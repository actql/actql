#ifndef ACTQL_PRIVATE_RUNTIME_INITIALIZATION_SHIM_H
#define ACTQL_PRIVATE_RUNTIME_INITIALIZATION_SHIM_H
#include "control_shim.h"

/* One selected component's process-lifetime initialization record. Each
 * connection has its own InstalledArenaHost and closes that Host separately.
 * The existing initial control envelope owns the Runtime record. */
typedef struct actql_control_runtime_origin actql_control_runtime_origin;

/* Publish the same static record before invoking this component's emitted
 * initializer. No second call, failure, reply loss or fork may reset it.
 * There is deliberately no close/free operation: arena/Engine/thread cleanup
 * does not retire this component's process-global Runtime responsibility.
 * Currentness requires the original process and the initializing thread's
 * live thread-local entry marker. A later thread may reuse an OS thread ID. */
int actql_control_runtime_initialize_into(actql_control_runtime_origin **slot);
int actql_control_runtime_current(actql_control_runtime_origin *original);
#endif
