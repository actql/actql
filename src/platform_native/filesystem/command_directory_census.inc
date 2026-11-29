/* Included by the existing filesystem Owner after its ordinary census. The
 * selected command never asks libc to construct/grow a DIR or fill/sort an
 * entire union directory. No generic census or object-name rule changes. */
#define ACTQL_COMMAND_CENSUS_BYTES 65536
/* Private, process-local prefix on the same retained capture allocation. */
#define ACTQL_COMMAND_DIRECTORY_STAMP_BYTES (7 * sizeof(uint64_t))

#ifdef ACTQL_SCOPED_READ_ALLOCATOR
extern actql_read_context *actql_bootstrap_current_read_context(void);
#endif

#if defined(__APPLE__) && defined(ACTQL_SCOPED_READ_ALLOCATOR)
/* Required getattrlistbulk attributes, packed in their documented order.
 * Copy fields rather than dereferencing potentially unaligned kernel data. */
static const char *actql_command_census_name(
    const unsigned char *record, size_t bytes) {
  const size_t prefix = sizeof(uint32_t) + sizeof(attribute_set_t);
  attribute_set_t returned;
  attrreference_t reference;
  if (bytes < prefix + sizeof(reference)) return NULL;
  memcpy(&returned, record + sizeof(uint32_t), sizeof(returned));
  memcpy(&reference, record + prefix, sizeof(reference));
  if (!(returned.commonattr & ATTR_CMN_NAME) || reference.attr_dataoffset < 0 ||
      reference.attr_length == 0) return NULL;
  size_t offset = (size_t)reference.attr_dataoffset;
  if (offset < sizeof(reference) || offset > bytes - prefix ||
      reference.attr_length > bytes - prefix - offset) return NULL;
  const char *name = (const char *)record + prefix + offset;
  size_t length = reference.attr_length;
  if (name[length - 1] != 0 || memchr(name, 0, length - 1)) return NULL;
  return name;
}

/* This finite Darwin command selection supports APFS without union stacking.
 * Only the public bounded kernel attribute interface is used; other selected
 * filesystems refuse before acquisition. No alternate libc route is selected. */
static int32_t actql_command_directory_original(
    actql_native_filesystem_root *root, struct stat *original) {
  if (!root || root->fd < 0) return -1;
  if (root->census_cleanup_unconfirmed || root->namespace_cleanup_unconfirmed)
    return 3;
  if (root->census_stream || root->census_descriptor_acquired) return -1;
  struct statfs filesystem;
  if (fstat(root->fd, original) != 0 || !S_ISDIR(original->st_mode) ||
      fstatfs(root->fd, &filesystem) != 0) {
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling,
      "inspect selected directory census failed");
    return -1;
  }
  if ((filesystem.f_flags & MNT_UNION) ||
      memcmp(filesystem.f_fstypename, "apfs", sizeof("apfs")) != 0) {
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling,
      "selected directory census filesystem unavailable");
    return -1;
  }
  return 0;
}

typedef int32_t (*actql_command_directory_member)(
    actql_native_filesystem_root *root, void *state, const char *name);

static void actql_command_directory_stamp(
    const struct stat *original, unsigned char *bytes) {
  const uint64_t words[] = {
    (uint64_t)original->st_dev, (uint64_t)original->st_ino,
    (uint64_t)original->st_mode,
    (uint64_t)original->st_mtimespec.tv_sec, (uint64_t)original->st_mtimespec.tv_nsec,
    (uint64_t)original->st_ctimespec.tv_sec, (uint64_t)original->st_ctimespec.tv_nsec};
  memcpy(bytes, words, sizeof(words));
}

static bool actql_command_directory_generation_matches(
    actql_native_filesystem_root *root, const unsigned char *original) {
  struct stat current;
  unsigned char stamp[ACTQL_COMMAND_DIRECTORY_STAMP_BYTES];
  if (root->fd < 0 || fstat(root->fd, &current) != 0 ||
      !S_ISDIR(current.st_mode) || current.st_nlink == 0) return false;
  actql_command_directory_stamp(&current, stamp);
  return memcmp(original, stamp, sizeof(stamp)) == 0;
}

static int32_t actql_command_directory_member_stat(
    actql_native_filesystem_root *root, const char *name, struct stat *member) {
  if (fstatat(root->fd, name, member, AT_SYMLINK_NOFOLLOW) == 0) return 0;
  int error = errno;
  actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling,
    "inspect selected census member", error);
  return error == ENOENT ? 1 : -1;
}

static int32_t actql_command_directory_walk(
    actql_native_filesystem_root *root, const struct stat *original,
    int32_t maximum, int32_t limit_issue,
    actql_command_directory_member visit, void *state) {
  unsigned char *buffer = malloc(ACTQL_COMMAND_CENSUS_BYTES);
  if (!buffer) return 2;
  int descriptor = openat(root->fd, ".",
    O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
  if (descriptor < 0) {
    free(buffer);
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling,
      "open selected directory census", errno);
    return -1;
  }
  root->census_descriptor = descriptor;
  root->census_descriptor_acquired = true;
  root->census_descriptor_close_consumed = false;
  struct attrlist attributes = {0};
  attributes.bitmapcount = ATTR_BIT_MAP_COUNT;
  attributes.commonattr = ATTR_BULK_REQUIRED;
  int32_t result = 0, observed = 0;
  bool malformed = false;
  while (result == 0) {
    int entries = getattrlistbulk(descriptor, &attributes, buffer,
      ACTQL_COMMAND_CENSUS_BYTES, 0);
    if (entries < 0) {
      actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling,
        "read selected directory census", errno);
      result = -1; break;
    }
    if (entries == 0) break;
    size_t offset = 0;
    for (int entry = 0; entry < entries; ++entry) {
      if (observed == maximum + 2) {result = limit_issue; break;}
      observed++;
      if (offset > ACTQL_COMMAND_CENSUS_BYTES - sizeof(uint32_t)) {
        malformed = true; result = -1; break;
      }
      uint32_t bytes;
      memcpy(&bytes, buffer + offset, sizeof(bytes));
      if (bytes == 0 || bytes > ACTQL_COMMAND_CENSUS_BYTES - offset) {
        malformed = true; result = -1; break;
      }
      const char *name = actql_command_census_name(buffer + offset, bytes);
      offset += bytes;
      if (!name) {malformed = true; result = -1; break;}
      if (!strcmp(name, ".") || !strcmp(name, "..")) continue;
      if (!*name || strchr(name, '/')) {malformed = true; result = -1; break;}
      result = visit(root, state, name);
      if (result != 0) break;
    }
  }
  if (malformed)
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling,
      "invalid selected directory census record");
  if (result == 0) {
    unsigned char stamp[ACTQL_COMMAND_DIRECTORY_STAMP_BYTES];
    actql_command_directory_stamp(original, stamp);
    if (!actql_command_directory_generation_matches(root, stamp)) result = 1;
  }
  free(buffer);
  root->census_descriptor_close_consumed = true;
  int closed = close(descriptor), error = errno;
  if (root->test_census_close_failures > 0) {
    root->test_census_close_failures--; closed = -1; error = EIO;
  }
  if (closed != 0) {
    if (result == 0) {
      actql_census_unconfirmed(root, "close selected directory census", error);
      return 3;
    }
    actql_census_record_unconfirmed(root, "close selected directory census", error);
    return result;
  }
  root->census_descriptor = -1;
  root->census_descriptor_acquired = false;
  return result;
}

typedef struct {
  const unsigned char *frame;
  unsigned char *seen;
  int32_t count;
  int32_t matched;
} actql_command_census_expected;

static int32_t actql_command_directory_compare_member(
    actql_native_filesystem_root *root, void *state, const char *name) {
  actql_command_census_expected *expected = state;
  const unsigned char *entry = expected->frame;
  for (int32_t index = 0; index < expected->count; ++index) {
    const char *expected_name = (const char *)entry + 1;
    if (!strcmp(expected_name, name)) {
      if (expected->seen[index]) return 1;
      struct stat member;
      int32_t observed = actql_command_directory_member_stat(root, name, &member);
      if (observed != 0) return observed;
      if ((*entry == 'f' && !S_ISREG(member.st_mode)) ||
          (*entry == 'd' && !S_ISDIR(member.st_mode))) return 1;
      expected->seen[index] = 1;
      expected->matched++;
      return 0;
    }
    entry += strlen(expected_name) + 2;
  }
  return 1;
}

static int32_t actql_command_directory_census_bounded(
    actql_native_filesystem_root *root, moonbit_bytes_t frame,
    int32_t length, int32_t count) {
  if (!actql_census_frame_valid(frame, length, count)) return 4;
  struct stat original;
  int32_t result = actql_command_directory_original(root, &original);
  if (result != 0) return result;
  unsigned char *seen = count == 0 ? NULL : calloc((size_t)count, 1);
  if (count != 0 && !seen) return 2;
  actql_command_census_expected expected = {frame, seen, count, 0};
  result = actql_command_directory_walk(root, &original, count, 1,
    actql_command_directory_compare_member, &expected);
  free(seen);
  if (root->census_cleanup_unconfirmed) {
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling,
      root->census_cleanup_error);
    return 3;
  }
  return result == 0 && expected.matched != count ? 1 : result;
}

typedef struct {
  unsigned char *output;
  size_t capacity;
  size_t length;
  int32_t maximum;
  int32_t entries;
} actql_command_directory_inventory;

static int32_t actql_command_directory_record_member(
    actql_native_filesystem_root *root, void *state, const char *name) {
  actql_command_directory_inventory *inventory = state;
  size_t length = strlen(name);
  if (inventory->entries == inventory->maximum ||
      length + 2 > inventory->capacity - inventory->length) return 2;
  struct stat member;
  int32_t observed = actql_command_directory_member_stat(root, name, &member);
  if (observed != 0) return observed;
  unsigned char *entry = inventory->output + inventory->length;
  *entry = S_ISREG(member.st_mode) ? 'f' : S_ISDIR(member.st_mode) ? 'd' : 'o';
  memcpy(entry + 1, name, length + 1);
  inventory->length += length + 2;
  inventory->entries++;
  return 0;
}

static int32_t actql_command_directory_inventory_bounded(
    actql_native_filesystem_root *root, moonbit_bytes_t output,
    int32_t capacity, int32_t maximum) {
  if (!output || capacity < 0 ||
      (size_t)Moonbit_array_length(output) < ACTQL_COMMAND_DIRECTORY_STAMP_BYTES ||
      (size_t)capacity > (size_t)Moonbit_array_length(output) - ACTQL_COMMAND_DIRECTORY_STAMP_BYTES ||
      maximum < 0 || maximum > INT32_MAX - 2)
    return -4;
  struct stat original;
  int32_t result = actql_command_directory_original(root, &original);
  if (result == 0) {
    actql_command_directory_inventory inventory = {
      output + ACTQL_COMMAND_DIRECTORY_STAMP_BYTES, (size_t)capacity, 0, maximum, 0};
    result = actql_command_directory_walk(root, &original, maximum, 2,
      actql_command_directory_record_member, &inventory);
    if (result == 0) {
      actql_command_directory_stamp(&original, output);
      return actql_command_directory_generation_matches(root, output)
        ? (int32_t)inventory.length : -5;
    }
  }
  if (result < 0) return result;
  if (result == 1) return -5;
  return -result;
}

static int32_t actql_command_directory_inventory_current(
    actql_native_filesystem_root *root, moonbit_bytes_t frame) {
  if (!root || !frame || (size_t)Moonbit_array_length(frame) < ACTQL_COMMAND_DIRECTORY_STAMP_BYTES)
    return -5;
  if (root->census_cleanup_unconfirmed || root->namespace_cleanup_unconfirmed) return -3;
  if (root->census_stream || root->census_descriptor_acquired) return -1;
  return actql_command_directory_generation_matches(root, frame) ? 0 : -5;
}

static bool actql_command_directory_selected(actql_native_filesystem_root *root) {
  return actql_native_command_platform_current() && root &&
    root->read_context_user && root->read_context &&
    actql_bootstrap_current_read_context() == root->read_context;
}
#endif

int32_t actql_native_filesystem_command_directory_census(
    actql_native_filesystem_root *root, moonbit_bytes_t frame,
    int32_t length, int32_t count) {
#if defined(__APPLE__) && defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (actql_command_directory_selected(root))
    return actql_command_directory_census_bounded(root, frame, length, count);
#else
  (void)frame; (void)length; (void)count;
#endif
  if (root) actql_replace_bounded_error(&root->error, root->diagnostic_ceiling,
    "selected directory census original unavailable");
  return -1;
}

/* The caller owns the bounded output. Only a successful scan and close
 * authorize consumption of its populated prefix. */
int32_t actql_native_filesystem_command_directory_inventory_workspace(
    actql_native_filesystem_root *root) {
#if defined(__APPLE__) && defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (actql_command_directory_selected(root)) return ACTQL_COMMAND_CENSUS_BYTES;
#else
  (void)root;
#endif
  return 0;
}

int32_t actql_native_filesystem_command_directory_inventory(
    actql_native_filesystem_root *root, moonbit_bytes_t output,
    int32_t capacity, int32_t maximum) {
#if defined(__APPLE__) && defined(ACTQL_SCOPED_READ_ALLOCATOR)
  if (actql_command_directory_selected(root))
    return actql_command_directory_inventory_bounded(root, output, capacity, maximum);
#else
  (void)root; (void)output; (void)capacity; (void)maximum;
#endif
  return -6;
}
