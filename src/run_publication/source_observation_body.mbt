///|
pub const COMPLETED_SOURCE_EVIDENCE_MAX_BYTES : Int32 = 65536

///|
pub const COMPLETED_SOURCE_EVIDENCE_MAX_NODES : Int32 = 512

///|
pub const COMPLETED_SOURCE_EVIDENCE_MAX_DEPTH : Int32 = 16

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
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  seal_completed_source_observation_owned(fields, None, before_body?)
}

///|
// Data codec of the existing completed Source evidence, not a capture issuer.
// The Row Owner must supply exactly its captured-input order and custody.
pub(all) struct CompletedFileListingReportRow {
  row_ordinal : Int32
  resource_ref_cid : String
  version : String?
  reported_media_type : String?
  media_type : String?
}

///|
const FILE_LISTING_REPORT_ROW_NODES : Int32 = 6

///|
/// The report array spends the same wire allowance on both sides of the
/// handoff. Every report node takes at least a byte. The other Source fields
/// still spend their original node limit after the closed shape is checked.
pub fn completed_source_observation_within_limits(
  value : RunEvidenceValue,
) -> Bool {
  completed_source_observation_fits(value, COMPLETED_SOURCE_EVIDENCE_MAX_BYTES)
}

///|
fn completed_source_observation_fits(
  value : RunEvidenceValue,
  max_bytes : Int32,
) -> Bool {
  guard value.name == "source_evidence" &&
    value.wire_usage is Some((bytes, nodes, depth)) &&
    bytes <= max_bytes &&
    depth <= COMPLETED_SOURCE_EVIDENCE_MAX_DEPTH else {
    return false
  }
  let report_nodes = match
    @json.object_field(value.value, "file_listing_reports") {
    Some(reports) =>
      match @json.object_field(reports, "rows") {
        Some(@json.Array(rows)) =>
          @json.array_count(rows) * FILE_LISTING_REPORT_ROW_NODES
        _ => return false
      }
    None => 0
  }
  nodes - report_nodes <= COMPLETED_SOURCE_EVIDENCE_MAX_NODES
}

///|
pub fn admit_completed_source_observation(
  wire : String,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  admit_run_evidence_value(
    "source_evidence",
    wire,
    COMPLETED_SOURCE_EVIDENCE_MAX_BYTES,
    COMPLETED_SOURCE_EVIDENCE_MAX_BYTES,
    COMPLETED_SOURCE_EVIDENCE_MAX_DEPTH,
  ).bind(finish_completed_source_observation)
}

///|
fn finish_completed_source_observation(
  source : RunEvidenceValue,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  if completed_source_observation_within_limits(source) {
    Ok(source)
  } else {
    Err(RunEvidenceEncoding)
  }
}

///|
/// Count the same encoded report while the original row is admitted. The
/// accumulated report bytes are a lower bound on the complete sealed wire.
/// Only the final codec can admit the complete envelope and its identity.
pub fn advance_completed_file_listing_report_bytes(
  previous_bytes : Int32,
  row : CompletedFileListingReportRow,
  max_bytes~ : Int32 = COMPLETED_SOURCE_EVIDENCE_MAX_BYTES,
) -> Result[Int32, RunEvidenceValueIssue] {
  if previous_bytes < 0 || previous_bytes > max_bytes || row.row_ordinal < 0 {
    return Err(RunEvidenceEncoding)
  }
  let separator = if row.row_ordinal == 0 { 0 } else { 1 }
  let remaining = max_bytes - previous_bytes - separator
  if remaining <= 0 {
    return Err(FileListingEvidenceCapacity)
  }
  try {
    let writer = @encode.measuring_writer(
      remaining,
      FILE_LISTING_REPORT_ROW_NODES,
      1,
    )
    emit_completed_file_listing_report_row(writer, row)
    Ok(previous_bytes + separator + @encode.finish_measurement(writer))
  } catch {
    @encode.OutputLimit => Err(FileListingEvidenceCapacity)
    _ => Err(RunEvidenceEncoding)
  }
}

///|
/// Encode correlation from the same completed acquisition/capture Owner.
/// This API validates data only; an arbitrary row array proves no observation,
/// byte custody, current authority, publication ordering or physical funding.
pub fn seal_completed_file_listing_observation(
  fields : CompletedSourceObservationBody,
  row_count : Int32,
  rows : Array[CompletedFileListingReportRow],
  max_bytes~ : Int32 = COMPLETED_SOURCE_EVIDENCE_MAX_BYTES,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  if row_count < 0 || row_count != rows.length() {
    return Err(RunEvidenceReferenceMismatch("file_listing_reports.row_count"))
  }
  if max_bytes <= 0 {
    return Err(RunEvidenceEncoding)
  }
  seal_completed_source_observation_owned(
    fields,
    Some(rows),
    max_bytes~,
    before_body?,
  )
}

///|
fn seal_completed_source_observation_owned(
  fields : CompletedSourceObservationBody,
  listing : Array[CompletedFileListingReportRow]?,
  max_bytes~ : Int32 = COMPLETED_SOURCE_EVIDENCE_MAX_BYTES,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  let input = fields.input
  if input.name != "source_input_logical" ||
    contract_string_from_value(input.value, "completeness") != Some("complete") ||
    contract_string_from_value(input.value, "source_contract_cid") !=
    Some(fields.source_contract_cid) {
    return Err(RunEvidenceReferenceMismatch("source_input"))
  }
  let nodes = if listing is Some(_) {
    max_bytes
  } else {
    COMPLETED_SOURCE_EVIDENCE_MAX_NODES
  }
  // The final seal adds one comma and its canonical digest member. Reserve
  // that member inside the existing report byte budget before writing.
  let bytes = if listing is Some(_) {
    let seal_bytes = 1 + "\"source_evidence_cid\":\"sha256:\"".length() + 64
    max_bytes - seal_bytes
  } else {
    max_bytes
  }
  if before_body is Some(reserve) {
    let (size, count, depth) = measure_run_evidence_body(
      "source_evidence",
      bytes,
      nodes,
      COMPLETED_SOURCE_EVIDENCE_MAX_DEPTH,
      writer => emit_completed_source_observation(writer, fields, listing),
    ) catch {
      @encode.OutputLimit if listing is Some(_) =>
        return Err(FileListingEvidenceCapacity)
      _ => return Err(RunEvidenceEncoding)
    }
    if !reserve(size, count, depth) {
      return Err(RunEvidenceEncoding)
    }
  }
  if listing is Some(rows) {
    for index, row in rows {
      if row.row_ordinal != index || !valid_contract_cid(row.resource_ref_cid) {
        return Err(RunEvidenceReferenceMismatch("file_listing_reports.row"))
      }
      match (row.reported_media_type, row.media_type) {
        (None, None) => ()
        (Some(reported), Some(projected)) =>
          if @contract.normalize_content_media_type_case(reported, 16384) !=
            Ok(projected) {
            return Err(
              RunEvidenceReferenceMismatch("file_listing_reports.media_type"),
            )
          }
        _ =>
          return Err(
            RunEvidenceReferenceMismatch("file_listing_reports.report"),
          )
      }
    }
  }
  let writer = @encode.writer(bytes, nodes, COMPLETED_SOURCE_EVIDENCE_MAX_DEPTH) catch {
    _ => return Err(RunEvidenceEncoding)
  }
  let body = try {
    emit_completed_source_observation(writer, fields, listing)
    @encode.finish(writer)
  } catch {
    @encode.OutputLimit if listing is Some(_) =>
      return Err(FileListingEvidenceCapacity)
    _ => return Err(RunEvidenceEncoding)
  }
  seal_run_evidence_value(
    "source_evidence",
    body,
    max_bytes,
    nodes,
    COMPLETED_SOURCE_EVIDENCE_MAX_DEPTH,
  ).bind(value => {
    if completed_source_observation_fits(value, max_bytes) {
      Ok(value)
    } else {
      Err(RunEvidenceEncoding)
    }
  })
}

///|
fn emit_completed_source_observation(
  writer : @encode.Writer,
  fields : CompletedSourceObservationBody,
  listing : Array[CompletedFileListingReportRow]?,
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
  if listing is Some(rows) {
    @encode.key(writer, "file_listing_reports")
    @encode.begin_object(writer)
    @encode.key(writer, "row_count")
    @encode.number_value(writer, rows.length().to_double())
    @encode.key(writer, "rows")
    @encode.begin_array(writer)
    for row in rows {
      emit_completed_file_listing_report_row(writer, row)
    }
    @encode.end_array(writer)
    @encode.end_object(writer)
  }
  @encode.end_object(writer)
}

///|
fn emit_completed_file_listing_report_row(
  writer : @encode.Writer,
  row : CompletedFileListingReportRow,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_ordered_object(writer)
  emit_source_listing_nullable(writer, "media_type", row.media_type)
  emit_source_listing_nullable(
    writer,
    "reported_media_type",
    row.reported_media_type,
  )
  @encode.ordered_key(writer, "resource_ref_cid")
  @encode.string_value(writer, row.resource_ref_cid)
  @encode.ordered_key(writer, "row_ordinal")
  @encode.number_value(writer, row.row_ordinal.to_double())
  emit_source_listing_nullable(writer, "version", row.version)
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
  @encode.ordered_key(writer, name)
  match value {
    Some(value) => @encode.string_value(writer, value)
    None => @encode.null_value(writer)
  }
}
