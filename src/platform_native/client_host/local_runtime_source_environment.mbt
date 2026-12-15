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
fn local_runtime_source_evidence_matches(
  entry : @canonical.CanonicalValue,
  reference : String,
  contract : String,
  view : String,
) -> Bool {
  local_runtime_source_member_text(entry, "source_ref") == Some(reference) &&
  local_runtime_source_member_text(entry, "source_contract_cid") ==
  Some(contract) &&
  local_runtime_source_member_text(entry, "source_view_contract_cid") ==
  Some(view) &&
  local_runtime_source_member_text(entry, "read_mode") == Some("snapshot")
}

///|
// Keep the closed package comparison for all unrelated members, including its
// policy, commands, mappings and manifest. Then match the additional Source
// view, catalog and contracts to the same selected Snapshot and Capability.
fn local_runtime_source_environment_compatible(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  reference : String,
  contract : String,
) -> Bool raise @encode.EncodeFailure {
  guard local_runtime_source_additions(original, installed, "schema_snapshots")
    is Some(snapshots) &&
    snapshots.length() == 1 &&
    local_runtime_source_additions(
      original, installed, "connector_capabilities",
    )
    is Some(capabilities) &&
    capabilities.length() == 1 &&
    local_runtime_source_additions(original, installed, "source_views")
    is Some(views) &&
    views.length() == 1 &&
    local_runtime_source_additions(original, installed, "connector_catalogs")
    is Some(catalogs) &&
    catalogs.length() == 1 &&
    local_runtime_source_additions(original, installed, "contract_registry")
    is Some(registry) &&
    local_runtime_source_member_text(views[0], "contract_cid") is Some(view) &&
    local_runtime_source_member_text(views[0], "connector_id")
    is Some(connector) &&
    local_runtime_source_member_text(views[0], "view_id") is Some(view_id) &&
    !connector.is_empty() &&
    !view_id.is_empty() &&
    reference.length() >
    "connector://".length() + connector.length() + view_id.length() + 2 &&
    reference.has_prefix("connector://" + connector + "/") &&
    reference.has_suffix("#" + view_id) &&
    local_runtime_source_evidence_matches(
      snapshots[0],
      reference,
      contract,
      view,
    ) &&
    local_runtime_source_evidence_matches(
      capabilities[0],
      reference,
      contract,
      view,
    ) else {
    return false
  }
  let catalog = catalogs[0]
  guard local_runtime_source_member_text(catalog, "connector_id") ==
    Some(connector) &&
    @canonical.object_field(catalog, "source_views")
    is Some(@canonical.Array(catalog_views)) &&
    @canonical.array_count(catalog_views) == 1 &&
    @canonical.object_field(catalog, "commands")
    is Some(@canonical.Array(commands)) &&
    @canonical.array_count(commands) == 0 &&
    @canonical.object_field(catalog, "contracts")
    is Some(@canonical.Array(contracts)) &&
    @canonical.cid_value(
      @canonical.array_at(catalog_views, 0).unwrap(),
      65536,
      8192,
      64,
    ) ==
    @canonical.cid_value(views[0], 65536, 8192, 64) else {
    return false
  }
  let registered : Set[String] = Set([])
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
  @canonical.stringify_value(left, 65536, 8192, 64) ==
  @canonical.stringify_value(right, 65536, 8192, 64)
}
