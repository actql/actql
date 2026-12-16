///|
/// An installation selection prepared from a captured operator file. Runtime
/// binding verifies the same file bytes before using this logical description.
pub(all) struct NativeLocalRuntimeSourceOriginal {
  name : String
  body : Bytes
  sources : Array[(String, String)]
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
fn local_runtime_source_evidence_member(
  entries : Array[@canonical.CanonicalValue],
  source : (String, String),
  view : String,
) -> Bool {
  let mut found = false
  for entry in entries {
    if local_runtime_source_member_text(entry, "source_ref") == Some(source.0) {
      if found ||
        !local_runtime_source_evidence_matches(entry, source.0, source.1, view) {
        return false
      }
      found = true
    }
  }
  found
}

///|
// Compare the same original package members, then match every additional
// Snapshot, Capability, View, Catalog and registry entry to an installed Source.
fn local_runtime_source_environment_compatible(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  sources : Array[(String, String)],
) -> Bool raise @encode.EncodeFailure {
  guard !sources.is_empty() &&
    local_runtime_source_additions(original, installed, "schema_snapshots")
    is Some(snapshots) &&
    snapshots.length() == sources.length() &&
    local_runtime_source_additions(
      original, installed, "connector_capabilities",
    )
    is Some(capabilities) &&
    capabilities.length() == sources.length() &&
    local_runtime_source_additions(original, installed, "source_views")
    is Some(views) &&
    views.length() == sources.length() &&
    local_runtime_source_additions(original, installed, "connector_catalogs")
    is Some(catalogs) &&
    local_runtime_source_additions(original, installed, "contract_registry")
    is Some(registry) else {
    return false
  }
  let owners : Map[String, Set[String]] = Map([])
  let selected_views : Set[String] = Set([])
  for source in sources {
    let mut selected = None
    for entry in views {
      guard local_runtime_source_member_text(entry, "connector_id")
        is Some(connector) &&
        local_runtime_source_member_text(entry, "view_id") is Some(view_id) &&
        local_runtime_source_member_text(entry, "contract_cid")
        is Some(contract) &&
        !connector.is_empty() &&
        !view_id.is_empty() else {
        return false
      }
      if source.0.length() >
        "connector://".length() + connector.length() + view_id.length() + 2 &&
        source.0.has_prefix("connector://" + connector + "/") &&
        source.0.has_suffix("#" + view_id) &&
        local_runtime_source_evidence_member(snapshots, source, contract) &&
        local_runtime_source_evidence_member(capabilities, source, contract) {
        if selected is Some(_) {
          return false
        }
        selected = Some(
          (connector, @canonical.cid_value(entry, 65536, 8192, 64)),
        )
      }
    }
    guard selected is Some((connector, cid)) && !selected_views.contains(cid) else {
      return false
    }
    selected_views.insert(cid)
    let owned = match owners.get(connector) {
      Some(items) => items
      None => {
        let items : Set[String] = Set([])
        owners[connector] = items
        items
      }
    }
    owned.insert(cid)
  }
  if catalogs.length() != owners.length() {
    return false
  }
  let registered : Set[String] = Set([])
  let seen_catalogs : Set[String] = Set([])
  for catalog in catalogs {
    guard local_runtime_source_member_text(catalog, "connector_id")
      is Some(connector) &&
      !seen_catalogs.contains(connector) &&
      owners.get(connector) is Some(owned) &&
      @canonical.object_field(catalog, "source_views")
      is Some(@canonical.Array(catalog_views)) &&
      @canonical.array_count(catalog_views) == owned.length() &&
      @canonical.object_field(catalog, "commands")
      is Some(@canonical.Array(commands)) &&
      @canonical.array_count(commands) == 0 &&
      @canonical.object_field(catalog, "contracts")
      is Some(@canonical.Array(contracts)) else {
      return false
    }
    seen_catalogs.insert(connector)
    for index in 0..<@canonical.array_count(catalog_views) {
      let cid = @canonical.cid_value(
        @canonical.array_at(catalog_views, index).unwrap(),
        65536,
        8192,
        64,
      )
      if !owned.contains(cid) {
        return false
      }
      owned.remove(cid)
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
