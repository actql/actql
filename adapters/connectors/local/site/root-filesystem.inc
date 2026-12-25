/* Local Connector I/O under an original directory descriptor. These handles
 * carry acquired descriptor custody, not Account, Run or read permission. */
#include <dirent.h>
#include <stdio.h>
#include <sys/file.h>

#include "root-filesystem-platform.inc"

#define LOCAL_NAME_BYTES 1024
#define LOCAL_ROOT_BYTES 4096
#define LOCAL_READ_BYTES 65536
/* The public reader ceiling counts relative path components. Its directory
 * iterator and final file add two physical child levels under that path. */
#define LOCAL_DEPTH 130

typedef struct local_fs_owner { napi_type_tag tag; } local_fs_owner;
typedef struct local_fs_original {
  local_fs_owner *owner;
  struct local_fs_original *parent;
  napi_ref retained, parent_reference;
  int descriptor, failure, close_error;
  bool consumed, closed, stopping, directory, writable, published, unlinked, cleanup_synced;
  bool write_active, write_lock, write_peer, exclusive_directory, publication_lock, payload_area, payload_file;
  bool payload_stage_entered, payload_staged, payload_stop_prepared, payload_final_entered;
  dev_t payload_root_device;
  ino_t payload_root_inode;
  struct stat payload_stop;
  struct local_fs_original *write_root;
  uint32_t children, depth;
  uint64_t entries, max_entries;
  uint64_t written, max_write_bytes;
  DIR *stream;
  struct stat identity;
  char name[LOCAL_ROOT_BYTES + 1];
  char destination[LOCAL_NAME_BYTES + 1];
} local_fs_original;

static bool local_fs_text(napi_env env, napi_value value, char *output,
    size_t maximum, bool root, bool self) {
  napi_valuetype type; size_t units = 0, bytes = 0, copied = 0;
  uint16_t text[LOCAL_ROOT_BYTES + 1];
  if (napi_typeof(env, value, &type) != napi_ok || type != napi_string ||
      napi_get_value_string_utf16(env, value, NULL, 0, &units) != napi_ok ||
      units > maximum || (!units && !self) ||
      napi_get_value_string_utf16(env, value, text, LOCAL_ROOT_BYTES + 1, &copied) != napi_ok ||
      copied != units) return false;
  for (size_t index = 0; index < units; index++) {
    uint16_t unit = text[index];
    if (!unit) return false;
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (++index == units || text[index] < 0xdc00 || text[index] > 0xdfff) return false;
    } else if (unit >= 0xdc00 && unit <= 0xdfff) return false;
  }
  if (napi_get_value_string_utf8(env, value, NULL, 0, &bytes) != napi_ok || bytes > maximum ||
      napi_get_value_string_utf8(env, value, output, maximum + 1, &copied) != napi_ok ||
      copied != bytes || memchr(output, 0, bytes)) return false;
  if (root) return bytes && output[0] == '/';
  return !strchr(output, '/') && strcmp(output, ".") && strcmp(output, "..");
}
static local_fs_original *local_fs_argument(napi_env env, napi_value value,
    local_fs_owner *owner) {
  bool matches = false; void *wrapped = NULL;
  if (napi_check_object_type_tag(env, value, &owner->tag, &matches) != napi_ok || !matches ||
      napi_unwrap(env, value, &wrapped) != napi_ok || !wrapped) return NULL;
  local_fs_original *original = wrapped;
  return original->owner == owner ? original : NULL;
}
static bool local_fs_same(const struct stat *a, const struct stat *b) {
  return a->st_dev == b->st_dev && a->st_ino == b->st_ino &&
    (a->st_mode & S_IFMT) == (b->st_mode & S_IFMT) && b->st_nlink != 0;
}
static bool local_fs_private_directory(const struct stat *value) {
  return S_ISDIR(value->st_mode) && value->st_uid == geteuid() && (value->st_mode & 077) == 0;
}
static bool local_fs_current(local_fs_original *original) {
  if (!original || original->consumed || original->stopping || original->failure || original->descriptor < 0) return false;
  struct stat descriptor, named;
  if (fstat(original->descriptor, &descriptor) != 0 ||
      !local_fs_same(&original->identity, &descriptor) ||
      ((original->exclusive_directory || original->payload_area) && !local_fs_private_directory(&descriptor)) ||
      (original->payload_file && (descriptor.st_uid != geteuid() || (descriptor.st_mode & 077) != 0 ||
        descriptor.st_size < 0 || (uint64_t)descriptor.st_size > original->max_write_bytes))) goto stale;
  if (original->parent) {
    if (!local_fs_current(original->parent) ||
        fstatat(original->parent->descriptor, original->name[0] ? original->name : ".",
          &named, AT_SYMLINK_NOFOLLOW) != 0) goto stale;
  } else if (lstat(original->name, &named) != 0) goto stale;
  if (!local_fs_same(&original->identity, &named) ||
      (original->write_peer && !local_fs_current(original->write_root))) goto stale;
  return true;
stale:
  original->failure = ESTALE; return false;
}
static void local_fs_finalize(napi_env env, void *data, void *hint) {
  (void)env; (void)hint;
  local_fs_original *original = data;
  /* A strong reference retains every live or uncertain physical original.
   * Finalization/process teardown is never used to acknowledge its close. */
  if (original->descriptor >= 0 || original->stream || original->parent_reference) return;
  free(original);
}
static napi_value local_fs_allocate(napi_env env, local_fs_owner *owner,
    local_fs_original *parent, napi_value parent_value, const char *name,
    bool directory, uint64_t entries) {
  local_fs_original *original = calloc(1, sizeof(*original)); napi_value object;
  if (!original) return unavailable(env, "LocalFileAllocationFailed");
  original->owner = owner; original->descriptor = -1;
  original->directory = directory; original->max_entries = entries;
  original->parent = parent; original->depth = parent ? parent->depth + 1 : 0;
  memcpy(original->name, name, strlen(name) + 1);
  if (napi_create_object(env, &object) != napi_ok ||
      napi_type_tag_object(env, object, &owner->tag) != napi_ok) {free(original); return NULL;}
  if (napi_wrap(env, object, original, local_fs_finalize, NULL, NULL) != napi_ok) {
    free(original); return NULL;
  }
  if (parent && napi_create_reference(env, parent_value, 1, &original->parent_reference) != napi_ok) return NULL;
  if (napi_create_reference(env, object, 1, &original->retained) != napi_ok) {
    if (original->parent_reference) {
      napi_delete_reference(env, original->parent_reference); original->parent_reference = NULL;
    }
    return NULL;
  }
  /* Publish the cleanup-capable wrapper before the first fallible syscall.
   * Failed open/stat/stream initialization returns this same original. */
  if (parent) {
    parent->children++;
    if (!local_fs_current(parent)) {original->failure = ESTALE; return object;}
  }
  return object;
}
static napi_value local_fs_create(napi_env env, local_fs_owner *owner,
    local_fs_original *parent, napi_value parent_value, const char *name,
    bool directory, uint64_t entries) {
  napi_value object = local_fs_allocate(env, owner, parent, parent_value, name, directory, entries);
  if (!object) return NULL;
  local_fs_original *original = local_fs_argument(env, object, owner);
  if (!original || original->failure) return object;
  if (parent) {
    struct stat named;
    if (fstatat(parent->descriptor, name[0] ? name : ".", &named, AT_SYMLINK_NOFOLLOW) != 0) {
      original->failure = errno; return object;
    }
    if (directory ? !S_ISDIR(named.st_mode) : !S_ISREG(named.st_mode)) {
      original->failure = EINVAL; return object;
    }
  }
  /* Nonblocking open also prevents a raced regular-file-to-FIFO replacement
   * from blocking before fstat can reject the acquired non-regular child. */
  int flags = O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | (directory ? O_DIRECTORY : 0);
  original->descriptor = parent
    ? openat(parent->descriptor, name[0] ? name : ".", flags) : open(name, flags);
  if (original->descriptor < 0) {original->failure = errno; return object;}
  if (fstat(original->descriptor, &original->identity) != 0) {
    original->failure = errno; return object;
  }
  if (directory ? !S_ISDIR(original->identity.st_mode) : !S_ISREG(original->identity.st_mode)) {
    original->failure = EINVAL; return object;
  }
  if (directory && parent) {
    original->stream = fdopendir(original->descriptor);
    if (!original->stream) original->failure = errno;
  }
  return object;
}
static void local_fs_lock_directory(local_fs_original *original) {
  int locked;
  do {locked = flock(original->descriptor, LOCK_EX | LOCK_NB);} while (locked < 0 && errno == EINTR);
  if (locked != 0) original->failure = errno;
}

/* The installed Host lends the existing Store flock as a physical descriptor.
 * Busy is reported only after this unsuccessful descriptor is closed. */
static napi_value local_fs_open_advisory_lock(napi_env env, napi_callback_info info) {
  napi_value args[3], result;
  size_t count = 3;
  char path[LOCAL_ROOT_BYTES + 1];
  bool directory, shared;
  if (napi_get_cb_info(env, info, &count, args, NULL, NULL) != napi_ok || count != 3 ||
      !local_fs_text(env, args[0], path, LOCAL_ROOT_BYTES, true, false) ||
      napi_get_value_bool(env, args[1], &directory) != napi_ok ||
      napi_get_value_bool(env, args[2], &shared) != napi_ok)
    return unavailable(env, "InvalidLocalAdvisoryLock");

  int access = directory ? O_RDONLY | O_DIRECTORY : O_RDWR | O_CREAT;
  int descriptor = open(path, access | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0600);
  if (descriptor < 0) return unavailable(env, "LocalAdvisoryLockOpenFailed");
  struct stat original;
  if (fstat(descriptor, &original) != 0 ||
      (directory ? !S_ISDIR(original.st_mode) : !S_ISREG(original.st_mode))) {
    if (close(descriptor) != 0) return unavailable(env, "LocalAdvisoryLockReturnFailed");
    return unavailable(env, "InvalidLocalAdvisoryLock");
  }

  int locked;
  do {
    locked = flock(descriptor, (shared ? LOCK_SH : LOCK_EX) | LOCK_NB);
  } while (locked != 0 && errno == EINTR);
  if (locked != 0) {
    int cause = errno;
    if (close(descriptor) != 0) return unavailable(env, "LocalAdvisoryLockReturnFailed");
    if (cause == EAGAIN || cause == EWOULDBLOCK)
      return unavailable(env, "LocalAdvisoryLockHeld");
    return unavailable(env, "LocalAdvisoryLockFailed");
  }
  if (napi_create_int32(env, descriptor, &result) == napi_ok) return result;
  if (close(descriptor) != 0) return unavailable(env, "LocalAdvisoryLockReturnFailed");
  return NULL;
}
static napi_value local_fs_open_root_original(napi_env env, napi_callback_info info, bool lock) {
  napi_value args[1]; size_t count = 1; void *data = NULL;
  char path[LOCAL_ROOT_BYTES + 1];
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 1 || !data ||
      !local_fs_text(env, args[0], path, LOCAL_ROOT_BYTES, true, false))
    return unavailable(env, "InvalidLocalFileRoot");
  napi_value object = local_fs_create(env, data, NULL, NULL, path, true, 0);
  if (lock && object) {
    local_fs_original *original = local_fs_argument(env, object, data);
    if (original && !original->failure) {
      original->publication_lock = true;
      local_fs_lock_directory(original);
    }
  }
  return object;
}
static napi_value local_fs_open_root(napi_env env, napi_callback_info info) {
  return local_fs_open_root_original(env, info, false);
}
static napi_value local_fs_open_locked_root(napi_env env, napi_callback_info info) {
  return local_fs_open_root_original(env, info, true);
}
static napi_value local_fs_open_child(napi_env env, napi_callback_info info, bool directory) {
  napi_value args[3]; size_t count = directory ? 3 : 2; void *data = NULL;
  char name[LOCAL_NAME_BYTES + 1]; uint64_t entries = 0;
  /* The entry bound crosses N-API as a JavaScript safe integer. */
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok ||
      count != (directory ? 3u : 2u) || !data ||
      !local_fs_text(env, args[1], name, LOCAL_NAME_BYTES, false, directory) ||
      (directory && !bound(env, args[2], UINT64_C(9007199254740991), &entries)))
    return unavailable(env, "InvalidLocalFileChild");
  local_fs_original *parent = local_fs_argument(env, args[0], data);
  if (!parent || !parent->directory || parent->depth >= LOCAL_DEPTH ||
      parent->children == UINT32_MAX) return unavailable(env, "ForeignLocalFileRoot");
  if (parent->stopping) return unavailable(env, "LocalFileOriginalChanged");
  return local_fs_create(env, data, parent, args[0], name, directory, entries);
}
/* Acquire a new private child relative to the original results descriptor.
 * Returning the retained handle preserves custody even when observation fails
 * after mkdir. Sync is a separate operation on this same acquired directory. */
static napi_value local_fs_create_payload_area(napi_env env, napi_callback_info info) {
  napi_value args[2]; size_t count = 2; void *data = NULL;
  char name[LOCAL_NAME_BYTES + 1];
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 2 || !data ||
      !local_fs_text(env, args[1], name, LOCAL_NAME_BYTES, false, false))
    return unavailable(env, "InvalidLocalFileChild");
  local_fs_original *parent = local_fs_argument(env, args[0], data);
  if (!parent || !parent->directory || parent->depth != 0 || parent->children == UINT32_MAX)
    return unavailable(env, "ForeignLocalFileRoot");
  if (!local_fs_current(parent)) return unavailable(env, "LocalFileOriginalChanged");
  napi_value object = local_fs_allocate(env, data, parent, args[0], name, true, 0);
  if (!object) return NULL;
  local_fs_original *area = local_fs_argument(env, object, data);
  if (!area || area->failure) return object;
  if (mkdirat(parent->descriptor, name, 0700) != 0) {
    area->failure = errno;
    return object;
  }
  struct stat named;
  if (fstatat(parent->descriptor, name, &named, AT_SYMLINK_NOFOLLOW) != 0) {
    area->failure = errno;
    return object;
  }
  if (!local_fs_private_directory(&named)) {area->failure = ESTALE; return object;}
  area->descriptor = openat(parent->descriptor, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | O_DIRECTORY);
  if (area->descriptor < 0 || fstat(area->descriptor, &area->identity) != 0) {
    area->failure = errno;
    return object;
  }
  if (!local_fs_same(&named, &area->identity) || !local_fs_private_directory(&area->identity)) {
    area->failure = ESTALE;
    return object;
  }
  area->payload_area = true;
  return object;
}

static napi_value local_fs_sync_payload_area(napi_env env, napi_callback_info info) {
  napi_value args[1]; size_t count = 1; void *data = NULL;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 1 || !data)
    return unavailable(env, "ForeignLocalFileRoot");
  local_fs_original *area = local_fs_argument(env, args[0], data);
  if (!area || !area->payload_area || !local_fs_current(area))
    return unavailable(env, "LocalFileOriginalChanged");
  if (fsync(area->parent->descriptor) != 0) return unavailable(env, "LocalFilePublishDurabilityUnknown");
  if (!local_fs_current(area)) return unavailable(env, "LocalFileOriginalChanged");
  return undefined(env);
}

static napi_value local_fs_open_directory(napi_env env, napi_callback_info info) {
  return local_fs_open_child(env, info, true);
}
static napi_value local_fs_open_locked_directory(napi_env env, napi_callback_info info) {
  napi_value args[4]; size_t count = 4; void *data = NULL;
  char name[LOCAL_NAME_BYTES + 1]; uint64_t device, inode; bool lossless;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok ||
      count != 4 || !data || !local_fs_text(env, args[1], name, LOCAL_NAME_BYTES, false, false) ||
      napi_get_value_bigint_uint64(env, args[2], &device, &lossless) != napi_ok || !lossless ||
      napi_get_value_bigint_uint64(env, args[3], &inode, &lossless) != napi_ok || !lossless)
    return unavailable(env, "InvalidLocalSqliteStateDirectory");
  local_fs_original *parent = local_fs_argument(env, args[0], data);
  if (!local_fs_current(parent) || !parent->directory || parent->depth != 0 ||
      parent->children == UINT32_MAX) return unavailable(env, "LocalFileOriginalChanged");
  napi_value object = local_fs_allocate(env, data, parent, args[0], name, true, 0);
  if (!object) return NULL;
  local_fs_original *original = local_fs_argument(env, object, data);
  if (!original || original->failure) return object;
  struct stat named;
  const int flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC;
  original->exclusive_directory = true;
  if (fstatat(parent->descriptor, name, &named, AT_SYMLINK_NOFOLLOW) != 0 ||
      !local_fs_private_directory(&named) ||
      (uint64_t)named.st_dev != device || (uint64_t)named.st_ino != inode) {
    original->failure = ESTALE; return object;
  }
  original->descriptor = openat(parent->descriptor, name, flags);
  if (original->descriptor < 0 ||
      fstat(original->descriptor, &original->identity) != 0 ||
      !local_fs_same(&named, &original->identity) || !local_fs_current(original)) {
    original->failure = ESTALE; return object;
  }
  local_fs_lock_directory(original);
  if (!original->failure) local_fs_current(original);
  return object;
}
static napi_value local_fs_open_file(napi_env env, napi_callback_info info) {
  return local_fs_open_child(env, info, false);
}
static local_fs_original *local_fs_one(napi_env env, napi_callback_info info) {
  napi_value args[1]; size_t count = 1; void *data = NULL;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 1 || !data) return NULL;
  return local_fs_argument(env, args[0], data);
}
static napi_value local_fs_check(napi_env env, napi_callback_info info) {
  local_fs_original *original = local_fs_one(env, info);
  if (original && (original->exclusive_directory || original->publication_lock) &&
      (original->failure == EWOULDBLOCK || original->failure == EAGAIN))
    return unavailable(env, "LocalSqliteStateDirectoryBusy");
  if (!local_fs_current(original)) return unavailable(env, "LocalFileOriginalChanged");
  return undefined(env);
}
static bool local_fs_bigint(napi_env env, napi_value result, const char *name, int64_t number) {
  napi_value value;
  return napi_create_bigint_int64(env, number, &value) == napi_ok &&
    napi_set_named_property(env, result, name, value) == napi_ok;
}
static napi_value local_fs_stat(napi_env env, napi_callback_info info) {
  local_fs_original *original = local_fs_one(env, info); struct stat value; napi_value result;
  if (!local_fs_current(original) || fstat(original->descriptor, &value) != 0)
    return unavailable(env, "LocalFileOriginalChanged");
  int64_t modified_seconds, modified_nanos, changed_seconds, changed_nanos;
  local_fs_times(&value, &modified_seconds, &modified_nanos, &changed_seconds, &changed_nanos);
  /* Keep the native seconds/nanos pair exact; no binary64 timestamp/size path. */
  if (napi_create_object(env, &result) != napi_ok ||
      !local_fs_bigint(env, result, "dev", value.st_dev) ||
      !local_fs_bigint(env, result, "ino", value.st_ino) ||
      !local_fs_bigint(env, result, "size", value.st_size) ||
      !local_fs_bigint(env, result, "links", value.st_nlink) ||
      !local_fs_bigint(env, result, "modifiedSeconds", modified_seconds) ||
      !local_fs_bigint(env, result, "modifiedNanos", modified_nanos) ||
      !local_fs_bigint(env, result, "changedSeconds", changed_seconds) ||
      !local_fs_bigint(env, result, "changedNanos", changed_nanos) ||
      napi_object_freeze(env, result) != napi_ok) return NULL;
  return result;
}
static napi_value local_fs_entry_kind(napi_env env, napi_callback_info info) {
  napi_value args[2], result; size_t count = 2; void *data = NULL;
  char name[LOCAL_NAME_BYTES + 1]; struct stat status;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 2 || !data ||
      !local_fs_text(env, args[1], name, LOCAL_NAME_BYTES, false, false))
    return unavailable(env, "InvalidLocalFileChild");
  local_fs_original *parent = local_fs_argument(env, args[0], data);
  if (!local_fs_current(parent) || !parent->directory)
    return unavailable(env, "LocalFileOriginalChanged");
  if (fstatat(parent->descriptor, name, &status, AT_SYMLINK_NOFOLLOW) != 0)
    return unavailable(env, "LocalFileEntryUnavailable");
  /* This observation selects an open operation, not identity or authority.
   * The subsequent descriptor acquisition independently checks its kind. */
  const char *kind = S_ISREG(status.st_mode) ? "file" : S_ISDIR(status.st_mode) ? "directory"
    : S_ISLNK(status.st_mode) ? "symlink" : "other";
  return napi_create_string_utf8(env, kind, NAPI_AUTO_LENGTH, &result) == napi_ok ? result : NULL;
}
static napi_value local_fs_next(napi_env env, napi_callback_info info) {
  local_fs_original *original = local_fs_one(env, info); napi_value result;
  if (!local_fs_current(original) || !original->stream)
    return unavailable(env, "LocalFileOriginalChanged");
  for (;;) {
    errno = 0; struct dirent *entry = readdir(original->stream);
    if (!entry) {
      if (errno) {original->failure = errno; return unavailable(env, "LocalDirectoryReadFailed");}
      return napi_get_null(env, &result) == napi_ok ? result : NULL;
    }
    size_t length = strnlen(entry->d_name, LOCAL_NAME_BYTES + 1);
    if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
    if (!length || length > LOCAL_NAME_BYTES || ++original->entries > original->max_entries) {
      original->failure = EOVERFLOW; return unavailable(env, "LocalDirectoryEntryLimit");
    }
    return napi_create_buffer_copy(env, length, entry->d_name, NULL, &result) == napi_ok ? result : NULL;
  }
}
static napi_value local_fs_read(napi_env env, napi_callback_info info) {
  napi_value args[3], result; size_t count = 3; void *data = NULL;
  uint64_t amount; double offset; napi_valuetype type;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 3 || !data ||
      !bound(env, args[2], LOCAL_READ_BYTES, &amount) ||
      napi_typeof(env, args[1], &type) != napi_ok || type != napi_number ||
      napi_get_value_double(env, args[1], &offset) != napi_ok ||
      !(offset >= 0 && offset <= 9007199254740991.0) || (double)(int64_t)offset != offset)
    return unavailable(env, "InvalidLocalFileReadBounds");
  local_fs_original *original = local_fs_argument(env, args[0], data);
  if (!local_fs_current(original) || original->directory)
    return unavailable(env, "LocalFileOriginalChanged");
  unsigned char bytes[LOCAL_READ_BYTES];
  ssize_t read_bytes = pread(original->descriptor, bytes, amount, (off_t)offset);
  if (read_bytes < 0) return unavailable(env, "LocalFileReadFailed");
  return napi_create_buffer_copy(env, (size_t)read_bytes, bytes, NULL, &result) == napi_ok ? result : NULL;
}
static napi_value local_fs_close(napi_env env, napi_callback_info info) {
  local_fs_original *original = local_fs_one(env, info); napi_value result, outcome, error;
  if (!original) return unavailable(env, "ForeignLocalFileRoot");
  original->stopping = true;
  if (!original->consumed && !original->children) {
    if (original->writable && !original->payload_file && !original->published &&
        original->descriptor >= 0 && !original->cleanup_synced) goto observed;
    original->consumed = true;
    int descriptor = original->descriptor; original->descriptor = -1;
    DIR *stream = original->stream; original->stream = NULL;
    if (descriptor < 0 || (stream ? closedir(stream) : close(descriptor)) == 0) original->closed = true;
    else original->close_error = errno;
    if (original->closed && original->write_lock) {
      if (!original->write_root->exclusive_directory &&
          flock(original->write_root->descriptor, LOCK_UN) != 0) {
        original->closed = false; original->close_error = errno;
      } else {
        original->write_root->write_active = false;
        if (original->write_peer) {original->write_root->children--; original->write_peer = false;}
        original->write_lock = false; original->write_root = NULL;
      }
    }
    if (original->closed) {
      if (original->parent_reference) {
        original->parent->children--;
        napi_delete_reference(env, original->parent_reference); original->parent_reference = NULL;
        original->parent = NULL;
      }
      if (original->retained) {
        napi_delete_reference(env, original->retained); original->retained = NULL;
      }
    }
  }
observed:;
  const char *state = original->closed ? "closed" : original->consumed ? "unknown" : "pending";
  if (napi_create_object(env, &result) != napi_ok ||
      napi_create_string_utf8(env, state, NAPI_AUTO_LENGTH, &outcome) != napi_ok ||
      napi_create_int32(env, original->close_error, &error) != napi_ok ||
      napi_set_named_property(env, result, "outcome", outcome) != napi_ok ||
      napi_set_named_property(env, result, "errno", error) != napi_ok ||
      napi_object_freeze(env, result) != napi_ok) return NULL;
  return result;
}
/* A callback may keep the JS object, but no operation can recover the
 * original once the synchronous loan ends, including on exception. */
typedef struct { void *original; } local_fs_loan;

static void local_fs_loan_finalize(napi_env env, void *data, void *hint) {
  (void)env; (void)hint;
  free(data);
}

static napi_value local_fs_loan_object(napi_env env, const napi_type_tag *tag,
    const napi_property_descriptor *methods, size_t method_count) {
  napi_value object;
  if (napi_create_object(env, &object) != napi_ok ||
      napi_type_tag_object(env, object, tag) != napi_ok ||
      napi_define_properties(env, object, method_count, methods) != napi_ok) return NULL;
  return object;
}

static napi_value local_fs_call_loan(napi_env env, napi_value original,
    napi_value callback, napi_value object, void *state) {
  napi_value result;
  if (!object || napi_object_freeze(env, object) != napi_ok) return NULL;
  local_fs_loan *loan = malloc(sizeof(*loan));
  if (!loan) return unavailable(env, "LocalFileAllocationFailed");
  loan->original = state;
  if (napi_wrap(env, object, loan, local_fs_loan_finalize, NULL, NULL) != napi_ok) {
    free(loan);
    return NULL;
  }
  napi_status invoked = napi_call_function(env, original, callback, 1, &object, &result);
  loan->original = NULL;
  return invoked == napi_ok ? result : NULL;
}

static void *local_fs_loan_state(napi_env env, napi_callback_info info,
    const napi_type_tag *tag, size_t expected, napi_value *args) {
  napi_value receiver;
  size_t count = expected;
  bool matches = false;
  void *wrapped = NULL;
  if (napi_get_cb_info(env, info, &count, args, &receiver, NULL) != napi_ok ||
      count != expected ||
      napi_check_object_type_tag(env, receiver, tag, &matches) != napi_ok || !matches ||
      napi_unwrap(env, receiver, &wrapped) != napi_ok || !wrapped) return NULL;
  return ((local_fs_loan *)wrapped)->original;
}

#include "root-file-writer.inc"

/* This loan lasts for the synchronous callback. It keeps the directory open
 * and performs the descriptor/name custody check once at admission. */
static const napi_type_tag local_fs_directory_loan = {
  UINT64_C(0x414354514c444952), UINT64_C(0x4c4f414e2d763031)
};

static local_fs_original *local_fs_loan_arguments(napi_env env, napi_callback_info info,
    size_t expected, napi_value *args) {
  local_fs_original *directory = local_fs_loan_state(env, info, &local_fs_directory_loan, expected, args);
  return directory && !directory->stopping ? directory : NULL;
}

static napi_value local_fs_loan_stat(napi_env env, napi_callback_info info) {
  napi_value args[1];
  local_fs_original *directory = local_fs_loan_arguments(env, info, 1, args);
  char name[LOCAL_NAME_BYTES + 1];
  struct stat value;
  if (!directory) return unavailable(env, "LocalFileOriginalChanged");
  if (!local_fs_text(env, args[0], name, LOCAL_NAME_BYTES, false, false))
    return unavailable(env, "InvalidLocalFilePath");
  if (fstatat(directory->descriptor, name, &value, AT_SYMLINK_NOFOLLOW) != 0)
    return local_fs_errno(env, errno);
  return local_fs_name_observation(env, &value);
}

static napi_value local_fs_loan_unlink(napi_env env, napi_callback_info info) {
  napi_value args[1];
  void *data = NULL;
  if (napi_get_cb_info(env, info, NULL, NULL, NULL, &data) != napi_ok) return NULL;
  local_fs_original *directory = local_fs_loan_arguments(env, info, 1, args);
  char name[LOCAL_NAME_BYTES + 1];
  if (!directory) return unavailable(env, "LocalFileOriginalChanged");
  if (!local_fs_text(env, args[0], name, LOCAL_NAME_BYTES, false, false))
    return unavailable(env, "InvalidLocalFilePath");
  return local_fs_errno(env, unlinkat(directory->descriptor, name, data ? AT_REMOVEDIR : 0) == 0 ? 0 : errno);
}

static napi_value local_fs_loan_sync(napi_env env, napi_callback_info info) {
  local_fs_original *directory = local_fs_loan_arguments(env, info, 0, NULL);
  if (!directory) return unavailable(env, "LocalFileOriginalChanged");
  return local_fs_errno(env, fsync(directory->descriptor) == 0 ? 0 : errno);
}

static napi_value local_fs_with_directory(napi_env env, napi_callback_info info) {
  napi_value args[2], loan, result;
  size_t count = 2;
  void *data = NULL;
  if (napi_get_cb_info(env, info, &count, args, NULL, &data) != napi_ok || count != 2 || !data)
    return unavailable(env, "ForeignLocalFileRoot");
  local_fs_original *directory = local_fs_argument(env, args[0], data);
  if (!directory || !directory->directory || directory->children == UINT32_MAX ||
      !local_fs_current(directory)) return unavailable(env, "LocalFileOriginalChanged");
  static const napi_property_descriptor methods[] = {
    {.utf8name = "stat", .method = local_fs_loan_stat},
    {.utf8name = "unlink", .method = local_fs_loan_unlink},
    {.utf8name = "rmdir", .method = local_fs_loan_unlink, .data = (void *)1},
    {.utf8name = "sync", .method = local_fs_loan_sync},
  };
  loan = local_fs_loan_object(env, &local_fs_directory_loan, methods,
    sizeof(methods) / sizeof(methods[0]));
  directory->children++;
  result = local_fs_call_loan(env, args[0], args[1], loan, directory);
  directory->children--;
  return result;
}
/* Inert implementation DATA from this same image, not a Resource or allowance.
 * Each retained path descriptor owns one real allocation, including its name
 * arrays. Fixed N-API/call-stack overhead is not a second per-wrapper quote. */
static napi_value local_fs_write_construction_profile(napi_env env, napi_callback_info info) {
  size_t count = 0; void *data = NULL; napi_value result;
  if (napi_get_cb_info(env, info, &count, NULL, NULL, &data) != napi_ok || count != 0 || !data ||
      napi_create_object(env, &result) != napi_ok) return NULL;
  const char *names[] = {"nativeOriginalBytes", "maxRootBytes", "maxNameBytes", "maxDepth", "writeQuantumBytes"};
  const int64_t values[] = {sizeof(local_fs_original), LOCAL_ROOT_BYTES, LOCAL_NAME_BYTES,
    LOCAL_DEPTH, LOCAL_READ_BYTES};
  for (size_t index = 0; index < sizeof(values) / sizeof(values[0]); index++) {
    napi_value value;
    if (napi_create_int64(env, values[index], &value) != napi_ok ||
        napi_set_named_property(env, result, names[index], value) != napi_ok) return NULL;
  }
  if (napi_object_freeze(env, result) != napi_ok) return NULL;
  return result;
}
static bool initialize_local_files(napi_env env, napi_value exports) {
  local_fs_owner *owner = calloc(1, sizeof(*owner));
  if (!owner) {unavailable(env, "LocalFileAllocationFailed"); return false;}
  owner->tag.lower = (uint64_t)(uintptr_t)owner; owner->tag.upper = UINT64_C(0x414354514c46494c);
  const char *names[] = {"openFileRoot", "openLockedFileRoot", "openFileDirectory", "openRootFile", "fileRootCurrent",
    "fileRootStat", "fileRootNext", "fileRootRead", "fileRootClose", "fileRootEntryKind",
    "openRootFileWriter", "withFileRootWriter", "withFileRootPublication",
    "localFileWriteConstructionProfile",
    "openLockedFileDirectory", "createPayloadArea", "syncPayloadArea", "openPayloadAreaFile", "syncPayloadAreaFile",
    "withPayloadFileStaging", "withPayloadFileStop", "withPayloadFilePublication", "openStateSourceFileWriter",
    "withFileRootDirectory", "withFileRootCleanup", "openAdvisoryLock"};
  napi_callback callbacks[] = {local_fs_open_root, local_fs_open_locked_root, local_fs_open_directory, local_fs_open_file,
    local_fs_check, local_fs_stat, local_fs_next, local_fs_read, local_fs_close, local_fs_entry_kind,
    local_fs_open_writer, local_fs_with_writer, local_fs_with_writer_publication,
    local_fs_write_construction_profile,
    local_fs_open_locked_directory, local_fs_create_payload_area, local_fs_sync_payload_area, local_fs_open_payload_area_file, local_fs_sync_payload_area_file,
    local_fs_with_payload_staging, local_fs_with_payload_stop, local_fs_with_payload_publication, local_fs_open_source_writer,
    local_fs_with_directory, local_fs_with_writer_cleanup, local_fs_open_advisory_lock};
  for (size_t index = 0; index < sizeof(callbacks) / sizeof(callbacks[0]); index++) {
    napi_value function;
    if (napi_create_function(env, names[index], NAPI_AUTO_LENGTH, callbacks[index], owner, &function) != napi_ok ||
        napi_set_named_property(env, exports, names[index], function) != napi_ok) return false;
  }
  return true;
}
