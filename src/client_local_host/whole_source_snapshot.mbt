///|
/// Private File evidence held across a Model wait in the original Store.
/// The signed Checkpoint chooses the body. The checked input still owns
/// its schema, occurrence and allocation when this body is read back.
pub struct ClientWholeSourceSnapshot {
  binding : String
  identity : Array[String]
  schema_cid : String
  rows_cid : String
  rows : Array[String]
  source_evidence : String
  input_logical : String
  started : String
  completed : String
}

///|
const MODEL_WHOLE_SOURCE_STORAGE_VERSION = "actql-installed-model-whole-source-storage/0.1"

///|
pub const MODEL_QUERY_SOURCE_STORAGE_VERSION = "actql-model-query-source-capture/0.1"

///|
priv enum StoredModelSourceKind {
  StoredWhole
  StoredQuery
}

///|
let stored_whole_source_suffix : Bytes = @utf8.encode(
  ",\"version\":\"" + MODEL_WHOLE_SOURCE_STORAGE_VERSION + "\"}",
)

///|
let stored_query_source_suffix : Bytes = @utf8.encode(
  ",\"version\":\"" + MODEL_QUERY_SOURCE_STORAGE_VERSION + "\"}",
)

///|
// This is the final member in both canonical SourceCapture writers. The
// caller already holds the authenticated original Store body. The chosen
// decoder still checks the complete document, binding and original receipt.
fn stored_model_source_kind(body : Bytes) -> StoredModelSourceKind? {
  let whole_start = body.length() - stored_whole_source_suffix.length()
  if whole_start >= 0 && body[whole_start:] == stored_whole_source_suffix[:] {
    Some(StoredWhole)
  } else {
    let query_start = body.length() - stored_query_source_suffix.length()
    if query_start >= 0 && body[query_start:] == stored_query_source_suffix[:] {
      Some(StoredQuery)
    } else {
      None
    }
  }
}

///|
/// Copy only the rows of this original checked Whole capture. Quote the
/// row copy and the exact escaped representation before constructing them.
pub fn capture_client_whole_source_snapshot(
  source : @query.CapturedInputSource,
  capacity : ClientInstalledWholeSourceCapacity,
  binding : String,
  evidence : @publication.RunEvidenceValue,
  logical : @publication.RunEvidenceValue,
  started : String,
  completed : String,
  fund : (Int64) -> Bool,
) -> Result[Bytes, ClientSourceCaptureIssue] {
  let (identity, schema_cid, rows_cid, rows) = match
    export_client_whole_source_capture(
      source,
      capacity,
      binding,
      fund_rows=Some((bytes, rows) => {
        fund(bytes.to_int64() * 3L + rows.to_int64() * 24L)
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let source_evidence = @publication.run_evidence_value_json(evidence)
  let input_logical = @publication.run_evidence_value_json(logical)
  let limit = @publication.SourceCapture.limit()
  let nodes = limit.min(16 + identity.length() + rows.length())
  let emit = fn(writer) raise {
    @encode.begin_object(writer)
    for
      (name, value) in [
        ("binding", binding),
        ("completed_at", completed),
        ("input_logical", input_logical),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, value)
    }
    @encode.key(writer, "rows")
    @encode.begin_array(writer)
    for row in rows {
      @encode.string_value(writer, row)
    }
    @encode.end_array(writer)
    for
      (name, value) in [
        ("rows_cid", rows_cid),
        ("schema_cid", schema_cid),
        ("source_evidence", source_evidence),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, value)
    }
    @encode.key(writer, "source_identity")
    @encode.begin_array(writer)
    for value in identity {
      @encode.string_value(writer, value)
    }
    @encode.end_array(writer)
    @encode.key(writer, "started_at")
    @encode.string_value(writer, started)
    @encode.key(writer, "version")
    @encode.string_value(writer, MODEL_WHOLE_SOURCE_STORAGE_VERSION)
    @encode.end_object(writer)
  }
  try {
    let meter = @encode.measuring_writer(limit, nodes, 2)
    emit(meter)
    let bytes = @encode.finish_measurement(meter).to_int64()
    // The escaped body and UTF-8 copy coexist with the unescaped rows.
    if !fund(bytes * 6L + rows.length().to_int64() * 24L) {
      return Err(CustodyUnavailable)
    }
    let writer = @encode.writer(limit, nodes, 2)
    emit(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(CustodyUnavailable)
  }
}

///|
fn whole_source_snapshot_text(
  fields : @decode.ObjectView,
  name : String,
) -> String? {
  match @decode.lookup(fields, name) {
    Some(field) => @decode.text(field).to_option()
    None => None
  }
}

///|
fn whole_source_snapshot_strings(
  fields : @decode.ObjectView,
  name : String,
) -> Array[String]? {
  guard @decode.lookup(fields, name) is Some(field) &&
    @decode.elements(field) is Ok(items) else {
    return None
  }
  let strings = Array(capacity=items.length())
  for item in items {
    guard @decode.text(item) is Ok(text) else { return None }
    strings.push(text)
  }
  Some(strings)
}

///|
/// Decode the authenticated wire using the selected input's current row limit.
/// Restoring the snapshot still requires its original charged input owner.
pub fn read_client_whole_source_snapshot(
  body : Bytes,
  capacity : ClientInstalledWholeSourceCapacity,
  binding : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientSourceCaptureIssue],
) -> Result[ClientWholeSourceSnapshot, ClientSourceCaptureIssue] {
  let maximum = @publication.SourceCapture.limit()
  let limits = @row_source_host.row_input_acquisition_limits(
    capacity.acquisition,
  )
  let nodes = (limits.max_rows.to_int64() + 64L)
    .min(body.length().to_int64())
    .to_int()
  guard body.length() > 0 && body.length() <= maximum else {
    return Err(BindingMismatch)
  }
  if fund(body.length(), nodes, 2) is Err(issue) {
    return Err(issue)
  }
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: maximum,
      max_nodes: nodes,
      max_depth: 2,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: nodes,
      max_depth: 2,
      max_string_bytes: maximum,
      max_total_string_bytes: maximum,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "binding", "completed_at", "input_logical", "rows", "rows_cid", "schema_cid",
      "source_evidence", "source_identity", "started_at", "version",
    ])
    is Ok(fields) &&
    whole_source_snapshot_text(fields, "version") ==
    Some(MODEL_WHOLE_SOURCE_STORAGE_VERSION) &&
    whole_source_snapshot_text(fields, "binding") == Some(binding) &&
    whole_source_snapshot_text(fields, "completed_at") is Some(completed) &&
    whole_source_snapshot_text(fields, "started_at") is Some(started) &&
    whole_source_snapshot_text(fields, "source_evidence")
    is Some(source_evidence) &&
    whole_source_snapshot_text(fields, "input_logical") is Some(input_logical) &&
    whole_source_snapshot_text(fields, "rows_cid") is Some(rows_cid) &&
    whole_source_snapshot_text(fields, "schema_cid") is Some(schema_cid) &&
    whole_source_snapshot_strings(fields, "source_identity") is Some(identity) &&
    whole_source_snapshot_strings(fields, "rows") is Some(rows) &&
    rows.length() <= limits.max_rows else {
    return Err(BindingMismatch)
  }
  Ok({
    binding,
    identity,
    schema_cid,
    rows_cid,
    rows,
    source_evidence,
    input_logical,
    started,
    completed,
  })
}

///|
/// Calculate the receiving allocation from these authenticated rows and the
/// original checked Input. The File Run keeps the same parent Ledger.
pub fn ClientWholeSourceSnapshot::restoration_capacity(
  self : Self,
  capacity : ClientInstalledWholeSourceCapacity,
) -> @execution.ExecutionCapacity? {
  whole_source_capture_restoration_capacity(capacity, self.rows)
}

///|
/// Reopen the captured Input on that receiving allocation. Original Source
/// observation and physical acquisition remain finished.
pub fn ClientWholeSourceSnapshot::restore(
  self : Self,
  capacity : ClientInstalledWholeSourceCapacity,
  binding : String,
  ledger : @resources.Ledger,
  current : () -> Bool,
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[ClientAccountedSourceCapture, ClientSourceCaptureIssue] {
  restore_accounted_client_whole_source_capture(
    capacity,
    binding,
    self.binding,
    self.identity,
    self.schema_cid,
    self.rows_cid,
    self.rows,
    ledger,
    current,
    reference_issuer?,
  )
}
