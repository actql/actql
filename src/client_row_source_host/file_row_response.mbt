///|
/// The one original response of an installed file read. Its physical bytes
/// settle before a format decoder may consume the original RowRun ticket.
pub struct FileRowResponse {
  priv borrow : RowRunResponseBorrow
  priv max_bytes : Int32
  priv mut phase : FileRowResponsePhase
}

///|
pub fn new_file_row_response(
  borrow : RowRunResponseBorrow,
  max_bytes : Int32,
) -> FileRowResponse {
  { borrow, max_bytes, phase: BeforeRead, }
}

///|
priv enum FileRowResponsePhase {
  BeforeRead
  ReadingFile(RowPageCharge)
  Settling(RowPageCharge, Int64?)
  Sealed
}

///|
/// Mark the funded physical attempt before opening the selected file Reader.
/// The existing RowRun page ticket excludes any other response or second read.
pub fn begin_file_row_response(
  response : FileRowResponse,
) -> Result[Unit, RowHostIssue] {
  let (run, _) = match row_run_response_original(response.borrow) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard response.phase is BeforeRead &&
    run.attempt.state is Reading(read) &&
    run.physical is Some(physical) &&
    read.pages == 0L &&
    run.page_charge is None &&
    row_input_read_current(run, read) else {
    return Err(InvalidState)
  }
  // Retain before the Ledger's current callback. A duplicate response cannot
  // enter while this same owner's debit is in progress or has failed.
  response.phase = Sealed
  let charge = { owner: run.attempt, received_bytes: 0L, consumed: false, }
  run.page_charge = Some(charge)
  match
    @resources.require_intact_transfer_reservation(
      physical.ledger,
      physical.reservation,
      response.max_bytes.to_int64(),
    ) {
    Err(issue) => {
      abort_row_run(run)
      return Err(Physical(issue))
    }
    Ok(_) => ()
  }
  match begin_row_run_response_attempt(response.borrow) {
    Err(issue) => {
      abort_row_run(run)
      return Err(issue)
    }
    Ok(_) => ()
  }
  guard row_run_response_charge_current(response.borrow, charge) else {
    abort_row_run(run)
    return Err(InvalidState)
  }
  response.phase = ReadingFile(charge)
  Ok(())
}

///|
/// Abort an entered physical read. An authenticated prefix counts as actual
/// transfer; absent observation retains its full uncertain envelope. Neither
/// case yields a page, a new physical attempt or a cleanup acknowledgement.
pub fn fail_file_row_response(
  response : FileRowResponse,
  observed_bytes : Int64?,
) -> Result[Unit, RowHostIssue] {
  let (run, _) = match row_run_response_original(response.borrow) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard response.phase is ReadingFile(charge) &&
    row_run_response_charge_current(response.borrow, charge) &&
    valid_file_row_observation(response, observed_bytes) else {
    return Err(InvalidState)
  }
  match settle_file_row_transfer(response, run, charge, observed_bytes, false) {
    Err(issue) => Err(issue)
    Ok(_) => {
      abort_row_run(run)
      Ok(())
    }
  }
}

///|
fn valid_file_row_observation(
  response : FileRowResponse,
  observed : Int64?,
) -> Bool {
  match observed {
    None => true
    Some(bytes) => bytes >= 0L && bytes <= response.max_bytes.to_int64()
  }
}

///|
// Settle the one actual transfer before decoding. The observation remains
// on this response if the original Ledger refuses or the host call unwinds.
fn settle_file_row_transfer(
  response : FileRowResponse,
  run : RowRun,
  charge : RowPageCharge,
  observed : Int64?,
  retiring : Bool,
) -> Result[Unit, RowHostIssue] {
  guard run.physical is Some(physical) &&
    run.page_charge is Some(held) &&
    physical_equal(held, charge) &&
    !charge.consumed else {
    return Err(InvalidState)
  }
  response.phase = Settling(charge, observed)
  match
    @resources.settle_entered_transfer(
      physical.ledger,
      physical.reservation,
      response.max_bytes.to_int64(),
      observed,
    ) {
    Err(issue) => Err(Physical(issue))
    Ok(settled) => {
      if !settled && !retiring {
        return Err(InvalidState)
      }
      response.phase = Sealed
      Ok(())
    }
  }
}

///|
/// Settle an abandoned response before retiring its original read. If a
/// response was observed, retain that same byte fact even after unwind.
pub fn retire_file_row_response(
  response : FileRowResponse,
  observed_bytes : Int64?,
) -> Result[Unit, RowHostIssue] {
  let (charge, observed) = match response.phase {
    BeforeRead | Sealed => return Ok(())
    ReadingFile(charge) => {
      guard valid_file_row_observation(response, observed_bytes) else {
        return Err(InvalidState)
      }
      (charge, observed_bytes)
    }
    Settling(charge, original) => (charge, original)
  }
  let run = response.borrow.run
  match settle_file_row_transfer(response, run, charge, observed, true) {
    Err(issue) => Err(issue)
    Ok(_) => {
      abort_row_run(run)
      Ok(())
    }
  }
}

///|
/// Return the original charge for the complete file. The decoder must
/// consume this ticket when admitting its first rows.
pub fn accept_file_row_response(
  response : FileRowResponse,
  body : Bytes,
) -> Result[RowPageCharge, RowHostIssue] {
  let (run, _) = match row_run_response_original(response.borrow) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let observed = body.length().to_int64()
  guard response.phase is ReadingFile(charge) &&
    row_run_response_charge_current(response.borrow, charge) &&
    run.attempt.state is Reading(read) &&
    read.pages == 0L &&
    row_input_read_current(run, read) &&
    valid_file_row_observation(response, Some(observed)) else {
    return Err(InvalidState)
  }
  settle_file_row_transfer(response, run, charge, Some(observed), false).bind(_ => {
    guard row_run_response_charge_current(response.borrow, charge) &&
      row_input_read_current(run, read) else {
      return Err(InvalidState)
    }
    charge.received_bytes = observed
    Ok(charge)
  })
}
