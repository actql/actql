///|
// Necessary live-custody facts of the same Row physical Owner, not a new
// capacity grant, caller Bool, upper-bound proof or Source authorization.
// No token leaves this package. Its listing reservation is issued before
// allocation and only this Owner may settle it after actual retirement.
// A future funded receiver handoff must be checked here explicitly; a closed
// or pending source token cannot silently borrow the old execution allowance.
fn row_listing_encoding_reservation_live(physical : RowPhysical) -> Bool {
  @resources.reservation_open(physical.reservation) &&
  !@resources.reservation_pending(physical.reservation)
}

///|
const ROW_LISTING_RESPONSE_WORKSPACE_FACTOR : Int64 = 4L

///|
/// The existing directory response workspace covers the original wire,
/// bounded conversion and the later evidence writer of that response.
pub fn row_listing_response_workspace(max_bytes : Int32) -> Int64 {
  ROW_LISTING_RESPONSE_WORKSPACE_FACTOR * max_bytes.to_int64()
}

///|
// Establish the report writer's ceiling on the first request of this read.
// The listing byte bound supplies the admitted extent. Only the original
// live response workspace may fund any increase over the default ceiling.
fn select_row_listing_evidence_capacity(
  run : RowRun,
  read : RowSourceRead,
) -> Result[Unit, RowHostIssue] {
  guard read.listing is Some(progress) &&
    progress.attempts == 1L &&
    row_read_listing_reports(read) is Some(reports) else {
    return Ok(())
  }
  guard run.physical is Some(physical) &&
    row_listing_encoding_reservation_live(physical) &&
    progress.request_pending &&
    progress.received_bytes == 0L &&
    reports.wire_bytes == 0 else {
    return Err(Physical(InvalidCharge))
  }
  row_listing_maximum(progress, ListingBytes)
  .map_err(issue => Source(issue))
  .map(admitted => {
    let affordable = physical.execution_scratch /
      ROW_LISTING_RESPONSE_WORKSPACE_FACTOR
    reports.wire_limit = Int32::max(
      reports.wire_limit,
      admitted.min(affordable).min(2147483647L).to_int(),
    )
  })
}
