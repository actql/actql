/* Physical staging only: the existing Effect Owner supplies the approved
 * request, original Content, claim and Account grant before these calls.
 * The original directory FD, not a resolved string, bounds every mutation. */
static napi_value local_fs_acquire_writer(napi_env env, local_fs_owner *owner,
    local_fs_original *parent, napi_value parent_value, const char *temporary,
    const char *destination, uint64_t maximum, local_fs_original *state_owner) {
  /* Publish cleanup custody before the first lock/open/stat can fail. */
  napi_value object = local_fs_allocate(env, owner, parent, parent_value, temporary, false, 0);
  if (!object) return NULL;
  local_fs_original *original = local_fs_argument(env, object, owner);
  if (!original || original->failure) return object;
  original->writable = true; original->max_write_bytes = maximum;
  original->payload_file = destination == NULL;
  if (!original->payload_file) {
    memcpy(original->destination, destination, strlen(destination) + 1);
    local_fs_original *root = state_owner;
    if (!root) {
      root = parent;
      while (root->parent && !root->exclusive_directory) root = root->parent;
    }
    if (root->write_active) {original->failure = EBUSY; return object;}
    if (!root->exclusive_directory && flock(root->descriptor, LOCK_EX | LOCK_NB) != 0) {
      original->failure = errno; return object;
    }
    if (state_owner) {
      state_owner->children++;
      original->write_peer = true;
    }
    root->write_active = true; original->write_root = root; original->write_lock = true;
  }
  original->descriptor = openat(parent->descriptor, temporary,
    O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0600);
  if (original->descriptor < 0) {original->failure = errno; return object;}
  if (fstat(original->descriptor, &original->identity) != 0 ||
      !S_ISREG(original->identity.st_mode) || original->identity.st_nlink != 1) {
    original->failure = errno ? errno : EINVAL; return object;
  }
  return object;
}

static napi_value local_fs_open_bound_writer(napi_env env, napi_callback_info info, bool source) {
  napi_value args[5]; size_t count = source ? 5 : 4; void *data = NULL;
  char temporary[LOCAL_NAME_BYTES + 1], destination[LOCAL_NAME_BYTES + 1];
  uint64_t maximum;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != (source ? 5u : 4u) || !data ||
      !local_fs_text(env, args[1], temporary, LOCAL_NAME_BYTES, false, false) ||
      !local_fs_text(env, args[2], destination, LOCAL_NAME_BYTES, false, false) ||
      !strcmp(temporary, destination) ||
      !bound(env, args[3], UINT64_C(2147483647), &maximum))
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *parent = local_fs_argument(env, args[0], data);
  if (!parent || !parent->directory || parent->depth >= LOCAL_DEPTH ||
      parent->children == UINT32_MAX || parent->stopping)
    return unavailable(env, "ForeignLocalFileRoot");
  local_fs_original *state = NULL;
  if (source) {
    state = local_fs_argument(env, args[4], data);
    if (!state || !state->exclusive_directory || !local_fs_current(state) ||
        state->children == UINT32_MAX || !parent->payload_area ||
        (strcmp(parent->name, "source") &&
          (strcmp(parent->name, "account") || strcmp(destination, "account.json"))) ||
        parent->parent != state->parent || parent == state)
      return unavailable(env, "ForeignLocalFileRoot");
  }
  return local_fs_acquire_writer(env, data, parent, args[0], temporary, destination, maximum, state);
}

static napi_value local_fs_open_writer(napi_env env, napi_callback_info info) {
  return local_fs_open_bound_writer(env, info, false);
}

static napi_value local_fs_open_source_writer(napi_env env, napi_callback_info info) {
  return local_fs_open_bound_writer(env, info, true);
}

static napi_value local_fs_open_payload_area_file(napi_env env, napi_callback_info info) {
  napi_value args[3]; size_t count = 3; void *data = NULL;
  char name[LOCAL_NAME_BYTES + 1]; uint64_t maximum;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 3 || !data ||
      !local_fs_text(env, args[1], name, LOCAL_NAME_BYTES, false, false) ||
      !bound(env, args[2], UINT64_C(2147483647), &maximum))
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *parent = local_fs_argument(env, args[0], data);
  if (!parent || !parent->payload_area || parent->children || !local_fs_current(parent))
    return unavailable(env, "LocalFileOriginalChanged");
  /* The adopted Publisher retains its state lease. The private area and
   * exclusive file are sufficient here without acquiring a second flock. */
  return local_fs_acquire_writer(env, data, parent, args[0], name, NULL, maximum, NULL);
}

static napi_value local_fs_sync_payload_area_file(napi_env env, napi_callback_info info) {
  napi_value args[1]; size_t count = 1; void *data = NULL;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 1 || !data)
    return unavailable(env, "ForeignLocalFileRoot");
  local_fs_original *file = local_fs_argument(env, args[0], data);
  if (!file || !file->payload_file || !local_fs_current(file))
    return unavailable(env, "LocalFileOriginalChanged");
  if ((file->written && fsync(file->descriptor) != 0) || fsync(file->parent->descriptor) != 0)
    return unavailable(env, "LocalFilePublishDurabilityUnknown");
  if (!local_fs_current(file)) return unavailable(env, "LocalFileOriginalChanged");
  return undefined(env);
}

static const napi_type_tag local_fs_writer_loan = {
  UINT64_C(0x414354514c575254), UINT64_C(0x4c4f414e2d763031)
};

typedef struct {
  local_fs_original *writer;
  napi_value buffer;
  size_t length;
  uint64_t start;
} local_fs_borrowed_writer;

static local_fs_borrowed_writer *local_fs_writer_loan_arguments(napi_env env,
    napi_callback_info info, size_t expected, napi_value *args) {
  local_fs_borrowed_writer *borrowed = local_fs_loan_state(env, info, &local_fs_writer_loan, expected, args);
  return borrowed && !borrowed->writer->stopping ? borrowed : NULL;
}

static bool local_fs_write_index(napi_env env, napi_value value, uint64_t maximum, uint64_t *result) {
  double number;
  if (napi_get_value_double(env, value, &number) != napi_ok ||
      !(number >= 0 && number <= (double)maximum) || (double)(uint64_t)number != number) return false;
  *result = (uint64_t)number;
  return true;
}

static napi_value local_fs_write_once(napi_env env, napi_callback_info info) {
  napi_value args[2];
  local_fs_borrowed_writer *borrowed = local_fs_writer_loan_arguments(env, info, 2, args);
  uint64_t offset, length;
  if (!borrowed) return unavailable(env, "LocalFileWriteUnavailable");
  if (!local_fs_write_index(env, args[0], borrowed->length, &offset) ||
      !bound(env, args[1], LOCAL_READ_BYTES, &length) || !length ||
      length > borrowed->length - offset)
    return unavailable(env, "InvalidLocalFileWrite");
  void *bytes = NULL;
  size_t current_length = 0;
  if (napi_get_buffer_info(env, borrowed->buffer, &bytes, &current_length) != napi_ok ||
      !bytes || current_length != borrowed->length)
    return unavailable(env, "InvalidLocalFileWriteBytes");
  ssize_t count = pwrite(borrowed->writer->descriptor, (const unsigned char *)bytes + offset,
    (size_t)length, (off_t)(borrowed->start + offset));
  napi_value result;
  return napi_create_int32(env, count < 0 ? -errno : (int32_t)count, &result) == napi_ok ? result : NULL;
}

static napi_value local_fs_record_write(napi_env env, napi_callback_info info) {
  napi_value args[2];
  local_fs_borrowed_writer *borrowed = local_fs_writer_loan_arguments(env, info, 2, args);
  uint64_t confirmed, failure;
  if (!borrowed) return unavailable(env, "LocalFileWriteUnavailable");
  if (!local_fs_write_index(env, args[0], borrowed->length, &confirmed) ||
      !local_fs_write_index(env, args[1], INT32_MAX, &failure))
    return unavailable(env, "InvalidLocalFileWrite");
  borrowed->writer->written = borrowed->start + confirmed;
  borrowed->writer->failure = (int)failure;
  return undefined(env);
}

static bool local_fs_private_payload_writer(local_fs_original *file) {
  return file && file->payload_file && !file->payload_stage_entered &&
    !file->payload_staged && file->parent && file->parent->payload_area;
}

static napi_value local_fs_borrow_writer(napi_env env, napi_callback_info info, bool private_payload) {
  napi_value args[3], loan, result;
  size_t count = 3, length = 0;
  void *data = NULL, *bytes = NULL;
  bool buffer = false;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 3 || !data ||
      napi_is_buffer(env, args[1], &buffer) != napi_ok || !buffer ||
      napi_get_buffer_info(env, args[1], &bytes, &length) != napi_ok ||
      !length || length > LOCAL_READ_BYTES)
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *original = local_fs_argument(env, args[0], data);
  if (!original || !original->writable || original->published ||
      (private_payload ? !local_fs_private_payload_writer(original) :
        (original->payload_file && !original->payload_staged)) ||
      original->children || length > original->max_write_bytes - original->written ||
      !local_fs_current(original)) return unavailable(env, "LocalFileWriteUnavailable");
  static const napi_property_descriptor methods[] = {
    {.utf8name = "writeOnce", .method = local_fs_write_once},
    {.utf8name = "recordWrite", .method = local_fs_record_write},
  };
  loan = local_fs_loan_object(env, &local_fs_writer_loan, methods,
    sizeof(methods) / sizeof(methods[0]));
  local_fs_borrowed_writer borrowed = {original, args[1], length, original->written};
  original->children++;
  result = local_fs_call_loan(env, args[0], args[2], loan, &borrowed);
  original->children--;
  return result;
}

static napi_value local_fs_with_writer(napi_env env, napi_callback_info info) {
  return local_fs_borrow_writer(env, info, false);
}

static napi_value local_fs_with_private_payload_writer(napi_env env, napi_callback_info info) {
  return local_fs_borrow_writer(env, info, true);
}

static napi_value local_fs_name_observation(napi_env env, const struct stat *value) {
  napi_value observation, mode, device, inode, size, links;
  if (napi_create_object(env, &observation) != napi_ok ||
      napi_create_uint32(env, (uint32_t)value->st_mode & S_IFMT, &mode) != napi_ok ||
      napi_create_bigint_uint64(env, (uint64_t)value->st_dev, &device) != napi_ok ||
      napi_create_bigint_uint64(env, (uint64_t)value->st_ino, &inode) != napi_ok ||
      napi_create_bigint_int64(env, (int64_t)value->st_size, &size) != napi_ok ||
      napi_create_bigint_uint64(env, (uint64_t)value->st_nlink, &links) != napi_ok ||
      napi_set_named_property(env, observation, "mode", mode) != napi_ok ||
      napi_set_named_property(env, observation, "device", device) != napi_ok ||
      napi_set_named_property(env, observation, "inode", inode) != napi_ok ||
      napi_set_named_property(env, observation, "size", size) != napi_ok ||
      napi_set_named_property(env, observation, "links", links) != napi_ok) return NULL;
  napi_value owner, permissions, modified_seconds, modified_nanos, changed_seconds, changed_nanos;
  int64_t ms, mn, cs, cn;
  local_fs_times(value, &ms, &mn, &cs, &cn);
  if (napi_create_uint32(env, (uint32_t)value->st_uid, &owner) != napi_ok ||
      napi_create_uint32(env, (uint32_t)value->st_mode & 0777, &permissions) != napi_ok ||
      napi_create_bigint_int64(env, ms, &modified_seconds) != napi_ok ||
      napi_create_bigint_int64(env, mn, &modified_nanos) != napi_ok ||
      napi_create_bigint_int64(env, cs, &changed_seconds) != napi_ok ||
      napi_create_bigint_int64(env, cn, &changed_nanos) != napi_ok ||
      napi_set_named_property(env, observation, "owner", owner) != napi_ok ||
      napi_set_named_property(env, observation, "permissions", permissions) != napi_ok ||
      napi_set_named_property(env, observation, "modifiedSeconds", modified_seconds) != napi_ok ||
      napi_set_named_property(env, observation, "modifiedNanos", modified_nanos) != napi_ok ||
      napi_set_named_property(env, observation, "changedSeconds", changed_seconds) != napi_ok ||
      napi_set_named_property(env, observation, "changedNanos", changed_nanos) != napi_ok) return NULL;
  return observation;
}

static napi_value local_fs_errno(napi_env env, int number) {
  napi_value result;
  return napi_create_int32(env, number, &result) == napi_ok ? result : NULL;
}

static const napi_type_tag local_fs_cleanup_loan = {
  UINT64_C(0x414354514c434c4e), UINT64_C(0x4c4f414e2d763031)
};

static local_fs_original *local_fs_unwrap_cleanup(napi_env env, napi_callback_info info) {
  return local_fs_loan_state(env, info, &local_fs_cleanup_loan, 0, NULL);
}

static napi_value local_fs_cleanup_stat(napi_env env, napi_callback_info info) {
  local_fs_original *file = local_fs_unwrap_cleanup(env, info);
  void *named = NULL;
  struct stat value;
  if (!file) return unavailable(env, "LocalFileOriginalChanged");
  if (napi_get_cb_info(env, info, NULL, NULL, NULL, &named) != napi_ok) return NULL;
  int result = named ? fstatat(file->parent->descriptor, file->name, &value, AT_SYMLINK_NOFOLLOW)
    : fstat(file->descriptor, &value);
  return result == 0 ? local_fs_name_observation(env, &value) : local_fs_errno(env, errno);
}

static napi_value local_fs_cleanup_unlink(napi_env env, napi_callback_info info) {
  local_fs_original *file = local_fs_unwrap_cleanup(env, info);
  if (!file) return unavailable(env, "LocalFileOriginalChanged");
  if (unlinkat(file->parent->descriptor, file->name, 0) != 0) return local_fs_errno(env, errno);
  file->unlinked = true;
  return local_fs_errno(env, 0);
}

static napi_value local_fs_cleanup_sync(napi_env env, napi_callback_info info) {
  local_fs_original *file = local_fs_unwrap_cleanup(env, info);
  if (!file) return unavailable(env, "LocalFileOriginalChanged");
  if (fsync(file->parent->descriptor) != 0) return local_fs_errno(env, errno);
  file->cleanup_synced = true;
  return local_fs_errno(env, 0);
}

static napi_value local_fs_with_writer_cleanup(napi_env env, napi_callback_info info) {
  napi_value args[2], loan, result, unlinked;
  size_t count = 2;
  void *data = NULL;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 2 || !data)
    return unavailable(env, "ForeignLocalFileRoot");
  local_fs_original *file = local_fs_argument(env, args[0], data);
  if (!file) return unavailable(env, "ForeignLocalFileRoot");
  file->stopping = true;
  if (file->children) return local_fs_errno(env, 0);
  if (!file->writable || file->payload_file || file->published || file->descriptor < 0 || file->cleanup_synced)
    return local_fs_errno(env, 0);
  struct stat parent;
  if (file->parent->descriptor < 0) return local_fs_errno(env, EBADF);
  if (fstat(file->parent->descriptor, &parent) != 0) return local_fs_errno(env, errno);
  if (!local_fs_same(&file->parent->identity, &parent)) return local_fs_errno(env, ESTALE);
  static const napi_property_descriptor methods[] = {
    {.utf8name = "descriptorStat", .method = local_fs_cleanup_stat},
    {.utf8name = "nameStat", .method = local_fs_cleanup_stat, .data = (void *)1},
    {.utf8name = "unlinkOnce", .method = local_fs_cleanup_unlink},
    {.utf8name = "syncOnce", .method = local_fs_cleanup_sync},
  };
  loan = local_fs_loan_object(env, &local_fs_cleanup_loan, methods,
    sizeof(methods) / sizeof(methods[0]));
  if (!loan || napi_get_boolean(env, file->unlinked, &unlinked) != napi_ok ||
      napi_set_named_property(env, loan, "unlinked", unlinked) != napi_ok) return NULL;
  file->children++;
  result = local_fs_call_loan(env, args[0], args[1], loan, file);
  file->children--;
  return result;
}

static napi_value local_fs_replace_rename(napi_env env, napi_callback_info info) {
  napi_value args[1];
  bool overwrite;
  local_fs_borrowed_writer *borrowed = local_fs_writer_loan_arguments(env, info, 1, args);
  if (!borrowed) return unavailable(env, "LocalFileWriteUnavailable");
  if (napi_get_value_bool(env, args[0], &overwrite) != napi_ok)
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *file = borrowed->writer;
  return local_fs_errno(env, local_fs_rename(file->parent->descriptor, file->name,
    file->destination, overwrite) == 0 ? 0 : errno);
}

static napi_value local_fs_replace_ack(napi_env env, napi_callback_info info) {
  local_fs_borrowed_writer *borrowed = local_fs_writer_loan_arguments(env, info, 0, NULL);
  if (!borrowed) return unavailable(env, "LocalFileWriteUnavailable");
  local_fs_original *file = borrowed->writer;
  file->published = true;
  memcpy(file->name, file->destination, strlen(file->destination) + 1);
  return undefined(env);
}

static napi_value local_fs_replace_sync(napi_env env, napi_callback_info info) {
  void *parent = NULL;
  local_fs_borrowed_writer *borrowed = local_fs_writer_loan_arguments(env, info, 0, NULL);
  if (!borrowed) return unavailable(env, "LocalFileWriteUnavailable");
  if (napi_get_cb_info(env, info, NULL, NULL, NULL, &parent) != napi_ok) return NULL;
  local_fs_original *file = borrowed->writer;
  int descriptor = parent ? file->parent->descriptor : file->descriptor;
  return local_fs_errno(env, fsync(descriptor) == 0 ? 0 : errno);
}

static napi_value local_fs_with_writer_publication(napi_env env, napi_callback_info info) {
  napi_value args[2], loan, result;
  size_t count = 2;
  void *data = NULL;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 2 || !data)
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *file = local_fs_argument(env, args[0], data);
  if (!file || !file->writable || file->payload_file || file->published || file->children ||
      !local_fs_current(file)) return unavailable(env, "LocalFileWriteUnavailable");
  static const napi_property_descriptor methods[] = {
    {.utf8name = "syncFile", .method = local_fs_replace_sync},
    {.utf8name = "syncParent", .method = local_fs_replace_sync, .data = (void *)1},
    {.utf8name = "renameOnce", .method = local_fs_replace_rename},
    {.utf8name = "recordRename", .method = local_fs_replace_ack},
  };
  loan = local_fs_loan_object(env, &local_fs_writer_loan, methods,
    sizeof(methods) / sizeof(methods[0]));
  local_fs_borrowed_writer borrowed = {.writer = file};
  file->children++;
  result = local_fs_call_loan(env, args[0], args[1], loan, &borrowed);
  file->children--;
  return result;
}

static const napi_type_tag local_fs_payload_loan = {
  UINT64_C(0x414354514c504159), UINT64_C(0x4c4f414e2d763031)
};

typedef enum {
  LOCAL_PAYLOAD_STAGE, LOCAL_PAYLOAD_STOP, LOCAL_PAYLOAD_PUBLISH
} local_fs_payload_action;

typedef struct {
  local_fs_payload_action action;
  local_fs_original *file, *source, *target;
  napi_ref target_ref;
  struct stat observed;
  char name[LOCAL_NAME_BYTES + 1];
} local_fs_borrowed_payload;

static local_fs_borrowed_payload *local_fs_payload_arguments(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_loan_state(env, info, &local_fs_payload_loan, 0, NULL);
  return loan && (!loan->target || !loan->target->stopping) &&
    (loan->action == LOCAL_PAYLOAD_PUBLISH || !loan->file->stopping) ? loan : NULL;
}

static napi_value local_fs_payload_descriptor_stat(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan) return unavailable(env, "LocalFileOriginalChanged");
  return fstat(loan->file->descriptor, &loan->observed) == 0
    ? local_fs_name_observation(env, &loan->observed) : local_fs_errno(env, errno);
}

static napi_value local_fs_payload_name_stat(napi_env env, napi_callback_info info) {
  void *final = NULL;
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan) return unavailable(env, "LocalFileOriginalChanged");
  if (napi_get_cb_info(env, info, NULL, NULL, NULL, &final) != napi_ok) return NULL;
  struct stat value;
  const char *name = final ? loan->name : loan->file->name;
  local_fs_original *directory = final ? loan->target : loan->source;
  if (!directory) return unavailable(env, "LocalFileOriginalChanged");
  return fstatat(directory->descriptor, name, &value, AT_SYMLINK_NOFOLLOW) == 0
    ? local_fs_name_observation(env, &value) : local_fs_errno(env, errno);
}

static napi_value local_fs_payload_stop_stat(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan) return unavailable(env, "LocalFileOriginalChanged");
  return local_fs_name_observation(env, &loan->file->payload_stop);
}

static napi_value local_fs_payload_sync(napi_env env, napi_callback_info info) {
  void *data = NULL;
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan) return unavailable(env, "LocalFileOriginalChanged");
  if (napi_get_cb_info(env, info, NULL, NULL, NULL, &data) != napi_ok) return NULL;
  if ((data == (void *)1 && !loan->source) || (data == (void *)2 && !loan->target))
    return unavailable(env, "LocalFileOriginalChanged");
  int descriptor = data == (void *)1 ? loan->source->descriptor
    : data == (void *)2 ? loan->target->descriptor : loan->file->descriptor;
  return local_fs_errno(env, fsync(descriptor) == 0 ? 0 : errno);
}

static napi_value local_fs_payload_link(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan || !loan->target) return unavailable(env, "LocalFileOriginalChanged");
  return local_fs_errno(env, linkat(loan->source->descriptor, loan->file->name,
    loan->target->descriptor, loan->name, 0) == 0 ? 0 : errno);
}

static napi_value local_fs_payload_unlink(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan || !loan->target) return unavailable(env, "LocalFileOriginalChanged");
  return local_fs_errno(env, unlinkat(loan->source->descriptor, loan->file->name, 0) == 0 ? 0 : errno);
}

static napi_value local_fs_payload_record_attempt(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan) return unavailable(env, "LocalFileOriginalChanged");
  if (loan->action == LOCAL_PAYLOAD_STAGE) loan->file->payload_stage_entered = true;
  else if (loan->action == LOCAL_PAYLOAD_PUBLISH) loan->file->payload_final_entered = true;
  return undefined(env);
}

static napi_value local_fs_payload_record_stage_name(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan || !loan->target_ref) return unavailable(env, "LocalFileOriginalChanged");
  local_fs_original *file = loan->file;
  napi_delete_reference(env, file->parent_reference);
  loan->source->children--;
  loan->target->children++;
  file->parent = loan->target;
  file->parent_reference = loan->target_ref;
  loan->target_ref = NULL;
  memcpy(file->name, loan->name, strlen(loan->name) + 1);
  return undefined(env);
}

static napi_value local_fs_payload_record_staged(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan || loan->action != LOCAL_PAYLOAD_STAGE)
    return unavailable(env, "LocalFileOriginalChanged");
  loan->file->payload_staged = true;
  return undefined(env);
}

static napi_value local_fs_payload_record_stop(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan || loan->action != LOCAL_PAYLOAD_STOP)
    return unavailable(env, "LocalFileOriginalChanged");
  local_fs_original *file = loan->file;
  file->payload_stop = loan->observed;
  file->payload_root_device = file->parent->identity.st_dev;
  file->payload_root_inode = file->parent->identity.st_ino;
  file->payload_stop_prepared = true;
  file->published = true;
  return undefined(env);
}

static napi_value local_fs_payload_recheck(napi_env env, napi_callback_info info) {
  local_fs_borrowed_payload *loan = local_fs_payload_arguments(env, info);
  if (!loan || !local_fs_current(loan->file))
    return local_fs_errno(env, ESTALE);
  return local_fs_errno(env, 0);
}

static napi_value local_fs_borrow_payload(napi_env env, napi_callback_info info,
    local_fs_payload_action action, bool completed_private_payload) {
  const size_t expected = action == LOCAL_PAYLOAD_STOP ? 2 : 4;
  napi_value args[4], handle, result, written;
  size_t count = expected;
  void *data = NULL;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != expected || !data)
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_borrowed_payload original = {0};
  original.action = action;
  local_fs_original *file = local_fs_argument(env, args[0], data);
  if (!file || !file->payload_file || file->children)
    return unavailable(env, "LocalFileOriginalChanged");
  original.file = file;
  original.source = file->parent;
  if (action != LOCAL_PAYLOAD_STOP) {
    if (!local_fs_text(env, args[2], original.name, LOCAL_NAME_BYTES, false, false))
      return unavailable(env, "InvalidLocalFileWrite");
    original.target = local_fs_argument(env, args[1], data);
    if (!original.target || !original.target->directory ||
        original.target->children >= UINT32_MAX - 1 ||
        (action == LOCAL_PAYLOAD_PUBLISH && !local_fs_current(original.target))) return unavailable(env, "LocalFileOriginalChanged");
  }
  if (action == LOCAL_PAYLOAD_STAGE) {
    if (!original.source || !original.source->payload_area || original.source->parent != original.target ||
        !local_fs_current(file) || file->payload_stage_entered ||
        (completed_private_payload ? !local_fs_private_payload_writer(file) || !file->written : file->written != 0))
      return unavailable(env, "LocalFileOriginalChanged");
  } else if (action == LOCAL_PAYLOAD_STOP) {
    if (!local_fs_current(file) || !file->payload_staged || file->payload_stop_prepared)
      return unavailable(env, "LocalFileOriginalChanged");
  } else {
    if (!file->payload_stop_prepared || !file->closed || file->payload_final_entered ||
        !strcmp(file->name, original.name) ||
        original.target->identity.st_dev != file->payload_root_device ||
        original.target->identity.st_ino != file->payload_root_inode)
      return unavailable(env, "LocalFileOriginalChanged");
    original.source = original.target;
  }
  static const napi_property_descriptor methods[] = {
    {.utf8name = "descriptorStat", .method = local_fs_payload_descriptor_stat},
    {.utf8name = "stagingStat", .method = local_fs_payload_name_stat},
    {.utf8name = "finalStat", .method = local_fs_payload_name_stat, .data = (void *)1},
    {.utf8name = "stopStat", .method = local_fs_payload_stop_stat},
    {.utf8name = "syncFile", .method = local_fs_payload_sync},
    {.utf8name = "syncSource", .method = local_fs_payload_sync, .data = (void *)1},
    {.utf8name = "syncTarget", .method = local_fs_payload_sync, .data = (void *)2},
    {.utf8name = "linkOnce", .method = local_fs_payload_link},
    {.utf8name = "unlinkOnce", .method = local_fs_payload_unlink},
    {.utf8name = "recordAttempt", .method = local_fs_payload_record_attempt},
    {.utf8name = "recordStageName", .method = local_fs_payload_record_stage_name},
    {.utf8name = "recordStaged", .method = local_fs_payload_record_staged},
    {.utf8name = "recordStop", .method = local_fs_payload_record_stop},
    {.utf8name = "recheck", .method = local_fs_payload_recheck},
  };
  handle = local_fs_loan_object(env, &local_fs_payload_loan, methods,
    sizeof(methods) / sizeof(methods[0]));
  if (!handle || napi_create_bigint_uint64(env, file->written, &written) != napi_ok ||
      napi_set_named_property(env, handle, "written", written) != napi_ok) return NULL;
  if (action == LOCAL_PAYLOAD_STAGE &&
      napi_create_reference(env, args[1], 1, &original.target_ref) != napi_ok) return NULL;
  file->children++;
  if (original.target) original.target->children++;
  result = local_fs_call_loan(env, args[0], args[expected - 1], handle, &original);
  if (original.target) original.target->children--;
  file->children--;
  if (original.target_ref) napi_delete_reference(env, original.target_ref);
  return result;
}

static napi_value local_fs_with_payload_staging(napi_env env, napi_callback_info info) {
  return local_fs_borrow_payload(env, info, LOCAL_PAYLOAD_STAGE, false);
}

static napi_value local_fs_with_completed_payload_staging(napi_env env, napi_callback_info info) {
  return local_fs_borrow_payload(env, info, LOCAL_PAYLOAD_STAGE, true);
}

static napi_value local_fs_with_payload_stop(napi_env env, napi_callback_info info) {
  return local_fs_borrow_payload(env, info, LOCAL_PAYLOAD_STOP, false);
}

static napi_value local_fs_with_payload_publication(napi_env env, napi_callback_info info) {
  return local_fs_borrow_payload(env, info, LOCAL_PAYLOAD_PUBLISH, false);
}
