#include "command-component-owner.h"
#include "../../../src/platform_native/host_bootstrap/command_platform_component_owner.h"
#include "moonbit.h"
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifndef ACTQL_COMMAND_SOURCE_SHA
#error The selected component owner needs its installed source SHA
#endif

static const char command_source[] = ACTQL_COMMAND_SOURCE_SHA;
_Static_assert(sizeof(command_source) == 41, "Expected a full source SHA");

typedef struct {
  actql_native_command_platform_original original;
  size_t component_users;
  char scratch[4097];
} node_command_component_owner;

/* Leave runs inside the same synchronous addon call, including its callbacks.
 * Each owner keeps its own member/load custody across separate calls. */
static _Thread_local actql_native_command_platform_original *current_owner;
static _Thread_local unsigned int current_depth;

static bool node_command_component_thread(
    const actql_native_command_platform_original *owner) {
  return owner && owner->process == getpid() &&
    pthread_equal(owner->thread, pthread_self());
}

actql_native_command_platform_original *
actql_node_command_component_owner_create(const char *scratch) {
  if (!scratch || scratch[0] != '/') return NULL;
  size_t length = strnlen(scratch, 4097);
  if (length > 4096) return NULL;
  node_command_component_owner *owner = calloc(1, sizeof(*owner));
  if (!owner) return NULL;
  memcpy(owner->scratch, scratch, length + 1);
  owner->original.process = getpid();
  owner->original.thread = pthread_self();
  owner->original.source = command_source;
  return &owner->original;
}

bool actql_node_command_component_owner_enter(
    actql_native_command_platform_original *owner) {
  if (!node_command_component_thread(owner) || owner->closing ||
      (current_owner && current_owner != owner) || current_depth == UINT_MAX)
    return false;
  current_owner = owner;
  ++current_depth;
  return true;
}

void actql_node_command_component_owner_leave(
    actql_native_command_platform_original *owner) {
  if (current_owner != owner || !current_depth) return;
  if (--current_depth == 0) current_owner = NULL;
}

bool actql_node_command_component_owner_retain(
    actql_native_command_platform_original *owner) {
  if (!node_command_component_thread(owner)) return false;
  node_command_component_owner *original = (node_command_component_owner *)owner;
  if (original->component_users == SIZE_MAX) return false;
  ++original->component_users;
  return true;
}

void actql_node_command_component_owner_release(
    actql_native_command_platform_original *owner) {
  node_command_component_owner *original = (node_command_component_owner *)owner;
  --original->component_users;
}

bool actql_node_command_component_owner_close(
    actql_native_command_platform_original *owner) {
  if (!node_command_component_thread(owner) || current_owner == owner) return false;
  if (((node_command_component_owner *)owner)->component_users) return false;
  for (size_t i = 0; i < sizeof(owner->loads) / sizeof(owner->loads[0]); ++i) {
    if (owner->loads[i].attempted && !owner->loads[i].released) return false;
  }
  owner->closing = true;
  free(owner);
  return true;
}

actql_native_command_platform_original *
actql_native_command_platform_current(void) {
  return node_command_component_thread(current_owner) && !current_owner->closing
    ? current_owner : NULL;
}

const char *actql_native_command_platform_scratch_directory(
    actql_native_command_platform_original *owner) {
  if (!owner || owner != actql_native_command_platform_current()) return NULL;
  return ((node_command_component_owner *)owner)->scratch;
}

static bool actql_command_original_load(actql_native_command_platform_load *load) {
  actql_native_command_platform_original *owner = current_owner;
  return node_command_component_thread(owner) &&
    (load == &owner->loads[0] || load == &owner->loads[1] ||
     load == &owner->loads[2]) &&
    load->entry == owner && load->attempted;
}

#include "../../../src/platform_native/host_bootstrap/command_platform_component_owner.inc"
