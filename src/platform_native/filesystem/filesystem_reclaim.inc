/* The Native filesystem and Node addon instantiate these operations with
 * their existing descriptor custody and diagnostic adapters. */
#ifndef ACTQL_FILESYSTEM_RECLAIM_LINKAGE
#define ACTQL_FILESYSTEM_RECLAIM_LINKAGE
#endif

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

ACTQL_FILESYSTEM_RECLAIM_LINKAGE
int32_t actql_native_filesystem_reclaim_generation(
  actql_native_filesystem_root *root,
  moonbit_bytes_t name,
  int32_t length,
  uint64_t device,
  uint64_t inode,
  int64_t size
) {
  if (root == NULL || root->fd < 0) return -1;
  actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, NULL);
  char *name_text = actql_copy_text(name, length);
  if (name_text == NULL) {
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "object name allocation failed");
    return -1;
  }
  if (!actql_valid_name(name_text, (size_t)length) || size < 0) {
    free(name_text);
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "invalid object generation");
    return 1;
  }
  struct stat status;
  if (fstatat(root->fd, name_text, &status, AT_SYMLINK_NOFOLLOW) != 0) {
    int stat_error = errno;
    free(name_text);
    if (stat_error == ENOENT) {
      if (actql_sync_root(root) == 0) return 0;
      actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling, "sync Store root", errno);
      return -1;
    }
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling,
      "inspect committed file for reclamation",
      stat_error
    );
    return -1;
  }
  if (!S_ISREG(status.st_mode) ||
      !actql_exact_generation(&status, device, inode, size)) {
    free(name_text);
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "generation mismatch");
    return 1;
  }
  if (unlinkat(root->fd, name_text, 0) != 0) {
    int unlink_error = errno;
    free(name_text);
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling,
      "remove committed generation",
      unlink_error
    );
    return -1;
  }
  free(name_text);
  if (actql_sync_root(root) != 0) {
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling, "sync Store root", errno);
    return -1;
  }
  return 0;
}

// Removes one exact empty directory below the root: 0 when removed or
// already absent, 1 when another directory or a file holds the name, 3 when
// it is not empty, -1 otherwise.
ACTQL_FILESYSTEM_RECLAIM_LINKAGE
int32_t actql_native_filesystem_remove_directory(
  actql_native_filesystem_root *root,
  moonbit_bytes_t name,
  int32_t length,
  uint64_t device,
  uint64_t inode
) {
  if (root == NULL || root->fd < 0) return -1;
  actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, NULL);
  char *name_text = actql_copy_text(name, length);
  if (name_text == NULL) {
    actql_replace_bounded_error(&root->error, root->diagnostic_ceiling, "directory name allocation failed");
    return -1;
  }
  if (!actql_valid_name(name_text, (size_t)length)) {
    free(name_text);
    return 1;
  }
  struct stat status;
  if (fstatat(root->fd, name_text, &status, AT_SYMLINK_NOFOLLOW) != 0) {
    int stat_error = errno;
    free(name_text);
    if (stat_error == ENOENT) {
      if (actql_sync_root(root) == 0) return 0;
      actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling, "sync Store root", errno);
      return -1;
    }
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling, "inspect directory for removal", stat_error);
    return -1;
  }
  if (!S_ISDIR(status.st_mode) || (uint64_t)status.st_dev != device ||
      (uint64_t)status.st_ino != inode) {
    free(name_text);
    return 1;
  }
  if (unlinkat(root->fd, name_text, AT_REMOVEDIR) != 0) {
    int remove_error = errno;
    free(name_text);
    if (remove_error == ENOTEMPTY || remove_error == EEXIST) return 3;
    if (remove_error == ENOENT) return 0;
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling, "remove directory", remove_error);
    return -1;
  }
  free(name_text);
  if (actql_sync_root(root) != 0) {
    actql_replace_bounded_errno_error(&root->error, root->diagnostic_ceiling, "sync Store root", errno);
    return -1;
  }
  return 0;
}

#undef ACTQL_FILESYSTEM_RECLAIM_LINKAGE
