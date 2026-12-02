///|
/// The time selected by the original Node publication owner and its optional
/// retained input deadline. Publication and named reads have separate clocks.
struct ClientLocalNodePublicationClock {
  observed_at : String
  retain_until : String?
  available_until : String
  delete_by : String
  metadata_delete_by : String
}

///|
pub fn select_client_local_node_publication_clock(
  observed_at : String,
  retain_until : String?,
) -> ClientLocalNodePublicationClock? {
  guard @values.timestamp_epoch_milliseconds(observed_at) is Some(at) else {
    return None
  }
  let earliest = at + 3600000L
  let available = match retain_until {
    None => earliest
    Some(floor) => {
      guard @values.timestamp_epoch_milliseconds(floor) is Some(value) else {
        return None
      }
      earliest.max(value)
    }
  }
  let metadata = (at + 604800000L).max(available + 7200000L)
  guard @values.epoch_milliseconds_timestamp(available) is Some(available_until) &&
    @values.epoch_milliseconds_timestamp(available + 3600000L)
    is Some(delete_by) &&
    @values.epoch_milliseconds_timestamp(metadata) is Some(metadata_delete_by) else {
    return None
  }
  Some({
    observed_at,
    retain_until,
    available_until,
    delete_by,
    metadata_delete_by,
  })
}

///|
pub fn ClientLocalNodePublicationClock::selection(
  self : Self,
) -> (String, String?) {
  (self.observed_at, self.retain_until)
}

///|
pub fn ClientLocalNodePublicationClock::bounds(
  self : Self,
) -> (String, String, String, String) {
  (
    self.available_until,
    self.delete_by,
    self.metadata_delete_by,
    self.metadata_delete_by,
  )
}

///|
/// Compare the selected clock to the existing admitted retention contract and
/// the dependencies already chosen for that original publication.
pub fn ClientLocalNodePublicationClock::matches_policy(
  self : Self,
  policy : @publication.PublicationContract,
  retention_contract_cid : String,
  metadata_policy_cid : String,
  clock_contract_cid : String,
  effective_data_policy_cid : String,
) -> Bool {
  @publication.result_retention_capture_bounds(
    policy, retention_contract_cid, metadata_policy_cid, clock_contract_cid, effective_data_policy_cid,
  ) ==
  Some(self.bounds())
}

///|
/// The existing named Result authority supplies a fresh sample for each read.
/// Holding the clock selection does not authorize a grant or a delivery.
struct ClientLocalNodeReadClock {
  authorized_at : String
  expires_at : String
}

///|
pub fn select_client_local_node_read_clock(
  authorized_at : String,
) -> ClientLocalNodeReadClock? {
  guard @values.timestamp_epoch_milliseconds(authorized_at) is Some(at) &&
    @values.epoch_milliseconds_timestamp(at + 3600000L) is Some(expires_at) else {
    return None
  }
  Some({ authorized_at, expires_at, })
}

///|
pub fn ClientLocalNodeReadClock::selection(self : Self) -> (String, String) {
  (self.authorized_at, self.expires_at)
}
