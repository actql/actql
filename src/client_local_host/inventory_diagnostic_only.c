#include <stdint.h>
#include <unistd.h>
#include "moonbit.h"

MOONBIT_FFI_EXPORT void actql_inventory_diagnostic_only(
    moonbit_bytes_t wire, int32_t length) {
  (void)write(STDERR_FILENO, wire, (size_t)length);
}
