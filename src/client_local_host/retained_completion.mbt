///|
priv enum ClientRetainedRowsIssue {
  CustodyUnavailable
  Content(@execution.RetainedContentReadIssue)
  Readmission(@execution.TrustedOutputIssue)
  Import(@execution.CompletedImportIssue)
}

///|
/// Source and Model callers authenticate their own occurrence and reserve
/// the receiving capacity before lending a snapshot. The original receipt
/// binds the admitted cells to this occurrence through revocation and close.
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
      preparation,
      descriptor,
      max_rows,
      values,
      wire,
      1000000,
      retain_rows=true,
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
      Err(issue) => return Err(Content(issue))
    }
  }
  let receipt = match @execution.finish_retained_content_read(reader) {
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
        if @execution.retained_output_matches_receipt(material, proof) {
          Some(material)
        } else {
          None
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Readmission(issue))
  }
  let output = match
    @execution.readmit_trusted_retained_output(port, receipt, content=reader) {
    Ok(value) => value
    Err(issue) => return Err(Readmission(issue))
  }
  if report_work is Some(report) {
    report(@execution.retained_content_read_cumulative_work(reader))
  }
  if !@execution.completed_output_available(output) {
    return Err(Import(@execution.Unavailable))
  }
  Ok((output, live))
}
