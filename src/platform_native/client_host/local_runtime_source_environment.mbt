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
// Supplement a packaged environment only with the evidence attached to the
// operator's selected Source. Every packaged entry must still be present.
fn local_runtime_source_additions(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  name : String,
  added_identities~ : Set[String]? = None,
) -> Array[@canonical.CanonicalValue]? raise @encode.EncodeFailure {
  guard @canonical.object_field(original, name) is Some(@canonical.Array(after)) &&
    @canonical.object_field(installed, name) is Some(@canonical.Array(before)) else {
    return None
  }
  let expected : Set[String] = Set([])
  for index in 0..<@canonical.array_count(before) {
    let entry = @canonical.array_at(before, index).unwrap()
    let cid = @canonical.cid_value(entry, 65536, 8192, 64)
    if expected.contains(cid) {
      return None
    }
    expected.insert(cid)
  }
  let additions = []
  let seen : Set[String] = Set([])
  for index in 0..<@canonical.array_count(after) {
    let entry = @canonical.array_at(after, index).unwrap()
    let cid = @canonical.cid_value(entry, 65536, 8192, 64)
    if seen.contains(cid) {
      return None
    }
    seen.insert(cid)
    if expected.contains(cid) {
      expected.remove(cid)
    } else {
      additions.push(entry)
      if added_identities is Some(identities) {
        identities.insert(cid)
      }
    }
  }
  if expected.is_empty() {
    Some(additions)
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
  entries : Array[@canonical.CanonicalValue],
) -> Map[(String, String), String]? {
  let index : Map[(String, String), String] = Map([])
  for entry in entries {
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
  view : @canonical.CanonicalValue,
) -> Bool {
  guard local_runtime_source_member_text(view, "connector_id")
    is Some(connector) &&
    local_runtime_source_member_text(view, "view_id") is Some(view_id) else {
    return false
  }
  !connector.is_empty() &&
  !view_id.is_empty() &&
  reference.length() >
  "connector://".length() + connector.length() + view_id.length() + 2 &&
  reference.has_prefix("connector://" + connector + "/") &&
  reference.has_suffix("#" + view_id)
}

///|
fn local_runtime_source_catalog_contracts(
  catalogs : Array[@canonical.CanonicalValue],
  views : Map[String, @canonical.CanonicalValue],
  site_connectors : Set[String],
) -> Set[String]? raise @encode.EncodeFailure {
  let remaining = views.copy()
  let seen : Set[String] = Set([])
  let registered : Set[String] = Set([])
  for catalog in catalogs {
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
        remaining.get(cid) is Some(view) &&
        local_runtime_source_member_text(view, "connector_id") ==
        Some(connector) &&
        @canonical.cid_value(catalog_view, 65536, 8192, 64) ==
        @canonical.cid_value(view, 65536, 8192, 64) else {
        return None
      }
      remaining.remove(cid)
    }
    for index in 0..<@canonical.array_count(contracts) {
      registered.insert(
        @canonical.cid_value(
          @canonical.array_at(contracts, index).unwrap(),
          65536,
          8192,
          64,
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
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  catalogs : Array[@canonical.CanonicalValue],
  manifests : Map[String, @canonical.CanonicalValue],
) -> Bool raise @encode.EncodeFailure {
  let command_identities : Set[String] = Set([])
  guard local_runtime_source_additions(
      original,
      installed,
      "command_contracts",
      added_identities=Some(command_identities),
    )
    is Some(_) &&
    local_runtime_source_additions(original, installed, "mapping_contracts")
    is Some(mappings) &&
    catalogs.length() == manifests.length() else {
    return false
  }
  let declarations : Map[String, (String, String, Set[(String, String)])] = Map([],
  )
  let catalog_connectors : Set[String] = Set([])
  for catalog in catalogs {
    guard local_runtime_source_member_text(catalog, "connector_id")
      is Some(connector) &&
      manifests.get(connector) is Some(manifest) &&
      !catalog_connectors.contains(connector) &&
      @canonical.object_field(catalog, "commands")
      is Some(@canonical.Array(commands)) else {
      return false
    }
    catalog_connectors.insert(connector)
    let declared : Set[(String, String)] = Set([])
    for index in 0..<@canonical.array_count(commands) {
      let command = @canonical.array_at(commands, index).unwrap()
      let identity = @canonical.cid_value(command, 65536, 8192, 64)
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
      let manifest_cid = @canonical.cid_value(manifest, 65536, 8192, 64)
      declarations[manifest_cid] = (connector, catalog_cid, declared)
    }
  }
  for mapping in mappings {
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
        local_runtime_source_additions(after, before, "connectors")
        is Some(added) else {
        return None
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
  guard local_runtime_source_additions(original, installed, "schema_snapshots")
    is Some(snapshots) &&
    local_runtime_source_evidence_index(snapshots) is Some(snapshot_by_source) &&
    local_runtime_source_additions(
      original, installed, "connector_capabilities",
    )
    is Some(capabilities) &&
    local_runtime_source_evidence_index(capabilities)
    is Some(capability_by_source) &&
    local_runtime_source_additions(original, installed, "source_views")
    is Some(views) &&
    local_runtime_source_additions(original, installed, "connector_catalogs")
    is Some(catalogs) &&
    local_runtime_source_additions(original, installed, "contract_registry")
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
        original,
        installed,
        catalogs.filter(catalog => {
          local_runtime_source_member_text(catalog, "connector_id")
          .map(connector => connectors.contains(connector))
          .unwrap_or(false)
        }),
        manifests,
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
  let by_view : Map[String, @canonical.CanonicalValue] = Map([])
  for view in views {
    guard local_runtime_source_member_text(view, "contract_cid") is Some(cid) &&
      !by_view.contains(cid) else {
      return false
    }
    by_view[cid] = view
  }
  let used_views : Set[String] = Set([])
  for source in sources {
    let (reference, _) = source
    guard snapshot_by_source.get(source) is Some(cid) &&
      capability_by_source.get(source) == Some(cid) &&
      by_view.get(cid) is Some(view) &&
      local_runtime_source_ref_matches_view(reference, view) &&
      local_runtime_source_member_text(view, "connector_id")
      .map(connector => connectors.contains(connector))
      .unwrap_or(false) ==
      !resident_sources.contains(source) else {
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
    if !registered.contains(@canonical.cid_value(binding, 65536, 8192, 64)) {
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
/// the signed Environment may add only the independently selected resident
/// sources to that original.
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
    (sources.resident() is Some(_) || !shared_sources.is_empty()) &&
    self.retained_operator_settings() is Some((_, name, _)) &&
    self.selected_configuration_in_original_read(name) is Ok(bytes) else {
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
      )
      is Some(authored) &&
      local_runtime_capacity_environment_original(
        loaded_wire,
        expected_cid=Some(actual),
        preserve_capacity=true,
      )
      is Some(site_environment) else {
      return Err(Journal(RuntimeBinding(EnvironmentMismatch)))
    }
    let selected = sources
      .resident()
      .map(resident => {
        let binding = resident.binding
        [
          (binding.source_ref, binding.source_contract_cid),
          ..resident.additional,
        ]
      })
      .unwrap_or([])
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
