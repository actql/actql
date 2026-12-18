///|
/// The canonical binding for export of the original pre-INFER completion.
pub fn model_fixed_input_binding(
  scope : BoundModelInvocationScope,
) -> Result[String, RunEvidenceValueIssue] {
  try {
    let writer = @encode.writer(1024, 16, 2)
    @encode.begin_object(writer)
    review_text(writer, "input_artifact_cid", scope.input.identity)
    review_text(writer, "run_definition_cid", scope.definition.identity)
    review_text(writer, "scope_cid", scope.scope.identity)
    @encode.key(writer, "strategy_revision")
    @encode.number_value(writer, scope.expected.strategy_revision.to_double())
    @encode.key(writer, "task_index")
    @encode.number_value(writer, scope.expected.task_index.to_double())
    review_text(writer, "version", "actql-model-fixed-input-binding/0.1")
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(RunEvidenceEncoding)
  }
}

///|
/// Emit exactly the originals re-admitted by the existing Model snapshot
/// reader. Even the inner Run wire is funded before it is materialized.
pub fn bound_model_scope_original_wire(
  scope : BoundModelInvocationScope,
  max_wire_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[String, RunEvidenceValueIssue] {
  guard scope.admission.compiled_plan.wire_usage
    is Some((plan_bytes, plan_nodes, plan_depth)) &&
    scope.definition.wire_usage
    is Some((definition_bytes, definition_nodes, definition_depth)) &&
    plan_bytes <= max_wire_bytes &&
    definition_bytes <= max_wire_bytes &&
    fund(plan_bytes, plan_nodes, plan_depth) &&
    fund(definition_bytes, definition_nodes, definition_depth) else {
    return Err(RunEvidenceEncoding)
  }
  let plan = publication_contract_json(scope.admission.compiled_plan)
  let definition = publication_contract_json(scope.definition)
  let emit = fn(writer : @encode.Writer) raise @encode.EncodeFailure {
    @encode.begin_object(writer)
    review_text(
      writer,
      "boundInvocationTemplateWire",
      scope.admission.template.wire,
    )
    review_text(writer, "compiledPlanWire", plan)
    review_text(writer, "preparedInvocationWire", scope.admission.prepared.wire)
    review_text(
      writer,
      "runAuthorizationWire",
      scope.admission.authorization.wire,
    )
    review_text(writer, "runDefinitionWire", definition)
    @encode.end_object(writer)
  }
  try {
    let meter = @encode.measuring_writer(max_wire_bytes, 16, 2)
    emit(meter)
    let (bytes, nodes, depth) = @encode.observed_writer_usage(meter)
    if !fund(bytes, nodes, depth) {
      return Err(RunEvidenceEncoding)
    }
    let writer = @encode.writer(max_wire_bytes, 16, 2)
    emit(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(RunEvidenceEncoding)
  }
}

///|
/// Include every ordered slot wire and its original checked boundary.
pub fn emit_bound_model_scope_originals(
  scope : BoundModelInvocationScope,
  run_wire : String,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "expectedBoundary")
  @encode.begin_object(writer)
  let boundary = scope.expected
  review_text(writer, "account_id", boundary.account_id)
  review_text(writer, "configuration_cid", boundary.configuration_cid)
  review_text(
    writer,
    "configuration_contract_cid",
    boundary.configuration_contract_cid,
  )
  review_text(writer, "connection", boundary.connection)
  review_text(writer, "context_cid", boundary.context_cid)
  review_text(writer, "entry_id", boundary.entry_id)
  review_text(writer, "inference_barrier_cid", boundary.inference_barrier_cid)
  review_text(
    writer,
    "installation_revision_cid",
    boundary.installation_revision_cid,
  )
  review_text(writer, "principal", boundary.principal)
  review_text(
    writer,
    "provider_configuration_cid",
    boundary.provider_configuration_cid,
  )
  review_text(writer, "resource", boundary.resource)
  @encode.key(writer, "strategy_revision")
  @encode.number_value(writer, boundary.strategy_revision.to_double())
  @encode.key(writer, "task_index")
  @encode.number_value(writer, boundary.task_index.to_double())
  review_text(writer, "unit_id", boundary.unit_id)
  @encode.end_object(writer)
  review_text(writer, "inputArtifactWire", scope.input.wire)
  review_text(writer, "originalRunWire", run_wire)
  review_text(writer, "preparedInvocationWire", scope.admission.prepared.wire)
  review_text(writer, "providerBindingWire", scope.provider.wire)
  review_text(writer, "scopeWire", scope.scope.wire)
  @encode.key(writer, "slotWires")
  @encode.begin_array(writer)
  for slot in scope.slots {
    @encode.string_value(writer, slot.wire)
  }
  @encode.end_array(writer)
  @encode.end_object(writer)
}
