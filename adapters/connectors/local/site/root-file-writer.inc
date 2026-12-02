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

static napi_value local_fs_write(napi_env env, napi_callback_info info) {
  napi_value args[2]; size_t count = 2, length = 0; void *data = NULL, *bytes = NULL;
  bool buffer = false;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 2 || !data ||
      napi_is_buffer(env, args[1], &buffer) != napi_ok || !buffer ||
      napi_get_buffer_info(env, args[1], &bytes, &length) != napi_ok ||
      !length || length > LOCAL_READ_BYTES)
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *original = local_fs_argument(env, args[0], data);
  if (!local_fs_current(original) || !original->writable || original->published ||
      (original->payload_file && !original->payload_staged) ||
      length > original->max_write_bytes - original->written)
    return unavailable(env, "LocalFileWriteUnavailable");
  size_t offset = 0;
  while (offset < length) {
    ssize_t amount = pwrite(original->descriptor, (unsigned char *)bytes + offset,
      length - offset, (off_t)(original->written + offset));
    if (amount < 0 && errno == EINTR) continue;
    if (amount <= 0) {
      original->failure = amount < 0 ? errno : EIO;
      return unavailable(env, "LocalFileWriteFailed");
    }
    offset += (size_t)amount;
  }
  original->written += length;
  return undefined(env);
}

static napi_value local_fs_publish(napi_env env, napi_callback_info info) {
  napi_value args[2]; size_t count = 2; void *data = NULL; bool overwrite;
  napi_valuetype type;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 2 || !data ||
      napi_typeof(env, args[1], &type) != napi_ok || type != napi_boolean ||
      napi_get_value_bool(env, args[1], &overwrite) != napi_ok)
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *original = local_fs_argument(env, args[0], data);
  if (!local_fs_current(original) || !original->writable || original->payload_file || original->published)
    return unavailable(env, "LocalFileWriteUnavailable");
  if (fsync(original->descriptor) != 0) return unavailable(env, "LocalFileSyncFailed");
  /* Exclusive rename is the create condition itself, not a preceding exists
   * check. Replacement swaps the directory entry, never follows its symlink. */
  int result = local_fs_rename(original->parent->descriptor, original->name,
    original->destination, overwrite);
  if (result != 0) return unavailable(env,
    errno == EEXIST ? "LocalFileDestinationExists" : "LocalFilePublishFailed");
  original->published = true;
  memcpy(original->name, original->destination, strlen(original->destination) + 1);
  /* A failure after rename is an uncertain durable outcome. The Effect's
   * original claim/journal must reconcile it; this method never retries. */
  if (fsync(original->parent->descriptor) != 0)
    return unavailable(env, "LocalFilePublishDurabilityUnknown");
  return undefined(env);
}

/* Match one owned file relative to its held directory. Link/unlink may change
 * ctime; a pre-link stop comparison includes it, the post-link match does not. */
static bool local_fs_payload_name_matches(local_fs_original *root, const char *name,
    const struct stat *expected, bool check_ctime) {
  struct stat actual;
  if (fstatat(root->descriptor, name, &actual, AT_SYMLINK_NOFOLLOW) != 0 ||
      !local_fs_same(expected, &actual) || !S_ISREG(actual.st_mode) ||
      actual.st_uid != geteuid() || (actual.st_mode & 077) != 0 ||
      actual.st_size != expected->st_size) return false;
  int64_t ems, emn, ecs, ecn, ams, amn, acs, acn;
  local_fs_times(expected, &ems, &emn, &ecs, &ecn);
  local_fs_times(&actual, &ams, &amn, &acs, &acn);
  return ems == ams && emn == amn && (!check_ctime || (ecs == acs && ecn == acn));
}

static napi_value local_fs_stage_payload_area_file(napi_env env, napi_callback_info info) {
  napi_value args[3]; size_t count = 3; void *data = NULL;
  char stage[LOCAL_NAME_BYTES + 1];
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 3 || !data ||
      !local_fs_text(env, args[2], stage, LOCAL_NAME_BYTES, false, false))
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *file = local_fs_argument(env, args[0], data);
  local_fs_original *target = local_fs_argument(env, args[1], data);
  if (!file || !target || !file->payload_file || file->payload_stage_entered ||
      file->written || !local_fs_current(file) || !local_fs_current(target) ||
      !file->parent || !file->parent->payload_area || file->parent->parent != target ||
      target->children == UINT32_MAX) return unavailable(env, "LocalFileOriginalChanged");
  local_fs_original *source = file->parent;
  struct stat identity;
  if (fstat(file->descriptor, &identity) != 0 || identity.st_size != 0)
    return unavailable(env, "LocalFileOriginalChanged");
  napi_ref target_ref = NULL;
  if (napi_create_reference(env, args[1], 1, &target_ref) != napi_ok) return NULL;
  file->payload_stage_entered = true;
  const char *error = NULL;
  if (linkat(source->descriptor, file->name, target->descriptor, stage, 0) != 0) {
    error = errno == EEXIST ? "LocalFileDestinationExists" : "LocalFilePublishFailed";
  } else if (!local_fs_payload_name_matches(target, stage, &identity, false) ||
      !local_fs_payload_name_matches(source, file->name, &identity, false) ||
      fsync(target->descriptor) != 0 || fsync(source->descriptor) != 0 ||
      !local_fs_payload_name_matches(source, file->name, &identity, false) ||
      unlinkat(source->descriptor, file->name, 0) != 0) {
    error = "LocalFilePublishDurabilityUnknown";
  }
  if (error) {
    napi_delete_reference(env, target_ref);
    return unavailable(env, error);
  }
  /* The staged name now owns the live writer, even if the final sync fails. */
  napi_delete_reference(env, file->parent_reference);
  source->children--;
  target->children++;
  file->parent = target;
  file->parent_reference = target_ref;
  memcpy(file->name, stage, strlen(stage) + 1);
  if (fsync(source->descriptor) != 0 || !local_fs_current(file))
    return unavailable(env, "LocalFilePublishDurabilityUnknown");
  file->payload_staged = true;
  return undefined(env);
}

static napi_value local_fs_prepare_payload_file_stop(napi_env env, napi_callback_info info) {
  local_fs_original *file = local_fs_one(env, info);
  if (!file || !file->payload_file || !file->payload_staged || file->payload_stop_prepared ||
      !local_fs_current(file)) return unavailable(env, "LocalFileOriginalChanged");
  if (fsync(file->descriptor) != 0) return unavailable(env, "LocalFileSyncFailed");
  if (!local_fs_current(file) || fstat(file->descriptor, &file->payload_stop) != 0 ||
      file->payload_stop.st_size < 0 || (uint64_t)file->payload_stop.st_size != file->written)
    return unavailable(env, "LocalFileOriginalChanged");
  file->payload_root_device = file->parent->identity.st_dev;
  file->payload_root_inode = file->parent->identity.st_ino;
  file->payload_stop_prepared = true;
  file->published = true; /* Disable any further write prior to physical close. */
  return undefined(env);
}

static napi_value local_fs_publish_stopped_payload_file(napi_env env, napi_callback_info info) {
  napi_value args[3]; size_t count = 3; void *data = NULL;
  char destination[LOCAL_NAME_BYTES + 1];
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 3 || !data ||
      !local_fs_text(env, args[2], destination, LOCAL_NAME_BYTES, false, false))
    return unavailable(env, "InvalidLocalFileWrite");
  local_fs_original *file = local_fs_argument(env, args[0], data);
  local_fs_original *root = local_fs_argument(env, args[1], data);
  if (!file || !root || !file->payload_stop_prepared || !file->closed ||
      file->payload_final_entered || !root->directory || !strcmp(file->name, destination) ||
      !local_fs_current(root) || root->identity.st_dev != file->payload_root_device ||
      root->identity.st_ino != file->payload_root_inode ||
      !local_fs_payload_name_matches(root, file->name, &file->payload_stop, true))
    return unavailable(env, "LocalFileOriginalChanged");
  file->payload_final_entered = true;
  if (linkat(root->descriptor, file->name, root->descriptor, destination, 0) != 0)
    return unavailable(env, errno == EEXIST ? "LocalFileDestinationExists" : "LocalFilePublishFailed");
  if (!local_fs_payload_name_matches(root, destination, &file->payload_stop, false) ||
      fsync(root->descriptor) != 0 ||
      !local_fs_payload_name_matches(root, file->name, &file->payload_stop, false) ||
      unlinkat(root->descriptor, file->name, 0) != 0 ||
      fsync(root->descriptor) != 0 ||
      !local_fs_payload_name_matches(root, destination, &file->payload_stop, false))
    return unavailable(env, "LocalFilePublishDurabilityUnknown");
  return undefined(env);
}
