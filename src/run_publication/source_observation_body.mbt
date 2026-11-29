///|
/// Codec inputs from an existing completed acquisition owner. These fields
/// are not custody, current read authority, or a provider completion proof.
pub(all) struct CompletedSourceObservationBody {
  input : RunEvidenceValue
  source_ref : String
  source_contract_cid : String
  schema_evidence_cid : String
  capability_evidence_cid : String
  authority_scope_cid : String
  source_data_policy_cid : String
  data_classification : String
  source_view_contract_cid : String
  observed_at : String
  snapshot_ref : String
}

///|
/// Share the existing snapshot/read-committed Source wire codec. Callers must
/// prove their own exact capture tuple and current authority before encoding.
/// A selected-key observation does not imply a full provider snapshot.
pub fn seal_completed_source_observation(
  fields : CompletedSourceObservationBody,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  seal_completed_source_observation_owned(fields, None).map_err(
    completed_source_observation_issue,
  )
}

///|
// Data codec of the existing completed Source evidence, not a capture issuer.
// The Row Owner must supply exactly its captured-input order and custody.
pub(all) struct CompletedFileListingReportRow {
  row_ordinal : Int
  resource_ref_cid : String
  version : String?
  reported_media_type : String?
  media_type : String?
}

///|
/// Encode correlation from the same completed acquisition/capture Owner.
/// This API validates data only; an arbitrary row array proves no observation,
/// byte custody, current authority, publication ordering or physical funding.
pub fn seal_completed_file_listing_observation(
  fields : CompletedSourceObservationBody,
  row_count : Int,
  rows : Array[CompletedFileListingReportRow],
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  seal_completed_file_listing_inline(fields, row_count, rows).map_err(
    completed_source_observation_issue,
  )
}

///|
/// Offer the existing inline form. Only the complete document extent can
/// return None and allow the caller to fund a companion set.
pub fn try_seal_completed_file_listing_inline(
  fields : CompletedSourceObservationBody,
  rows : Array[CompletedFileListingReportRow],
) -> Result[RunEvidenceValue?, RunEvidenceValueIssue] {
  if file_listing_reports_exceed_inline_nodes(rows.length()) {
    if !completed_source_observation_input_matches(fields) {
      return Err(RunEvidenceReferenceMismatch("source_input"))
    }
    // Companion issuance must still check every row. This lower bound only
    // avoids building an inline writer that cannot produce a document.
    return Ok(None)
  }
  match seal_completed_file_listing_inline(fields, rows.length(), rows) {
    Ok(value) => Ok(Some(value))
    Err(InlineExtentExceeded) => Ok(None)
    Err(ObservationRefused(issue)) => Err(issue)
  }
}

///|
// Only the original full-document format limit can select report
// companions. Keep invalid evidence and other refusal paths distinct.
priv enum CompletedSourceObservationIssue {
  InlineExtentExceeded
  ObservationRefused(RunEvidenceValueIssue)
}

///|
fn completed_source_observation_issue(
  issue : CompletedSourceObservationIssue,
) -> RunEvidenceValueIssue {
  match issue {
    InlineExtentExceeded => RunEvidenceEncoding
    ObservationRefused(issue) => issue
  }
}

///|
fn seal_completed_file_listing_inline(
  fields : CompletedSourceObservationBody,
  row_count : Int,
  rows : Array[CompletedFileListingReportRow],
) -> Result[RunEvidenceValue, CompletedSourceObservationIssue] {
  if row_count < 0 || row_count != rows.length() {
    return Err(
      ObservationRefused(
        RunEvidenceReferenceMismatch("file_listing_reports.row_count"),
      ),
    )
  }
  // Every report requires at least one node. This is a necessary preflight
  // against the existing 256-node writer bound, not another count ceiling or
  // a physical grant. Refuse before an unbounded projection walk; the writer
  // still enforces the complete document's exact byte/node/depth limits.
  if rows.length() > FILE_LISTING_REPORT_NODES {
    return Err(ObservationRefused(RunEvidenceEncoding))
  }
  for index, row in rows {
    match validate_completed_file_listing_row(row, index) {
      Err(issue) => return Err(ObservationRefused(issue))
      Ok(_) => ()
    }
  }
  seal_completed_source_observation_owned(fields, Some(InlineFileListing(rows)))
}

///|
priv enum CompletedFileListingReportRepresentation {
  InlineFileListing(Array[CompletedFileListingReportRow])
  PagedFileListing(Int, Array[RunEvidenceValue])
}

///|
/// Seal the ordered CIDs of these same admitted pages when their original
/// complete report cannot fit inline. This is a codec operation; the Source
/// supplier must separately hold and fund the same capture and pages.
pub fn[E] issue_completed_file_listing_paged_observation(
  fields : CompletedSourceObservationBody,
  row_count : Int,
  pages : Array[RunEvidenceValue],
  fund : (FileListingReportPageInventory) -> Result[Unit, E],
) -> Result[RunEvidenceValue, FileListingReportPageIssue[E]] {
  if row_count <= 0 || pages.is_empty() || pages.length() > row_count {
    return Err(
      ReportPageEvidence(
        RunEvidenceReferenceMismatch("file_listing_reports.page_cids"),
      ),
    )
  }
  if !completed_source_observation_input_matches(fields) {
    return Err(ReportPageEvidence(RunEvidenceReferenceMismatch("source_input")))
  }
  guard file_listing_source_measurement_inventory() is Some(measurement) else {
    return Err(ReportPageEvidence(RunEvidenceEncoding))
  }
  match fund(measurement) {
    Err(issue) => return Err(ReportPageFunding(issue))
    Ok(_) => ()
  }
  let listing = Some(PagedFileListing(row_count, pages))
  let (bytes, nodes, depth) = try {
    let writer = @encode.measuring_writer(
      FILE_LISTING_REPORT_WIRE_BYTES - FILE_LISTING_SOURCE_IDENTITY_BYTES,
      FILE_LISTING_REPORT_NODES - 1,
      FILE_LISTING_REPORT_DEPTH,
    )
    emit_completed_source_observation(fields, listing, writer)
    @encode.finish_measurement_usage(writer)
  } catch {
    _ => return Err(ReportPageEvidence(RunEvidenceEncoding))
  }
  let bytes = bytes + FILE_LISTING_SOURCE_IDENTITY_BYTES
  let nodes = nodes + 1
  guard file_listing_source_materialization_inventory(bytes, nodes, depth)
    is Some(materialization) else {
    return Err(ReportPageEvidence(RunEvidenceEncoding))
  }
  match fund(materialization) {
    Err(issue) => return Err(ReportPageFunding(issue))
    Ok(_) => ()
  }
  let value = match
    seal_completed_source_observation_owned(
      fields,
      listing,
      extent=Some((bytes, nodes, depth)),
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(ReportPageEvidence(completed_source_observation_issue(issue)))
  }
  match validate_source_evidence_file_listing_pages(value, pages) {
    Ok(_) => Ok(value)
    Err(_) =>
      Err(
        ReportPageEvidence(
          RunEvidenceReferenceMismatch("file_listing_reports.page_cids"),
        ),
      )
  }
}

///|
fn validate_completed_file_listing_row(
  row : CompletedFileListingReportRow,
  ordinal : Int,
) -> Result[Unit, RunEvidenceValueIssue] {
  if row.row_ordinal != ordinal || !valid_contract_cid(row.resource_ref_cid) {
    return Err(RunEvidenceReferenceMismatch("file_listing_reports.row"))
  }
  match (row.reported_media_type, row.media_type) {
    (None, None) => Ok(())
    (Some(reported), Some(projected)) =>
      if @contract.normalize_content_media_type_case(reported, 16384) ==
        Ok(projected) {
        Ok(())
      } else {
        Err(RunEvidenceReferenceMismatch("file_listing_reports.media_type"))
      }
    _ => Err(RunEvidenceReferenceMismatch("file_listing_reports.report"))
  }
}

///|
fn completed_source_observation_input_matches(
  fields : CompletedSourceObservationBody,
) -> Bool {
  let input = fields.input
  input.name == "source_input_logical" &&
  contract_string_from_value(input.value, "completeness") == Some("complete") &&
  contract_string_from_value(input.value, "source_contract_cid") ==
  Some(fields.source_contract_cid)
}

///|
const FILE_LISTING_SOURCE_IDENTITY_BYTES : Int = 96

///|
fn seal_completed_source_observation_owned(
  fields : CompletedSourceObservationBody,
  listing : CompletedFileListingReportRepresentation?,
  extent? : (Int, Int, Int)? = None,
) -> Result[RunEvidenceValue, CompletedSourceObservationIssue] {
  if !completed_source_observation_input_matches(fields) {
    return Err(ObservationRefused(RunEvidenceReferenceMismatch("source_input")))
  }
  let (wire_bytes, nodes, depth) = extent.unwrap_or(
    (
      FILE_LISTING_REPORT_WIRE_BYTES,
      FILE_LISTING_REPORT_NODES,
      FILE_LISTING_REPORT_DEPTH,
    ),
  )
  // The identity-free listing body shares the final document's format
  // extent. Its remaining root member (comma, key, colon, CID string)
  // occupies 96 ASCII bytes and one node at depth 1.
  let (body_bytes, body_nodes) = if listing is Some(_) {
    (wire_bytes - FILE_LISTING_SOURCE_IDENTITY_BYTES, nodes - 1)
  } else {
    (wire_bytes, nodes)
  }
  let writer = @encode.writer(body_bytes, body_nodes, depth) catch {
    _ => return Err(ObservationRefused(RunEvidenceEncoding))
  }
  let body = try {
    emit_completed_source_observation(fields, listing, writer)
    @encode.finish(writer)
  } catch {
    @encode.OutputLimit if listing is Some(InlineFileListing(_)) =>
      return Err(InlineExtentExceeded)
    _ => return Err(ObservationRefused(RunEvidenceEncoding))
  }
  seal_run_evidence_value("source_evidence", body, wire_bytes, nodes, depth).map_err(issue => {
      ObservationRefused(issue)
    },
  )
}

///|
fn emit_completed_source_observation(
  fields : CompletedSourceObservationBody,
  listing : CompletedFileListingReportRepresentation?,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for
    (key, value) in [
      ("version", "actql-source-evidence/0.1"),
      ("source_ref", fields.source_ref),
      ("input_logical_cid", fields.input.identity),
      ("source_contract_cid", fields.source_contract_cid),
      ("schema_evidence_cid", fields.schema_evidence_cid),
      ("capability_evidence_cid", fields.capability_evidence_cid),
      ("authority_scope_cid", fields.authority_scope_cid),
      ("source_data_policy_cid", fields.source_data_policy_cid),
      ("effective_data_policy_cid", fields.source_data_policy_cid),
      ("data_classification", fields.data_classification),
      ("source_view_contract_cid", fields.source_view_contract_cid),
      ("output_carrier", "relation"),
      ("read_mode", "snapshot"),
      ("observed_at", fields.observed_at),
      ("snapshot_ref", fields.snapshot_ref),
      ("completeness", "complete"),
      ("consistency_level", "read_committed"),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  @encode.key(writer, "ordering_evidence")
  @encode.begin_object(writer)
  @encode.key(writer, "stable")
  @encode.bool_value(writer, false)
  @encode.key(writer, "keys")
  @encode.begin_array(writer)
  @encode.end_array(writer)
  @encode.end_object(writer)
  if listing is Some(original) {
    @encode.key(writer, "file_listing_reports")
    @encode.begin_object(writer)
    match original {
      InlineFileListing(rows) => {
        @encode.key(writer, "row_count")
        @encode.number_value(writer, rows.length().to_double())
        @encode.key(writer, "rows")
        @encode.begin_array(writer)
        for row in rows {
          emit_completed_file_listing_row(writer, row)
        }
        @encode.end_array(writer)
      }
      PagedFileListing(count, pages) => {
        @encode.key(writer, "row_count")
        @encode.number_value(writer, count.to_double())
        @encode.key(writer, "page_cids")
        @encode.begin_array(writer)
        for page in pages {
          @encode.string_value(writer, page.identity)
        }
        @encode.end_array(writer)
      }
    }
    @encode.end_object(writer)
  }
  @encode.end_object(writer)
}

///|
fn emit_completed_file_listing_row(
  writer : @encode.Writer,
  row : CompletedFileListingReportRow,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "row_ordinal")
  @encode.number_value(writer, row.row_ordinal.to_double())
  @encode.key(writer, "resource_ref_cid")
  @encode.string_value(writer, row.resource_ref_cid)
  emit_source_listing_nullable(writer, "version", row.version)
  emit_source_listing_nullable(
    writer,
    "reported_media_type",
    row.reported_media_type,
  )
  emit_source_listing_nullable(writer, "media_type", row.media_type)
  @encode.end_object(writer)
}

///|
// Borrow each nullable scalar directly instead of allocating a three-entry
// tuple array for every report. This encoder has no retention/issuer authority.
fn emit_source_listing_nullable(
  writer : @encode.Writer,
  name : String,
  value : String?,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, name)
  match value {
    Some(value) => @encode.string_value(writer, value)
    None => @encode.null_value(writer)
  }
}
