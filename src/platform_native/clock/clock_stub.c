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
