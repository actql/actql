///|
fn sdk_run_state_update_construction_capacity() -> (Int64, Int64)? {
  @host.client_saved_run_state_update_construction_capacity()
}

///|
fn reconcile_sdk_run_state_update_capacity(
  value : Instance,
  output : StoredPublicationCommitExport,
  prior_bytes : Int32,
  update : @host.ClientSavedRunStateUpdate,
) -> Result[Unit, Int32] {
  guard output.sdk_run_state_update_capacity is Some(capacity) else {
    return Err(-4)
  }
  let (key, prior, revision, body) = @host.client_saved_run_state_update_row(
    update,
  )
  // The retained case returns the exact original Bytes for both fields. A
  // replacement has independent wire backing even for an equal-length row.
  let new_bytes = if revision == prior { 0 } else { body.length() }
  let state = @host.client_saved_run_state_update_candidate_wire(update)
  guard @host.client_saved_run_state_update_retention(
      prior_bytes.to_int64(),
      new_bytes.to_int64(),
      key.length().to_int64(),
      state.length().to_int64(),
    )
    is Some(retained) else {
    return Err(-4)
  }
  @resources.shrink_capacity_reservation(
    value.root,
    capacity,
    retained,
    retained,
  ).map_err(_ => -4)
}
