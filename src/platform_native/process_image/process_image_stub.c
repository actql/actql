#define _XOPEN_SOURCE 700
#include <stdint.h>
#if defined(__APPLE__)
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdlib.h>
#include <string.h>
#elif defined(__linux__)
#include <unistd.h>
#endif

int32_t actql_native_process_image_path(unsigned char *output, int32_t capacity) {
  if (capacity <= 0) return 0;
#if defined(__APPLE__)
  char path[PATH_MAX], resolved[PATH_MAX];
  uint32_t path_size = sizeof(path);
  if (_NSGetExecutablePath(path, &path_size) != 0 || !realpath(path, resolved)) return 0;
  size_t length = strlen(resolved);
  if (length >= (size_t)capacity) return 0;
  memcpy(output, resolved, length);
  return (int32_t)length;
#elif defined(__linux__)
  ssize_t length = readlink("/proc/self/exe", (char *)output, (size_t)capacity);
  return length > 0 && length < capacity ? (int32_t)length : 0;
#else
  (void)output;
  return 0;
#endif
}
