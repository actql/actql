#ifndef ACTQL_NATIVE_COMMAND_PLATFORM_ENTRY_H
#define ACTQL_NATIVE_COMMAND_PLATFORM_ENTRY_H

#include "../../platform_native/host_bootstrap/command_platform.h"
#include <stdatomic.h>
#include <pthread.h>
#include <unistd.h>

/* Ordinary main initializes the command connection after bounded input capture.
 * The supported runtime and libc are trusted; this is not a startup-history or
 * whole-process allocation proof. Component integrity and original load custody
 * remain with the existing filesystem and component Owners. */
struct actql_native_command_platform_load {
  actql_native_observed_component_member *member;
  void *module;
  bool attempted, observed, released;
};

/* The CLI lends this existing storage once. The Local preparation retains
 * the nominal owner through acquisition, use and all physical returns. */
struct actql_native_command_connection {
  const void *local_owner;
  const void *runtime;
  char manifest[65];
  bool retired;
  actql_native_command_platform_load loads[ACTQL_NATIVE_COMMAND_MODEL_HTTP_COMPONENT];
};

struct actql_native_command_platform_original {
  pid_t process;
  pthread_t thread;
  const char *source;
  struct actql_native_command_connection connection;
};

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
  return actql_command_entry_thread(entry) ? entry : NULL;
}

bool actql_native_client_claim_local_command(const void *owner) {
  actql_native_command_platform_original *entry = actql_native_command_platform_current();
  if (!entry || !owner) return false;
  struct actql_native_command_connection *connection = &entry->connection;
  if (connection->local_owner || connection->runtime || connection->retired) return false;
  connection->local_owner = owner;
  return true;
}

bool actql_native_client_bind_local_command_runtime(const void *owner, const void *runtime) {
  actql_native_command_platform_original *entry = actql_native_command_platform_current();
  if (!entry || !owner || !runtime) return false;
  struct actql_native_command_connection *connection = &entry->connection;
  if (connection->local_owner != owner || connection->runtime || connection->retired) return false;
  connection->runtime = runtime;
  return true;
}

/* Unselected preparations (including Remote HTTPS) never owned this loan.
 * The original Local owner keeps it if any observed module remains pending. */
bool actql_native_client_return_local_command(const void *owner) {
  if (!owner) return false;
  struct actql_native_command_connection *connection = &actql_command_entry.connection;
  if (connection->local_owner != owner) return true;
  if (!actql_command_entry_thread(&actql_command_entry)) return false;
  for (size_t i = 0; i < ACTQL_NATIVE_COMMAND_MODEL_HTTP_COMPONENT; i++) {
    const actql_native_command_platform_load *load = &connection->loads[i];
    if (load->attempted && (!load->observed || !load->released)) return false;
  }
  connection->local_owner = NULL;
  connection->runtime = NULL;
  connection->retired = true;
  return true;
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

static bool actql_command_hex(const char *text, size_t length) {
  if (!text) return false;
  for (size_t i = 0; i < length; ++i)
    if (!((text[i] >= '0' && text[i] <= '9') ||
          (text[i] >= 'a' && text[i] <= 'f'))) return false;
  return text[length] == 0;
}

actql_native_command_platform_load *actql_native_command_platform_begin_load(
    actql_native_command_platform_original *entry,
    enum actql_native_command_component_kind kind,
    actql_native_observed_component_member *member) {
  if (!entry || entry != actql_native_command_platform_current() || !member ||
      kind < ACTQL_NATIVE_COMMAND_SQLITE_COMPONENT ||
      kind > ACTQL_NATIVE_COMMAND_MODEL_HTTP_COMPONENT) return NULL;
  struct actql_native_command_connection *connection = &entry->connection;
  actql_native_command_platform_load *load = &connection->loads[kind - 1];
  if (connection->retired || (connection->local_owner && !connection->runtime) ||
      load->attempted ||
      actql_native_observed_component_member_kind(member) != kind ||
      !actql_native_observed_component_member_current(member)) return NULL;
  const void *runtime = actql_native_observed_component_member_runtime(member);
  const char *source = actql_native_observed_component_member_source(member);
  const char *hash = actql_native_observed_component_member_sha256(member);
  const char *manifest =
    actql_native_observed_component_member_manifest_sha256(member);
  const char *path = actql_native_observed_component_member_path(member);
  if (!runtime || !actql_command_hex(source, 40) ||
      strcmp(source, entry->source) != 0 || !actql_command_hex(hash, 64) ||
      !actql_command_hex(manifest, 64) || !path || path[0] != '/' ||
      strnlen(path, 4097) > 4096 ||
      (connection->runtime && connection->runtime != runtime) ||
      (connection->manifest[0] && strcmp(connection->manifest, manifest) != 0)) return NULL;
  if (!connection->runtime) connection->runtime = runtime;
  if (!connection->manifest[0]) {
    memcpy(connection->manifest, manifest, sizeof(connection->manifest));
  }
  moonbit_incref(member);
  load->member = member;
  load->attempted = true;
  return load;
}

static bool actql_command_original_load(actql_native_command_platform_load *load) {
  struct actql_native_command_connection *connection = &actql_command_entry.connection;
  /* Compare addresses before dereferencing a caller-provided pointer. */
  return (load == &connection->loads[0] || load == &connection->loads[1] ||
          load == &connection->loads[2]) &&
    actql_command_entry_thread(&actql_command_entry) &&
    !connection->retired && load->attempted;
}

int actql_native_command_platform_load_current(
    actql_native_command_platform_load *load) {
  return actql_command_original_load(load) && !load->released && load->member &&
    actql_native_observed_component_member_current(load->member);
}

int actql_native_command_platform_observe_load(
    actql_native_command_platform_load *load, void *module) {
  if (!actql_command_original_load(load) || load->observed || load->released)
    return 0;
  /* Record the SAME partial handle even when member currentness changed during
   * dlopen. Normal validation may refuse; original cleanup still owns it. */
  load->module = module;
  load->observed = true;
  return actql_native_command_platform_load_current(load);
}

int actql_native_command_platform_module_released(
    actql_native_command_platform_load *load, void *module) {
  if (!actql_command_original_load(load) || !load->observed ||
      load->module != module) return 0;
  if (load->released) return 1;
  actql_native_observed_component_member *member = load->member;
  load->member = NULL;
  load->released = true;
  moonbit_decref(member);
  /* Leave both attempted and the Runtime association spent. Never inspect the
   * borrowed Runtime or freed member after this acknowledgment. */
  return 1;
}


#endif
