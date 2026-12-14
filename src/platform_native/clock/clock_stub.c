#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <stdint.h>
#include <time.h>

int32_t actql_native_clock_read(int32_t monotonic, int64_t *result) {
  struct timespec time;
  if (clock_gettime(monotonic ? CLOCK_MONOTONIC : CLOCK_REALTIME, &time) != 0)
    return -errno;
  result[0] = (int64_t)time.tv_sec;
  result[1] = (int64_t)time.tv_nsec;
  return 0;
}

int32_t actql_native_clock_wait_once(
  int64_t seconds, int32_t nanoseconds, int64_t *remaining
) {
  struct timespec requested = { .tv_sec = (time_t)seconds, .tv_nsec = nanoseconds };
  struct timespec rest = { 0 };
  if (nanosleep(&requested, &rest) == 0) return 0;
  int error = errno;
  remaining[0] = (int64_t)rest.tv_sec;
  remaining[1] = (int64_t)rest.tv_nsec;
  return -error;
}

int32_t actql_native_clock_interrupted_errno(void) { return EINTR; }
