///|
/// Retire the unused admission buffer without completing a whole Source.
/// Only the original settled reader can supply the proof for its companion.
pub fn finish_ordered_row_query(
  run : RowRun,
  acquisition : RowInputAcquisition,
  companion : RowInputCompanion,
  validation : @planning.OrderedQueryValidation,
  run_wire : String,
  scope : String,
  capture : (() -> Bool) -> Result[
    (@query.CapturedInputSource, @execution.RowWireIdentity),
    @query.CapturedSourceIssue,
  ],
) -> Result[Unit, RowHostIssue] {
  guard physical_equal(run, companion.run) &&
    row_input_companion_current(companion) &&
    run.configuration is InputConfiguration(actual) &&
    physical_equal(actual, acquisition) &&
    run.attempt.authority is InputAuthority(authority) &&
    run.attempt.state is Reading(read) &&
    read.rows == 0L &&
    read.pages == 0L &&
    read.listing is None &&
    read.keyed is None &&
    run.page_charge is None &&
    row_provider_cleanup_bound(run) &&
    run.physical is Some(physical) &&
    physical.allocation is Unallocated &&
    cancel_row_source_read(read) else {
    return Err(InvalidState)
  }
  run.attempt.state = OrderedInput(read.input, None)
  let live = fn() {
    input_row_capture_live(run) &&
    run.attempt.state is OrderedInput(input, _) &&
    physical_equal(input, read.input) &&
    row_input_companion_current(companion)
  }
  guard live() &&
    row_input_capture_identity(acquisition) is Some(original) &&
    row_input_acquisition_request_wire(acquisition) is Ok(request) &&
    @sha.text_hex(request) is Ok(request_hash) &&
    @sha.text_hex(run_wire) is Ok(run_hash) else {
    return Err(InvalidState)
  }
  let (source, identity) = match capture(live) {
    Ok(pair) => pair
    Err(issue) => return Err(Consumer(issue))
  }
  guard @query.captured_source_matches_selected_acquisition(
      source,
      acquisition.preparation.original,
    ) &&
    @query.captured_source_statistics(source) is Some(stats) &&
    stats.rows <= acquisition.preparation.limits.max_rows &&
    @planning.seal_ordered_query_receipt(
      validation,
      original,
      "sha256:" + request_hash,
      "sha256:" + run_hash,
      scope,
      @planning.query_evidence_registration_name(authority.issuer.registration),
      @planning.query_evidence_attempt_number(authority.token),
      source,
      identity,
      acquisition.preparation.limits.wire,
      live,
    )
    is Some(receipt) &&
    live() &&
    row_input_initial_capacity(acquisition.preparation) is Some(initial) else {
    return Err(InvalidState)
  }
  match
    @resources.retain_allocation(
      physical.ledger,
      physical.reservation,
      @execution.execution_capacity_retained_bytes(initial),
    ) {
    Ok(holding) => physical.allocation = RowOwned(holding)
    Err(issue) => return Err(Physical(issue))
  }
  run.attempt.state = OrderedInput(read.input, Some((source, receipt, scope)))
  Ok(())
}

///|
/// Compare the sealed receipt of the original acquisition attempt with its
/// planned Take. Live custody of the capture is checked by the receiver.
pub fn row_ordered_capture_matches_take(
  capture : RowSourceCapture,
  take : @planning.CheckedOrderedSourceTake,
) -> Bool {
  capture.observation is OrderedObservation(original, receipt, _) &&
  capture.run.attempt.authority is InputAuthority(authority) &&
  physical_equal(original, authority) &&
  capture.run.attempt.state is OrderedInput(_, None) &&
  receipt.validation.count == take.count &&
  receipt.validation.offset == take.offset
}
