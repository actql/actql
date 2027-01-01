///|
/// A bounded export of one live, checked acquisition occurrence. The descriptor
/// and row bodies are facts for private Store custody, never replay authority.
struct ClientSourceCaptureExport {
  requirement_cid : String
  binding : String
  descriptor_wire : String
  rows : Array[String]
}

///|
/// A receiving instance borrows independently verified durable custody. Closing
/// this instance revokes consumers, not the Store's physical cleanup obligation.
struct ClientSourceCapture {
  source : @query.CapturedInputSource
  live : Ref[Bool]
}

///|
pub(all) enum ClientSourceCaptureIssue {
  BindingMismatch
  InvalidDescriptor
  CustodyUnavailable
  Capture(@query.CapturedSourceIssue)
  Export(@execution.CompletedExportIssue)
  Evidence(@execution.RetainedCompletionEvidenceIssue)
  Content(@execution.RetainedContentReadIssue)
  Readmission(@execution.TrustedOutputIssue)
  Import(@execution.CompletedImportIssue)
  RecoveryRequestFunding(ClientRequestPreparationIssue)
  RecoveryWorkFunding(ClientInstalledManagedRunIssue)
  Physical(@resources.LedgerIssue)
  Original(@row_source_host.RowOriginalCaptureIssue)
}

///|
fn source_capture_values() -> @execution.ValueLimits {
  {
    max_nodes: 20000,
    max_text_bytes: 1000000,
    max_depth: 100,
    max_work: @execution.materialized_work_limit(None),
  }
}

///|
// The private row wire already bounds every serialized value node, byte
// and level. Use that same envelope on both sides of the Query receipt.
fn saved_query_source_capture_values(
  wire : @execution.RowWireLimits,
) -> @execution.ValueLimits {
  {
    max_nodes: wire.max_nodes,
    max_text_bytes: wire.max_bytes,
    max_depth: wire.max_depth,
    max_work: @execution.materialized_work_limit(None),
  }
}

///|
fn source_capture_wire() -> @execution.RowWireLimits {
  {
    max_columns: 100,
    max_order_work: 10000,
    max_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 100,
  }
}

///|
fn source_capture_decode() -> @execution.RetainedRowDecodeLimits {
  {
    max_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 64,
    max_text_bytes: 1000000,
  }
}

///|
/// Host-private transport of bounded completion facts. This does not widen
/// process-evidence or establish durable custody by decoding a descriptor.
fn source_capture_descriptor_wire(
  value : @execution.RetainedCompletionDescriptor,
) -> String? {
  retained_completion_descriptor_wire(
    value, source_completion_descriptor_version,
  )
}

///|
let source_completion_descriptor_version = "actql-host-source-completion/0.1"

///|
fn retained_completion_descriptor_wire(
  value : @execution.RetainedCompletionDescriptor,
  version : String,
) -> String? {
  let document : Json = {
    "version": version,
    "registry_cid": value.registry_cid,
    "values_contract_cid": value.values_contract_cid,
    "rows_cid": value.rows_cid,
    "output_step": value.output_step,
    "input_count": value.input_count,
    "columns": value.columns,
    "rows": value.rows,
    "bytes": value.bytes,
    "nodes": value.nodes,
    "depth": value.depth,
    "values": {
      "nodes": value.values.nodes,
      "text_bytes": value.values.text_bytes,
      "work": value.values.work,
    },
  }
  let canonical = @identity.from_json(document, 128, 8, 8192) catch {
    _ => return None
  }
  Some(@identity.stringify_value(canonical, 8192, 128, 8)) catch {
    _ => None
  }
}

///|
fn source_capture_descriptor_number(
  value : @identity.CanonicalValue,
  name : String,
) -> Int32? {
  guard @identity.object_field(value, name) is Some(Number(number)) &&
    number >= 0 &&
    number <= 2147483647.0 else {
    return None
  }
  let integer = number.to_int()
  if integer.to_double() == number {
    Some(integer)
  } else {
    None
  }
}

///|
fn source_capture_descriptor_cid(
  value : @identity.CanonicalValue,
  name : String,
) -> String? {
  guard @identity.object_field(value, name) is Some(String(cid)) &&
    cid.length() == 71 &&
    cid.has_prefix("sha256:") else {
    return None
  }
  for char in cid[7:].iter() {
    if !((char >= '0' && char <= '9') || (char >= 'a' && char <= 'f')) {
      return None
    }
  }
  Some(cid)
}

///|
pub fn read_client_source_capture_descriptor(
  wire : String,
) -> Result[@execution.RetainedCompletionDescriptor, ClientSourceCaptureIssue] {
  match
    read_retained_completion_descriptor(
      wire, source_completion_descriptor_version,
    ) {
    Some(descriptor) => Ok(descriptor)
    None => Err(InvalidDescriptor)
  }
}

///|
fn read_retained_completion_descriptor(
  wire : String,
  version : String,
) -> @execution.RetainedCompletionDescriptor? {
  if wire.length() > 8192 {
    return None
  }
  let value = @identity.from_json(@json.parse(wire), 128, 8, 8192) catch {
    _ => return None
  }
  guard @identity.object_field_count(value) == Some(12) &&
    @identity.object_field(value, "version") is Some(String(actual_version)) &&
    actual_version == version &&
    source_capture_descriptor_cid(value, "registry_cid") is Some(registry_cid) &&
    source_capture_descriptor_cid(value, "values_contract_cid")
    is Some(values_contract_cid) &&
    source_capture_descriptor_cid(value, "rows_cid") is Some(rows_cid) &&
    source_capture_descriptor_number(value, "output_step") is Some(output_step) &&
    source_capture_descriptor_number(value, "input_count") is Some(input_count) &&
    source_capture_descriptor_number(value, "columns") is Some(columns) &&
    source_capture_descriptor_number(value, "rows") is Some(rows) &&
    source_capture_descriptor_number(value, "bytes") is Some(bytes) &&
    source_capture_descriptor_number(value, "nodes") is Some(nodes) &&
    source_capture_descriptor_number(value, "depth") is Some(depth) &&
    @identity.object_field(value, "values") is Some(values) &&
    @identity.object_field_count(values) == Some(3) &&
    source_capture_descriptor_number(values, "nodes") is Some(value_nodes) &&
    source_capture_descriptor_number(values, "text_bytes") is Some(text_bytes) &&
    source_capture_descriptor_number(values, "work") is Some(work) else {
    return None
  }
  let descriptor : @execution.RetainedCompletionDescriptor = {
    registry_cid,
    values_contract_cid,
    rows_cid,
    output_step,
    input_count,
    columns,
    rows,
    bytes,
    nodes,
    depth,
    values: { nodes: value_nodes, text_bytes, work, },
  }
  // Closed shape and canonical spelling, including normalized keys and integers.
  if retained_completion_descriptor_wire(descriptor, version) != Some(wire) {
    return None
  }
  Some(descriptor)
}

///|
/// Read-only geometry of the SAME original Query capture. Equal requirements
/// or an unrelated schema cannot enlarge the installed Source identity path.
/// This grants no read, publication, stop or restoration authority.
pub fn client_source_capture_schema_columns(
  source : @query.CapturedInputSource,
  requirement : @planning.QueryRequirement,
) -> Int32? {
  let original = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  if !@query.captured_source_matches_query(source, original) {
    return None
  }
  @planning.query_source_capture_schema_columns(requirement)
}

///|
/// Borrow the registered capture's already admitted envelope for a Site
/// Transfer or identity scan. Result projection cannot change Source columns.
pub fn client_adopted_source_transfer_export_limits(
  source : @query.CapturedInputSource,
  acquisition : @row_source_host.RowAcquisition,
  transfer_max_bytes : Int32,
  max_batch_bytes : Int32,
) -> Result[
  @publication_host.PublicationOutputExportLimits,
  ClientSourceCaptureIssue,
] {
  let requirement = @row_source_host.row_acquisition_requirement(acquisition)
  guard client_source_capture_schema_columns(source, requirement)
    is Some(columns) else {
    return Err(BindingMismatch)
  }
  guard @query.captured_source_statistics(source) is Some(stats) else {
    return Err(CustodyUnavailable)
  }
  let original = @row_source_host.row_query_acquisition_completion_limits(
    acquisition,
  )
  let measured = original.retention.measurement
  let bytes = Int32::min(
    transfer_max_bytes,
    original.retention.retained_wire_bytes,
  )
  // Logical Relation framing adds three nodes and two levels to row wire.
  // The underlying row/value limits still come from the checked acquisition.
  // Each emitted node takes at least one canonical byte. Size the writers
  // from this live capture, even when the acquisition ceiling saturates.
  let nodes = Int32::min(stats.canonical_wire_bytes, measured.max_nodes)
  let wire = {
    ..measured,
    max_columns: columns,
    max_bytes: Int32::min(bytes, measured.max_bytes),
    max_nodes: Int32::min(bytes, nodes),
  }
  guard wire.max_bytes > 0 &&
    max_batch_bytes > 0 &&
    wire.max_nodes <= 2147483644 &&
    wire.max_depth <= 2147483645 else {
    return Err(Export(Wire(InvalidLimits)))
  }
  Ok({
    max_result_fields: columns,
    max_result_mapping_work: 0,
    max_result_order_work: 0,
    max_result_workspace_entries: 0,
    max_rows: stats.rows,
    values: original.execution.rows.output_values,
    payload_wire: wire,
    logical_wire: {
      ..wire,
      max_bytes: measured.max_bytes,
      max_nodes: wire.max_nodes + 3,
      max_depth: wire.max_depth + 2,
    },
    schema: {
      max_fields: columns,
      max_bytes: original.records.max_bytes,
      max_nodes: original.records.max_nodes,
      max_depth: original.records.max_depth,
    },
    max_batch_bytes: Int32::min(wire.max_bytes, max_batch_bytes),
  })
}

///|
/// The geometry of the existing saved Query codec. An authenticated receipt
/// can be checked with this same envelope without a physical provider.
pub fn client_saved_query_source_export_limits(
  source : @query.CapturedInputSource,
  requirement : @planning.QueryRequirement,
) -> Result[
  @publication_host.PublicationOutputExportLimits,
  ClientSourceCaptureIssue,
] {
  guard client_source_capture_schema_columns(source, requirement)
    is Some(columns) else {
    return Err(BindingMismatch)
  }
  guard @query.captured_source_row_count(source) is Some(row_count) else {
    return Err(CustodyUnavailable)
  }
  let wire = { ..source_capture_wire(), max_columns: columns, }
  Ok({
    max_result_fields: columns,
    max_result_mapping_work: 0,
    max_result_order_work: 0,
    max_result_workspace_entries: 0,
    max_rows: row_count,
    values: saved_query_source_capture_values(wire),
    payload_wire: wire,
    logical_wire: wire,
    schema: {
      max_fields: columns,
      max_bytes: 100000,
      max_nodes: 10000,
      max_depth: 100,
    },
    max_batch_bytes: 1000000,
  })
}

///|
/// The Host binds Run/request, occurrence, selected configuration, physical
/// Source, original attempt and authority in its immutable private record.
/// This string is not an authorization grant. The source/requirement pair is
/// checked here before any export; copied descriptors cannot issue this owner.
pub fn export_client_source_capture(
  source : @query.CapturedInputSource,
  requirement : @planning.QueryRequirement,
  binding : String,
  fund~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[ClientSourceCaptureExport, ClientSourceCaptureIssue] {
  if binding.is_empty() || binding.length() > 262144 {
    return Err(BindingMismatch)
  }
  let limits = match
    client_saved_query_source_export_limits(source, requirement) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let row_count = limits.max_rows
  if fund is Some(reserve) {
    guard @query.captured_source_cell_identity_start_capacity(source)
      is Some(start) &&
      @execution.preparation_array_representation(
        1L,
        row_count.to_int64(),
        true,
      )
      is Some(entries) &&
      @execution.preparation_representation_cost(entries) is Some(rows) &&
      @execution.checked_preparation_add_product(
        @execution.execution_capacity_execution_bytes(start),
        rows,
        1L,
      )
      is Some(working) &&
      reserve(rows, working) else {
      return Err(CustodyUnavailable)
    }
  }
  let stream = match
    @query.prepare_captured_source_relation_export(
      source,
      row_count,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      limits.max_batch_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  let rows : Array[String] = match fund {
    Some(_) => Array(capacity=row_count)
    None => []
  }
  let mut writer_workspace = 0L
  let before_write = fund.map(reserve => {
    (capacity : @execution.ExecutionCapacity) => {
      writer_workspace = @execution.execution_capacity_execution_bytes(capacity)
      reserve(0L, writer_workspace)
    }
  })
  let before_decode = fund.map(reserve => {
    (bytes, nodes, depth) => {
      guard installed_effect_capture_row_decode_workspace(bytes, nodes, depth)
        is Some(decoder) &&
        @execution.preparation_representation_cost({
          record_headers: 1L,
          reference_slots: 0L,
          scalar_words: 2L,
          owned_utf16_units: bytes.to_int64(),
          owned_wire_bytes: 0L,
        })
        is Some(row) &&
        @execution.checked_preparation_add_product(
          writer_workspace,
          @execution.execution_capacity_execution_bytes(decoder),
          1L,
        )
        is Some(decoding) &&
        @execution.checked_preparation_add_product(decoding, row, 1L)
        is Some(peak) else {
        return false
      }
      reserve(row, peak)
    }
  })
  let fund_references = fund.map(reserve => {
    (retained, workspace) => {
      guard @execution.checked_preparation_add_product(
          writer_workspace, workspace, 1L,
        )
        is Some(coheld) &&
        @execution.checked_preparation_add_product(coheld, retained, 1L)
        is Some(peak) else {
        return false
      }
      reserve(retained, peak)
    }
  })
  while true {
    match
      @execution.next_completed_output_export_canonical_row(
        stream,
        100000,
        100,
        1000000,
        before_measure=before_write,
        before_emit=before_write,
        before_decode~,
        fund_references~,
      ) {
      Ok(Some((_, batch, _))) => rows.push(batch[1:].to_owned())
      Ok(None) => break
      Err(issue) => {
        @execution.cancel_completed_output_export(stream)
        return Err(Export(issue))
      }
    }
  }
  let (receipt, _) = match
    @execution.finish_completed_relation_export(
      stream,
      before_finish=before_write,
    ) {
    Ok(value) => value
    Err(issue) => {
      @execution.cancel_completed_output_export(stream)
      return Err(Export(issue))
    }
  }
  defer @execution.cancel_completed_relation_export_receipt(receipt)
  if fund is Some(reserve) {
    guard @execution.completed_relation_export_retained_capacity(receipt)
      is Some(metadata) &&
      installed_effect_canonical_body_capacity(8192, 128, 8) is Some(descriptor) &&
      @execution.checked_preparation_add_product(
        @execution.execution_capacity_execution_bytes(metadata),
        @execution.execution_capacity_execution_bytes(descriptor),
        1L,
      )
      is Some(working) &&
      reserve(@execution.execution_capacity_retained_bytes(descriptor), working) else {
      return Err(CustodyUnavailable)
    }
  }
  // A representation conversion preserves the real completion identity. Its
  // liveness is bounded by the original capture while its descriptor is issued.
  let handle = @execution.retain_admitted_output_stream(
    @execution.completed_relation_export_content(receipt),
    (),
    fn() { @query.captured_source_available(source) },
  )
  let retained = match
    @execution.bind_completed_relation_export(
      receipt,
      @execution.retained_output_material(handle),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Export(issue))
  }
  let evidence = match
    @execution.retain_completion_evidence(
      retained,
      100,
      limits.schema.max_fields,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  guard source_capture_descriptor_wire(
      @execution.retained_completion_descriptor(evidence),
    )
    is Some(descriptor_wire) else {
    return Err(InvalidDescriptor)
  }
  Ok({
    requirement_cid: @planning.query_requirement_cid(requirement),
    binding,
    descriptor_wire,
    rows,
  })
}

///|
pub fn client_source_capture_export_requirement(
  value : ClientSourceCaptureExport,
) -> String {
  value.requirement_cid
}

///|
pub fn client_source_capture_export_binding(
  value : ClientSourceCaptureExport,
) -> String {
  value.binding
}

///|
pub fn client_source_capture_export_descriptor(
  value : ClientSourceCaptureExport,
) -> String {
  value.descriptor_wire
}

///|
pub fn client_source_capture_export_rows(
  value : ClientSourceCaptureExport,
) -> Array[String] {
  value.rows.copy()
}

///|
/// Installed Host recovery only. Before this call the Host authenticates its
/// persisted record and compares the original task/input/attempt, Run identity,
/// physical binding and selected configuration with the fenced continuation.
/// The fixed custody callback must retain those checks and current receiving
/// permission. It is not supplied by Program text, a Connector or wire input.
/// Rows and descriptor alone never constitute successful execution evidence.
pub fn restore_client_source_capture(
  requirement : @planning.QueryRequirement,
  saved_requirement_cid : String,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  supplied_rows : Array[String],
  custody_available : () -> Bool,
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[ClientSourceCapture, ClientSourceCaptureIssue] {
  let prepared = match
    prepare_client_source_readmission(
      requirement,
      saved_requirement_cid,
      expected_binding,
      saved_binding,
      descriptor_wire,
      supplied_rows,
      () => check_source_readmission_custody(custody_available),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  restore_client_source_capture_prepared(
    requirement,
    prepared,
    supplied_rows,
    custody_available,
    reference_issuer?,
  )
}

///|
priv struct ClientSourceReadmissionPreparation {
  query : @query.QuerySequence
  preparation : @execution.CompletionPreparation
  descriptor : @execution.RetainedCompletionDescriptor
  facts : @execution.RetainedReadmissionFacts
}

///|
fn prepare_client_source_readmission(
  requirement : @planning.QueryRequirement,
  saved_requirement_cid : String,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  supplied_rows : Array[String],
  check_custody : () -> Result[Unit, ClientSourceCaptureIssue],
) -> Result[ClientSourceReadmissionPreparation, ClientSourceCaptureIssue] {
  let descriptor = match
    read_client_source_capture_descriptor(descriptor_wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if saved_requirement_cid != @planning.query_requirement_cid(requirement) ||
    expected_binding.is_empty() ||
    expected_binding.length() > 262144 ||
    expected_binding != saved_binding ||
    descriptor.rows != supplied_rows.length() {
    return Err(BindingMismatch)
  }
  match check_custody() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let query = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  let preparation = @execution.generated_completion_preparation(
    @query.query_generated_sequence(query),
  )
  let facts = match
    @execution.prepare_retained_readmission_facts(
      preparation,
      descriptor,
      supplied_rows.length(),
      { producer_inputs: None, schema_columns: None, name_bytes: Some(10000), },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Readmission(issue))
  }
  Ok({ query, preparation, descriptor, facts, })
}

///|
fn check_source_readmission_custody(
  custody_available : () -> Bool,
) -> Result[Unit, ClientSourceCaptureIssue] {
  if custody_available() {
    Ok(())
  } else {
    Err(CustodyUnavailable)
  }
}

///|
fn restore_client_source_capture_prepared(
  requirement : @planning.QueryRequirement,
  prepared : ClientSourceReadmissionPreparation,
  supplied_rows : Array[String],
  custody_available : () -> Bool,
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[ClientSourceCapture, ClientSourceCaptureIssue] {
  let { query, preparation, descriptor, facts, } = prepared
  if supplied_rows.length() != @execution.retained_readmission_rows(facts) {
    return Err(BindingMismatch)
  }
  let columns = @execution.retained_readmission_schema_columns(facts)
  let wire = { ..source_capture_wire(), max_columns: columns, }
  let (output, live) = match
    readmit_client_retained_rows(
      preparation,
      descriptor,
      facts,
      supplied_rows.copy(),
      saved_query_source_capture_values(wire),
      wire,
      source_capture_decode(),
      custody_available,
      reference_issuer?,
    ) {
    Ok(value) => value
    Err(CustodyUnavailable) => return Err(CustodyUnavailable)
    Err(Content(issue)) => return Err(Content(issue))
    Err(Readmission(issue)) => return Err(Readmission(issue))
    Err(Import(issue)) => return Err(Import(issue))
  }
  let capture_port = match
    @query.prepare_trusted_capture_port(
      query,
      @planning.query_requirement_program(requirement),
      fn(_ : Unit) {
        if @execution.completed_output_available(output) {
          Some((output, descriptor.bytes))
        } else {
          None
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  @query.capture_verified_source(capture_port, ())
  .map(source => { source, live, })
  .map_err(issue => Capture(issue))
}

///|
pub fn client_source_capture_source(
  value : ClientSourceCapture,
) -> @query.CapturedInputSource? {
  if value.live.val && @query.captured_source_available(value.source) {
    Some(value.source)
  } else {
    None
  }
}

///|
pub fn close_client_source_capture(value : ClientSourceCapture) -> Bool {
  let was_live = value.live.val
  value.live.val = false
  was_live
}

///|
priv enum ClientSourceCaptureCustody {
  WholeCustody(@row_source_host.RowInputAcquisition, @resources.Reservation)
  QueryCustody(@planning.QueryRequirement, @resources.Reservation)
}

///|
/// Exact receiving allocation on the original Run ledger. Logical close does
/// not release this allocation while a DAG consumer still owns it.
struct ClientAccountedSourceCapture {
  capture : ClientSourceCapture
  ledger : @resources.Ledger
  holding : @resources.Holding
  closed : Ref[Bool]
  mut close_requested : Bool
  mut original : @row_source_host.RowRestoredOriginalInput?
  mut dag : (@strategy.CapturedDAG, Int32)?
  mut input_dag : @strategy.CapturedDAG?
  input_custody : ClientSourceCaptureCustody
}

///|
pub fn restore_accounted_client_source_capture(
  requirement : @planning.QueryRequirement,
  saved_requirement_cid : String,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  rows : Array[String],
  ledger : @resources.Ledger,
  capacity : ClientInstalledCaptureCapacity,
  custody_available : () -> Bool,
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[ClientAccountedSourceCapture, ClientSourceCaptureIssue] {
  if @planning.query_requirement_cid(capacity.requirement) !=
    @planning.query_requirement_cid(requirement) {
    return Err(BindingMismatch)
  }
  // The same receiving Ledger backs reconstruction/import, not the physical
  // acquisition that already ended. Keep its original capacity identity check
  // above, then reserve the actual receiver overlap BEFORE descriptor/row parse.
  let quote_reservation = match
    @resources.reserve_capacity(ledger, 0L, source_capture_restore_quote_bytes) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  let metadata = source_capture_restoration_capacity(
    descriptor_wire,
    [],
    input_columns=0,
  )
  guard metadata is Some(metadata) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(metadata),
      @execution.retained_readmission_facts_control_bytes() +
      source_readmission_header_return_bytes,
      1L,
    )
    is Some(metadata_retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(metadata),
      @execution.retained_readmission_facts_control_bytes() +
      source_readmission_header_return_bytes,
      1L,
    )
    is Some(metadata_execution) else {
    @resources.settle_capacity(ledger, quote_reservation) |> ignore
    return Err(Physical(InvalidCharge))
  }
  match
    @resources.grow_capacity_reservation(
      ledger,
      quote_reservation,
      metadata_retained,
      Int64::max(source_capture_restore_quote_bytes, metadata_execution),
    ) {
    Err(issue) => {
      @resources.settle_capacity(ledger, quote_reservation) |> ignore
      return Err(Physical(issue))
    }
    Ok(_) => ()
  }
  let reservation = match
    @resources.reserve_attempt(
      ledger,
      0L,
      0L,
      0L,
      quantities=@resources.quantity_neutral_amounts(ledger),
    ) {
    Ok(value) => value
    Err(issue) => {
      @resources.settle_capacity(ledger, quote_reservation) |> ignore
      return Err(Physical(issue))
    }
  }
  let prepared = match
    prepare_client_source_readmission(
      requirement,
      saved_requirement_cid,
      expected_binding,
      saved_binding,
      descriptor_wire,
      rows,
      () => {
        // The saved binding has matched. Debit once before attempting to
        // recover its local custody, even if that original is unavailable.
        match @resources.consume_reserved_attempt(ledger, reservation) {
          Ok(_) => check_source_readmission_custody(custody_available)
          Err(issue) => Err(Physical(issue))
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => {
      @resources.settle_reservation(ledger, reservation) |> ignore
      @resources.settle_capacity(ledger, quote_reservation) |> ignore
      return Err(issue)
    }
  }
  // The pure header constructor returned. Parser/normalizer scratch did not
  // escape; this SAME quote token retains every returned descriptor/fact/CID.
  match
    @resources.shrink_capacity_reservation(
      ledger, quote_reservation, source_readmission_header_retained_bytes, source_readmission_header_quote_execution,
    ) {
    Err(issue) => {
      @resources.settle_reservation(ledger, reservation) |> ignore
      @resources.settle_capacity(ledger, quote_reservation) |> ignore
      return Err(Physical(issue))
    }
    Ok(_) => ()
  }
  let restoring = match
    source_capture_restoration_capacity(
      descriptor_wire,
      rows,
      input_columns=@execution.retained_readmission_schema_columns(
        prepared.facts,
      ),
      metadata_facts=Some(prepared.facts),
    ) {
    Some(value) => value
    None => {
      @resources.settle_reservation(ledger, reservation) |> ignore
      @resources.settle_capacity(ledger, quote_reservation) |> ignore
      return Err(Physical(InvalidCharge))
    }
  }
  let retained = @execution.execution_capacity_retained_bytes(restoring)
  let execution = @execution.execution_capacity_execution_bytes(restoring)
  match
    @resources.grow_execution_reservation_capacity(
      ledger, reservation, retained, execution,
    ) {
    Ok(_) => ()
    Err(issue) => {
      @resources.settle_reservation(ledger, reservation) |> ignore
      @resources.settle_capacity(ledger, quote_reservation) |> ignore
      return Err(Physical(issue))
    }
  }
  match @resources.settle_capacity(ledger, quote_reservation) {
    Err(issue) => {
      @resources.settle_reservation(ledger, reservation) |> ignore
      return Err(Physical(issue))
    }
    Ok(_) => ()
  }
  let capture = match
    restore_client_source_capture_prepared(
      requirement,
      prepared,
      rows,
      custody_available,
      reference_issuer?,
    ) {
    Ok(value) => value
    Err(issue) => {
      @resources.settle_reservation(ledger, reservation) |> ignore
      return Err(issue)
    }
  }
  let holding = match
    @resources.retain_allocation(ledger, reservation, retained) {
    Ok(value) => value
    Err(issue) => {
      close_client_source_capture(capture) |> ignore
      @resources.settle_reservation(ledger, reservation) |> ignore
      return Err(Physical(issue))
    }
  }
  match @resources.settle_reservation(ledger, reservation) {
    Ok(_) => ()
    Err(issue) => {
      close_client_source_capture(capture) |> ignore
      @resources.release_allocation(ledger, holding) |> ignore
      return Err(Physical(issue))
    }
  }
  Ok({
    capture,
    ledger,
    holding,
    closed: Ref(false),
    close_requested: false,
    original: None,
    dag: None,
    input_dag: None,
    input_custody: QueryCustody(requirement, reservation),
  })
}

///|
pub fn accounted_client_source_capture_source(
  value : ClientAccountedSourceCapture,
) -> @query.CapturedInputSource? {
  if value.close_requested ||
    value.closed.val ||
    !@resources.holding_available(value.ledger, value.holding) {
    None
  } else {
    client_source_capture_source(value.capture)
  }
}

///|
/// This read is backed by the existing receiving Source allocation. It cannot
/// outlive that Source or be restored under another uncharged private owner.
pub fn accounted_client_source_original_read(
  value : ClientAccountedSourceCapture,
) -> @execution.SuppliedRelationRead? {
  guard accounted_client_source_capture_source(value) is Some(_) &&
    value.original is Some(original) else {
    return None
  }
  @row_source_host.restored_row_original_read(original)
}

///|
pub fn retain_accounted_client_source_capture_task(
  value : ClientAccountedSourceCapture,
  dag : @strategy.CapturedDAG,
  task : Int32,
) -> Result[Unit, ClientSourceCaptureIssue] {
  guard !value.close_requested &&
    !value.closed.val &&
    value.dag is None &&
    value.input_dag is None &&
    accounted_client_source_capture_source(value) is Some(source) &&
    @strategy.captured_task_source_matches(dag, task, source) else {
    return Err(BindingMismatch)
  }
  let closed = value.closed
  match
    @strategy.retain_captured_task_allocation(dag, task, value.holding, release_confirmed=fn() {
      closed.val
    }) {
    Ok(_) => value.dag = Some((dag, task))
    Err(issue) => return Err(Physical(issue))
  }
  Ok(())
}

///|
pub fn accounted_client_source_capture_cleanup_pending(
  value : ClientAccountedSourceCapture,
) -> Bool {
  if value.closed.val && value.dag is Some((dag, _)) {
    @strategy.refresh_captured_retention(dag)
  }
  @resources.holding_available(value.ledger, value.holding)
}

///|
priv enum ClientSourceCaptureReturn {
  ReclaimingRows
  AwaitingReturn
  Returned
}

///|
/// A synchronous owner continues only while its already revoked private
/// rows are being reclaimed. The original consumer and allocation still
/// need their own acknowledgements.
pub fn close_accounted_client_source_capture(
  value : ClientAccountedSourceCapture,
  quantum~ : Int32 = 64,
) -> Bool {
  while true {
    match advance_accounted_client_source_capture_return(value, quantum) {
      ReclaimingRows => continue
      AwaitingReturn => return false
      Returned => return true
    }
  }
  false
}

///|
fn advance_accounted_client_source_capture_return(
  value : ClientAccountedSourceCapture,
  quantum : Int32,
) -> ClientSourceCaptureReturn {
  if !value.close_requested {
    value.close_requested = true
    close_client_source_capture(value.capture) |> ignore
  }
  if !value.closed.val {
    // Revoke every consumer before returning this supplied input. A sibling
    // captured task still owns its backing until its own physical close.
    if value.input_dag is Some(dag) &&
      !@strategy.retire_captured_task_consumers(dag) {
      return AwaitingReturn
    }
    if value.original is Some(original) {
      if !@row_source_host.close_restored_row_original_input(original, quantum) {
        // A positive slice that has more rows removes private references.
        return if quantum > 0 { ReclaimingRows } else { AwaitingReturn }
      }
      value.original = None
    }
    value.closed.val = true
    match value.dag {
      Some((dag, task)) => @strategy.close_captured_task_output(dag, task)
      None =>
        @resources.release_allocation(value.ledger, value.holding) |> ignore
    }
  }
  if accounted_client_source_capture_cleanup_pending(value) {
    AwaitingReturn
  } else {
    Returned
  }
}
