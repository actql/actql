///|
const FILE_LISTING_REPORT_WIRE_BYTES : Int = 16384

///|
const FILE_LISTING_REPORT_NODES : Int = 256

///|
const FILE_LISTING_REPORT_DEPTH : Int = 16

///|
const FILE_LISTING_REPORT_PAGE_IDENTITY_BYTES : Int = 92

///|
const FILE_LISTING_REPORT_PAGE_FIXED_NODES : Int = 9

///|
const FILE_LISTING_REPORT_ROW_NODES : Int = 6

///|
/// Seal a contiguous range of original report rows under the same document
/// bounds as Source Evidence. The page retains the original occurrence
/// ordinals, including repetitions of a Resource. It supplies no custody,
/// currentness, resource budget, or permission to reacquire a Source.
pub fn seal_completed_file_listing_report_page(
  fields : CompletedSourceObservationBody,
  page_ordinal : Int,
  first_row : Int,
  end_row : Int,
  rows : Array[CompletedFileListingReportRow],
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  if fields.input.name != "source_input_logical" ||
    contract_string_from_value(fields.input.value, "completeness") !=
    Some("complete") ||
    contract_string_from_value(fields.input.value, "source_contract_cid") !=
    Some(fields.source_contract_cid) {
    return Err(RunEvidenceReferenceMismatch("source_input"))
  }
  if page_ordinal < 0 ||
    first_row < 0 ||
    end_row <= first_row ||
    end_row > rows.length() {
    return Err(RunEvidenceReferenceMismatch("file_listing_report_page.rows"))
  }
  // Even the minimum row geometry needs one object and five scalars.
  // Nine nodes are occupied by the root, its members, and final identity.
  if end_row - first_row >
    (FILE_LISTING_REPORT_NODES - FILE_LISTING_REPORT_PAGE_FIXED_NODES) /
    FILE_LISTING_REPORT_ROW_NODES {
    return Err(RunEvidenceEncoding)
  }
  for index in first_row..<end_row {
    match validate_completed_file_listing_row(rows[index], index) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  seal_file_listing_report_page_bounded(
    fields,
    page_ordinal,
    first_row,
    end_row,
    rows,
    FILE_LISTING_REPORT_WIRE_BYTES,
    FILE_LISTING_REPORT_NODES,
    FILE_LISTING_REPORT_DEPTH,
  )
}

///|
fn seal_file_listing_report_page_bounded(
  fields : CompletedSourceObservationBody,
  page_ordinal : Int,
  first_row : Int,
  end_row : Int,
  rows : Array[CompletedFileListingReportRow],
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  let body = try {
    let writer = @encode.writer(
      bytes - FILE_LISTING_REPORT_PAGE_IDENTITY_BYTES,
      nodes - 1,
      depth,
    )
    emit_file_listing_report_page(
      fields, page_ordinal, first_row, end_row, rows, writer,
    )
    @encode.finish(writer)
  } catch {
    _ => return Err(RunEvidenceEncoding)
  }
  seal_run_evidence_value("file_listing_report_page", body, bytes, nodes, depth)
}

///|
fn emit_file_listing_report_page(
  fields : CompletedSourceObservationBody,
  page_ordinal : Int,
  first_row : Int,
  end_row : Int,
  rows : Array[CompletedFileListingReportRow],
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-file-listing-report-page/0.1")
  @encode.key(writer, "input_logical_cid")
  @encode.string_value(writer, fields.input.identity)
  @encode.key(writer, "authority_scope_cid")
  @encode.string_value(writer, fields.authority_scope_cid)
  @encode.key(writer, "snapshot_ref")
  @encode.string_value(writer, fields.snapshot_ref)
  @encode.key(writer, "page_ordinal")
  @encode.number_value(writer, page_ordinal.to_double())
  @encode.key(writer, "first_row_ordinal")
  @encode.number_value(writer, first_row.to_double())
  @encode.key(writer, "rows")
  @encode.begin_array(writer)
  for index in first_row..<end_row {
    emit_completed_file_listing_row(writer, rows[index])
  }
  @encode.end_array(writer)
  @encode.end_object(writer)
}
