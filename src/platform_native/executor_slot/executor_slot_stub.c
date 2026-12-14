#define _POSIX_C_SOURCE 200809L
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE
#endif

#include "moonbit.h"

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#if defined(__APPLE__)
#include <mach-o/dyld.h>
#endif
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

// The executor slot lock is one file per Site executor slot. It is opened,
// never unlinked or recreated, and held with flock(2). A lock held through an
// open file description survives in every process that inherited that
// description, so ownership passes from parent to child without a gap.

enum {
  ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD = 10,
  ACTQL_EXECUTOR_SLOT_MAX_ARGUMENTS = 256,
};

static char *actql_executor_slot_text(moonbit_bytes_t bytes, int32_t length) {
  if (length <= 0 || memchr(bytes, 0, (size_t)length) != NULL) return NULL;
  char *text = malloc((size_t)length + 1);
  if (text == NULL) return NULL;
  memcpy(text, bytes, (size_t)length);
  text[length] = '\0';
  return text;
}

static bool actql_executor_slot_private(const struct stat *status) {
  return S_ISREG(status->st_mode) && status->st_uid == geteuid() &&
    (status->st_mode & 077) == 0;
}

// Opens the slot file, creating it once when absent. Returns a descriptor at
// or above ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD, close-on-exec, or -1.
int32_t actql_executor_slot_open(moonbit_bytes_t path, int32_t length) {
  char *text = actql_executor_slot_text(path, length);
  if (text == NULL) return -1;
  int descriptor = open(
    text,
    O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW,
    S_IRUSR | S_IWUSR
  );
  free(text);
  if (descriptor < 0) return -1;
  struct stat status;
  if (fstat(descriptor, &status) != 0 || !actql_executor_slot_private(&status)) {
    close(descriptor);
    return -1;
  }
  int moved = fcntl(
    descriptor,
    F_DUPFD_CLOEXEC,
    ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD
  );
  close(descriptor);
  return moved < 0 ? -1 : moved;
}

// 0 acquired (or already held through this description), 1 held elsewhere,
// -1 error.
int32_t actql_executor_slot_try_lock(int32_t descriptor) {
  if (descriptor < 0) return -1;
  while (true) {
    if (flock(descriptor, LOCK_EX | LOCK_NB) == 0) return 0;
    if (errno == EINTR) continue;
    return errno == EWOULDBLOCK ? 1 : -1;
  }
}

// Confirms that the descriptor is the current slot file named by path (not a
// replaced or recreated file) and that this description holds the lock.
// 0 held, 1 not held (another description holds it), 2 replaced, -1 error.
int32_t actql_executor_slot_verify(
  int32_t descriptor,
  moonbit_bytes_t path,
  int32_t length
) {
  char *text = actql_executor_slot_text(path, length);
  if (text == NULL || descriptor < 0) {
    free(text);
    return -1;
  }
  struct stat named;
  struct stat opened;
  bool named_valid = lstat(text, &named) == 0;
  free(text);
  if (fstat(descriptor, &opened) != 0 || !actql_executor_slot_private(&opened)) {
    return -1;
  }
  if (!named_valid || named.st_dev != opened.st_dev ||
      named.st_ino != opened.st_ino || !S_ISREG(named.st_mode)) {
    return 2;
  }
  int32_t locked = actql_executor_slot_try_lock(descriptor);
  return locked;
}

int32_t actql_executor_slot_close(int32_t descriptor) {
  if (descriptor < 0) return -1;
  return close(descriptor) == 0 ? 0 : -1;
}

// One independently opened description pins the original slot inode without
// extending the child's inherited flock description. This parent-owned object
// must live outside an exclusive child region that its stop observation retires.
typedef struct {
  int descriptor;
  int unknown_descriptor;
  pthread_t owner_thread;
  int32_t status;
  dev_t device;
  ino_t inode;
  bool pinned;
  bool close_unknown;
} actql_executor_slot_anchor;

static void actql_executor_slot_anchor_finalize(void *pointer) {
  actql_executor_slot_anchor *anchor = pointer;
  // Best-effort finalization is never an observed cleanup acknowledgement.
  if (anchor->descriptor >= 0) {
    int original = anchor->descriptor;
    anchor->descriptor = -1;
    (void)close(original);
  }
}

void *actql_executor_slot_anchor_open(
  int32_t descriptor, moonbit_bytes_t path, int32_t length
) {
  actql_executor_slot_anchor *anchor = moonbit_make_external_object(
    actql_executor_slot_anchor_finalize, sizeof(*anchor)
  );
  memset(anchor, 0, sizeof(*anchor));
  anchor->descriptor = -1;
  anchor->unknown_descriptor = -1;
  anchor->owner_thread = pthread_self();
  anchor->status = -2;
  if (descriptor < 0) return anchor;
  anchor->status = actql_executor_slot_verify(descriptor, path, length);
  if (anchor->status != 0) return anchor;
  char *text = actql_executor_slot_text(path, length);
  if (text == NULL) { anchor->status = -3; return anchor; }
  int opened = open(text, O_RDWR | O_CLOEXEC | O_NOFOLLOW);
  free(text);
  if (opened < 0) { anchor->status = -3; return anchor; }
  // Keep even a refused opened original in this same cleanup carrier.
  anchor->descriptor = opened;
  if (opened < ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD) {
    int moved = fcntl(opened, F_DUPFD_CLOEXEC,
      ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD);
    if (moved < 0) { anchor->status = -3; return anchor; }
    anchor->descriptor = moved;
    if (actql_executor_slot_close(opened) != 0) {
      anchor->unknown_descriptor = opened;
      anchor->close_unknown = true;
      anchor->status = -4;
      return anchor;
    }
    opened = moved;
  }
  struct stat original, observed;
  if (fstat(descriptor, &original) != 0 || fstat(opened, &observed) != 0 ||
      !actql_executor_slot_private(&observed)) {
    anchor->status = -1;
    return anchor;
  }
  anchor->device = observed.st_dev;
  anchor->inode = observed.st_ino;
  if (original.st_dev != observed.st_dev || original.st_ino != observed.st_ino) {
    anchor->status = 2;
  }
  return anchor;
}

int32_t actql_executor_slot_anchor_status(actql_executor_slot_anchor *anchor) {
  if (!pthread_equal(anchor->owner_thread, pthread_self())) return -1;
  return anchor->status;
}

int32_t actql_executor_slot_anchor_thread_current(actql_executor_slot_anchor *anchor) {
  return pthread_equal(anchor->owner_thread, pthread_self()) ? 0 : -1;
}

static int32_t actql_executor_slot_anchor_check(
  actql_executor_slot_anchor *anchor, moonbit_bytes_t path, int32_t length
) {
  if (!pthread_equal(anchor->owner_thread, pthread_self())) return -1;
  if (anchor->close_unknown) return -4;
  if (anchor->descriptor < 0) return -2;
  if (anchor->status != 0) return anchor->status;
  struct stat opened;
  if (fstat(anchor->descriptor, &opened) != 0 ||
      opened.st_dev != anchor->device || opened.st_ino != anchor->inode) {
    // An externally consumed descriptor is not safe to close after reuse.
    anchor->unknown_descriptor = anchor->descriptor;
    anchor->descriptor = -1;
    anchor->close_unknown = true;
    return -4;
  }
  char *text = actql_executor_slot_text(path, length);
  if (text == NULL) return -1;
  struct stat named;
  bool valid = lstat(text, &named) == 0 &&
    actql_executor_slot_private(&named) &&
    named.st_dev == anchor->device && named.st_ino == anchor->inode;
  free(text);
  if (!valid) anchor->status = 2; // Observed replacement cannot be repaired.
  return anchor->status;
}

int32_t actql_executor_slot_anchor_pin(
  actql_executor_slot_anchor *anchor, moonbit_bytes_t path, int32_t length
) {
  int32_t status = actql_executor_slot_anchor_check(anchor, path, length);
  if (status != 0) return status;
  status = actql_executor_slot_try_lock(anchor->descriptor);
  if (status != 0) return status;
  anchor->pinned = true;
  return actql_executor_slot_anchor_check(anchor, path, length);
}

int32_t actql_executor_slot_anchor_current(
  actql_executor_slot_anchor *anchor, moonbit_bytes_t path, int32_t length,
  int32_t require_pin
) {
  if (require_pin != 0 && require_pin != 1) return -1;
  int32_t status = actql_executor_slot_anchor_check(anchor, path, length);
  if (status != 0) return status;
  if (require_pin == 0) return 0;
  if (!anchor->pinned) return -1;
  return actql_executor_slot_try_lock(anchor->descriptor);
}

int32_t actql_executor_slot_anchor_close(actql_executor_slot_anchor *anchor) {
  if (!pthread_equal(anchor->owner_thread, pthread_self())) return -1;
  if (anchor->descriptor < 0) return anchor->close_unknown ? -1 : 0;
  // Consume once before observing close; an ambiguous result never retries it.
  int original = anchor->descriptor;
  anchor->descriptor = -1;
  anchor->pinned = false;
  if (actql_executor_slot_close(original) != 0) {
    anchor->unknown_descriptor = original;
    anchor->close_unknown = true;
    return -1;
  }
  return anchor->close_unknown ? -1 : 0;
}

// Whitebox fault observation only, never a scoped-stop constructor.
int32_t actql_executor_slot_test_anchor_descriptor(
  actql_executor_slot_anchor *anchor
) {
  return anchor->descriptor;
}

typedef struct {
  actql_executor_slot_anchor *anchor;
  int result;
} actql_executor_slot_test_anchor_thread;

static void *actql_executor_slot_test_anchor_thread_run(void *pointer) {
  actql_executor_slot_test_anchor_thread *probe = pointer;
  probe->result = actql_executor_slot_anchor_thread_current(probe->anchor);
  return NULL;
}

int32_t actql_executor_slot_test_anchor_foreign_thread(
  actql_executor_slot_anchor *anchor
) {
  actql_executor_slot_test_anchor_thread *probe = malloc(sizeof(*probe));
  if (probe == NULL) return -2;
  probe->anchor = anchor;
  probe->result = 0;
  moonbit_incref(anchor);
  pthread_t thread;
  if (pthread_create(&thread, NULL, actql_executor_slot_test_anchor_thread_run, probe) != 0) {
    moonbit_decref(anchor);
    free(probe);
    return -2;
  }
  // An unconfirmed join retains its original payload and reference; it does
  // not free storage that a possibly live probe could still access.
  if (pthread_join(thread, NULL) != 0) return -2;
  int result = probe->result;
  moonbit_decref(anchor);
  free(probe);
  return result == -1 ? 1 : 0;
}

// Fresh whitebox namespace only: retain the old inode under a separate name.
int32_t actql_executor_slot_test_replace_scoped_slot(
  moonbit_bytes_t path, int32_t length
) {
  char *text = actql_executor_slot_text(path, length);
  if (text == NULL) return -1;
  size_t n = strlen(text);
  char *retained = malloc(n + sizeof(".original"));
  if (retained == NULL) { free(text); return -1; }
  memcpy(retained, text, n);
  memcpy(retained + n, ".original", sizeof(".original"));
  int result = rename(text, retained);
  if (result == 0) {
    int fd = open(text, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
    result = fd < 0 ? -1 : close(fd);
  }
  free(retained);
  free(text);
  return result;
}

// Starts executable with NUL-separated arguments (argv[0] included). The slot
// description is installed at target_descriptor in the child only, without
// close-on-exec, so the child and its descendants hold the same lock. Every
// other private descriptor stays close-on-exec. Returns the child pid or -1.
static int32_t actql_executor_slot_spawn_streams(
  moonbit_bytes_t executable,
  int32_t executable_length,
  moonbit_bytes_t arguments,
  int32_t arguments_length,
  int32_t descriptor,
  int32_t target_descriptor,
  int32_t input_descriptor,
  int32_t output_descriptor,
  int32_t backing_descriptor,
  char *const selected_environment[]
) {
  if (descriptor < ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD ||
      target_descriptor < 3 ||
      target_descriptor >= ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD ||
      arguments_length <= 0 || arguments[arguments_length - 1] != 0) {
    return -1;
  }
  char *path = actql_executor_slot_text(executable, executable_length);
  if (path == NULL) return -1;
  // Reject a target already known to be unusable before handing over the
  // slot. POSIX permits spawn to return a pid and report exec failure only
  // through child exit 127; that is not a reliable admission error channel.
  // This check does not make the later exec atomic or turn its exit into
  // proof of execution. Post-spawn failures still belong to the child owner.
  struct stat target;
  if (stat(path, &target) != 0 || !S_ISREG(target.st_mode) ||
      faccessat(AT_FDCWD, path, X_OK, AT_EACCESS) != 0) {
    free(path);
    return -1;
  }
  char *block = malloc((size_t)arguments_length);
  if (block == NULL) {
    free(path);
    return -1;
  }
  memcpy(block, arguments, (size_t)arguments_length);
  char *argv[ACTQL_EXECUTOR_SLOT_MAX_ARGUMENTS + 1];
  int count = 0;
  int32_t offset = 0;
  bool valid = true;
  while (offset < arguments_length) {
    if (count == ACTQL_EXECUTOR_SLOT_MAX_ARGUMENTS) {
      valid = false;
      break;
    }
    argv[count] = block + offset;
    count += 1;
    offset += (int32_t)strlen(block + offset) + 1;
  }
  argv[count] = NULL;
  if (!valid || count == 0) {
    free(block);
    free(path);
    return -1;
  }
  posix_spawn_file_actions_t actions;
  if (posix_spawn_file_actions_init(&actions) != 0) {
    free(block);
    free(path);
    return -1;
  }
  // dup2 onto a different number clears close-on-exec on the target only.
  bool configured =
    posix_spawn_file_actions_adddup2(&actions, descriptor, target_descriptor) ==
    0;
  // An optional pipe read end becomes the holder's standard input.
  if (configured && input_descriptor >= 0) {
    configured =
      posix_spawn_file_actions_adddup2(&actions, input_descriptor, 0) == 0;
  }
  if (configured && output_descriptor >= 0) {
    configured =
      posix_spawn_file_actions_adddup2(&actions, output_descriptor, 1) == 0;
  }
  if (configured && backing_descriptor >= 0) {
    configured =
      posix_spawn_file_actions_adddup2(&actions, backing_descriptor, 4) == 0;
  }
  pid_t pid = -1;
  int spawned = configured
    ? posix_spawn(&pid, path, &actions, NULL, argv,
        selected_environment == NULL ? environ : selected_environment)
    : -1;
  posix_spawn_file_actions_destroy(&actions);
  free(block);
  free(path);
  return spawned == 0 && pid > 0 ? (int32_t)pid : -1;
}

// Original one-way ABI and default path remain unchanged.
int32_t actql_executor_slot_spawn(
  moonbit_bytes_t executable, int32_t executable_length,
  moonbit_bytes_t arguments, int32_t arguments_length,
  int32_t descriptor, int32_t target_descriptor, int32_t input_descriptor
) {
  return actql_executor_slot_spawn_streams(executable, executable_length,
    arguments, arguments_length, descriptor, target_descriptor,
    input_descriptor, -1, -1, NULL);
}

int32_t actql_executor_slot_spawn_duplex(
  moonbit_bytes_t executable, int32_t executable_length,
  moonbit_bytes_t arguments, int32_t arguments_length,
  int32_t descriptor, int32_t target_descriptor, int32_t input_descriptor,
  int32_t output_descriptor
) {
  if (input_descriptor < ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD ||
      output_descriptor < ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD ||
      input_descriptor == output_descriptor) return -1;
  return actql_executor_slot_spawn_streams(executable, executable_length,
    arguments, arguments_length, descriptor, target_descriptor,
    input_descriptor, output_descriptor, -1, NULL);
}

// A single waitpid observation: exit status 0..255, 256 + signal, or
// 512 while running. A negative value carries the original errno.
int32_t actql_executor_slot_wait(int32_t pid, int32_t block) {
  if (pid <= 0) return -EINVAL;
  int status = 0;
  pid_t observed = waitpid((pid_t)pid, &status, block ? 0 : WNOHANG);
  if (observed < 0) return -errno;
  if (observed == 0) return 512;
  if (WIFEXITED(status)) return WEXITSTATUS(status);
  if (WIFSIGNALED(status)) return 256 + WTERMSIG(status);
  return -EIO;
}

int32_t actql_executor_slot_interrupted_errno(void) { return EINTR; }

int32_t actql_executor_slot_signal(int32_t pid, int32_t signal_number) {
  if (pid <= 0) return -1;
  return kill((pid_t)pid, signal_number) == 0 ? 0 : -1;
}

moonbit_bytes_t actql_executor_slot_current_executable(void) {
  char output[PATH_MAX];
  size_t length = 0;
#if defined(__APPLE__)
  uint32_t size = PATH_MAX;
  if (_NSGetExecutablePath(output, &size) == 0) length = strlen(output);
#elif defined(__linux__)
  ssize_t count = readlink("/proc/self/exe", output, PATH_MAX - 1);
  if (count > 0 && count < PATH_MAX) length = (size_t)count;
#endif
  moonbit_bytes_t bytes = moonbit_make_bytes_raw((int32_t)length);
  if (length > 0) memcpy(bytes, output, length);
  return bytes;
}

// Process control for a resident Site parent: a termination request is only
// recorded here; the resident loop decides what to stop.
static volatile sig_atomic_t actql_executor_slot_terminate_flag = 0;
// Transport wake only. Consuming it never clears the termination request and
// never proves cleanup, process exit or descendant retirement.
static volatile sig_atomic_t actql_executor_slot_cleanup_wake = 0;

static void actql_executor_slot_on_terminate(int signal_number) {
  (void)signal_number;
  actql_executor_slot_terminate_flag = 1;
  actql_executor_slot_cleanup_wake = 1;
}

void actql_executor_slot_ignore_sigpipe(void) {
  // A holder that ended closes its channel. Writing to it must fail, not
  // stop the control process.
  (void)signal(SIGPIPE, SIG_IGN);
}

int32_t actql_executor_slot_term_signal(void) { return SIGTERM; }
int32_t actql_executor_slot_int_signal(void) { return SIGINT; }

int32_t actql_executor_slot_register_termination_signal(int32_t signal_number) {
  struct sigaction action = { 0 };
  action.sa_handler = actql_executor_slot_on_terminate;
  sigemptyset(&action.sa_mask);
  return sigaction(signal_number, &action, NULL) == 0 ? 0 : -errno;
}

int32_t actql_executor_slot_termination_requested(void) {
  return actql_executor_slot_terminate_flag ? 1 : 0;
}

// The caller owns the blocked mask while consuming the wake. Clearing
// this transport flag does not acknowledge termination or cleanup.
int32_t actql_executor_slot_take_cleanup_wake(void) {
  int32_t observed = actql_executor_slot_cleanup_wake;
  actql_executor_slot_cleanup_wake = 0;
  return observed;
}

int32_t actql_executor_slot_suspend_for_cleanup(const sigset_t *previous) {
  sigset_t waiting = *previous;
  sigdelset(&waiting, SIGTERM);
  sigdelset(&waiting, SIGINT);
  int observed = sigsuspend(&waiting);
  return observed < 0 ? -errno : observed;
}

// Failure to establish the mask cannot be an ACK or an immediate retry loop.
// Park without a flag test until a later signal; progress is unconfirmed here.
int32_t actql_executor_slot_park_cleanup_unconfirmed(void) {
  return pause();
}

// Appends one line and syncs it before returning, for acceptance evidence
// that must be durable before the next step. 0 on success, -1 otherwise.
int32_t actql_executor_slot_append_line(
  moonbit_bytes_t path,
  int32_t path_length,
  moonbit_bytes_t line,
  int32_t line_length
) {
  char *text = actql_executor_slot_text(path, path_length);
  if (text == NULL || line_length < 0) {
    free(text);
    return -1;
  }
  int descriptor = open(
    text,
    O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC | O_NOFOLLOW,
    S_IRUSR | S_IWUSR
  );
  free(text);
  if (descriptor < 0) return -1;
  bool written = true;
  int32_t offset = 0;
  while (written && offset < line_length) {
    ssize_t count = write(
      descriptor,
      line + offset,
      (size_t)(line_length - offset)
    );
    if (count < 0) {
      if (errno == EINTR) continue;
      written = false;
    } else {
      offset += (int32_t)count;
    }
  }
  if (written && write(descriptor, "\n", 1) != 1) written = false;
  if (written && fsync(descriptor) != 0) written = false;
  if (close(descriptor) != 0) written = false;
  return written ? 0 : -1;
}

// A one-way channel from the control process to a holder: returns
// (read_fd << 16) | write_fd, both close-on-exec and above the private
// range, or -1. The read end is installed as the holder's standard input.
int32_t actql_executor_slot_open_channel(void) {
  int ends[2];
  if (pipe(ends) != 0) return -1;
  int read_end = fcntl(ends[0], F_DUPFD_CLOEXEC,
    ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD);
  int write_end = fcntl(ends[1], F_DUPFD_CLOEXEC,
    ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD);
  close(ends[0]);
  close(ends[1]);
  if (read_end < 0 || write_end < 0 || read_end > 32767 || write_end > 32767) {
    if (read_end >= 0) close(read_end);
    if (write_end >= 0) close(write_end);
    return -1;
  }
  int flags = fcntl(write_end, F_GETFL);
  if (flags < 0 || fcntl(write_end, F_SETFL, flags | O_NONBLOCK) != 0) {
    close(read_end);
    close(write_end);
    return -1;
  }
  return (read_end << 16) | write_end;
}

// Whitebox reuse probe only: the target must already be closed. Install a new
// pipe writer at that number and return its independent reader. This does not
// inject a production close result or certify the original descriptor's ACK.
int32_t actql_executor_slot_test_reuse_closed_descriptor(int32_t target) {
  if (target < ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD) return -1;
  errno = 0;
  if (fcntl(target, F_GETFD) >= 0 || errno != EBADF) return -1;
  int ends[2];
  if (pipe(ends) != 0) return -1;
  int reader = ends[0];
  int writer = ends[1];
  if (reader == target) {
    reader = fcntl(ends[0], F_DUPFD_CLOEXEC,
      ACTQL_EXECUTOR_SLOT_FIRST_PRIVATE_FD);
    close(ends[0]);
    if (reader < 0) {
      close(writer);
      return -1;
    }
  }
  if (writer != target) {
    if (dup2(writer, target) < 0) {
      close(writer);
      close(reader);
      return -1;
    }
    close(writer);
  }
  if (fcntl(target, F_SETFD, FD_CLOEXEC) != 0) {
    close(target);
    close(reader);
    return -1;
  }
  return reader;
}

int32_t actql_executor_slot_channel_unread(int32_t descriptor) {
  int unread = 0;
  if (ioctl(descriptor, FIONREAD, &unread) != 0) return -errno;
  return unread;
}

int32_t actql_executor_slot_channel_write(
  int32_t descriptor, moonbit_bytes_t frame, int32_t length, int32_t offset
) {
  if (offset < 0 || offset >= length) return -EINVAL;
  ssize_t count = write(descriptor, frame + offset, (size_t)(length - offset));
  return count < 0 ? -errno : (int32_t)count;
}

int32_t actql_executor_slot_would_block_errno(void) { return EWOULDBLOCK; }
int32_t actql_executor_slot_again_errno(void) { return EAGAIN; }

sigset_t *actql_executor_slot_begin_input(void) {
  sigset_t *previous = malloc(sizeof(*previous));
  if (previous == NULL) return NULL;
  sigset_t watched;
  sigemptyset(&watched);
  sigaddset(&watched, SIGTERM);
  sigaddset(&watched, SIGINT);
  if (sigprocmask(SIG_BLOCK, &watched, previous) != 0) {
    free(previous);
    return NULL;
  }
  return previous;
}

// Atomically unmask while waiting on the input descriptor. The holder
// exclusively owns the read end, so no other reader can drain a ready byte.
int32_t actql_executor_slot_wait_input(const sigset_t *previous) {
  fd_set readable;
  FD_ZERO(&readable);
  FD_SET(STDIN_FILENO, &readable);
  int observed = pselect(1, &readable, NULL, NULL, NULL, previous);
  return observed < 0 ? -errno : observed;
}

// A byte (0..255), EOF (256), or the original errno.
int32_t actql_executor_slot_read_input_byte(void) {
  uint8_t byte;
  ssize_t count = read(STDIN_FILENO, &byte, 1);
  return count < 0 ? -errno : count == 0 ? 256 : (int32_t)byte;
}

int32_t actql_executor_slot_end_input(sigset_t *previous) {
  int status = sigprocmask(SIG_SETMASK, previous, NULL);
  int error = status == 0 ? 0 : -errno;
  free(previous);
  return error;
}

int32_t actql_executor_slot_has_input_mask(const sigset_t *previous) {
  return previous != NULL;
}

// Acceptance evidence only: ends this process at once with SIGKILL, as an
// abrupt external kill would, without running any cleanup.
int32_t actql_executor_slot_kill_self(void) {
  kill(getpid(), SIGKILL);
  return -1;
}

#include "duplex_stub.h"
#include "child_launch_stub.h"
