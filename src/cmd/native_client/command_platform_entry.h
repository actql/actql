#ifndef ACTQL_NATIVE_COMMAND_PLATFORM_ENTRY_H
#define ACTQL_NATIVE_COMMAND_PLATFORM_ENTRY_H

#include "../../platform_native/host_bootstrap/command_platform_component_owner.h"
#include <stdatomic.h>
#include <pthread.h>
#include <unistd.h>

/* Ordinary main initializes the command connection after bounded input capture.
 * The supported runtime and libc are trusted; this is not a startup-history or
 * whole-process allocation proof. Component integrity and original load custody
 * remain with the existing filesystem and component Owners. */
static _Atomic int actql_command_entry_state;
static actql_native_command_platform_original actql_command_entry;

static bool actql_command_entry_thread(
    const actql_native_command_platform_original *entry) {
  return entry == &actql_command_entry &&
    atomic_load_explicit(&actql_command_entry_state, memory_order_acquire) == 2 &&
    entry->process == getpid() && pthread_equal(entry->thread, pthread_self());
}

/* Called by normal MoonBit main, before command parsing or Host acquisition.
 * Help, version and parse failure do not acquire a Host or native component. */
void actql_native_client_capture_command_entry(void) {
  if (atomic_load_explicit(&actql_command_entry_state, memory_order_acquire) != 0)
    return;
  if (actql_command_input_status != ACTQL_COMMAND_INPUT_OK ||
      !actql_command_input_source) return;
  actql_command_entry.process = getpid();
  actql_command_entry.thread = pthread_self();
  actql_command_entry.source = actql_command_input_source;
  atomic_store_explicit(&actql_command_entry_state, 2, memory_order_release);
}

actql_native_command_platform_original *
actql_native_command_platform_current(void) {
  actql_native_command_platform_original *entry = &actql_command_entry;
  return actql_command_entry_thread(entry) && !entry->closing ? entry : NULL;
}

/* Compatibility entrance for private diagnostics. Ordinary commands do not
 * acquire a special pre-main managed arena or issue capacity from this value. */
actql_native_command_platform_original *
actql_native_command_platform_initial_current(void) {
  return actql_native_command_platform_current();
}

bool actql_native_command_platform_managed_selection(
    actql_native_command_platform_original *entry, size_t out[4]) {
  (void)entry;
  (void)out;
  return false;
}

const char *actql_native_command_platform_scratch_directory(
    actql_native_command_platform_original *entry) {
  return entry && entry == actql_native_command_platform_current()
    ? actql_command_input_scratch : NULL;
}

static bool actql_command_original_load(actql_native_command_platform_load *load) {
  /* Compare addresses before dereferencing a caller-provided pointer. */
  return (load == &actql_command_entry.loads[0] ||
          load == &actql_command_entry.loads[1] ||
          load == &actql_command_entry.loads[2]) &&
    actql_command_entry_thread(&actql_command_entry) &&
    load->entry == &actql_command_entry && load->attempted;
}

#include "../../platform_native/host_bootstrap/command_platform_component_owner.inc"

#endif
