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
/// The existing directory response workspace covers the original wire,
/// bounded conversion and the later evidence writer of that response.
pub fn row_listing_response_workspace(max_bytes : Int32) -> Int64 {
  4L * max_bytes.to_int64()
}

///|
/// Reuse the selected directory response's funded encoding workspace after
/// the transport closes. Report admission and final encoding use the same
/// byte ceiling. Remote observations keep their own protocol bounds.
pub fn bind_row_run_listing_evidence_response_capacity(
  run : RowRun,
) -> Result[Unit, RowHostIssue] {
  guard !run.closed &&
    run.physical is Some(physical) &&
    row_listing_encoding_reservation_live(physical) &&
    run.attempt.state is Reading(read) &&
    read.listing is Some(progress) &&
    progress.request_pending &&
    progress.received_bytes == 0L &&
    row_read_listing_reports(read) is Some(reports) &&
    reports.wire_bytes == 0 &&
    row_listing_response_workspace(read.page_limits.max_bytes) <=
    physical.execution_scratch else {
    return Err(Physical(InvalidCharge))
  }
  reports.wire_limit = read.page_limits.max_bytes
  Ok(())
}
