///|
/// Codec failure versus the original RowRun's custody, capacity or admission.
pub(all) enum LocalCsvWholeResponseIssue {
  Csv(LocalCsvPageIssue)
  Row(RowHostIssue)
}

///|
priv enum LocalCsvWholeResponsePhase {
  BeforeRead
  ReadingFile(RowPageCharge)
  Settling(RowPageCharge, Int64?)
  Sealed
}

///|
/// One file response for the existing cleanup-bound Whole read. The installed Project
/// owner supplies its exact selected table and declaration before opening the
/// original Root. This record grants no path, Source or file-read authority.
pub struct LocalCsvWholeResponse {
  priv borrow : RowRunResponseBorrow
  priv table : LocalCsvTable
  priv max_bytes : Int32
  priv max_rows : Int32
  priv max_page_bytes : Int32
  priv mut phase : LocalCsvWholeResponsePhase
}

///|
/// The caller starts the original RowRun with this table's paid transport
/// quote. Check its effective geometry before the one physical read.
pub fn prepare_local_csv_whole_response(
  borrow : RowRunResponseBorrow,
  declaration : RowDeclaration,
  table : LocalCsvTable,
  quote : LocalCsvPageTransport,
  max_page_bytes : Int32,
) -> Result[LocalCsvWholeResponse, LocalCsvWholeResponseIssue] {
  let (run, selected) = match row_run_response_original(borrow) {
    Ok(value) => value
    Err(issue) => return Err(Row(issue))
  }
  guard selected is InputResponse(acquisition) &&
    row_input_acquisition_target_resource(acquisition) == table.view.resource &&
    !row_input_acquisition_is_listing(acquisition) else {
    return Err(Row(ForeignDeclaration))
  }
  match check_row_input_acquisition_declaration(acquisition, declaration) {
    Ok(_) => ()
    Err(issue) => return Err(Row(issue))
  }
  guard run.attempt.state is Reading(read) &&
    run.physical is Some(physical) &&
    run.page_charge is None &&
    read.pages == 0L &&
    row_input_read_current(run, read) else {
    return Err(Row(InvalidState))
  }
  guard max_page_bytes > 0 &&
    quote.transfer_bytes > 0L &&
    quote.transfer_bytes <= 2147483647L &&
    quote.max_rows > 0L &&
    quote.max_rows <= 2147483647L &&
    quote.execution_bytes > 0L else {
    return Err(Csv(InvalidLocalCsvLimits))
  }
  guard physical.execution_scratch >= quote.execution_bytes &&
    max_page_bytes <= read.page_limits.max_bytes else {
    return Err(Row(Physical(InvalidLimits)))
  }
  Ok({
    borrow,
    table,
    max_bytes: quote.transfer_bytes.to_int(),
    max_rows: quote.max_rows.to_int(),
    max_page_bytes,
    phase: BeforeRead,
  })
}

///|
/// Mark the already funded physical attempt before opening the selected Root.
/// The existing RowRun page ticket excludes any other response or second read.
pub fn begin_local_csv_whole_response(
  response : LocalCsvWholeResponse,
) -> Result[Unit, LocalCsvWholeResponseIssue] {
  let (run, _) = match row_run_response_original(response.borrow) {
    Ok(value) => value
    Err(issue) => return Err(Row(issue))
  }
  guard response.phase is BeforeRead &&
    run.attempt.state is Reading(read) &&
    run.physical is Some(physical) &&
    read.pages == 0L &&
    run.page_charge is None &&
    row_input_read_current(run, read) else {
    return Err(Row(InvalidState))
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
      return Err(Row(Physical(issue)))
    }
    Ok(_) => ()
  }
  match begin_row_run_response_attempt(response.borrow) {
    Err(issue) => {
      abort_row_run(run)
      return Err(Row(issue))
    }
    Ok(_) => ()
  }
  guard row_run_response_charge_current(response.borrow, charge) else {
    abort_row_run(run)
    return Err(Row(InvalidState))
  }
  response.phase = ReadingFile(charge)
  Ok(())
}

///|
/// Abort an entered physical read. An authenticated prefix counts as actual
/// transfer; absent observation retains its full uncertain envelope. Neither
/// case yields a page, a new physical attempt or a cleanup acknowledgement.
pub fn fail_local_csv_whole_response(
  response : LocalCsvWholeResponse,
  observed_bytes : Int64?,
) -> Result[Unit, LocalCsvWholeResponseIssue] {
  let (run, _) = match row_run_response_original(response.borrow) {
    Ok(value) => value
    Err(issue) => return Err(Row(issue))
  }
  guard response.phase is ReadingFile(charge) &&
    row_run_response_charge_current(response.borrow, charge) &&
    valid_local_csv_observation(response, observed_bytes) else {
    return Err(Row(InvalidState))
  }
  match
    settle_local_csv_transfer(response, run, charge, observed_bytes, false) {
    Err(issue) => Err(issue)
    Ok(_) => {
      abort_row_run(run)
      Ok(())
    }
  }
}

///|
fn valid_local_csv_observation(
  response : LocalCsvWholeResponse,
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
fn settle_local_csv_transfer(
  response : LocalCsvWholeResponse,
  run : RowRun,
  charge : RowPageCharge,
  observed : Int64?,
  retiring : Bool,
) -> Result[Unit, LocalCsvWholeResponseIssue] {
  guard run.physical is Some(physical) &&
    run.page_charge is Some(held) &&
    physical_equal(held, charge) &&
    !charge.consumed else {
    return Err(Row(InvalidState))
  }
  response.phase = Settling(charge, observed)
  match
    @resources.settle_entered_transfer(
      physical.ledger,
      physical.reservation,
      response.max_bytes.to_int64(),
      observed,
    ) {
    Err(issue) => Err(Row(Physical(issue)))
    Ok(settled) => {
      if !settled && !retiring {
        return Err(Row(InvalidState))
      }
      response.phase = Sealed
      Ok(())
    }
  }
}

///|
/// Settle an abandoned response before retiring its original read. If a
/// response was observed, retain that same byte fact even after unwind.
pub fn retire_local_csv_whole_response(
  response : LocalCsvWholeResponse,
  observed_bytes : Int64?,
) -> Result[Unit, LocalCsvWholeResponseIssue] {
  let (charge, observed) = match response.phase {
    BeforeRead | Sealed => return Ok(())
    ReadingFile(charge) => {
      guard valid_local_csv_observation(response, observed_bytes) else {
        return Err(Row(InvalidState))
      }
      (charge, observed_bytes)
    }
    Settling(charge, original) => (charge, original)
  }
  let run = response.borrow.run
  match settle_local_csv_transfer(response, run, charge, observed, true) {
    Err(issue) => Err(issue)
    Ok(_) => {
      abort_row_run(run)
      Ok(())
    }
  }
}

///|
// The File reader's backing is a component of the SAME RowRun reservation.
// Increases and returns preserve the receiver's admitted rows and transfer
// ticket. The Ledger fences the owner at page/1,024-key boundaries.
fn resize_local_csv_workspace(
  run : RowRun,
  read : RowSourceRead,
  needed : Int64,
) -> Result[Unit, LocalCsvWholeResponseIssue] {
  guard run.physical is Some(physical) && row_input_read_current(run, read) else {
    return Err(Row(InvalidState))
  }
  let previous = physical.execution_scratch
  if previous == needed {
    return Ok(())
  }
  let (retained, execution) = match
    @resources.reservation_capacity_amounts(
      physical.ledger,
      physical.reservation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Row(Physical(issue)))
  }
  guard execution >= previous &&
    @execution.checked_preparation_add_product(execution - previous, needed, 1L)
    is Some(total) else {
    return Err(Row(Physical(InvalidLimits)))
  }
  let resized = if needed > previous {
    grow_row_run_memory(
      run,
      physical.ledger,
      physical.reservation,
      retained,
      total,
    )
  } else {
    @resources.reduce_execution_reservation(
      physical.ledger,
      physical.reservation,
      total,
    ).map_err(issue => Physical(issue))
  }
  match resized {
    Ok(_) => physical.execution_scratch = needed
    Err(issue) => return Err(Row(issue))
  }
  guard row_input_read_current(run, read) else { return Err(Row(InvalidState)) }
  Ok(())
}

///|
/// Charge the original raw body once, then consume that same ticket for the
/// checked Relation page. Failure seals this response, retaining RowRun and
/// physical cleanup on their original owners.
pub fn accept_local_csv_whole_response(
  response : LocalCsvWholeResponse,
  body : Bytes,
) -> Result[Int32, LocalCsvWholeResponseIssue] {
  let (run, _) = match row_run_response_original(response.borrow) {
    Ok(value) => value
    Err(issue) => return Err(Row(issue))
  }
  guard response.phase is ReadingFile(charge) &&
    row_run_response_charge_current(response.borrow, charge) &&
    run.attempt.state is Reading(read) &&
    read.pages == 0L &&
    row_input_read_current(run, read) else {
    return Err(Row(InvalidState))
  }
  let observed = body.length().to_int64()
  guard valid_local_csv_observation(response, Some(observed)) else {
    return Err(Csv(InvalidLocalCsvLimits))
  }
  match
    settle_local_csv_transfer(response, run, charge, Some(observed), false) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // Only the first logical page consumes the file's physical receipt.
  // Subsequent pages admit derived rows with zero additional transfer.
  guard row_run_response_charge_current(response.borrow, charge) &&
    row_input_read_current(run, read) else {
    return Err(Row(InvalidState))
  }
  charge.received_bytes = observed
  let table = response.table
  guard local_csv_page_workspace(
      table,
      response.max_page_bytes.to_int64(),
      response.max_rows.to_int64(),
    )
    is Some(page) &&
    @execution.checked_preparation_add_product(page, observed, 1L)
    is Some(parsing) else {
    abort_row_run(run)
    return Err(Row(Physical(InvalidLimits)))
  }
  // The physical read and its immutable copy constructor have returned.
  // Only the original raw Bytes still overlap the page workspace.
  match resize_local_csv_workspace(run, read, parsing) {
    Err(issue) => {
      abort_row_run(run)
      return Err(issue)
    }
    Ok(_) => ()
  }
  let per_row_nodes = table.column_names.length().to_int64() + 1L
  let rows_per_page = Int32::min(
    read.page_limits.max_rows,
    ((read.page_limits.max_nodes.to_int64() - 1L) / per_row_nodes).to_int(),
  )
  let first = Ref(Some(charge))
  let delivered = visit_local_csv_pages(
    body,
    table.column_names,
    table.integer_columns,
    table.keys,
    response.max_bytes,
    response.max_bytes,
    response.max_rows,
    response.max_page_bytes,
    rows_per_page,
    wire => {
      let ticket = match first.val {
        Some(original) => {
          first.val = None
          original
        }
        None =>
          match charge_row_run_page(run, b"") {
            Ok(ticket) => ticket
            Err(issue) => return Err(Row(issue))
          }
      }
      accept_charged_row_run_page(run, ticket, @utf8.encode(wire))
      .map(_ => ())
      .map_err(issue => Row(issue))
    },
    issue => Csv(issue),
    measure_keys=keys => {
      guard @execution.checked_preparation_add_product(parsing, keys, 1L)
        is Some(needed) else {
        return Err(Row(Physical(InvalidLimits)))
      }
      resize_local_csv_workspace(run, read, needed)
    },
  )
  match delivered {
    Err(issue) => {
      abort_row_run(run)
      Err(issue)
    }
    Ok(rows) =>
      // The page writer and file-wide key Map have returned. Keep the raw
      // body covered until its caller returns and retires response workspace.
      match resize_local_csv_workspace(run, read, observed) {
        Ok(_) => Ok(rows)
        Err(issue) => {
          abort_row_run(run)
          Err(issue)
        }
      }
  }
}
