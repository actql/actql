///|
pub(all) enum FileListingReportPageConstruction {
  MeasureReportPage
  MaterializeReportPage(Int, Int, Int)
}

///|
pub(all) enum FileListingReportPageIssue[E] {
  ReportPageFunding(E)
  ReportPageEvidence(RunEvidenceValueIssue)
}

///|
/// Issue the longest nonempty consecutive prefix that fits the existing
/// complete page bounds. The caller funds the bounded measuring frame, then
/// the exact materialization before it begins. A capacity refusal never
/// selects a smaller page. No provider page or earlier report is replaced.
pub fn[E] issue_next_completed_file_listing_report_page(
  fields : CompletedSourceObservationBody,
  page_ordinal : Int,
  first_row : Int,
  rows : Array[CompletedFileListingReportRow],
  fund : (FileListingReportPageConstruction, FileListingReportPageInventory) -> Result[
    Unit,
    E,
  ],
) -> Result[(Int, RunEvidenceValue), FileListingReportPageIssue[E]] {
  if page_ordinal < 0 || first_row < 0 || first_row >= rows.length() {
    return Err(
      ReportPageEvidence(
        RunEvidenceReferenceMismatch("file_listing_report_page.rows"),
      ),
    )
  }
  if fields.input.name != "source_input_logical" ||
    contract_string_from_value(fields.input.value, "completeness") !=
    Some("complete") ||
    contract_string_from_value(fields.input.value, "source_contract_cid") !=
    Some(fields.source_contract_cid) {
    return Err(ReportPageEvidence(RunEvidenceReferenceMismatch("source_input")))
  }
  match fund_file_listing_report_page(MeasureReportPage, fund) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (end_row, bytes, nodes, depth) = match
    measure_file_listing_report_prefix(fields, page_ordinal, first_row, rows) {
    Ok(value) => value
    Err(issue) => return Err(ReportPageEvidence(issue))
  }
  match
    fund_file_listing_report_page(
      MaterializeReportPage(bytes, nodes, depth),
      fund,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  seal_file_listing_report_page_bounded(
    fields, page_ordinal, first_row, end_row, rows, bytes, nodes, depth,
  )
  .map(page => (end_row, page))
  .map_err(issue => ReportPageEvidence(issue))
}

///|
fn[E] fund_file_listing_report_page(
  phase : FileListingReportPageConstruction,
  fund : (FileListingReportPageConstruction, FileListingReportPageInventory) -> Result[
    Unit,
    E,
  ],
) -> Result[Unit, FileListingReportPageIssue[E]] {
  guard file_listing_report_page_construction_inventory(phase)
    is Some(inventory) else {
    return Err(ReportPageEvidence(RunEvidenceEncoding))
  }
  fund(phase, inventory).map_err(issue => ReportPageFunding(issue))
}

///|
fn measure_file_listing_report_prefix(
  fields : CompletedSourceObservationBody,
  page_ordinal : Int,
  first_row : Int,
  rows : Array[CompletedFileListingReportRow],
) -> Result[(Int, Int, Int, Int), RunEvidenceValueIssue] {
  let (header_bytes, header_nodes, depth) = try {
    let writer = @encode.measuring_writer(
      FILE_LISTING_REPORT_WIRE_BYTES,
      FILE_LISTING_REPORT_NODES,
      FILE_LISTING_REPORT_DEPTH,
    )
    emit_file_listing_report_page(
      fields, page_ordinal, first_row, first_row, rows, writer,
    )
    @encode.finish_measurement_usage(writer)
  } catch {
    _ => return Err(RunEvidenceEncoding)
  }
  let mut bytes = header_bytes + FILE_LISTING_REPORT_PAGE_IDENTITY_BYTES
  let mut nodes = header_nodes + 1
  let mut page_depth = depth
  let mut end_row = first_row
  while end_row < rows.length() &&
        nodes <= FILE_LISTING_REPORT_NODES - FILE_LISTING_REPORT_ROW_NODES {
    let row = rows[end_row]
    match validate_completed_file_listing_row(row, end_row) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    let (row_bytes, row_nodes, row_depth) = try {
      let writer = @encode.measuring_writer(
        FILE_LISTING_REPORT_WIRE_BYTES,
        FILE_LISTING_REPORT_ROW_NODES,
        FILE_LISTING_REPORT_DEPTH,
      )
      emit_completed_file_listing_row(writer, row)
      @encode.finish_measurement_usage(writer)
    } catch {
      _ => return Err(RunEvidenceEncoding)
    }
    let delimiter = if end_row == first_row { 0 } else { 1 }
    if row_bytes + delimiter > FILE_LISTING_REPORT_WIRE_BYTES - bytes {
      break
    }
    bytes += row_bytes + delimiter
    nodes += row_nodes
    page_depth = Int::max(page_depth, 2 + row_depth)
    end_row += 1
  }
  if end_row == first_row {
    return Err(RunEvidenceEncoding)
  }
  Ok((end_row, bytes, nodes, page_depth))
}
