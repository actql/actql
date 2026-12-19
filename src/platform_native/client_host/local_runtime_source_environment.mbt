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
  site : Bool,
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
      (site || @canonical.array_count(commands) == 0) &&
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
/// An adopted Site may describe its existing commands and store mappings.
/// Only the selected Catalog contributes those declarations. The Site must
/// still reconstruct the same complete Environment before serving requests.
fn local_runtime_site_catalog_declarations_match(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  catalog : @canonical.CanonicalValue,
  manifest_entry : @canonical.CanonicalValue,
  connector : String,
) -> Bool raise @encode.EncodeFailure {
  let command_identities : Set[String] = Set([])
  guard local_runtime_source_additions(
      original,
      installed,
      "command_contracts",
      added_identities=Some(command_identities),
    )
    is Some(commands) &&
    local_runtime_source_additions(original, installed, "mapping_contracts")
    is Some(mappings) &&
    @canonical.object_field(catalog, "commands")
    is Some(@canonical.Array(declared)) &&
    @canonical.array_count(declared) == commands.length() else {
    return false
  }
  if commands.is_empty() {
    return mappings.is_empty()
  }
  let declarations : Set[(String, String)] = Set([])
  for index in 0..<@canonical.array_count(declared) {
    let command = @canonical.array_at(declared, index).unwrap()
    guard local_runtime_source_member_text(command, "connector_id") ==
      Some(connector) &&
      local_runtime_source_member_text(command, "command_id") is Some(name) &&
      local_runtime_source_member_text(command, "contract_cid") is Some(cid) &&
      !declarations.contains((name, cid)) &&
      command_identities.contains(
        @canonical.cid_value(command, 65536, 8192, 64),
      ) else {
      return false
    }
    declarations.insert((name, cid))
  }
  if mappings.is_empty() {
    return true
  }
  guard local_runtime_source_member_text(catalog, "catalog_cid")
    is Some(catalog_cid) else {
    return false
  }
  let manifest_cid = @canonical.cid_value(manifest_entry, 65536, 8192, 64)
  let target_prefix = "connector://" + connector + "/"
  for mapping in mappings {
    guard local_runtime_source_member_text(mapping, "target_ref")
      is Some(target) &&
      target.has_prefix(target_prefix) &&
      target.length() > target_prefix.length() &&
      local_runtime_source_member_text(mapping, "connector_manifest_cid") ==
      Some(manifest_cid) &&
      @canonical.object_field(mapping, "store_command") is Some(command) &&
      local_runtime_source_member_text(command, "catalog_cid") ==
      Some(catalog_cid) &&
      local_runtime_source_member_text(command, "command_ref") is Some(name) &&
      local_runtime_source_member_text(command, "command_contract_cid")
      is Some(cid) &&
      declarations.contains((name, cid)) else {
      return false
    }
  }
  true
}

///|
fn local_runtime_site_manifest_added_connector(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  connector : String,
) -> @canonical.CanonicalValue? raise @encode.EncodeFailure {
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
        is Some([entry]) else {
        return None
      }
      entry
    }
    None => {
      guard @canonical.array_count(entries) == 1 else { return None }
      @canonical.array_at(entries, 0).unwrap()
    }
  }
  if local_runtime_source_member_text(added, "connector_id") == Some(connector) {
    Some(added)
  } else {
    None
  }
}

///|
/// Admit only the exact added Source originals selected from operator
/// installations. Packaged evidence and unrelated environment members stay
/// intact. Several selected resources may share one view and catalog.
fn local_runtime_source_installations_environment_compatible(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  selected : Array[(String, String)],
  site_connector~ : String? = None,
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
  let sources = if site_connector is Some(connector) {
    guard local_runtime_site_manifest_added_connector(
        original, installed, connector,
      )
      is Some(manifest_entry) &&
      catalogs is [catalog] &&
      local_runtime_site_catalog_declarations_match(
        original, installed, catalog, manifest_entry, connector,
      ) else {
      return false
    }
    snapshot_by_source.keys().to_array()
  } else {
    selected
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
      (
        site_connector is None ||
        local_runtime_source_member_text(view, "connector_id") == site_connector
      ) else {
      return false
    }
    snapshot_by_source.remove(source)
    used_views.insert(cid)
  }
  guard used_views.length() == by_view.length() &&
    local_runtime_source_catalog_contracts(
      catalogs,
      by_view,
      site_connector is Some(_),
    )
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
  if site_connector is Some(_) {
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
