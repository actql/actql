///|
/// Debit the already reserved provider attempt before physical I/O, including
/// operations which receive zero bytes. This neither dispatches nor authorizes
/// transport. The same reservation's existing latch makes repetition idempotent.
pub fn begin_row_run_response_attempt(
  value : RowRunResponseBorrow,
) -> Result[Unit, RowHostIssue] {
  match check_row_run_response_borrow_current(value) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match begin_row_run_physical_attempt(value.run) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // The original Resource current callback may synchronously revoke this
  // response owner. Keep the debit, but never allow I/O under a stale borrow.
  check_row_run_response_borrow_current(value)
}

///|
/// Account entry to a physical read before a response or byte count exists.
/// All pages share the reservation's existing one-shot debit.
pub fn begin_row_run_physical_attempt(
  run : RowRun,
) -> Result[Unit, RowHostIssue] {
  guard !run.closed &&
    run.attempt.state is Reading(_) &&
    run.physical is Some(physical) else {
    return Err(InvalidState)
  }
  if !row_provider_cleanup_bound(run) {
    return Err(Evidence(UnverifiedTransport))
  }
  match
    @resources.consume_reserved_attempt(physical.ledger, physical.reservation) {
    Err(issue) => return Err(Physical(issue))
    Ok(_) => ()
  }
  guard !run.closed && run.attempt.state is Reading(_) else {
    return Err(InvalidState)
  }
  Ok(())
}

///|
/// Append actual received bytes to one outstanding original page ticket.
/// The trusted response owner retains the ordered body and its transport
/// correspondence; this accounting port grants neither permission nor data
/// admission. The final original ticket still has to match the whole document.
pub fn extend_row_run_page_charge(
  run : RowRun,
  charge : RowPageCharge,
  body : Bytes,
) -> Result[Unit, RowHostIssue] {
  extend_row_run_page_charge_bytes(run, charge, body.length().to_int64())
}

///|
fn extend_row_run_page_charge_bytes(
  run : RowRun,
  charge : RowPageCharge,
  bytes : Int64,
) -> Result[Unit, RowHostIssue] {
  guard !run.closed &&
    run.attempt.state is Reading(read) &&
    run.physical is Some(physical) else {
    return Err(InvalidState)
  }
  if !row_provider_cleanup_bound(run) {
    return Err(Evidence(UnverifiedTransport))
  }
  if !physical_equal(charge.owner, run.attempt) {
    abort_row_run(run)
    return Err(Physical(ForeignOwner))
  }
  guard !charge.consumed &&
    run.page_charge is Some(expected) &&
    physical_equal(expected, charge) else {
    abort_row_run(run)
    return Err(Physical(InvalidCharge))
  }
  match
    @resources.charge_transfer(
      physical.ledger,
      physical.reservation,
      bytes,
      grow=row_run_measures_document_transfer(run),
    ) {
    Ok(_) => ()
    Err(issue) => {
      abort_row_run(run)
      return Err(Physical(issue))
    }
  }
  // Currentness can synchronously abort/close the run and consume this ticket.
  // The successful physical debit stays spent, but no stale ticket is renewed.
  guard !run.closed &&
    run.attempt.state is Reading(current) &&
    physical_equal(current, read) &&
    !charge.consumed &&
    run.page_charge is Some(expected) &&
    physical_equal(expected, charge) else {
    return Err(InvalidState)
  }
  // Both operands are nonnegative and bounded by the signed Int page limit.
  // Test subtraction before addition; oversized actual input remains spent.
  if charge.received_bytes > read.page_limits.max_bytes.to_int64() ||
    bytes > read.page_limits.max_bytes.to_int64() - charge.received_bytes {
    abort_row_run(run)
    return Err(Source(InvalidPage))
  }
  charge.received_bytes += bytes
  Ok(())
}

///|
pub(all) enum RowSourceStreamIssue {
  Owner(RowHostIssue)
  MinimumUnavailable
  BoundUnavailable
  ActualLimitReached
}

///|
/// Back one progress byte before the existing physical send fence. The
/// response body ceiling remains a bound, not a transfer reservation.
pub fn begin_row_run_streamed_transfer(
  borrow : RowRunResponseBorrow,
  total_limit : Int64,
  capacity? : (Int64, Int32, Int32) -> @execution.ExecutionCapacity?,
) -> Result[Unit, RowSourceStreamIssue] {
  match check_row_run_response_borrow_current(borrow) {
    Err(issue) => return Err(Owner(issue))
    Ok(_) => ()
  }
  if borrow.streamed_transfer is Some((charge, original)) {
    guard total_limit == original &&
      row_run_response_charge_current(borrow, charge) else {
      return Err(BoundUnavailable)
    }
    return Ok(())
  }
  guard total_limit > 0L && borrow.cleanup_state is Bound else {
    return Err(BoundUnavailable)
  }
  if borrow.streamed_bytes >= total_limit {
    return Err(ActualLimitReached)
  }
  if capacity is Some(quote) {
    guard quote(
        borrow.streamed_bytes,
        borrow.streamed_responses,
        borrow.streamed_peak_body,
      )
      is Some(required) else {
      return Err(BoundUnavailable)
    }
    match grow_row_run_response_construction_capacity(borrow, required) {
      Err(Physical(RetentionLimit | ExecutionLimit)) =>
        return Err(MinimumUnavailable)
      Err(issue) => return Err(Owner(issue))
      Ok(_) => borrow.streamed_capacity = Some(quote)
    }
  }
  match ensure_row_run_response_transfer_capacity(borrow, 1L) {
    Err(Physical(TransferLimit)) => return Err(MinimumUnavailable)
    Err(issue) => return Err(Owner(issue))
    Ok(_) => ()
  }
  match begin_row_run_response_attempt(borrow) {
    Err(issue) => return Err(Owner(issue))
    Ok(_) => ()
  }
  let charge = match charge_row_run_page(borrow.run, b"") {
    Ok(charge) => charge
    Err(issue) => return Err(Owner(issue))
  }
  borrow.streamed_transfer = Some((charge, total_limit))
  Ok(())
}

///|
/// Allocate and debit only the actual physical chunk. Debit survives a
/// later response, decoder, currentness or cancellation refusal.
pub fn observe_row_run_streamed_transfer(
  borrow : RowRunResponseBorrow,
  bytes : Int64,
) -> Result[Unit, RowSourceStreamIssue] {
  guard bytes > 0L &&
    borrow.streamed_transfer is Some((charge, total_limit)) &&
    row_run_response_charge_current(borrow, charge) &&
    borrow.run.physical is Some(physical) else {
    return Err(BoundUnavailable)
  }
  borrow.cleanup_state = GrowingWorkspace
  let reserved = @resources.ensure_transfer_reservation_capacity(
    physical.ledger,
    physical.reservation,
    bytes,
  )
  borrow.cleanup_state = Bound
  match reserved {
    Err(TransferLimit) => return Err(ActualLimitReached)
    Err(issue) => return Err(Owner(Physical(issue)))
    Ok(_) => ()
  }
  guard row_run_response_charge_current(borrow, charge) else {
    return Err(Owner(InvalidState))
  }
  match extend_row_run_page_charge_bytes(borrow.run, charge, bytes) {
    Err(Source(InvalidPage)) => return Err(ActualLimitReached)
    Err(issue) => return Err(Owner(issue))
    Ok(_) => ()
  }
  if bytes > total_limit - borrow.streamed_bytes {
    return Err(ActualLimitReached)
  }
  let body = charge.received_bytes.to_int()
  let peak = borrow.streamed_peak_body.max(body)
  if borrow.streamed_capacity is Some(quote) {
    guard quote(borrow.streamed_bytes + bytes, borrow.streamed_responses, peak)
      is Some(required) else {
      return Err(BoundUnavailable)
    }
    match grow_row_run_response_capacity(borrow, required) {
      Err(Physical(RetentionLimit | ExecutionLimit)) =>
        return Err(MinimumUnavailable)
      Err(issue) => return Err(Owner(issue))
      Ok(_) => ()
    }
  }
  borrow.streamed_bytes += bytes
  borrow.streamed_peak_body = peak
  Ok(())
}

///|
pub fn seal_row_run_streamed_transfer(
  borrow : RowRunResponseBorrow,
  original_bytes : Int64,
) -> Result[RowPageCharge, RowSourceStreamIssue] {
  guard borrow.streamed_transfer is Some((charge, _)) &&
    row_run_response_charge_current(borrow, charge) &&
    charge.received_bytes == original_bytes else {
    return Err(BoundUnavailable)
  }
  borrow.streamed_transfer = None
  borrow.streamed_responses += 1
  Ok(charge)
}
