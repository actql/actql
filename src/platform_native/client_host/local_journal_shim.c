#include <time.h>
#include "local_journal_shim_impl.h"

/* The Runtime owns the observed members. Only borrow its nominal record here;
 * do not read MoonBit layout or introduce a member-to-Runtime retention cycle. */
extern int32_t actql_native_filesystem_bind_component_runtime(void *, const void *);
int32_t actql_native_client_bind_component_runtime(void *runtime, void *member) {
  return actql_native_filesystem_bind_component_runtime(member, runtime);
}

int64_t actql_native_client_journal_monotonic_milliseconds(void) {
  struct timespec now;
  if (clock_gettime(CLOCK_MONOTONIC, &now) != 0 || now.tv_sec < 0 ||
      now.tv_sec > (INT64_MAX - 999) / 1000) return -1;
  return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}
