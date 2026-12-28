///|
/// Prepared from the exact live pre-INFER completion. This token is not a
/// Store acknowledgement and does not authorize a call.
pub struct DeferredModelInput {
  input_export : @input.ClientInferRetainedInputExport
  receipt : @publication_host.ClientModelCapturedInputReceipt
  body : Bytes
  continuation_wire : String
}

///|
pub struct CapturedModelInput {
  input_export : @input.ClientInferRetainedInputExport
  receipt : @publication_host.ClientModelCapturedInputReceipt
  body : Bytes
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
/// Retain the same Model scope and submitted intent in the existing fixed
/// input and continuation formats. The caller funds physical custody and
/// rechecks the live exporter before accepting a Store acknowledgement.
pub fn prepare_deferred_model_input(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  submitted : @publication_host.ClientSubmittedIntent,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[DeferredModelInput, @input.ClientInferRetainedInputIssue] {
  guard active.dispatch_admission is None else { return Err(BindingMismatch) }
  with_original_model_captured_input(
    active,
    prepared,
    submitted,
    fund,
    (scope, submission, input_export, receipt, body) => {
      let extent : @publication.PrivateEvidenceExtent = @publication.ModelInput
      write_deferred_model_wire(extent.limit(), fund, writer => {
        emit_deferred_model_continuation(scope, receipt, submission, writer)
      }).map(continuation_wire => {
        input_export,
        receipt,
        body,
        continuation_wire,
      })
    },
    evaluation=None,
  )
}

///|
/// Export the same fixed input for the direct settlement owner. The export
/// carries no Checkpoint response or permission to enter a Model call.
pub fn prepare_original_model_captured_input(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  submitted : @publication_host.ClientSubmittedIntent,
  fund : (Int32, Int32, Int32) -> Bool,
  evaluation~ : ClientPreparedModelEvaluationInput? = None,
) -> Result[CapturedModelInput, @input.ClientInferRetainedInputIssue] {
  with_original_model_captured_input(
    active,
    prepared,
    submitted,
    fund,
    (_, _, input_export, receipt, body) => Ok({ input_export, receipt, body, }),
    evaluation~,
  )
}

///|
fn[T] with_original_model_captured_input(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  submitted : @publication_host.ClientSubmittedIntent,
  fund : (Int32, Int32, Int32) -> Bool,
  consume : (
    @publication.BoundModelInvocationScope,
    @canonical.CanonicalValue,
    @input.ClientInferRetainedInputExport,
    @publication_host.ClientModelCapturedInputReceipt,
    Bytes,
  ) -> Result[T, @input.ClientInferRetainedInputIssue],
  evaluation~ : ClientPreparedModelEvaluationInput?,
) -> Result[T, @input.ClientInferRetainedInputIssue] {
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    @publication.model_fixed_input_binding(scope) is Ok(binding) &&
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
  let exported = match export_prepared_input(active, prepared, binding) {
    Ok(value) => value
    Err(issue) => return Err(issue)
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
    consume(scope, submission, exported, receipt, body)
  })
}
