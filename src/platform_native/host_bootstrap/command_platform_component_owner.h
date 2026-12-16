#ifndef ACTQL_NATIVE_COMMAND_PLATFORM_COMPONENT_OWNER_H
#define ACTQL_NATIVE_COMMAND_PLATFORM_COMPONENT_OWNER_H

#include "command_platform.h"
#include <pthread.h>
#include <sys/types.h>

/* Scope entry selects this original. Each component load stays with it
 * through the observed module release. */
struct actql_native_command_platform_load {
  actql_native_command_platform_original *entry;
  actql_native_observed_component_member *member;
  void *module;
  bool attempted, observed, released;
};

struct actql_native_command_platform_original {
  pid_t process;
  pthread_t thread;
  const char *source;
  const void *runtime;
  char manifest[65];
  bool closing;
  actql_native_command_platform_load loads[ACTQL_NATIVE_COMMAND_MODEL_HTTP_COMPONENT];
};

#endif
