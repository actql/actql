// Actual Writer implementation with diagnostic close/fsync fault injection.
// These counters do not claim an actual kernel EIO/EINTR occurrence.
#define _DARWIN_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
static int fixture_close(int);
static int fixture_fsync(int);
#define close fixture_close
#define fsync fixture_fsync
#include "../../src/platform_native/filesystem/filesystem_stub.c"
#undef close
#undef fsync
// No generated Moon entrypoint is linked; an unexpected runtime panic fails.
_Noreturn void moonbit_panic(void) { abort(); }
static int selected_fd = -1, close_calls, close_error, sync_error;
static bool no_retirement;
static int fixture_close(int fd) {
  if (fd != selected_fd) return close(fd);
  close_calls++;
  if (no_retirement) { errno = close_error; return -1; }
  int result = close(fd);
  if (result == 0 && close_error) { errno = close_error; return -1; }
  return result;
}
static int fixture_fsync(int fd) {
  if (fd == selected_fd && sync_error) { errno = sync_error; return -1; }
  return fsync(fd);
}
static moonbit_bytes_t text(const char *value) {
  size_t n = strlen(value);
  moonbit_bytes_t b = moonbit_make_bytes((int32_t)n, 0);
  memcpy(b, value, n); return b;
}
static void writer_fixture(const char *directory,
                           actql_native_filesystem_root *root,
                           actql_native_filesystem_writer *writer) {
  memset(root, 0, sizeof(*root)); memset(writer, 0, sizeof(*writer));
  root->fd = open(directory, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  assert(root->fd >= 0);
  writer->root = root; writer->staging_name = strdup("stage");
  writer->fd = openat(root->fd, "stage", O_CREAT | O_EXCL | O_RDWR | O_CLOEXEC, 0600);
  assert(writer->fd >= 0); assert(write(writer->fd, "abc", 3) == 3);
  struct stat s; assert(fstat(writer->fd, &s) == 0);
  writer->device = (uint64_t)s.st_dev; writer->inode = (uint64_t)s.st_ino;
  writer->ready = true; writer->staging_present = true;
  writer->max_bytes = writer->written = 3;
  selected_fd = writer->fd; close_calls = close_error = sync_error = 0;
  no_retirement = false;
}
static void release_buffers(actql_native_filesystem_writer *w) {
  free(w->staging_name); free(w->final_name); free(w->error);
  free(w->close_error);
}
/* Standalone C fixture exercises the physical calls with its known original. */
static int fixture_cancel(actql_native_filesystem_writer *writer) {
  if (actql_native_filesystem_writer_close_observation(writer) < 0) return -1;
  if (!actql_native_filesystem_writer_ready(writer) ||
      actql_native_filesystem_writer_cancelled(writer)) return 0;
  if (actql_native_filesystem_writer_close_for_cleanup(writer) != 0) return -1;
  for (int32_t final = 1; final >= 0; final--) {
    if (!actql_native_filesystem_writer_cleanup_name_pending(writer, final)) continue;
    uint64_t observation[4];
    int32_t failure = actql_native_filesystem_writer_stat_cleanup_name_once(writer, final, observation);
    assert(failure == 0 || failure == ENOENT);
    if (failure == 0) {
      assert(observation[0] && observation[1] == writer->device &&
             observation[2] == writer->inode && observation[3] == (uint64_t)writer->written);
      assert(actql_native_filesystem_writer_remove_cleanup_name_once(writer, final) == 0);
    }
    actql_native_filesystem_writer_ack_cleanup_name(writer, final);
  }
  assert(actql_native_filesystem_writer_sync_cleanup_root_once(writer) == 0);
  actql_native_filesystem_writer_ack_cleanup(writer);
  return 0;
}

/* The standalone fixture drives seal primitives with its known original.
 * The production order, restart, and refusals are exercised by MoonBit tests. */
static int fixture_seal(actql_native_filesystem_writer *writer,
                        moonbit_bytes_t final, int32_t length) {
  if (actql_native_filesystem_writer_close_observation(writer) < 0) return -1;
  if (!actql_native_filesystem_writer_ready(writer) ||
      (actql_native_filesystem_writer_seal_state(writer) & 1)) return 3;
  if (actql_native_filesystem_writer_sealed(writer)) return 0;
  assert(actql_native_filesystem_writer_bind_seal_name(writer, final, length));
  if (actql_native_filesystem_writer_sync_staging_once(writer) != 0) return -1;
  uint64_t observation[4];
  assert(actql_native_filesystem_writer_stat_staging_once(writer, observation) == 0);
  assert(observation[0] && observation[1] == writer->device &&
         observation[2] == writer->inode && observation[3] == (uint64_t)writer->written);
  if (actql_native_filesystem_writer_close_staging_once(writer) != 0) return -1;
  int failure = actql_native_filesystem_writer_link_final_once(writer);
  if (failure == EEXIST) return 1;
  assert(failure == 0);
  actql_native_filesystem_writer_ack_final_link(writer);
  assert(actql_native_filesystem_writer_stat_cleanup_name_once(writer, 1, observation) == 0);
  assert(observation[0] && observation[1] == writer->device &&
         observation[2] == writer->inode && observation[3] == (uint64_t)writer->written);
  assert(actql_native_filesystem_writer_remove_cleanup_name_once(writer, 0) == 0);
  actql_native_filesystem_writer_ack_cleanup_name(writer, 0);
  assert(actql_native_filesystem_writer_sync_cleanup_root_once(writer) == 0);
  assert(actql_native_filesystem_writer_stat_cleanup_name_once(writer, 1, observation) == 0);
  assert(observation[0] && observation[1] == writer->device &&
         observation[2] == writer->inode && observation[3] == (uint64_t)writer->written);
  actql_native_filesystem_writer_ack_seal(writer);
  return 0;
}

static void retry_cannot_finish_unknown(const char *directory, bool from_seal) {
  actql_native_filesystem_root root; actql_native_filesystem_writer w;
  writer_fixture(directory, &root, &w); int original = w.fd;
  close_error = EIO;
  moonbit_bytes_t final = text("object");
  int result = from_seal ? fixture_seal(&w, final, 6)
                         : fixture_cancel(&w);
  assert(result == -1 && close_calls == 1);
  moonbit_bytes_t diagnostic = actql_native_filesystem_writer_error(&w);
  int diagnostic_size = Moonbit_array_length(diagnostic);
  actql_replace_error(&w.error, "another operation failed");
  moonbit_bytes_t later = actql_native_filesystem_writer_error(&w);
  assert(Moonbit_array_length(later) == diagnostic_size &&
         memcmp(diagnostic, later, (size_t)diagnostic_size) == 0);
  moonbit_decref(diagnostic); moonbit_decref(later);
  int replacement = open("/dev/null", O_RDONLY);
  assert(replacement >= 0);
  if (replacement != original) { assert(dup2(replacement, original) == original); assert(close(replacement) == 0); }
  assert((from_seal ? fixture_seal(&w, final, 6)
                    : fixture_cancel(&w)) == -1);
  assert(fixture_cancel(&w) == -1);
  assert(close_calls == 1 && fcntl(original, F_GETFD) >= 0);
  struct stat s; assert(fstatat(root.fd, "stage", &s, AT_SYMLINK_NOFOLLOW) == 0);
  assert(fstatat(root.fd, "object", &s, AT_SYMLINK_NOFOLLOW) == -1 && errno == ENOENT);
  assert(close(original) == 0); assert(close(root.fd) == 0);
  moonbit_decref(final); release_buffers(&w);
}
static void interrupted_close_stays_unknown(const char *directory) {
  actql_native_filesystem_root root; actql_native_filesystem_writer w;
  writer_fixture(directory, &root, &w); int original = w.fd;
  close_error = EINTR; no_retirement = true;
  assert(fixture_cancel(&w) == -1);
  assert(fixture_cancel(&w) == -1);
  assert(close_calls == 1 && fcntl(original, F_GETFD) >= 0);
  // Fixture teardown owns this deliberately unretired FD; no product retry.
  assert(close(original) == 0); assert(close(root.fd) == 0); release_buffers(&w);
}
static void sync_failure_is_before_close(const char *directory) {
  actql_native_filesystem_root root; actql_native_filesystem_writer w;
  writer_fixture(directory, &root, &w); sync_error = EIO;
  moonbit_bytes_t final = text("object");
  assert(fixture_seal(&w, final, 6) == -1);
  assert(close_calls == 0 && w.fd == selected_fd);
  sync_error = 0; assert(fixture_cancel(&w) == 0);
  assert(close_calls == 1); assert(close(root.fd) == 0);
  moonbit_decref(final); release_buffers(&w);
}
static void confirmed_seal_is_idempotent(const char *directory) {
  actql_native_filesystem_root root; actql_native_filesystem_writer w;
  writer_fixture(directory, &root, &w); moonbit_bytes_t final = text("object");
  assert(fixture_seal(&w, final, 6) == 0);
  assert(fixture_seal(&w, final, 6) == 0 && close_calls == 1);
  assert(fixture_cancel(&w) == 0 && close_calls == 1);
  assert(close(root.fd) == 0); moonbit_decref(final); release_buffers(&w);
}
static void conflict_preserves_foreign_file(const char *directory) {
  actql_native_filesystem_root root; actql_native_filesystem_writer w;
  writer_fixture(directory, &root, &w);
  int fd = openat(root.fd, "object", O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0600);
  assert(fd >= 0 && write(fd, "different", 9) == 9 && close(fd) == 0);
  moonbit_bytes_t final = text("object");
  assert(fixture_seal(&w, final, 6) == 1);
  assert(fixture_cancel(&w) == 0 && close_calls == 1);
  char bytes[9]; fd = openat(root.fd, "object", O_RDONLY | O_CLOEXEC);
  assert(fd >= 0 && read(fd, bytes, 9) == 9 && memcmp(bytes, "different", 9) == 0);
  assert(close(fd) == 0 && close(root.fd) == 0);
  moonbit_decref(final); release_buffers(&w);
}
static void finalizer_preserves_unknown_material(const char *directory) {
  moonbit_bytes_t path = text(directory), stage = text("stage");
  actql_native_filesystem_root *root = actql_native_filesystem_open_root(path, (int32_t)strlen(directory));
  assert(root->fd >= 0);
  actql_native_filesystem_writer *writer = actql_native_filesystem_create_writer(root, stage, 5, 3);
  assert(writer->ready);
  moonbit_bytes_t body = text("abc");
  assert(actql_native_filesystem_write_staging_once(writer, body, 0, 3) == 3);
  actql_native_filesystem_writer_record_written(writer, 3);
  selected_fd = writer->fd; close_calls = 0; close_error = EIO;
  no_retirement = false;
  assert(fixture_cancel(writer) == -1);
  assert(actql_native_filesystem_writer_pending_cleanup(writer) == 1);
  moonbit_decref(writer);
  assert(close_calls == 1);
  struct stat status;
  assert(fstatat(root->fd, "stage", &status, AT_SYMLINK_NOFOLLOW) == 0 && status.st_size == 3);
  int fd = openat(root->fd, "stage", O_RDONLY | O_CLOEXEC); char actual[3];
  assert(fd >= 0 && read(fd, actual, 3) == 3 && memcmp(actual, "abc", 3) == 0);
  assert(close(fd) == 0);
  assert(actql_native_filesystem_root_close(root) == 0);
  moonbit_decref(root); moonbit_decref(path); moonbit_decref(stage); moonbit_decref(body);
}
int main(int argc, char **argv) {
  assert(argc == 3);
  if (!strcmp(argv[1], "seal-close-eio")) retry_cannot_finish_unknown(argv[2], true);
  else if (!strcmp(argv[1], "cancel-close-eio")) retry_cannot_finish_unknown(argv[2], false);
  else if (!strcmp(argv[1], "cancel-close-eintr")) interrupted_close_stays_unknown(argv[2]);
  else if (!strcmp(argv[1], "sync-before-close")) sync_failure_is_before_close(argv[2]);
  else if (!strcmp(argv[1], "confirmed-seal")) confirmed_seal_is_idempotent(argv[2]);
  else if (!strcmp(argv[1], "foreign-conflict")) conflict_preserves_foreign_file(argv[2]);
  else if (!strcmp(argv[1], "finalizer-unknown")) finalizer_preserves_unknown_material(argv[2]);
  else assert(false);
  printf("{\"case\":\"%s\",\"passed\":true,\"kernelFaultObserved\":false}\n", argv[1]); return 0;
}
