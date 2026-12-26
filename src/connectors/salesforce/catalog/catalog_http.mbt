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

///|
pub(all) enum NamedCatalogHttpObservationIssue {
  InvalidNamedResource
  UnavailableDescribe
  InvalidDescribe(CatalogSyncIssue)
  InvalidObservation(CatalogObservationIssue)
}

///|
/// Project one observed Describe under the already selected execution binding.
/// The caller owns both the credential use and the reservation before entry.
/// The exact response digest and use CID are committed to the existing
/// observation, and each binding keeps its own validation and wire identity.
pub fn project_named_catalog_http_observation(
  binding : CatalogExecutionBinding,
  resource : String,
  status : Int32,
  body : Bytes,
  use_cid : String,
  describe : DescribeLimits,
  max_observation_bytes : Int32,
) -> Result[CatalogObservation, NamedCatalogHttpObservationIssue] {
  let sync = match begin_named_catalog_sync([resource]) {
    Ok(value) => value
    Err(_) => return Err(InvalidNamedResource)
  }
  match
    accept_catalog_http_describe(
      sync,
      resource,
      status == 200,
      status,
      body,
      describe,
      RequireMetadata,
    ) {
    Ok(_) => ()
    Err(Rejected) => return Err(UnavailableDescribe)
    Err(Sync(issue)) => return Err(InvalidDescribe(issue))
  }
  match finish_catalog_sync(sync) {
    Ok(_) => ()
    Err(issue) => return Err(InvalidDescribe(issue))
  }
  prepare_owned_catalog_observation(
    sync,
    binding,
    "",
    [Some(use_cid)],
    [Some(catalog_response_sha256(body))],
    max_observation_bytes,
  ).map_err(issue => InvalidObservation(issue))
}

///|
/// Refresh the original named Catalog in its existing execution binding.
pub fn refresh_named_catalog_http_observation(
  original : CatalogObservation,
  resource : String,
  status : Int32,
  body : Bytes,
  use_cid : String,
  describe : DescribeLimits,
  max_observation_bytes : Int32,
) -> Result[CatalogObservation, NamedCatalogHttpObservationIssue] {
  // A publication can contain several mappings. Borrow only the named
  // resource's positive Describe, leaving the other originals untouched.
  let described = for index, name in original.names {
    if name == resource {
      break original.outcomes.get(index) is Some(Described(_))
    }
  } nobreak {
    false
  }
  guard described else { return Err(InvalidNamedResource) }
  project_named_catalog_http_observation(
    original.binding,
    resource,
    status,
    body,
    use_cid,
    describe,
    max_observation_bytes,
  )
}
