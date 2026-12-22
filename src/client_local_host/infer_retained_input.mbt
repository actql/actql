///|
/// The saved row words are borrowed until the existing readmission copy point.
pub trait ClientInferRetainedRows {
  fn infer_retained_row_count(Self) -> Int32
  fn infer_retained_row_at(Self, Int32) -> String
  fn copy_infer_retained_rows(Self) -> Array[String]
}

///|
pub impl ClientInferRetainedRows for Array[String] with fn infer_retained_row_count(
  self,
) {
  self.length()
}

///|
pub impl ClientInferRetainedRows for Array[String] with fn infer_retained_row_at(
  self,
  index,
) {
  self[index]
}

///|
pub impl ClientInferRetainedRows for Array[String] with fn copy_infer_retained_rows(
  self,
) {
  self.copy()
}

///|
pub impl ClientInferRetainedRows for FixedArray[String] with fn infer_retained_row_count(
  self,
) {
  self.length()
}

///|
pub impl ClientInferRetainedRows for FixedArray[String] with fn infer_retained_row_at(
  self,
  index,
) {
  self[index]
}

///|
pub impl ClientInferRetainedRows for FixedArray[String] with fn copy_infer_retained_rows(
  self,
) {
  Array::from_fixed_array(self)
}

///|
pub impl ClientInferRetainedRows for ReadOnlyArray[String] with fn infer_retained_row_count(
  self,
) {
  self.length()
}

///|
pub impl ClientInferRetainedRows for ReadOnlyArray[String] with fn infer_retained_row_at(
  self,
  index,
) {
  self[index]
}

///|
pub impl ClientInferRetainedRows for ReadOnlyArray[String] with fn copy_infer_retained_rows(
  self,
) {
  Array::from_iter(self.iter())
}

///|
/// A bounded view of the exact pre-INFER completion. Exported bytes describe
/// the completed occurrence but do not prove durable Store custody.
pub struct ClientInferRetainedInputExport {
  input : @execution.CompletedOutput
  facts : @execution.RetainedReadmissionFacts
  evidence : @execution.RetainedCompletionEvidence
  binding : String
  descriptor_wire : String
  rows : Array[String]
}

///|
/// The receiving instance borrows authenticated durable custody. Reclaiming
/// it revokes local consumers without deleting any retained Store original.
priv struct ClientInferRetainedInput {
  output : @execution.CompletedOutput
  live : Ref[Bool]
}

///|
pub(all) enum ClientInferRetainedInputIssue {
  BindingMismatch
  InvalidDescriptor
  CustodyUnavailable
  Export(@execution.CompletedExportIssue)
  Evidence(@execution.RetainedCompletionEvidenceIssue)
  Content(@execution.RetainedContentReadIssue)
  Readmission(@execution.TrustedOutputIssue)
  Import(@execution.CompletedImportIssue)
}

///|
fn infer_retained_descriptor_wire(
  value : @execution.RetainedCompletionDescriptor,
) -> String? {
  let document : Json = {
    "version": "actql-host-model-input-completion/0.1",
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
pub fn read_client_infer_retained_input_descriptor(
  wire : String,
) -> Result[
  @execution.RetainedCompletionDescriptor,
  ClientInferRetainedInputIssue,
] {
  if wire.length() > 8192 {
    return Err(InvalidDescriptor)
  }
  let value = @identity.from_json(@json.parse(wire), 128, 8, 8192) catch {
    _ => return Err(InvalidDescriptor)
  }
  guard @identity.object_field_count(value) == Some(12) &&
    @identity.object_field(value, "version")
    is Some(String("actql-host-model-input-completion/0.1")) &&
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
    return Err(InvalidDescriptor)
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
  if infer_retained_descriptor_wire(descriptor) != Some(wire) {
    return Err(InvalidDescriptor)
  }
  Ok(descriptor)
}

///|
/// Conversion of a live completion issued by the existing execution owner.
/// A complete export receipt and retained-completion evidence are both kept;
/// descriptor or content equality cannot recreate this live export token.
pub fn export_client_infer_retained_input(
  input : @execution.CompletedOutput,
  binding : String,
) -> Result[ClientInferRetainedInputExport, ClientInferRetainedInputIssue] {
  export_client_infer_retained_input_owned(input, binding, 100)
}

///|
fn export_client_infer_retained_input_owned(
  input : @execution.CompletedOutput,
  binding : String,
  max_rows : Int32,
  facts~ : @execution.RetainedReadmissionFacts? = None,
) -> Result[ClientInferRetainedInputExport, ClientInferRetainedInputIssue] {
  if binding.is_empty() || binding.length() > 262144 {
    return Err(BindingMismatch)
  }
  let facts = match facts {
    Some(value) => value
    None =>
      match @execution.retained_input_facts(input) {
        Ok(value) => value
        Err(_) => return Err(BindingMismatch)
      }
  }
  let stream = match
    @execution.prepare_completed_output_export(
      input,
      Int32::min(max_rows, @execution.retained_readmission_rows(facts)),
      source_capture_values(),
      source_capture_wire(),
      1000000,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Export(issue))
  }
  let rows : Array[String] = []
  while true {
    match
      @execution.next_completed_output_export_canonical_row(
        stream, 100000, 100, 1000000,
      ) {
      Ok(Some((_, batch, _))) => rows.push(batch[1:].to_owned())
      Ok(None) => break
      Err(issue) => {
        @execution.cancel_completed_output_export(stream)
        return Err(Export(issue))
      }
    }
  }
  let (receipt, _) = match @execution.finish_completed_output_export(stream) {
    Ok(value) => value
    Err(issue) => {
      @execution.cancel_completed_output_export(stream)
      return Err(Export(issue))
    }
  }
  let handle = @execution.retain_admitted_output_stream(
    @execution.completed_export_content(receipt),
    (),
    fn() { @execution.completed_output_available(input) },
  )
  let retained = match
    @execution.bind_completed_output_export(
      receipt,
      @execution.retained_output_material(handle),
    ) {
    Ok(value) => value
    Err(issue) => {
      @execution.cancel_completed_export_receipt(receipt)
      return Err(Export(issue))
    }
  }
  let evidence = match
    @execution.retain_completion_evidence_with_facts(retained, facts) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let descriptor = match
    @execution.retained_completion_descriptor_with_facts(evidence, facts) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  guard infer_retained_descriptor_wire(descriptor) is Some(descriptor_wire) else {
    return Err(InvalidDescriptor)
  }
  Ok({ input, facts, evidence, binding, descriptor_wire, rows, })
}

///|
pub fn client_infer_retained_input_export_matches(
  value : ClientInferRetainedInputExport,
  input : @execution.CompletedOutput,
) -> Bool {
  physical_equal(value.input, input) &&
  @execution.completed_output_available(input) &&
  @execution.retained_completion_matches_output(value.evidence, input)
}

///|
pub fn client_infer_retained_input_export_facts(
  value : ClientInferRetainedInputExport,
) -> @execution.RetainedReadmissionFacts {
  value.facts
}

///|
pub fn client_infer_retained_input_export_binding(
  value : ClientInferRetainedInputExport,
) -> String {
  value.binding
}

///|
pub fn client_infer_retained_input_export_descriptor(
  value : ClientInferRetainedInputExport,
) -> String {
  value.descriptor_wire
}

///|
pub fn client_infer_retained_input_export_rows(
  value : ClientInferRetainedInputExport,
) -> Array[String] {
  value.rows.copy()
}

///|
pub fn client_infer_retained_input_export_rows_fixed(
  value : ClientInferRetainedInputExport,
) -> FixedArray[String] {
  let rows = FixedArray::make(value.rows.length(), "")
  for index, row in value.rows {
    rows[index] = row
  }
  rows
}

///|
/// Additional receiving-proof transport overlaps the original Content output.
/// Use the export owner's exact fixed limits, and retain the row text plus
/// binding/descriptor until the existing Model input custody finishes cleanup.
fn client_content_completion_export_capacity() -> @execution.ExecutionCapacity? {
  guard @local.local_export_retention_capacity({
      max_rows: CLIENT_CONTENT_COMPLETION_ROWS,
      values: source_capture_values(),
      wire: source_capture_wire(),
      max_batch_bytes: 1000000,
    })
    is Some(exporting) else {
    return None
  }
  let retained = 8L * (1000000L + 2L * 8192L) +
    64L * (CLIENT_CONTENT_COMPLETION_ROWS.to_int64() + 128L)
  @execution.execution_capacity(retained, retained + exporting)
}

///|
/// Export the actual Content producer while its original completion is live.
/// Its original generation, Run definition and Store binding authenticate this
/// record when the Model input owner persists it. Saved JSON alone cannot issue
/// a completion or grant readmission authority.
pub fn export_client_content_generation_output(
  generation : @publication_host.ClientSerializationGeneration,
  run : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  store_cid : String,
) -> Result[ClientInferRetainedInputExport, ClientInferRetainedInputIssue] {
  guard @publication_host.client_serialization_generation_output_for(
      generation, run,
    )
    is Some(output) &&
    @publication_host.client_compiled_run_serialization(run) is Some(component) &&
    client_content_completion_binding(generation, run, definition, store_cid)
    is Some(binding) else {
    return Err(BindingMismatch)
  }
  let exported = match
    export_client_infer_retained_input_owned(
      output,
      binding,
      CLIENT_CONTENT_COMPLETION_ROWS,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The descriptor comes from the existing live export owner, not a predicted
  // completion assembled from the generated reference's envelope.
  let descriptor = @execution.retained_completion_descriptor(exported.evidence)
  if descriptor.output_step != component.step ||
    !client_infer_retained_input_export_matches(exported, output) {
    return Err(BindingMismatch)
  }
  Ok(exported)
}

///|
fn client_content_completion_binding(
  generation : @publication_host.ClientSerializationGeneration,
  run : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  store_cid : String,
) -> String? {
  guard @publication_host.client_serialization_generation_capture_for(
      generation, run, definition,
    )
    is Some(_) &&
    @publication_host.client_compiled_run_serialization(run) is Some(component) &&
    @publication_host.client_serialization_generation_recovery_bindings(
      generation, run, store_cid,
    )
    is Some(bindings) &&
    bindings.length() == 3 else {
    return None
  }
  let binding_document : Json = [
    "actql-host-content-producer-completion/0.1",
    @publication.publication_contract_identity(definition),
    bindings[2].1,
    store_cid,
    component.task,
    component.step,
  ]
  let binding_value = @identity.from_json(binding_document, 32, 4, 8192) catch {
    _ => return None
  }
  let binding = @identity.stringify_value(binding_value, 8192, 32, 4) catch {
    _ => return None
  }
  Some(binding)
}

///|
/// Readmission consumes exact stored bytes under a Host-authenticated original
/// Run/scope/input binding. The trusted callback must keep that Store custody
/// available; it is not supplied by a Program or by a provider response.
fn[R : ClientInferRetainedRows] restore_client_infer_retained_input(
  sequence : @execution.GeneratedSequence,
  infer_step : Int32,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  supplied_rows : R,
  custody_available : () -> Bool,
  reference_issuer? : @admitted.ReferenceIssuer,
  original_read~ : ClientInferOriginalInputRead? = None,
) -> Result[ClientInferRetainedInput, ClientInferRetainedInputIssue] {
  let owner = @execution.generated_sequence_owner(sequence)
  guard @lower.node_at(@lower.bound_preparation(owner), infer_step)
    is Some(node) &&
    @lower.payload(node) is @lower.Infer(_) &&
    @lower.node_input_target(node, 0) == Some(@pipeline.Step(infer_step - 1)) else {
    return Err(BindingMismatch)
  }
  restore_client_retained_completion(
    @execution.generated_completion_preparation(sequence),
    infer_step - 1,
    expected_binding,
    saved_binding,
    descriptor_wire,
    supplied_rows,
    custody_available,
    reference_issuer?,
    original_read~,
  )
}

///|
/// One receiving retention owner for both Model input and its Content producer.
/// The caller selects metadata only; original completion and byte custody must
/// still be authenticated before the exact stored rows are readmitted.
fn[R : ClientInferRetainedRows] restore_client_retained_completion(
  preparation : @execution.CompletionPreparation,
  output_step : Int32,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  supplied_rows : R,
  custody_available : () -> Bool,
  reference_issuer? : @admitted.ReferenceIssuer,
  value_work_limit~ : Int32? = None,
  report_work~ : (Int64) -> Unit = fn(_) { () },
  original_read~ : ClientInferOriginalInputRead? = None,
) -> Result[ClientInferRetainedInput, ClientInferRetainedInputIssue] {
  if original_read is Some(original) {
    // The fixed descriptor codec is paid before its first JSON/tree decoder.
    // Its existing128-node/8-depth grammar remains bounded on malformed data.
    let bytes = 3L * descriptor_wire.length().to_int64()
    guard bytes > 0L &&
      bytes <= 24576L &&
      program_artifact_parse_layout((bytes.to_int(), 128, 8)) is Some(metadata) &&
      @execution.compose_preparation_representation([
        metadata.value,
        metadata.temporary,
      ])
      is Some(metadata) &&
      @execution.preparation_representation_cost(metadata) is Some(bytes) &&
      @execution.checked_preparation_add_product(
        bytes,
        @execution.retained_readmission_facts_control_bytes(),
        1L,
      )
      is Some(bytes) &&
      @execution.execution_capacity(bytes, bytes) is Some(next) &&
      grow_original_infer_retained_input(original, next) else {
      return Err(CustodyUnavailable)
    }
  }
  let descriptor = match
    read_client_infer_retained_input_descriptor(descriptor_wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if expected_binding.is_empty() ||
    expected_binding.length() > 262144 ||
    expected_binding != saved_binding ||
    (original_read is None && supplied_rows.infer_retained_row_count() > 100) ||
    descriptor.rows != supplied_rows.infer_retained_row_count() ||
    descriptor.output_step != output_step {
    return Err(BindingMismatch)
  }
  if !custody_available() {
    return Err(CustodyUnavailable)
  }
  let facts = match
    @execution.prepare_retained_readmission_facts(
      preparation,
      descriptor,
      supplied_rows.infer_retained_row_count(),
      { producer_inputs: None, schema_columns: None, name_bytes: Some(10000), },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Readmission(issue))
  }
  let values = source_capture_values()
  let values = match value_work_limit {
    None => values
    Some(limit) => {
      if limit < 0 {
        return Err(InvalidDescriptor)
      }
      { ..values, max_work: Int32::min(values.max_work, limit), }
    }
  }
  let max_rows = match original_read {
    None => @execution.retained_readmission_rows(facts)
    Some(original) => {
      let mut text = 0L
      for index in 0..<supplied_rows.infer_retained_row_count() {
        let row = supplied_rows.infer_retained_row_at(index)
        text += row.length().to_int64()
      }
      guard text <= 2147483647L &&
        client_infer_retained_input_facts_capacity(
          facts,
          descriptor.bytes,
          descriptor.nodes,
          descriptor.depth,
          text.to_int(),
        )
        is Some(next) &&
        grow_original_infer_retained_input(original, next) &&
        custody_available() else {
        return Err(CustodyUnavailable)
      }
      @execution.retained_readmission_rows(facts)
    }
  }
  let decode = if original_read is Some(_) {
    // Invalid descriptor/row pairs cannot construct beyond the same admitted
    // geometry before their existing content-identity refusal.
    {
      ..source_capture_decode(),
      max_bytes: Int32::min(
        source_capture_decode().max_bytes,
        Int32::max(1, descriptor.bytes),
      ),
      max_nodes: Int32::min(
        source_capture_decode().max_nodes,
        Int32::max(1, descriptor.nodes),
      ),
      max_text_bytes: Int32::min(
        source_capture_decode().max_text_bytes,
        Int32::max(1, descriptor.bytes),
      ),
    }
  } else {
    source_capture_decode()
  }
  let rows = supplied_rows.copy_infer_retained_rows()
  let reader = match
    @execution.prepare_retained_content_read(
      preparation,
      descriptor,
      max_rows,
      values,
      source_capture_wire(),
      1000000,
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
    report_work(@execution.retained_content_read_cumulative_work(reader))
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
  report_work(read_work)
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
  let importing = match
    @execution.prepare_completed_output_import(
      restored,
      max_rows,
      values,
      source_capture_wire(),
      1000000,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Import(issue))
  }
  for row in rows {
    if !available() {
      @execution.cancel_completed_output_import(importing) |> ignore
      return Err(CustodyUnavailable)
    }
    let appended = @execution.append_completed_output_import_wire(
      importing,
      row,
      decode,
      reference_issuer?,
    )
    report_work(
      read_work + @execution.completed_output_import_cumulative_work(importing),
    )
    match appended {
      Ok(_) => ()
      Err(issue) => {
        @execution.cancel_completed_output_import(importing) |> ignore
        return Err(Import(issue))
      }
    }
  }
  let finished = @execution.finish_completed_output_import(importing)
  report_work(
    read_work + @execution.completed_output_import_cumulative_work(importing),
  )
  let output = match finished {
    Ok(value) => value
    Err(issue) => return Err(Import(issue))
  }
  if !available() {
    return Err(CustodyUnavailable)
  }
  Ok({ output, live, })
}

///|
fn close_client_infer_retained_input(value : ClientInferRetainedInput) -> Bool {
  let was_live = value.live.val
  value.live.val = false
  was_live
}

///|
/// Prepare only the checked sequence, then restore its original completed
/// prefix. No Local execution, Source open, or model invocation occurs here.
pub fn start_client_restored_infer_input(
  prepared : @publication_host.PreparedClientProgram,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  rows : Array[String],
  custody_available : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  mapping : @execution.InferPreparationLimits,
  fragment_body~ : String? = None,
  ordered_body~ : String? = None,
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[ClientInferInputExecution, ClientInferInputIssue] {
  start_client_restored_infer_input_rows(
    prepared,
    task,
    step,
    installed_contracts,
    values_body,
    expected_binding,
    saved_binding,
    descriptor_wire,
    rows,
    custody_available,
    execution,
    mapping,
    fragment_body~,
    ordered_body~,
    reference_issuer?,
  )
}

///|
pub fn[R : ClientInferRetainedRows] start_client_restored_infer_input_rows(
  prepared : @publication_host.PreparedClientProgram,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  rows : R,
  custody_available : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  mapping : @execution.InferPreparationLimits,
  fragment_body~ : String? = None,
  ordered_body~ : String? = None,
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[ClientInferInputExecution, ClientInferInputIssue] {
  if execution.max_work < 0 ||
    mapping.max_work < 0 ||
    rows.infer_retained_row_count() > execution.rows.max_rows {
    return Err(InvalidLimits)
  }
  guard prepare_client_infer_prefix(
      prepared,
      task,
      step,
      installed_contracts,
      values_body,
      fragment_body~,
      ordered_body~,
    )
    is Some(sequence) else {
    return Err(UnsupportedProgram)
  }
  start_client_restored_infer_input_sequence(
    sequence,
    step,
    expected_binding,
    saved_binding,
    descriptor_wire,
    rows,
    custody_available,
    mapping,
    reference_issuer?,
  )
}

///|
/// The composed caller supplies its original checked prefix, not a freshly
/// evaluated substitute. Its actual restored input still uses the same mapper.
pub fn start_client_restored_composed_infer_input(
  occurrence : @publication_host.ClientInferOccurrence,
  sequence : @execution.GeneratedSequence,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  rows : Array[String],
  custody_available : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  mapping : @execution.InferPreparationLimits,
  reference_issuer? : @admitted.ReferenceIssuer,
  original_read~ : ClientInferOriginalInputRead? = None,
) -> Result[ClientInferInputExecution, ClientInferInputIssue] {
  start_client_restored_composed_infer_input_rows(
    occurrence,
    sequence,
    expected_binding,
    saved_binding,
    descriptor_wire,
    rows,
    custody_available,
    execution,
    mapping,
    reference_issuer?,
    original_read~,
  )
}

///|
pub fn[R : ClientInferRetainedRows] start_client_restored_composed_infer_input_rows(
  occurrence : @publication_host.ClientInferOccurrence,
  sequence : @execution.GeneratedSequence,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  rows : R,
  custody_available : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  mapping : @execution.InferPreparationLimits,
  reference_issuer? : @admitted.ReferenceIssuer,
  original_read~ : ClientInferOriginalInputRead? = None,
) -> Result[ClientInferInputExecution, ClientInferInputIssue] {
  let (_, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  if execution.max_work < 0 ||
    mapping.max_work < 0 ||
    rows.infer_retained_row_count() > execution.rows.max_rows ||
    !physical_equal(
      @publication_host.client_infer_occurrence_preparation(occurrence),
      @execution.generated_sequence_owner(sequence),
    ) ||
    @execution.generated_sequence_step_count(sequence) != step {
    return Err(UnsupportedProgram)
  }
  for index in 0..<step {
    if @execution.generated_sequence_step_index_at(sequence, index) !=
      Some(index) {
      return Err(UnsupportedProgram)
    }
  }
  start_client_restored_infer_input_sequence(
    sequence,
    step,
    expected_binding,
    saved_binding,
    descriptor_wire,
    rows,
    custody_available,
    mapping,
    reference_issuer?,
    original_read~,
  )
}

///|
fn[R : ClientInferRetainedRows] start_client_restored_infer_input_sequence(
  sequence : @execution.GeneratedSequence,
  step : Int32,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  rows : R,
  custody_available : () -> Bool,
  limits : @execution.InferPreparationLimits,
  reference_issuer? : @admitted.ReferenceIssuer,
  original_read~ : ClientInferOriginalInputRead? = None,
) -> Result[ClientInferInputExecution, ClientInferInputIssue] {
  let owner = @execution.generated_sequence_owner(sequence)
  guard @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) &&
    @lower.payload(node) is @lower.Infer(infer) &&
    @lower.node_input_target(node, 0) is Some(target) else {
    return Err(UnsupportedProgram)
  }
  let expressions = match
    @lower.prepare_infer_inputs(
      infer,
      @lower.parameter_bindings(owner),
      @publication_host.client_standard_values_sequence_limits().expressions,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Preparation(issue))
  }
  let retained = match
    restore_client_infer_retained_input(
      sequence,
      step,
      expected_binding,
      saved_binding,
      descriptor_wire,
      rows,
      custody_available,
      reference_issuer?,
      original_read~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(RetainedInput(issue))
  }
  let bound = match
    @execution.bind_infer_completed_input(
      expressions,
      owner,
      target,
      retained.output,
    ) {
    Ok(value) => value
    Err(issue) => {
      close_client_infer_retained_input(retained) |> ignore
      return Err(Mapping(issue))
    }
  }
  let control = @bounded.control()
  let mapping = match
    @execution.start_infer_rows_preparation(control, bound, limits) {
    Ok(value) => value
    Err(issue) => {
      close_client_infer_retained_input(retained) |> ignore
      return Err(Mapping(issue))
    }
  }
  Ok({
    prefix: None,
    producer_inputs: [],
    retained_input: Some(retained),
    sequence: Some(sequence),
    infer_step: step,
    owner,
    target,
    expressions,
    limits,
    control,
    mapping: Some(mapping),
    rows: None,
    completed_input: Some(retained.output),
    prefix_done: true,
    stopped: false,
    cancelled: false,
    reclaimed: false,
    work: 0L,
  })
}

///|
/// Restore the original generated-Content Model input through the existing
/// retained completion and Infer mapper. The generation is borrowed evidence,
/// never a substitute encoder completion or permission to dispatch a Model.
pub fn start_client_restored_serialized_infer_input(
  prepared : @publication_host.PreparedClientProgram,
  run : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
  occurrence : @publication_host.ClientInferOccurrence,
  generation : @publication.BoundContentGeneration,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  rows : Array[String],
  custody_available : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  mapping : @execution.InferPreparationLimits,
  fragment_body~ : String? = None,
  ordered_body~ : String? = None,
) -> Result[ClientInferInputExecution, ClientInferInputIssue] {
  start_client_restored_serialized_infer_input_rows(
    prepared,
    run,
    definition,
    plan,
    occurrence,
    generation,
    installed_contracts,
    values_body,
    expected_binding,
    saved_binding,
    descriptor_wire,
    rows,
    custody_available,
    execution,
    mapping,
    fragment_body~,
    ordered_body~,
  )
}

///|
pub fn[R : ClientInferRetainedRows] start_client_restored_serialized_infer_input_rows(
  prepared : @publication_host.PreparedClientProgram,
  run : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
  occurrence : @publication_host.ClientInferOccurrence,
  generation : @publication.BoundContentGeneration,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  expected_binding : String,
  saved_binding : String,
  descriptor_wire : String,
  rows : R,
  custody_available : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  mapping : @execution.InferPreparationLimits,
  fragment_body~ : String? = None,
  ordered_body~ : String? = None,
) -> Result[ClientInferInputExecution, ClientInferInputIssue] {
  if execution.max_work < 0 ||
    mapping.max_work < 0 ||
    rows.infer_retained_row_count() > execution.rows.max_rows ||
    !@publication_host.client_serialization_recovery_matches_infer(
      run, definition, plan, occurrence, generation,
    ) {
    return Err(UnsupportedProgram)
  }
  guard @publication_host.client_compiled_run_serialization(run)
    is Some(component) &&
    @publication.bound_content_generation_reference_reissuer(generation)
    is Some(issuer) &&
    prepare_client_restored_serialization_sequence(
      prepared,
      occurrence,
      component.step,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
    )
    is Some(sequence) else {
    return Err(UnsupportedProgram)
  }
  let (_, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  start_client_restored_infer_input_sequence(
    sequence,
    step,
    expected_binding,
    saved_binding,
    descriptor_wire,
    rows,
    () => {
      custody_available() &&
      @publication.bound_content_generation_value(generation) is Some(_)
    },
    mapping,
    reference_issuer=issuer,
  )
}
