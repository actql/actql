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
      @canonical.array_count(commands) == 0 &&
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
fn local_runtime_site_manifest_adds_connector(
  original : @canonical.CanonicalValue,
  installed : @canonical.CanonicalValue,
  connector : String,
) -> Bool raise @encode.EncodeFailure {
  guard @canonical.object_field(original, "connector_manifest") is Some(after) &&
    @canonical.object_field_count(after) == Some(2) &&
    local_runtime_source_member_text(after, "version") ==
    Some("actql-connectors/0.1") &&
    @canonical.object_field(after, "connectors")
    is Some(@canonical.Array(entries)) else {
    return false
  }
  let added = match @canonical.object_field(installed, "connector_manifest") {
    Some(before) => {
      guard local_runtime_source_member_text(before, "version") ==
        Some("actql-connectors/0.1") &&
        local_runtime_source_additions(after, before, "connectors")
        is Some([entry]) else {
        return false
      }
      entry
    }
    None => {
      guard @canonical.array_count(entries) == 1 else { return false }
      @canonical.array_at(entries, 0).unwrap()
    }
  }
  local_runtime_source_member_text(added, "connector_id") == Some(connector)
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
    guard local_runtime_site_manifest_adds_connector(
      original, installed, connector,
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
    local_runtime_source_catalog_contracts(catalogs, by_view)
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
    left = @canonical.object_without_field(left, "connector_manifest").unwrap()
    if @canonical.object_without_field(right, "connector_manifest")
      is Some(base) {
      right = base
    }
  }
  @canonical.stringify_value(left, 65536, 8192, 64) ==
  @canonical.stringify_value(right, 65536, 8192, 64)
}
