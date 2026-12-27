///|
/// An installation selection prepared from a captured operator file. Runtime
/// binding verifies the same file bytes before using this logical description.
pub(all) struct NativeLocalRuntimeSourceOriginal {
  name : String
  body : Bytes
  source_ref : String
  source_contract_cid : String
}

///|
// Large settings retain only per-declaration identities and a bounded reader.
// The matcher materializes an individual declaration only while inspecting it.
priv struct NativeLocalRuntimeSourceEntry {
  identity : String
  limits : @environment.Limits
  body : () -> @canonical.CanonicalValue raise @encode.EncodeFailure
}

///|
type NativeLocalRuntimeSourceEntries = (String) -> Array[
  NativeLocalRuntimeSourceEntry,
]? raise @encode.EncodeFailure

///|
fn local_runtime_source_member_cid(
  value : @canonical.CanonicalValue,
  limits~ : @environment.Limits = local_runtime_source_ordinary_member_limits,
) -> String raise @encode.EncodeFailure {
  @canonical.cid_value(
    value,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
}

///|
fn local_runtime_canonical_source_entries(
  original : @canonical.CanonicalValue,
  name : String,
) -> Array[NativeLocalRuntimeSourceEntry]? raise @encode.EncodeFailure {
  guard @canonical.object_field(original, name)
    is Some(@canonical.Array(values)) else {
    return None
  }
  let entries = []
  for index in 0..<@canonical.array_count(values) {
    let value = @canonical.array_at(values, index).unwrap()
    entries.push({
      identity: local_runtime_source_member_cid(value),
      limits: local_runtime_source_ordinary_member_limits,
      body: () => value,
    })
  }
  Some(entries)
}

///|
fn local_runtime_added_source_entries(
  original : NativeLocalRuntimeSourceEntries,
  installed : NativeLocalRuntimeSourceEntries,
  name : String,
) -> Array[NativeLocalRuntimeSourceEntry]? raise @encode.EncodeFailure {
  guard original(name) is Some(authored) && installed(name) is Some(packaged) else {
    return None
  }
  let expected : Set[String] = Set([])
  for entry in packaged {
    if expected.contains(entry.identity) {
      return None
    }
    expected.insert(entry.identity)
  }
  let added = []
  let seen : Set[String] = Set([])
  for entry in authored {
    let identity = entry.identity
    if seen.contains(identity) {
      return None
    }
    seen.insert(identity)
    if expected.contains(identity) {
      expected.remove(identity)
    } else {
      added.push(entry)
    }
  }
  if expected.is_empty() {
    Some(added)
  } else {
    None
  }
}

///|
fn local_runtime_source_member_text(
  value : @canonical.CanonicalValue,
  name : String,
) -> String? {
  match @canonical.object_field(value, name) {
    Some(@canonical.String(text)) => Some(text)
    _ => None
  }
}

///|
fn local_runtime_source_evidence_index(
  entries : Array[NativeLocalRuntimeSourceEntry],
) -> Map[(String, String), String]? raise @encode.EncodeFailure {
  let index : Map[(String, String), String] = Map([])
  for source in entries {
    let entry = (source.body)()
    guard local_runtime_source_member_text(entry, "source_ref")
      is Some(reference) &&
      local_runtime_source_member_text(entry, "source_contract_cid")
      is Some(contract) &&
      local_runtime_source_member_text(entry, "source_view_contract_cid")
      is Some(view) &&
      local_runtime_source_member_text(entry, "read_mode") == Some("snapshot") &&
      !index.contains((reference, contract)) else {
      return None
    }
    index[(reference, contract)] = view
  }
  Some(index)
}

///|
fn local_runtime_source_ref_matches_view(
  reference : String,
  connector : String,
  view_id : String,
) -> Bool {
  !connector.is_empty() &&
  !view_id.is_empty() &&
  reference.length() >
  "connector://".length() + connector.length() + view_id.length() + 2 &&
  reference.has_prefix("connector://" + connector + "/") &&
  reference.has_suffix("#" + view_id)
}

///|
fn local_runtime_source_catalog_contracts(
  catalogs : Array[NativeLocalRuntimeSourceEntry],
  views : Map[String, (String, String, String)],
  site_connectors : Set[String],
) -> Set[String]? raise @encode.EncodeFailure {
  let remaining = views.copy()
  let seen : Set[String] = Set([])
  let registered : Set[String] = Set([])
  for entry in catalogs {
    let catalog = (entry.body)()
    guard local_runtime_source_member_text(catalog, "connector_id")
      is Some(connector) &&
      !seen.contains(connector) &&
      @canonical.object_field(catalog, "source_views")
      is Some(@canonical.Array(catalog_views)) &&
      @canonical.array_count(catalog_views) > 0 &&
      @canonical.object_field(catalog, "commands")
      is Some(@canonical.Array(commands)) &&
      (
        site_connectors.contains(connector) ||
        @canonical.array_count(commands) == 0
      ) &&
      @canonical.object_field(catalog, "contracts")
      is Some(@canonical.Array(contracts)) else {
      return None
    }
    seen.insert(connector)
    for index in 0..<@canonical.array_count(catalog_views) {
      let catalog_view = @canonical.array_at(catalog_views, index).unwrap()
      guard local_runtime_source_member_text(catalog_view, "contract_cid")
        is Some(cid) &&
        remaining.get(cid) is Some((view_connector, _, view_identity)) &&
        view_connector == connector &&
        local_runtime_source_member_cid(catalog_view, limits=entry.limits) ==
        view_identity else {
        return None
      }
      remaining.remove(cid)
    }
    for index in 0..<@canonical.array_count(contracts) {
      registered.insert(
        local_runtime_source_member_cid(
          @canonical.array_at(contracts, index).unwrap(),
          limits=entry.limits,
        ),
      )
    }
  }
  if remaining.is_empty() {
    Some(registered)
  } else {
    None
  }
}

///|
/// Only the selected Catalogs contribute commands and store mappings. The
/// Sites must still reconstruct this exact Environment before serving a Run.
fn local_runtime_site_catalog_declarations_match(
  original : NativeLocalRuntimeSourceEntries,
  installed : NativeLocalRuntimeSourceEntries,
  catalogs : Array[NativeLocalRuntimeSourceEntry],
  manifests : Map[String, @canonical.CanonicalValue],
  connectors : Set[String],
) -> Bool raise @encode.EncodeFailure {
  guard local_runtime_added_source_entries(
      original, installed, "command_contracts",
    )
    is Some(commands) &&
    local_runtime_added_source_entries(original, installed, "mapping_contracts")
    is Some(mappings) else {
    return false
  }
  let command_identities : Set[String] = Set(
    commands.map(entry => entry.identity),
  )
  let declarations : Map[String, (String, String, Set[(String, String)])] = Map([],
  )
  let catalog_connectors : Set[String] = Set([])
  for entry in catalogs {
    let catalog = (entry.body)()
    guard local_runtime_source_member_text(catalog, "connector_id")
      is Some(connector) else {
      return false
    }
    if !connectors.contains(connector) {
      continue
    }
    guard manifests.get(connector) is Some(manifest) &&
      !catalog_connectors.contains(connector) &&
      @canonical.object_field(catalog, "commands")
      is Some(@canonical.Array(commands)) else {
      return false
    }
    catalog_connectors.insert(connector)
    let declared : Set[(String, String)] = Set([])
    for index in 0..<@canonical.array_count(commands) {
      let command = @canonical.array_at(commands, index).unwrap()
      let identity = local_runtime_source_member_cid(
        command,
        limits=entry.limits,
      )
      guard local_runtime_source_member_text(command, "connector_id") ==
        Some(connector) &&
        local_runtime_source_member_text(command, "command_id") is Some(name) &&
        local_runtime_source_member_text(command, "contract_cid") is Some(cid) &&
        !declared.contains((name, cid)) &&
        command_identities.contains(identity) else {
        return false
      }
      declared.insert((name, cid))
      command_identities.remove(identity)
    }
    if !mappings.is_empty() && !declared.is_empty() {
      guard local_runtime_source_member_text(catalog, "catalog_cid")
        is Some(catalog_cid) else {
        return false
      }
      let manifest_cid = local_runtime_source_member_cid(manifest)
      declarations[manifest_cid] = (connector, catalog_cid, declared)
    }
  }
  for entry in mappings {
    let mapping = (entry.body)()
    guard local_runtime_source_member_text(mapping, "connector_manifest_cid")
      is Some(manifest) &&
      declarations.get(manifest) is Some((connector, catalog_cid, commands)) &&
      local_runtime_source_member_text(mapping, "target_ref") is Some(target) &&
      @canonical.object_field(mapping, "store_command") is Some(command) &&
      local_runtime_source_member_text(command, "catalog_cid") ==
      Some(catalog_cid) &&
      local_runtime_source_member_text(command, "command_ref") is Some(name) &&
      local_runtime_source_member_text(command, "command_contract_cid")
      is Some(cid) &&
      commands.contains((name, cid)) else {
      return false
    }
    let prefix = "connector://" + connector + "/"
    if !target.has_prefix(prefix) || target.length() <= prefix.length() {
      return false
    }
  }
  catalog_connectors.length() == manifests.length() &&
  command_identities.is_empty()
}

///|
fn local_runtime_site_manifest_additions(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  connectors : Set[String],
) -> Map[String, @canonical.CanonicalValue]? raise @encode.EncodeFailure {
  guard @canonical.object_field(original, "connector_manifest") is Some(after) &&
    @canonical.object_field_count(after) == Some(2) &&
    local_runtime_source_member_text(after, "version") ==
    Some("actql-connectors/0.1") &&
    @canonical.object_field(after, "connectors")
    is Some(@canonical.Array(entries)) else {
    return None
  }
  let added = match @canonical.object_field(installed, "connector_manifest") {
    Some(before) => {
      guard local_runtime_source_member_text(before, "version") ==
        Some("actql-connectors/0.1") &&
        local_runtime_added_source_entries(
          name => local_runtime_canonical_source_entries(after, name),
          name => local_runtime_canonical_source_entries(before, name),
          "connectors",
        )
        is Some(entries) else {
        return None
      }
      let added = []
      for entry in entries {
        added.push((entry.body)())
      }
      added
    }
    None =>
      Array::makei(@canonical.array_count(entries), index => {
        @canonical.array_at(entries, index).unwrap()
      })
  }
  guard added.length() == connectors.length() else { return None }
  let by_connector : Map[String, @canonical.CanonicalValue] = Map([])
  for entry in added {
    guard local_runtime_source_member_text(entry, "connector_id")
      is Some(connector) &&
      connectors.contains(connector) &&
      !by_connector.contains(connector) else {
      return None
    }
    by_connector[connector] = entry
  }
  Some(by_connector)
}

///|
/// Admit only the exact added Source originals selected from operator
/// installations. Packaged evidence and unrelated environment members stay
/// intact. Several selected resources may share one view and catalog.
fn local_runtime_source_installations_environment_compatible(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  selected : Array[(String, String)],
  site_connectors~ : Array[String] = [],
) -> Bool raise @encode.EncodeFailure {
  local_runtime_source_entry_comparison(
    name => local_runtime_canonical_source_entries(original, name),
    name => local_runtime_canonical_source_entries(installed, name),
    original,
    installed,
    selected,
    site_connectors~,
  )
}

///|
fn local_runtime_source_entry_comparison(
  original_entries : NativeLocalRuntimeSourceEntries,
  installed_entries : NativeLocalRuntimeSourceEntries,
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  selected : Array[(String, String)],
  site_connectors~ : Array[String],
) -> Bool raise @encode.EncodeFailure {
  guard local_runtime_added_source_entries(
      original_entries, installed_entries, "schema_snapshots",
    )
    is Some(snapshots) &&
    local_runtime_source_evidence_index(snapshots) is Some(snapshot_by_source) &&
    local_runtime_added_source_entries(
      original_entries, installed_entries, "connector_capabilities",
    )
    is Some(capabilities) &&
    local_runtime_source_evidence_index(capabilities)
    is Some(capability_by_source) &&
    local_runtime_added_source_entries(
      original_entries, installed_entries, "source_views",
    )
    is Some(views) &&
    local_runtime_added_source_entries(
      original_entries, installed_entries, "connector_catalogs",
    )
    is Some(catalogs) &&
    local_runtime_added_source_entries(
      original_entries, installed_entries, "contract_registry",
    )
    is Some(registry) else {
    return false
  }
  // A selected Site recreates its Catalog from the actual provider on open,
  // where its complete Check Environment must match this adopted original.
  // Before opening the provider, admit only additions for that connector.
  let connectors : Set[String] = Set([])
  for connector in site_connectors {
    connectors.insert(connector)
  }
  let site = !connectors.is_empty()
  let resident_sources : Set[(String, String)] = Set(selected)
  let sources = selected.copy()
  if site {
    guard local_runtime_site_manifest_additions(original, installed, connectors)
      is Some(manifests) &&
      local_runtime_site_catalog_declarations_match(
        original_entries, installed_entries, catalogs, manifests, connectors,
      ) else {
      return false
    }
    for source in snapshot_by_source.keys() {
      if !resident_sources.contains(source) {
        sources.push(source)
      }
    }
  }
  guard !sources.is_empty() &&
    snapshots.length() == sources.length() &&
    capabilities.length() == sources.length() else {
    return false
  }
  let by_view : Map[String, (String, String, String)] = Map([])
  for entry in views {
    let view = (entry.body)()
    guard local_runtime_source_member_text(view, "contract_cid") is Some(cid) &&
      local_runtime_source_member_text(view, "connector_id") is Some(connector) &&
      local_runtime_source_member_text(view, "view_id") is Some(view_id) &&
      !by_view.contains(cid) else {
      return false
    }
    by_view[cid] = (connector, view_id, entry.identity)
  }
  let used_views : Set[String] = Set([])
  for source in sources {
    let (reference, _) = source
    guard snapshot_by_source.get(source) is Some(cid) &&
      capability_by_source.get(source) == Some(cid) &&
      by_view.get(cid) is Some((connector, view_id, _)) &&
      local_runtime_source_ref_matches_view(reference, connector, view_id) &&
      connectors.contains(connector) == !resident_sources.contains(source) else {
      return false
    }
    snapshot_by_source.remove(source)
    used_views.insert(cid)
  }
  guard used_views.length() == by_view.length() &&
    local_runtime_source_catalog_contracts(catalogs, by_view, connectors)
    is Some(registered) else {
    return false
  }
  for binding in registry {
    if !registered.contains(binding.identity) {
      return false
    }
  }
  let mut left = original
  let mut right = installed
  for
    name in [
      "schema_snapshots", "connector_capabilities", "source_views", "connector_catalogs",
      "contract_registry",
    ] {
    guard @canonical.object_without_field(left, name) is Some(after) &&
      @canonical.object_without_field(right, name) is Some(before) else {
      return false
    }
    left = after
    right = before
  }
  if site {
    // The adopted Host can supply its lookup component when the packaged base
    // has none. A packaged lookup component, if present, must still match.
    if @canonical.object_field(right, "host_policy_profile")
      is Some(packaged_policy) &&
      @canonical.object_field(packaged_policy, "lookup_execution") is None &&
      @canonical.object_field(left, "host_policy_profile") is Some(policy) &&
      @canonical.object_without_field(policy, "lookup_execution") is Some(rest) {
      left = @canonical.object_with_replaced_fields(left, [
        ("host_policy_profile", rest),
      ]).unwrap()
    }
    for name in ["connector_manifest", "command_contracts", "mapping_contracts"] {
      left = @canonical.object_without_field(left, name).unwrap()
      right = @canonical.object_without_field(right, name).unwrap_or(right)
    }
  }
  @canonical.stringify_value(left, 65536, 8192, 64) ==
  @canonical.stringify_value(right, 65536, 8192, 64)
}

///|
fn native_local_site_base_with_lookup(
  packaged : String,
  lookup : @canonical.CanonicalValue,
) -> (String, Int64)? {
  try {
    guard @source.parse_json_bytes_preserving(@utf8.encode(packaged), {
        max_input_bytes: local_runtime_environment_max_bytes,
        max_nodes: local_runtime_environment_max_nodes,
        max_depth: local_runtime_environment_max_depth,
      })
      is Ok(parsed) else {
      return None
    }
    let base = @canonical.from_source(parsed, 8192, 64, 65536)
    guard @canonical.object_field(base, "host_policy_profile") is Some(policy) else {
      return None
    }
    if @canonical.object_field(policy, "lookup_execution") is Some(installed) {
      return if @canonical.stringify_value(installed, 65536, 8192, 64) ==
        @canonical.stringify_value(lookup, 65536, 8192, 64) {
        Some((packaged, 0L))
      } else {
        None
      }
    }
    guard @canonical.object_set_field(policy, "lookup_execution", lookup)
      is Some(selected) &&
      @canonical.object_without_field(base, "evidence_bundle_cid") is Some(body) &&
      @canonical.object_with_replaced_fields(body, [
        ("host_policy_profile", selected),
      ])
      is Some(body) &&
      @canonical.object_with_string_field(
        body,
        "evidence_bundle_cid",
        @canonical.cid_value(body, 65536, 8192, 64),
      )
      is Some(wire) else {
      return None
    }
    let text = @canonical.stringify_value(wire, 65536, 8192, 64)
    Some((text, text.length().to_int64() * 2L))
  } catch {
    _ => None
  }
}

///|
/// Borrow the adopted Host's lookup policy under the Read that admitted the
/// Site. Other fields, including the packaged inventory, remain the base for
/// the Site's actual declaration construction.
pub fn NativeLocalJournalCapture::configured_https_site_base_in_original_read(
  self : Self,
  packaged : String,
  adopted : NativeLocalAdoptedRequestEnvironment,
) -> Result[String, NativeLocalAdoptionIssue] {
  let environment = @checked.checking_environment_wire(adopted.environment)
  guard @decode.lookup_original_field(
      @environment.host_policy(environment),
      "lookup_execution",
    )
    is Some(_) else {
    return Ok(packaged)
  }
  self.with_original_journal_queries((_, queries) => {
    guard fund_local_runtime_configured_environment(
      packaged,
      packaged,
      queries.operation_access(),
    ) else {
      return Err(ConfigurationLimit)
    }
    guard @environment.check_lookup_execution(environment, {
        max_work: local_runtime_environment_max_bytes,
        max_bytes: local_runtime_environment_max_bytes,
      })
      is Ok(checked) &&
      @environment.lookup_execution_policy(checked) is Some(policy) &&
      @canonical.start_cursor_admission(
        @environment.lookup_execution_source(policy),
        8192,
        64,
        65536,
        65536,
      )
      is Some(admission) else {
      return Err(Journal(RuntimeBinding(EnvironmentMismatch)))
    }
    for _ in 0..<local_runtime_environment_max_bytes {
      match @canonical.advance_cursor_admission(admission) {
        CursorAdmissionContinue => ()
        CursorAdmissionComplete(lookup, _, _) => {
          guard native_local_site_base_with_lookup(packaged, lookup)
            is Some((base, retained)) else {
            return Err(Journal(RuntimeBinding(EnvironmentMismatch)))
          }
          let raw = if @resources.has_managed_allocator_placement() {
            retained
          } else {
            0L
          }
          return queries
            .prepare_metadata_construction(retained, retained, raw)
            .map(_ => base)
            .map_err(issue => Journal(issue))
        }
        _ => return Err(Journal(RuntimeBinding(EnvironmentMismatch)))
      }
    }
    Err(ConfigurationLimit)
  })
}

///|
/// The physical Site returns its own Environment. For a mixed installation
/// the signed Environment may add only the independently adopted Source
/// bindings to that original.
pub fn NativeLocalJournalCapture::configured_https_source_environment_current(
  self : Self,
  adopted : NativeLocalAdoptedRequestEnvironment,
  loaded : @checked.CheckEnvironment,
  loaded_wire : String,
  shared_sources~ : Array[NativeLocalHttpSourceOriginal] = [],
) -> Bool {
  let actual = @checked.checking_environment_cid(loaded)
  if actual == @checked.checking_environment_cid(adopted.environment) {
    return true
  }
  guard adopted.source is Some(sources) &&
    sources.https_site() is Some(_) &&
    self.retained_operator_settings() is Some((_, name, _)) &&
    self.selected_configuration_in_original_read(name) is Ok(bytes) else {
    return false
  }
  let selected = sources.catalog_source_bindings()
  if selected.is_empty() && shared_sources.is_empty() {
    return false
  }
  let bytes_extent = bytes.length().to_int64()
  if !self.fund_saved_result_read_metadata(2L * bytes_extent, 4L * bytes_extent) {
    return false
  }
  let original = @utf8.decode(bytes) catch { _ => return false }
  self.with_original_journal_queries((_, queries) => {
    guard fund_local_runtime_configured_environment(
        original,
        loaded_wire,
        queries.operation_access(),
        source=true,
      ) &&
      local_runtime_capacity_environment_original(
        original,
        expected_cid=Some(
          @checked.checking_environment_cid(adopted.environment),
        ),
        preserve_capacity=true,
        funded_source=true,
      )
      is Some(authored) &&
      local_runtime_capacity_environment_original(
        loaded_wire,
        expected_cid=Some(actual),
        preserve_capacity=true,
        funded_source=true,
      )
      is Some(site_environment) else {
      return Err(Journal(RuntimeBinding(EnvironmentMismatch)))
    }
    let common_connectors = shared_sources.map(source => {
      source.definition.declaration.connector_id
    })
    let compatible = local_runtime_source_installations_environment_compatible(
      authored,
      site_environment,
      selected,
      site_connectors=common_connectors,
    ) catch {
      _ => false
    }
    Ok(compatible)
  })
  is Ok(true)
}
