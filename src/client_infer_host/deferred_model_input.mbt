///|
/// The exact pre-INFER export and its canonical body. This value carries
/// neither Store acknowledgement nor dispatch authority.
pub struct CapturedModelInput {
  input_export : @input.ClientInferRetainedInputExport
  receipt : @publication_host.ClientModelCapturedInputReceipt
  body : Bytes
  priv scope : @publication.BoundModelInvocationScope
  priv submission : @canonical.CanonicalValue
  priv submitted_cid : String
}

///|
fn emit_deferred_model_text(
  writer : @encode.Writer,
  key : String,
  value : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, key)
  @encode.string_value(writer, value)
}

///|
fn emit_deferred_model_input(
  scope : @publication.BoundModelInvocationScope,
  original_run : String,
  exported : @input.ClientInferRetainedInputExport,
  snapshot : String,
  submission : @canonical.CanonicalValue,
  writer : @encode.Writer,
  evaluation : ClientPreparedModelEvaluationInput?,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  emit_deferred_model_text(writer, "binding", exported.binding)
  emit_deferred_model_text(writer, "callScopeSnapshotWire", snapshot)
  emit_deferred_model_text(writer, "descriptorWire", exported.descriptor_wire)
  if evaluation is Some(input) {
    @encode.key(writer, "evaluation")
    input.emit(scope, writer)
  }
  emit_deferred_model_text(
    writer,
    "inputArtifactCid",
    @publication.model_invocation_scope_input_cid(scope),
  )
  @encode.key(writer, "originals")
  @publication.emit_bound_model_scope_originals(scope, original_run, writer)
  @encode.key(writer, "rows")
  @encode.begin_array(writer)
  for row in exported.rows {
    @encode.string_value(writer, row)
  }
  @encode.end_array(writer)
  emit_deferred_model_text(
    writer,
    "scopeCid",
    @publication.model_invocation_scope_cid(scope),
  )
  @encode.key(writer, "submission")
  @canonical.emit_value(submission, writer)
  emit_deferred_model_text(writer, "version", "actql-installed-model-input/0.1")
  @encode.end_object(writer)
}

///|
fn emit_deferred_model_continuation(
  scope : @publication.BoundModelInvocationScope,
  receipt : @publication_host.ClientModelCapturedInputReceipt,
  submission : @canonical.CanonicalValue,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "receipt")
  @encode.begin_object(writer)
  emit_deferred_model_text(writer, "cid", receipt.cid)
  emit_deferred_model_text(writer, "ownerId", receipt.owner_id)
  emit_deferred_model_text(
    writer,
    "runDefinitionCid",
    receipt.run_definition_cid,
  )
  emit_deferred_model_text(writer, "runId", receipt.run_id)
  @encode.end_object(writer)
  emit_deferred_model_text(
    writer,
    "scopeCid",
    @publication.model_invocation_scope_cid(scope),
  )
  @encode.key(writer, "submission")
  @canonical.emit_value(submission, writer)
  emit_deferred_model_text(
    writer, "version", "actql-installed-model-continuation/0.1",
  )
  @encode.end_object(writer)
}

///|
fn write_deferred_model_wire(
  maximum : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Result[String, @input.ClientInferRetainedInputIssue] {
  try {
    let meter = @encode.measuring_writer(maximum, 100000, 64)
    emit(meter)
    let (bytes, nodes, depth) = @encode.observed_writer_usage(meter)
    if !fund(bytes, nodes, depth) {
      return Err(CustodyUnavailable)
    }
    let writer = @encode.writer(maximum, 100000, 64)
    emit(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(InvalidDescriptor)
  }
}

///|
/// Borrow the live completion in the originating Request before its first
/// Entry or approval wait. Its original materialization is single-use.
pub fn export_original_model_captured_input(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
) -> Result[
  @input.ClientInferRetainedInputExport,
  @input.ClientInferRetainedInputIssue,
] {
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    @publication.model_fixed_input_binding(scope) is Ok(binding) else {
    return Err(BindingMismatch)
  }
  export_prepared_input(active, prepared, binding)
}

///|
/// Seal the already exported rows on the original Read's funded writer.
/// The writer never reacquires the underlying rows or reads a ContentRef.
pub fn seal_original_model_captured_input(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  submitted : @publication_host.ClientSubmittedIntent,
  exported : @input.ClientInferRetainedInputExport,
  fund : (Int32, Int32, Int32) -> Bool,
  evaluation~ : ClientPreparedModelEvaluationInput? = None,
) -> Result[CapturedModelInput, @input.ClientInferRetainedInputIssue] {
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    @publication.model_fixed_input_binding(scope) is Ok(binding) &&
    @input.client_infer_retained_input_export_binding(exported) == binding &&
    prepared_input_export_matches(active, prepared, exported) &&
    prepared_input_scope_snapshot(active, prepared) is Ok(snapshot) else {
    return Err(BindingMismatch)
  }
  let extent : @publication.PrivateEvidenceExtent = @publication.ModelInput
  let maximum = extent.limit()
  let submission_wire = @publication_host.client_submitted_intent_wire(
    submitted,
  )
  guard @publication_host.client_model_captured_input_extent(submission_wire)
    is Some(bytes) &&
    fund(bytes, Int32::min(bytes, 100000), 64) &&
    @source.parse_json_bytes_preserving(@utf8.encode(submission_wire), {
      max_input_bytes: maximum,
      max_nodes: 100000,
      max_depth: 64,
    })
    is Ok(data) else {
    return Err(CustodyUnavailable)
  }
  let submission = @canonical.from_source(
    data,
    100000,
    64,
    bytes,
    data_keys=true,
  ) catch {
    _ => return Err(InvalidDescriptor)
  }
  guard @publication.bound_model_scope_original_wire(scope, maximum, fund)
    is Ok(original_run) else {
    return Err(InvalidDescriptor)
  }
  let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
    scope,
  )
  write_deferred_model_wire(maximum, fund, writer => {
    emit_deferred_model_input(
      scope, original_run, exported, snapshot, submission, writer, evaluation,
    )
  }).bind(wire => {
    guard prepared_input_export_matches(active, prepared, exported) else {
      return Err(CustodyUnavailable)
    }
    let body = @utf8.encode(wire)
    let receipt = @publication_host.client_model_captured_input_receipt(
      run_id, definition_cid, body,
    )
    Ok({
      input_export: exported,
      receipt,
      body,
      scope,
      submission,
      submitted_cid: @publication_host.client_submitted_intent_cid(submitted),
    })
  })
}

///|
/// Before borrowing the sealed body, check the current CallSet and exact
/// submitted intent again. A different completion with equal bytes cannot
/// stand in for the live exporter.
pub fn CapturedModelInput::matches(
  self : Self,
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  submitted : @publication_host.ClientSubmittedIntent,
) -> Bool {
  self.submitted_cid == @publication_host.client_submitted_intent_cid(submitted) &&
  @model.prepared_model_scope(prepared) is Some(scope) &&
  physical_equal(scope, self.scope) &&
  prepared_input_export_matches(active, prepared, self.input_export)
}

///|
/// A delegated wait appends its continuation to the same sealed input.
pub fn CapturedModelInput::continuation(
  self : Self,
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  submitted : @publication_host.ClientSubmittedIntent,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[String, @input.ClientInferRetainedInputIssue] {
  guard active.dispatch_admission is None &&
    self.matches(active, prepared, submitted) else {
    return Err(BindingMismatch)
  }
  let extent : @publication.PrivateEvidenceExtent = @publication.ModelInput
  write_deferred_model_wire(extent.limit(), fund, writer => {
    emit_deferred_model_continuation(
      self.scope,
      self.receipt,
      self.submission,
      writer,
    )
  })
}
