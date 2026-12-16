#include <moonbit.h>
#include <stdint.h>

/* Actual selected public runtime-header facts only. They are neither a
 * complete managed-object inventory nor a capacity/initial-service issuer. */
MOONBIT_FFI_EXPORT int64_t actql_native_managed_allocator_field(int32_t field) {
    switch (field) {
    case 0: return (int64_t)sizeof(struct moonbit_object);
    case 1: return (int64_t)sizeof(uint16_t);
    case 2: return (int64_t)sizeof(uint16_t); /* Selected String terminator. */
    case 3: return (int64_t)sizeof(struct moonbit_valtype_array_header);
    case 4: return (int64_t)sizeof(void *);
    default: return -1;
    }
}
