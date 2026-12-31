///|
/// One already captured observation, shared by completed-input consumers.
/// No raw output getter: all handoff retains the exact observation's liveness.
struct CapturedInputSource {
  program : @context.ProgramSourceIdentity
  mut owner : CapturedSourceOwner
  output : @execution.CompletedOutput
  live : () -> Bool
  wire_bytes : Int32
}

///|
priv enum CapturedSourceOwner {
  QueryCapture(QuerySequence, String?)
  InputCapture(SourceInputCapture)
  OrderedSourceCapture(
    @lower.BoundPrepared,
    OrderedOrigin,
    CapturedSourcePushdown?,
  )
}

///|
fn captured_source_bound_owner(
  source : CapturedInputSource,
) -> @lower.BoundPrepared {
  match source.owner {
    QueryCapture(query, _) => query_sequence_owner(query)
    InputCapture(input) => @lower.sequence_owner(input.context.sequence)
    OrderedSourceCapture(owner, _, _) => owner
  }
}

///|
/// Already measured canonical row-wire size, not transport frames, allocator
/// bytes, an admission exemption or a physical capacity bound.
pub struct CapturedSourceStatistics {
  rows : Int32
  canonical_wire_bytes : Int32
}

///|
pub fn captured_source_statistics(
  source : CapturedInputSource,
) -> CapturedSourceStatistics? {
  if !(source.live)() {
    return None
  }
  Some({
    rows: @execution.completed_row_count(source.output),
    canonical_wire_bytes: source.wire_bytes,
  })
}

///|
/// Check a Result occurrence without exposing the captured raw completion.
pub fn captured_source_matches_result(
  source : CapturedInputSource,
  occurrence : @execution.ManagedResultOccurrence,
) -> Bool {
  (source.live)() &&
  @execution.completed_output_matches_port(
    source.output,
    @execution.managed_result_occurrence_owner(occurrence),
    @results.port_target(@execution.managed_result_occurrence_port(occurrence)),
  )
}

///|
/// Export an exact checked Result view of the retained acquisition. The
/// original capture and consumer liveness remain active throughout export.
pub fn start_captured_source_result_export(
  source : CapturedInputSource,
  occurrence : @execution.ManagedResultOccurrence,
  result_view : @execution.CompletedResultViewLimits,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[
  @execution.CompletedResultRelationExportPreparation,
  @execution.CompletedExportIssue,
] {
  @execution.start_completed_result_relation_export(
    @execution.restrict_completed_output(source.output, source.live),
    occurrence,
    result_view,
    max_rows,
    values,
    payload_wire,
    logical_wire,
    schema_limits,
    max_batch_bytes,
  )
}

///|
pub(all) enum CapturedSourceIssue {
  Unavailable
  Binding(@execution.ProducerBindingIssue)
  Completion(@execution.TrustedOutputIssue)
  Storage(@execution.ProducerReadIssue)
  Export(@execution.CompletedExportIssue)
  DependencyBodyLimit
}

///|
/// Read-only physical export of the completed capture, never a raw output that
/// bypasses observation liveness through ordinary producer binding.
pub fn captured_source_storage(
  source : CapturedInputSource,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[@execution.ProducerStorage, CapturedSourceIssue] {
  if !(source.live)() {
    return Err(Unavailable)
  }
  @execution.prepare_producer_storage(
    @execution.restrict_completed_output(source.output, source.live),
    max_entries,
    max_name_bytes,
  ).map_err(issue => Storage(issue))
}

///|
/// Export the exact observed Relation through the common bounded logical
/// identity path. The restricted output preserves issuer liveness while the
/// caller advances the export; this does not expose a raw completion handle.
pub fn prepare_captured_source_relation_export(
  source : CapturedInputSource,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
) -> Result[@execution.CompletedOutputExport, CapturedSourceIssue] {
  if !(source.live)() {
    return Err(Unavailable)
  }
  let output = @execution.restrict_completed_output(source.output, source.live)
  let exported = match source.owner {
    QueryCapture(_, _) | OrderedSourceCapture(_, _, _) =>
      @execution.prepare_completed_relation_export(
        output, max_rows, values, payload_wire, logical_wire, schema_limits, max_batch_bytes,
      )
    InputCapture(input) =>
      @execution.prepare_completed_source_input_relation_export(
        output,
        input.read,
        max_rows,
        values,
        payload_wire,
        logical_wire,
        schema_limits,
        max_batch_bytes,
      )
  }
  exported.map_err(issue => Export(issue))
}

///|
/// Encoder facts from the same retained canonical preimages. Rows and schema
/// fields are deliberately not represented as nesting depth.
pub struct CapturedSourceRelationDependencyUsage {
  priv bodies : (String, String)?
  logical_bytes : Int32
  logical_nodes : Int32
  schema_bytes : Int32
  schema_nodes : Int32
}

///|
/// Identity established by one complete bounded traversal of the captured
/// Relation. It describes observed input material, not Run admission or a
/// source authorization grant.
pub struct CapturedSourceRelationIdentity {
  origin : CapturedInputSource
  logical_relation_cid : String
  schema_cid : String
  row_count : Int32
  priv mut dependency_bodies : CapturedSourceRelationDependencyUsage?
}

///|
/// A completed identity belongs to the exact capture that issued it.
pub fn captured_source_relation_identity_matches_source(
  identity : CapturedSourceRelationIdentity,
  source : CapturedInputSource,
) -> Bool {
  (source.live)() &&
  physical_equal(identity.origin.output, source.output) &&
  physical_equal(identity.origin.owner, source.owner) &&
  physical_equal(identity.origin.program, source.program)
}

///|
/// Project the original Source identity from an already finished transfer
/// export. A Named Result projection, foreign capture or retired receipt
/// cannot stand in for this Source even when it has the same rows.
pub fn captured_source_relation_identity_from_export(
  source : CapturedInputSource,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Result[CapturedSourceRelationIdentity, CapturedSourceIssue] {
  if !@execution.completed_relation_export_is_unprojected(receipt) ||
    !captured_source_result_export_has_original(source, receipt) {
    return Err(Export(ForeignMaterial))
  }
  Ok(captured_source_export_identity(source, receipt, None))
}

///|
/// Compare the original completion even for a checked Result projection.
/// The receipt owner still controls availability and access to the rows.
pub fn captured_source_result_export_has_original(
  source : CapturedInputSource,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  @execution.completed_relation_export_has_output_identity(
    receipt,
    source.output,
  )
}

///|
fn captured_source_export_identity(
  source : CapturedInputSource,
  receipt : @execution.CompletedRelationExportReceipt,
  dependency_bodies : CapturedSourceRelationDependencyUsage?,
) -> CapturedSourceRelationIdentity {
  {
    origin: source,
    logical_relation_cid: @execution.logical_relation_cid(
      @execution.completed_relation_export_identity(receipt),
    ),
    schema_cid: @execution.relation_schema_cid(
      @execution.completed_relation_export_schema_identity(receipt),
    ),
    row_count: @execution.output_stream_identity(
      @execution.completed_relation_export_content(receipt),
    ).3,
    dependency_bodies,
  }
}

///|
pub fn captured_source_relation_logical_cid(
  identity : CapturedSourceRelationIdentity,
) -> String {
  identity.logical_relation_cid
}

///|
pub fn captured_source_relation_schema_cid(
  identity : CapturedSourceRelationIdentity,
) -> String {
  identity.schema_cid
}

///|
pub fn captured_source_relation_row_count(
  identity : CapturedSourceRelationIdentity,
) -> Int32 {
  identity.row_count
}

///|
/// Read immutable preimages retained by this exact capture's identity pass.
/// No second export or provider read is performed and liveness still applies.
pub fn captured_source_relation_dependency_bodies(
  identity : CapturedSourceRelationIdentity,
  source : CapturedInputSource,
) -> (String, String)? {
  if !captured_source_relation_identity_matches_source(identity, source) {
    return None
  }
  match identity.dependency_bodies {
    Some(original) => original.bodies
    None => None
  }
}

///|
/// Additional fixed retention for measured facts around the original optional
/// body tuple. The tuple/Some already belongs to its old constructor inventory;
/// only H2/R2/W5 is new. This DATA grants no capacity or source permission.
pub fn captured_source_relation_dependency_usage_capacity() -> @execution.ExecutionCapacity {
  let bytes = @execution.preparation_representation_cost({
    record_headers: 2L,
    reference_slots: 2L,
    scalar_words: 5L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  @execution.execution_capacity(bytes, bytes).unwrap()
}

///|
/// Borrow already measured facts only while this same original Source and its
/// retained bodies are available. Equal CIDs or equal contents are not custody.
/// This getter performs no encoding, parsing, hashing or resource acquisition.
pub fn captured_source_relation_dependency_usage(
  identity : CapturedSourceRelationIdentity,
  source : CapturedInputSource,
) -> CapturedSourceRelationDependencyUsage? {
  if !captured_source_relation_identity_matches_source(identity, source) ||
    identity.dependency_bodies is None {
    return None
  }
  identity.dependency_bodies
}

///|
pub const CAPTURED_SOURCE_MAX_DEPENDENCY_BODY_BYTES : Int32 = 16_777_216

///|
/// Complete the bounded Result identity export. Effect callers can explicitly
/// retain canonical dependency bodies during that same traversal; ordinary
/// callers retain no row frames. The byte limit covers both retained bodies.
pub fn identify_captured_source_relation(
  source : CapturedInputSource,
  max_rows : Int32,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema_limits : @execution.RelationSchemaIdentityLimits,
  max_batch_bytes : Int32,
  retain_body_bytes~ : Int32 = 0,
) -> Result[CapturedSourceRelationIdentity, CapturedSourceIssue] {
  if retain_body_bytes < 0 ||
    retain_body_bytes > CAPTURED_SOURCE_MAX_DEPENDENCY_BODY_BYTES {
    return Err(DependencyBodyLimit)
  }
  let stream = match
    prepare_captured_source_relation_export(
      source, max_rows, values, payload_wire, logical_wire, schema_limits, max_batch_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut more = true
  let chunks : Array[String] = []
  let mut remaining = retain_body_bytes
  if retain_body_bytes > 0 {
    remaining -= @utf8.encode("{\"sort\":\"relation\",\"value\":}").length()
  }
  while more {
    match @execution.next_completed_output_export(stream) {
      Ok(Some(chunk)) =>
        if retain_body_bytes > 0 {
          let size = @utf8.encode(chunk).length()
          if size > remaining {
            @execution.cancel_completed_output_export(stream)
            return Err(DependencyBodyLimit)
          }
          remaining -= size
          chunks.push(chunk)
        }
      Ok(None) => more = false
      Err(issue) => {
        @execution.cancel_completed_output_export(stream)
        return Err(Export(issue))
      }
    }
  }
  let (receipt, tail) = match
    @execution.finish_completed_relation_export(stream) {
    Ok(value) => value
    Err(issue) => {
      @execution.cancel_completed_output_export(stream)
      return Err(Export(issue))
    }
  }
  let dependency_bodies = if retain_body_bytes > 0 {
    let schema = @execution.relation_schema_wire(
      @execution.completed_relation_export_schema_identity(receipt),
    )
    let tail_bytes = @utf8.encode(tail).length()
    if tail_bytes > remaining ||
      @utf8.encode(schema).length() > remaining - tail_bytes {
      @execution.cancel_completed_relation_export_receipt(receipt)
      return Err(DependencyBodyLimit)
    }
    chunks.push(tail)
    Some(("{\"sort\":\"relation\",\"value\":" + chunks.join("") + "}", schema))
  } else {
    None
  }
  let dependency_bodies = if dependency_bodies is Some(_) {
    // Destructure each temporary usage tuple before requesting the next one:
    // no simultaneous extra pair of three-word tuple records is retained.
    let (logical_bytes, logical_nodes, _) = @execution.logical_relation_usage(
      @execution.completed_relation_export_identity(receipt),
    )
    let (schema_bytes, schema_nodes, _) = @execution.relation_schema_usage(
      @execution.completed_relation_export_schema_identity(receipt),
    )
    Some({
      bodies: dependency_bodies,
      logical_bytes,
      logical_nodes,
      schema_bytes,
      schema_nodes,
    })
  } else {
    None
  }
  let identity = captured_source_export_identity(
    source, receipt, dependency_bodies,
  )
  @execution.cancel_completed_relation_export_receipt(receipt)
  Ok(identity)
}

///|
pub fn captured_source_matches(
  source : CapturedInputSource,
  program : @context.ProgramSourceIdentity,
  owner : @lower.BoundPrepared,
) -> Bool {
  (source.live)() &&
  physical_equal(source.program, program) &&
  physical_equal(captured_source_bound_owner(source), owner)
}

///|
/// Read the original capture coordinate. The consumer's producer binding
/// checks availability when it borrows the output.
pub fn captured_query_source_step(
  source : CapturedInputSource,
  program : @context.ProgramSourceIdentity,
  owner : @lower.BoundPrepared,
) -> Int32? {
  guard physical_equal(source.program, program) &&
    source.owner is QueryCapture(query, _) &&
    physical_equal(query_sequence_owner(query), owner) &&
    @acquisition.query_acquisition_capture(query_sequence_requirement(query))
    is @pipeline.Step(step) else {
    return None
  }
  Some(step)
}

///|
/// Preserve the actual issuer's registration on its verified Query receipt.
pub fn bind_captured_query_registration(
  source : CapturedInputSource,
  registration : String,
) -> Result[CapturedInputSource, CapturedSourceIssue] {
  guard source.owner is QueryCapture(sequence, None) &&
    !registration.is_empty() &&
    (source.live)() else {
    return Err(Unavailable)
  }
  source.owner = QueryCapture(sequence, Some(registration))
  Ok(source)
}

///|
/// Match the same nominal Query and borrow its receiver-completed operations.
/// A recovered capture has the same operations and no live registration.
pub fn captured_query_receipt_operations(
  source : CapturedInputSource,
  original : @acquisition.QueryAcquisition,
) -> (Int32, Int32, String?)? {
  guard source.owner is QueryCapture(sequence, registration) &&
    physical_equal(query_sequence_requirement(sequence), original) &&
    @acquisition.query_acquisition_capture(original) is @pipeline.Step(select) &&
    (source.live)() else {
    return None
  }
  Some(
    (
      @acquisition.query_acquisition_filter_index(original),
      select,
      registration,
    ),
  )
}

///|
pub fn captured_source_available(source : CapturedInputSource) -> Bool {
  (source.live)()
}

///|
pub fn captured_source_matches_query(
  source : CapturedInputSource,
  query : QuerySequence,
) -> Bool {
  (source.live)() &&
  source.owner is QueryCapture(original, _) &&
  physical_equal(original, query)
}

///|
/// Restrict an already owned capture without replacing its original liveness
/// checks or copying its retained data. This cannot construct a new observation.
pub fn restrict_captured_source(
  source : CapturedInputSource,
  available : () -> Bool,
) -> CapturedInputSource {
  {
    program: source.program,
    owner: source.owner,
    output: source.output,
    live: fn() { available() && (source.live)() },
    wire_bytes: source.wire_bytes,
  }
}

///|
pub fn captured_source_row_count(source : CapturedInputSource) -> Int32? {
  if (source.live)() {
    Some(@execution.completed_row_count(source.output))
  } else {
    None
  }
}

///|
pub fn bind_captured_source(
  source : CapturedInputSource,
  receiver : @lower.BoundPrepared,
  input : Int32,
) -> Result[@execution.BoundProducerInput, CapturedSourceIssue] {
  if !(source.live)() {
    return Err(Unavailable)
  }
  @execution.bind_live_completed_input(
    receiver,
    input,
    captured_source_bound_owner(source),
    source.output,
    source.live,
  ).map_err(issue => Binding(issue))
}

///|
/// Bind a same-pipeline consumer to the exact captured step. The restricted
/// completion keeps the observation live during subsequent provider reads;
/// binding is neither a copy nor a transfer of the capture cleanup owner.
pub fn bind_captured_source_operation(
  source : CapturedInputSource,
  receiver : @lower.BoundPrepared,
  step : Int32,
  input : Int32,
) -> Result[@execution.BoundProducerInput, CapturedSourceIssue] {
  if !(source.live)() {
    return Err(Unavailable)
  }
  if source.owner is InputCapture(capture) {
    return @execution.bind_completed_source_input_operation(
      receiver,
      step,
      input,
      @execution.restrict_completed_output(source.output, source.live),
      capture.read,
    ).map_err(issue => Binding(issue))
  }
  @execution.bind_completed_operation_input(
    receiver,
    step,
    input,
    captured_source_bound_owner(source),
    @execution.restrict_completed_output(source.output, source.live),
  ).map_err(issue => Binding(issue))
}

///|
/// Trusted installed capture verifier, not a Program/Connector configuration
/// callback. P must be the implementation's exact completed observation proof.
/// The verifier returns owned completed material, never a success Bool or CID.
struct TrustedCapturePort[P] {
  owner : QuerySequence
  program : @context.ProgramSourceIdentity
  verify : (P) -> (@execution.CompletedOutput, Int32)?
}

///|
pub fn query_program_matches(
  sequence : QuerySequence,
  program : @context.ProgramSourceIdentity,
) -> Bool {
  let query = query_sequence_requirement(sequence)
  let requests = @acquisition.query_acquisition_owner(query)
  guard @acquisition.pipeline_request_at(
      requests,
      @acquisition.query_acquisition_source_index(query),
    )
    is Some(@acquisition.Direct(mode, _)) else {
    return false
  }
  let declaration = @acquisition.declaration(@acquisition.mode_input(mode))
  @context.program_identity_stage_requests(program, declaration.stage_index)
  is Some(expected) &&
  physical_equal(expected, requests)
}

///|
/// Host-private wiring. Installation grants no observation or execution success.
/// The installed verifier must check records, exact attempt and issuer lifetime.
pub fn[P] prepare_trusted_capture_port(
  owner : QuerySequence,
  program : @context.ProgramSourceIdentity,
  verify : (P) -> (@execution.CompletedOutput, Int32)?,
) -> Result[TrustedCapturePort[P], CapturedSourceIssue] {
  if !query_program_matches(owner, program) {
    return Err(Unavailable)
  }
  Ok({ owner, program, verify, })
}

///|
pub fn[P] capture_verified_source(
  port : TrustedCapturePort[P],
  proof : P,
) -> Result[CapturedInputSource, CapturedSourceIssue] {
  guard (port.verify)(proof) is Some((output, wire_bytes)) &&
    wire_bytes >= 0 &&
    @execution.completed_output_matches_port(
      output,
      query_sequence_owner(port.owner),
      @acquisition.query_acquisition_capture(
        query_sequence_requirement(port.owner),
      ),
    ) else {
    return Err(Unavailable)
  }
  let live = fn() {
    match (port.verify)(proof) {
      Some((current, bytes)) =>
        physical_equal(current, output) &&
        bytes == wire_bytes &&
        @execution.completed_output_matches_port(
          current,
          query_sequence_owner(port.owner),
          @acquisition.query_acquisition_capture(
            query_sequence_requirement(port.owner),
          ),
        )
      None => false
    }
  }
  Ok({
    owner: QueryCapture(port.owner, None),
    program: port.program,
    output,
    live,
    wire_bytes,
  })
}

///|
/// Cut only retained preimage aliases after the actual consumer/Store lifetime
/// has ended. Logical identity and the original Source capture stay unchanged;
/// this is neither physical cleanup nor permission to repeat a read.
pub fn clear_captured_source_relation_dependency_bodies(
  identity : CapturedSourceRelationIdentity,
) -> Unit {
  identity.dependency_bodies = None
}
