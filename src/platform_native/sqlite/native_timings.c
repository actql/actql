#define _DARWIN_C_SOURCE
#define _POSIX_C_SOURCE 200809L

/* A consumer can link SQLite without pulling the filesystem stub. Independent
 * archive members let either library supply the same process-local counters. */
#include "../filesystem/native_timings.inc"
