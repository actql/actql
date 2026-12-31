///|
#derive(Eq, Debug)
pub(all) enum CatalogObservationRecoveryIssue {
  InvalidInventory
  ResponseMismatch
  ForeignObservation
  Listing(ListingIssue)
  Sync(CatalogSyncIssue)
  Observation(CatalogObservationIssue)
}

///|
/// Reproject retained provider bytes under the original exact observation.
/// This restores historical metadata only; it does not refresh permission,
/// schema, credential authority, or the right to dispatch a write.
pub fn recover_catalog_observation(
  expected_body : String,
  listing_bytes : Bytes,
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  binding : CatalogObservationBinding,
  list_use_cid : String,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  list_limits : ListLimits,
  describe_limits : DescribeLimits,
  max_observation_bytes : Int32,
) -> Result[CatalogObservation, CatalogObservationRecoveryIssue] {
  recover_owned_catalog_observation(
    expected_body,
    listing_bytes,
    describe_bytes,
    outcomes,
    SiteCatalog(binding),
    list_use_cid,
    describe_use_cids,
    describe_response_sha256,
    list_limits,
    describe_limits,
    max_observation_bytes,
  )
}

///|
fn check_catalog_describe_inventory(
  count : Int32,
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
) -> Result[Unit, CatalogObservationRecoveryIssue] {
  if describe_bytes.length() != count ||
    outcomes.length() != count ||
    describe_use_cids.length() != count ||
    describe_response_sha256.length() != count {
    Err(InvalidInventory)
  } else {
    Ok(())
  }
}

///|
fn recover_catalog_describes(
  sync : CatalogSync,
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  describe_response_sha256 : Array[String?],
  describe_limits : DescribeLimits,
) -> Result[Unit, CatalogObservationRecoveryIssue] {
  let count = sync.listing.selected.length()
  for index in 0..<count {
    let bytes = describe_bytes[index]
    match (bytes, describe_response_sha256[index]) {
      (Some(body), Some(digest)) if @sha.hex(body) == digest => ()
      (None, None) => ()
      _ => return Err(ResponseMismatch)
    }
    let name = sync.listing.selected[index].name
    let outcome = match (outcomes[index], bytes) {
      (1, Some(body)) =>
        catalog_sync_describe(sync, name, body, describe_limits)
      (2, _) => catalog_sync_unavailable(sync, name, PermissionDenied)
      (3, _) => catalog_sync_unavailable(sync, name, RateLimited)
      (4, _) => catalog_sync_unavailable(sync, name, ProviderUnavailable)
      (5, _) => catalog_sync_unavailable(sync, name, TransportInterrupted)
      (6, _) => catalog_sync_unavailable(sync, name, InvalidMetadata)
      (7, _) => catalog_sync_unavailable(sync, name, Cancelled)
      (8, _) => catalog_sync_unavailable(sync, name, NotFound)
      _ => return Err(InvalidInventory)
    }
    match outcome {
      Ok(_) => ()
      Err(issue) => return Err(Sync(issue))
    }
  }
  finish_catalog_sync(sync).map_err(issue => Sync(issue))
}

///|
fn recover_owned_catalog_observation(
  expected_body : String,
  listing_bytes : Bytes,
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  binding : CatalogExecutionBinding,
  list_use_cid : String,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  list_limits : ListLimits,
  describe_limits : DescribeLimits,
  max_observation_bytes : Int32,
) -> Result[CatalogObservation, CatalogObservationRecoveryIssue] {
  let listing = match project_resource_listing(listing_bytes, list_limits) {
    Ok(value) => value
    Err(issue) => return Err(Listing(issue))
  }
  match
    check_catalog_describe_inventory(
      listing.selected.length(),
      describe_bytes,
      outcomes,
      describe_use_cids,
      describe_response_sha256,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let sync = begin_catalog_sync(listing)
  match
    recover_catalog_describes(
      sync, describe_bytes, outcomes, describe_response_sha256, describe_limits,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let observation = match
    prepare_owned_catalog_observation(
      sync, binding, list_use_cid, describe_use_cids, describe_response_sha256, max_observation_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  if catalog_observation_json(observation) != expected_body {
    return Err(ForeignObservation)
  }
  Ok(observation)
}

///|
/// Reproject a retained describe-only observation of named Resources. The
/// result is incomplete by construction and is never a complete Catalog.
pub fn recover_named_catalog_observation(
  expected_body : String,
  names : Array[String],
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  binding : CatalogObservationBinding,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  describe_limits : DescribeLimits,
  max_observation_bytes : Int32,
) -> Result[CatalogObservation, CatalogObservationRecoveryIssue] {
  recover_owned_named_catalog_observation(
    expected_body,
    names,
    describe_bytes,
    outcomes,
    SiteCatalog(binding),
    describe_use_cids,
    describe_response_sha256,
    describe_limits,
    max_observation_bytes,
  )
}

///|
fn recover_owned_named_catalog_observation(
  expected_body : String,
  names : Array[String],
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  binding : CatalogExecutionBinding,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  describe_limits : DescribeLimits,
  max_observation_bytes : Int32,
) -> Result[CatalogObservation, CatalogObservationRecoveryIssue] {
  let sync = match begin_named_catalog_sync(names) {
    Ok(value) => value
    Err(issue) => return Err(Listing(issue))
  }
  match
    check_catalog_describe_inventory(
      names.length(),
      describe_bytes,
      outcomes,
      describe_use_cids,
      describe_response_sha256,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    recover_catalog_describes(
      sync, describe_bytes, outcomes, describe_response_sha256, describe_limits,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let observation = match
    prepare_owned_catalog_observation(
      sync, binding, "", describe_use_cids, describe_response_sha256, max_observation_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  if catalog_observation_json(observation) != expected_body {
    return Err(ForeignObservation)
  }
  Ok(observation)
}
