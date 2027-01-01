///|
/// Borrow saved generation evidence under the original reconstructed checked
/// compilation. The authenticated Model-input receipt supplies the original
/// generation CID; the Store separately supplies a currently issued Ref.
/// This grants neither Source/Model permission nor a fresh CompletedOutput.
pub fn readmit_client_serialization_generation_evidence(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  expected_generation_cid : String,
  input : @publication.RunEvidenceValue,
  derivation : @publication.RunEvidenceValue,
  generation : @publication.RunEvidenceValue,
  candidate : @publication.StoredGeneratedContentReference,
  content : @values.CheckedValue,
) -> Result[
  @publication.BoundContentGeneration,
  ClientSerializationGenerationIssue,
] {
  if check_client_compiled_run_definition(run, definition) is Err(_) {
    return Err(ForeignRun)
  }
  guard client_compiled_run_serialization(run) is Some(component) &&
    physical_equal(component.owner, run.owner) else {
    return Err(MissingComponent)
  }
  guard parse_plan_identity_value(
      @publication.run_evidence_value_json(input),
      16384,
      256,
      16,
    )
    is Some(input_body) &&
    parse_plan_identity_value(
      @publication.run_evidence_value_json(derivation),
      16384,
      256,
      16,
    )
    is Some(derivation_body) &&
    @canonical.object_field(input_body, "task_ordinal")
    is Some(@canonical.Number(task)) &&
    task == component.task.to_double() &&
    @canonical.object_field(input_body, "step_ordinal")
    is Some(@canonical.Number(step)) &&
    step == component.step.to_double() &&
    infer_scope_string(input_body, "input_fragment_cid") ==
    Some(component.input.logical_cid) else {
    return Err(ForeignInput)
  }
  if infer_scope_string(input_body, "effective_data_policy_cid") !=
    Some(@publication.captured_effect_dependency_body_cid(component.policy)) {
    return Err(PolicyMismatch)
  }
  guard @canonical.object_field(input_body, "row_count")
    is Some(@canonical.Number(rows)) &&
    rows >= 0 &&
    rows <= component.max_rows.to_double() &&
    @canonical.object_field(derivation_body, "byte_count")
    is Some(@canonical.Number(bytes)) &&
    bytes >= 0 &&
    bytes <= component.max_bytes.to_double() else {
    return Err(QuantityMismatch)
  }
  @publication.readmit_generated_content_observation(
    run.template,
    @publication.publication_contract_identity(definition),
    component.output.node_id,
    component.output.logical_cid,
    expected_generation_cid,
    input,
    derivation,
    generation,
    candidate,
    content,
  ).map_err(issue => Evidence(issue))
}
