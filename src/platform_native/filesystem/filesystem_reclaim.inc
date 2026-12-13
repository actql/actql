/* Descriptor-relative observations used by the Native filesystem. */

static char *actql_copy_text(moonbit_bytes_t bytes, int32_t length) {
  if (length < 0) return NULL;
  char *text = malloc((size_t)length + 1);
  if (text == NULL) return NULL;
  if (length > 0) memcpy(text, bytes, (size_t)length);
  text[length] = '\0';
  return text;
}

static bool actql_valid_name(const char *name, size_t length) {
  if (length == 0 || length > 128) return false;
  if ((length == 1 && name[0] == '.') ||
      (length == 2 && name[0] == '.' && name[1] == '.')) {
    return false;
  }
  for (size_t index = 0; index < length; index++) {
    unsigned char character = (unsigned char)name[index];
    if (!((character >= 'a' && character <= 'z') ||
          (character >= 'A' && character <= 'Z') ||
          (character >= '0' && character <= '9') || character == '-' ||
          character == '_' || character == '.')) {
      return false;
    }
  }
  return true;
}

static bool actql_exact_generation(
  const struct stat *status,
  uint64_t device,
  uint64_t inode,
  int64_t size
) {
  return (uint64_t)status->st_dev == device &&
         (uint64_t)status->st_ino == inode &&
         status->st_size >= 0 && (int64_t)status->st_size == size;
}

static int actql_sync_root(actql_native_filesystem_root *root) {
  if (root == NULL || root->fd < 0) {
    errno = EBADF;
    return -1;
  }
  if (root->test_sync_failures > 0) {
    root->test_sync_failures -= 1;
    errno = EIO;
    return -1;
  }
  return fsync(root->fd);
}

// Ordinary output basenames are not internal object identifiers. Preserve
// their exact bytes and let the selected filesystem enforce its actual limit.
// Every operation remains relative to the original directory descriptor.
static bool actql_valid_file_component(const char *name, size_t length) {
  if (name == NULL || length == 0 ||
      (length == 1 && name[0] == '.') ||
      (length == 2 && name[0] == '.' && name[1] == '.')) return false;
  for (size_t index = 0; index < length; index++) {
    if (name[index] == '\0' || name[index] == '/') return false;
  }
  return true;
}

int32_t actql_native_filesystem_inspect_generation(
  actql_native_filesystem_root *root,
  moonbit_bytes_t name,
  int32_t length
) {
  if (root == NULL || root->fd < 0) return -1;
  actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, NULL);
  root->result_device = 0;
  root->result_inode = 0;
  root->result_size = 0;
  char *name_text = actql_copy_text(name, length);
  if (name_text == NULL) {
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "object name allocation failed");
    return -1;
  }
  if (!actql_valid_file_component(name_text, (size_t)length)) {
    free(name_text);
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "invalid object name");
    return 2;
  }
  struct stat status;
  if (fstatat(root->fd, name_text, &status, AT_SYMLINK_NOFOLLOW) != 0) {
    int stat_error = errno;
    free(name_text);
    if (stat_error == ENOENT) return 1;
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling, "inspect object generation", stat_error);
    return -1;
  }
  free(name_text);
  if (!S_ISREG(status.st_mode) || status.st_size < 0) {
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "object is not a regular generation");
    return 2;
  }
  root->result_device = (uint64_t)status.st_dev;
  root->result_inode = (uint64_t)status.st_ino;
  root->result_size = (int64_t)status.st_size;
  return 0;
}

// Reports the identity of a directory below the root: 0 with the identity,
// 1 when absent, 2 when the name is not a directory, -1 otherwise.
int32_t actql_native_filesystem_inspect_directory(
  actql_native_filesystem_root *root,
  moonbit_bytes_t name,
  int32_t length
) {
  if (root == NULL || root->fd < 0) return -1;
  actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, NULL);
  root->result_device = 0;
  root->result_inode = 0;
  root->result_size = 0;
  char *name_text = actql_copy_text(name, length);
  if (name_text == NULL) {
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "directory name allocation failed");
    return -1;
  }
  if (!actql_valid_name(name_text, (size_t)length)) {
    free(name_text);
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "invalid directory name");
    return 2;
  }
  struct stat status;
  if (fstatat(root->fd, name_text, &status, AT_SYMLINK_NOFOLLOW) != 0) {
    int stat_error = errno;
    free(name_text);
    if (stat_error == ENOENT) return 1;
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling, "inspect directory", stat_error);
    return -1;
  }
  free(name_text);
  if (!S_ISDIR(status.st_mode)) return 2;
  root->result_device = (uint64_t)status.st_dev;
  root->result_inode = (uint64_t)status.st_ino;
  return 0;
}

#undef 