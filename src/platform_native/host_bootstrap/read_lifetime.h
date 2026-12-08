#ifndef ACTQL_NATIVE_READ_LIFETIME_H
#define ACTQL_NATIVE_READ_LIFETIME_H

#include <stdbool.h>
#include <stddef.h>

typedef struct actql_native_read_lifetime actql_native_read_lifetime;

/* The caller must already hold the original Read's entered scope. Library
 * custody survives leaving that scope and is returned after physical ACK. */
actql_native_read_lifetime *actql_native_read_current(void);
actql_native_read_lifetime *actql_native_read_retain_current(void);
bool actql_native_read_is_current(const actql_native_read_lifetime *read);
bool actql_native_read_release_after_ack(actql_native_read_lifetime *read);

/* A component's ordinary heap counts against the byte ceiling of its original
 * Read until its engine has shut down and the adapter has freed that heap. */
bool actql_native_read_reserve_library_heap(actql_native_read_lifetime *read, size_t bytes);
bool actql_native_read_return_library_heap(actql_native_read_lifetime *read, size_t bytes);
void *actql_native_read_buffer_allocate(size_t bytes);
void *actql_native_read_buffer_callocate(size_t count, size_t bytes);
void actql_native_read_buffer_free(void *buffer);

#endif
