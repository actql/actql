///|
priv enum ClientRetainedRowsIssue {
  CustodyUnavailable
  Content(@execution.RetainedContentReadIssue)
  Readmission(@execution.TrustedOutputIssue)
  ImportCustodyLost
  Import(@execution.CompletedImportIssue)
}

///|
/// Source and Model callers authenticate their own occurrence and reserve
/// the receiving capacity before lending a snapshot. One live receipt ties
/// both passes to that occurrence and revokes the converted output on close.
fn readmit_client_retained_rows(
  preparation : @execution.CompletionPreparation,
  descriptor : @execution.RetainedCompletionDescriptor,
  facts : @execution.RetainedReadmissionFacts,
  rows : Array[String],
  values : @execution.ValueLimits,
  wire : @execution.RowWireLimits,
  decode : @execution.RetainedRowDecodeLimits,
  custody_available : () -> Bool,
  reference_issuer? : @admitted.ReferenceIssuer,
  report_work? : (Int64) -> Unit,
) -> Result[(@execution.CompletedOutput, Ref[Bool]), ClientRetainedRowsIssue] {
  let max_rows = @execution.retained_readmission_rows(facts)
  let reader = match
    @execution.prepare_retained_content_read(
      preparation, descriptor, max_rows, values, wire, 1000000,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Content(issue))
  }
  for row in rows {
    if !custody_available() {
      @execution.cancel_retained_content_read(reader) |> ignore
      return Err(CustodyUnavailable)
    }
    let appended = @execution.append_retained_content_read(
      reader,
      row,
      decode,
      reference_issuer?,
    )
    if report_work is Some(report) {
      report(@execution.retained_content_read_cumulative_work(reader))
    }
    match appended {
      Ok(_) => ()
      Err(issue) => {
        @execution.cancel_retained_content_read(reader) |> ignore
        return Err(Content(issue))
      }
    }
  }
  let finished = @execution.finish_retained_content_read(reader)
  let read_work = @execution.retained_content_read_cumulative_work(reader)
  if report_work is Some(report) {
    report(read_work)
  }
  let receipt = match finished {
    Ok(value) => value
    Err(issue) => return Err(Content(issue))
  }
  let live = Ref(true)
  let available = fn() { live.val && custody_available() }
  let held = @execution.retain_admitted_output_stream(receipt, (), available)
  let material = @execution.retained_output_material(held)
  let port = match
    @execution.prepare_trusted_retained_readmission(
      preparation,
      descriptor,
      facts,
      fn(proof : @execution.AdmittedOutputStreamReceipt) {
        if available() &&
          physical_equal(proof, receipt) &&
          @execution.retained_output_matches_receipt(material, proof) {
          Some(material)
        } else {
          None
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Readmission(issue))
  }
  let restored = match
    @execution.readmit_trusted_retained_output(port, receipt) {
    Ok(value) => value
    Err(issue) => return Err(Readmission(issue))
  }
  // Convert the very same occurrence for Local consumers requiring cells.
  let importing = match
    @execution.prepare_completed_output_import(
      restored, max_rows, values, wire, 1000000,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Import(issue))
  }
  for row in rows {
    // The importer checks the live receipt before decoding each row and
    // cancels on loss. Keep the refusal distinct from a malformed row.
    let appended = @execution.append_completed_output_import_wire(
      importing,
      row,
      decode,
      reference_issuer?,
    )
    if report_work is Some(report) {
      report(
        read_work +
        @execution.completed_output_import_cumulative_work(importing),
      )
    }
    match appended {
      Ok(_) => ()
      Err(@execution.Unavailable) => return Err(ImportCustodyLost)
      Err(issue) => {
        @execution.cancel_completed_output_import(importing) |> ignore
        return Err(Import(issue))
      }
    }
  }
  let finished = @execution.finish_completed_output_import(importing)
  if report_work is Some(report) {
    report(
      read_work + @execution.completed_output_import_cumulative_work(importing),
    )
  }
  let output = match finished {
    Ok(value) => value
    Err(issue) => return Err(Import(issue))
  }
  Ok((output, live))
}
