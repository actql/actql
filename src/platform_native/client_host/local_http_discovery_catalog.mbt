///|
pub struct NativeLocalDiscoveryCatalogSite {
  catalog : @local.InstalledDiscoveryCatalog
  disclose : (String, () -> Result[Bool, String]) -> Result[Bool, String]
}

///|
pub struct NativeLocalResourceListing {
  observation_cid : String
  resources : Array[(String, String)]
  snapshot_truncated : Bool
  snapshot_complete : Bool
  result_truncated : Bool
}

///|
pub struct NativeLocalResourceInspection {
  observation_cid : String
  inspection : @local.InstalledDiscoveryInspection
}

///|
fn select_native_local_http_discovery_site(
  sites : ArrayView[NativeLocalHttpDiscoverySite],
  principal : String,
  connection : String,
) -> Result[NativeLocalHttpDiscoverySite, String] {
  let candidates = sites.iter().filter(site => site.connection == connection)
  guard candidates.next() is Some(site) && candidates.next() is None else {
    return Err("ResourceConnectionNotFound")
  }
  guard site.principal == principal else {
    return Err("ResourceDiscoveryDenied")
  }
  Ok(site)
}

///|
/// Filter the already adopted Catalog under the current Account. The limit
/// counts disclosed names, so a withheld entry cannot signal truncation.
pub fn native_local_list_http_resources(
  sites : ArrayView[NativeLocalHttpDiscoverySite],
  principal : String,
  connection : String,
  query : String,
  limit : Int32,
  authorize : (String, String) -> Result[Bool, String],
  live : () -> Bool,
) -> Result[NativeLocalResourceListing, String] {
  let site = match
    select_native_local_http_discovery_site(sites, principal, connection) {
    Ok(site) => site.catalog
    Err(code) => return Err(code)
  }
  guard query.length() <= 255 && limit >= 1 && limit <= 1000 else {
    return Err("InvalidClientRequest")
  }
  let catalog = site.catalog
  let query = query.to_lower()
  let resources = []
  let mut result_truncated = false
  for index in 0..<catalog.size {
    let (name, outcome) = (catalog.entry)(index)
    if !name.to_lower().contains(query) {
      continue
    }
    guard live() else { return Err("ResourceDiscoveryDenied") }
    match (site.disclose)(name, () => authorize(connection, name)) {
      Ok(false) => continue
      Ok(true) => ()
      Err(code) => return Err(code)
    }
    if resources.length() == limit {
      result_truncated = true
      break
    }
    resources.push((name, outcome))
  }
  guard live() else { return Err("ResourceDiscoveryDenied") }
  Ok({
    observation_cid: catalog.observation_cid,
    resources,
    snapshot_truncated: catalog.snapshot_truncated,
    snapshot_complete: catalog.snapshot_complete,
    result_truncated,
  })
}

///|
/// Apply disclosure before looking up the Resource in the selected Catalog.
pub fn native_local_inspect_http_resource(
  sites : ArrayView[NativeLocalHttpDiscoverySite],
  principal : String,
  connection : String,
  resource : String,
  max_bytes : Int32,
  authorize : (String, String) -> Result[Bool, String],
  live : () -> Bool,
) -> Result[NativeLocalResourceInspection, String] {
  let site = select_native_local_http_discovery_site(
    sites, principal, connection,
  ).map(site => site.catalog)
  site.bind(site => {
    let catalog = site.catalog
    guard (catalog.valid_inspection)(resource, max_bytes) else {
      return Err("InvalidClientRequest")
    }
    guard live() else { return Err("ResourceDiscoveryDenied") }
    (site.disclose)(resource, () => authorize(connection, resource)).bind(allowed => {
      guard allowed && live() else { return Err("ResourceDiscoveryDenied") }
      guard (catalog.inspect)(resource, max_bytes) is Some(inspection) else {
        return Err("MoonBitHostFailure")
      }
      Ok({ observation_cid: catalog.observation_cid, inspection, })
    })
  })
}
