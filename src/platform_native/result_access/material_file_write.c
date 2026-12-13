#include <errno.h>
#include <stdint.h>
#include <unistd.h>
#include "moonbit.h"

MOONBIT_FFI_EXPORT int32_t actql_native_material_file_write_once(
    int32_t descriptor, moonbit_bytes_t bytes, int32_t offset, int32_t length) {
  ssize_t written = write(descriptor, bytes + offset, (size_t)length);
  return written < 0 ? -errno : (int32_t)written;
}
