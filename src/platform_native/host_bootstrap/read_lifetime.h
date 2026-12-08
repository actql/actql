#ifndef ACTQL_NATIVE_READ_LIFETIME_H
#define ACTQL_NATIVE_READ_LIFETIME_H

#include <stdbool.h>

typedef struct actql_native_read_lifetime actql_native_read_lifetime;

/* The caller must already hold the original Read's entered scope. Library
 * custody survives leaving that scope and is returned after physical ACK. */
actql_native_read_lifetime *actql_native_read_current(void);
actql_native_read_lifetime *actql_native_read_retain_current(void);
bool actql_native_read_is_current(const actql_native_read_lifetime *read);
bool actql_native_read_release_after_ack(actql_native_read_lifetime *read);

#endif
