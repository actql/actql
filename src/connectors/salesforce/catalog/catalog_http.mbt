///|
/// The catalog listing and the named describe both use the declared API
/// version and an actual Salesforce API resource name.
pub struct CatalogHttpEndpoint {
  prefix : String
}

///|
pub fn prepare_catalog_http_endpoint(
  api_version : String,
) -> CatalogHttpEndpoint? {
  if !query_api_version_valid(api_version) {
    return None
  }
  Some({ prefix: "/services/data/" + api_version + "/sobjects/", })
}

///|
pub fn catalog_http_path(
  endpoint : CatalogHttpEndpoint,
  resource_name : String?,
) -> String? {
  match resource_name {
    None => Some(endpoint.prefix)
    Some(name) if valid_api_name(name) =>
      Some(endpoint.prefix + name + "/describe")
    Some(_) => None
  }
}

///|
pub(all) enum CatalogHttpDescribePolicy {
  RequireMetadata
  RecordUnavailable
}

///|
pub(all) enum CatalogHttpDescribeIssue {
  Rejected
  Sync(CatalogSyncIssue)
}

///|
/// Native Effect preflight needs an actual Describe. An inventory can retain
/// an unavailable entry, but such an entry never certifies a resource absent.
pub fn accept_catalog_http_describe(
  sync : CatalogSync,
  resource : String,
  accepted : Bool,
  status : Int32,
  body : Bytes,
  limits : DescribeLimits,
  policy : CatalogHttpDescribePolicy,
) -> Result[Unit, CatalogHttpDescribeIssue] {
  if accepted {
    catalog_sync_describe(sync, resource, body, limits).map_err(issue => {
      Sync(issue)
    })
  } else {
    match policy {
      RequireMetadata => Err(Rejected)
      RecordUnavailable =>
        catalog_sync_unavailable(
          sync,
          resource,
          catalog_http_failure(status, body, limits.max_bytes),
        ).map_err(issue => Sync(issue))
    }
  }
}
