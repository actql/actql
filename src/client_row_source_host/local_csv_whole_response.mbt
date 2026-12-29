///|
/// Codec failure versus the original RowRun's custody, capacity or admission.
pub(all) enum LocalCsvWholeResponseIssue {
  Csv(LocalCsvPageIssue)
  Row(RowHostIssue)
}

///|
/// One whole file response for the existing cleanup-bound RowRun. The installed Project
/// owner supplies its exact selected table and declaration before opening the
/// original Root. This record grants no path, Source or file-read authority.
pub struct LocalCsvWholeResponse {
  priv borrow : RowRunResponseBorrow
  priv table : LocalCsvTable
  priv max_bytes : Int32
  priv max_rows : Int32
  priv max_page_bytes : Int32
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
  let checked = match selected {
    InputResponse(acquisition) if row_input_acquisition_target_resource(
        acquisition,
      ) ==
      table.view.resource &&
      !row_input_acquisition_is_listing(acquisition) =>
      check_row_input_acquisition_declaration(acquisition, declaration)
    QueryResponse(acquisition) if row_query_acquisition_target_resource(
        acquisition,
      ) ==
      table.view.resource &&
      !row_acquisition_is_listing(acquisition) =>
      check_row_acquisition_original(
        acquisition,
        declaration,
        row_acquisition_requirement(acquisition),
      )
    _ => Err(ForeignDeclaration)
  }
  match checked {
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
  })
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
    grow_row_run_memory(physical.ledger, physical.reservation, retained, total)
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
/// Decode the authorized file under the original transfer ticket.
pub fn admit_charged_local_csv_rows(
  response : LocalCsvWholeResponse,
  charge : RowPageCharge,
  body : Bytes,
) -> Result[Int32, LocalCsvWholeResponseIssue] {
  let (run, _) = match row_run_response_original(response.borrow) {
    Ok(value) => value
    Err(issue) => return Err(Row(issue))
  }
  let observed = body.length().to_int64()
  guard run.attempt.state is Reading(read) &&
    row_run_response_charge_current(response.borrow, charge) &&
    charge.received_bytes == observed &&
    !charge.consumed else {
    return Err(Row(InvalidState))
  }
  if observed > response.max_bytes.to_int64() {
    return Err(Csv(InvalidLocalCsvLimits))
  }
  // Subsequent pages admit derived rows with zero additional transfer.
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
  let delivered = visit_local_csv_records(
    body,
    table.column_names,
    table.integer_columns,
    table.keys,
    response.max_bytes,
    response.max_bytes,
    response.max_rows,
    response.max_page_bytes,
    rows_per_page,
    (header, records, page_bytes, widest) => {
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
      accept_charged_record_page(run, ticket, 0, (owner, funded, transient) => {
        accept_text_records(
          run, owner, header, records, page_bytes, widest, funded, transient,
        )
      })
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
      // The staged records and file-wide key Map have returned. Keep the raw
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
