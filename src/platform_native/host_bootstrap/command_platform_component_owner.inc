/* Included by the physical entry that supplies current and verifies the
 * original load address for this process/thread. */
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
  actql_native_command_platform_load *load = &entry->loads[kind - 1];
  if (load->attempted ||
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
      (entry->runtime && (entry->runtime != runtime ||
                         strcmp(entry->manifest, manifest) != 0))) return NULL;
  if (!entry->runtime) {
    entry->runtime = runtime;
    memcpy(entry->manifest, manifest, sizeof(entry->manifest));
  }
  moonbit_incref(member);
  load->entry = entry;
  load->member = member;
  load->attempted = true;
  return load;
}

int actql_native_command_platform_load_current(
    actql_native_command_platform_load *load) {
  return actql_command_original_load(load) && !load->released && load->member &&
    actql_native_command_platform_current() == load->entry &&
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
