///|
let source_free_effect_result_scope_body : String =
  #|{"sources":[],"version":"actql-acquisition-scope/0.1"}

///|
let source_free_effect_result_scope_cid : String = "sha256:" +
  @sha.hex(@utf8.encode(source_free_effect_result_scope_body))

///|
fn source_free_effect_result_scope_matches(
  scope : @publication.PublicationContract,
) -> Bool {
  @publication.publication_contract_name(scope) == "acquisition_scope" &&
  @publication.publication_contract_identity(scope) ==
  source_free_effect_result_scope_cid
}

///|
/// Borrow the acquisition scope sealed by the actual source-free Artifact.
/// The original Run Invocation and checked compilation must both agree.
pub fn client_effect_source_free_result_original_scope(
  artifact : ClientEffectLocalResultArtifact,
  publication : ClientEffectSourceFreeInvocationOriginal,
) -> @publication.PublicationContract? {
  guard artifact.run_invocation is Some(invocation) &&
    physical_equal(invocation, publication.invocation) &&
    client_effect_local_invocation_matches(
      artifact.invocation,
      publication.compilation.owner,
      artifact.invocation.unit,
    ) &&
    (
      artifact.invocation.unit == 0 ||
      client_effect_values_unit_pinned(
        publication.compilation.owner,
        artifact.invocation.unit,
        client_effect_local_artifact_inputs(artifact),
      )
    ) &&
    artifact.scope is Some(scope) &&
    source_free_effect_result_scope_matches(scope) else {
    return None
  }
  Some(scope)
}

///|
fn checked_preconsumer_source_free_effect_result_policy(
  compiled : ClientCompiledRun,
  receiver : ClientInferPlanGraph,
  run_definition : @publication.PublicationContract,
  captured_definition_cid : String?,
  unit : Int32,
  name : String,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.CapturedEffectDependencyBody,
  ClientEffectLocalResultArtifactIssue,
] {
  guard compiled.compilation is Effects(allowed) &&
    allowed.compilation.compiled.infers is [original] &&
    physical_equal(receiver, original) &&
    physical_equal(receiver.occurrence.owner, compiled.owner) &&
    client_infer_occurrence_matches_plan(receiver.occurrence, original) &&
    client_infer_occurrence_matches_effect(
      receiver.occurrence,
      allowed.compilation.owner,
    ) &&
    @strategy.graph_source_free_inputs_complete(compiled.owner.graph) &&
    compiled.source_free_result_policy is Some(policy) &&
    captured_definition_cid ==
    Some(@publication.publication_contract_identity(run_definition)) &&
    check_client_compiled_run_definition(compiled, run_definition) is Ok(_) else {
    return Err(ForeignRun)
  }
  if unit != 0 ||
    client_infer_occurrence_result_import_count(receiver.occurrence) != 1 ||
    client_infer_occurrence_result_import_at(receiver.occurrence, 0) !=
    Some((unit, name)) {
    return Err(ForeignDefinition)
  }
  guard @publication.result_retention_policy_construction_geometry(
      retention,
      @publication.captured_effect_dependency_body_cid(policy),
      max_bytes,
      max_nodes,
      max_depth,
    )
    is Ok(None) else {
    return Err(Context(@publication.ForeignRetention))
  }
  Ok(policy)
}

///|
/// Issue the private artifact of the original Values producer for its checked
/// Model consumer. The final Run observation is outside this producer's custody.
pub fn issue_preconsumer_source_free_effect_result(
  compiled : ClientCompiledRun,
  receiver : ClientInferPlanGraph,
  run_definition : @publication.PublicationContract,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund : (Array[(String, @encode.EncodingConstructionGeometry)]) -> Bool,
) -> Result[
  (
    ClientEffectLocalInvocation,
    ClientEffectLocalResultArtifact,
    @publication.PublicationContract,
  ),
  ClientEffectLocalResultArtifactIssue,
] {
  guard compiled.compilation is Effects(allowed) else { return Err(ForeignRun) }
  let owner = allowed.compilation.owner
  let result = @strategy.captured_effect_local_result_export_result(exported)
  let borrow = @strategy.captured_effect_local_result_borrow(result)
  let unit = @strategy.captured_effect_local_result_stage(result)
  let name = @execution.managed_result_occurrence_name(
    @strategy.captured_any_result_borrow_occurrence(borrow),
  )
  if @strategy.captured_effect_local_unit_result_count(inputs) != 1 {
    return Err(ForeignDefinition)
  }
  let captured_definition_cid = @strategy.captured_effect_local_unit_inputs_run_definition_cid(
    inputs,
  )
  let policy = match
    checked_preconsumer_source_free_effect_result_policy(
      compiled, receiver, run_definition, captured_definition_cid, unit, name, retention,
      max_bytes, max_nodes, max_depth,
    ) {
    Ok(original) => @publication.captured_effect_dependency_body_cid(original)
    Err(issue) => return Err(issue)
  }
  let current = () => {
    @strategy.captured_effect_local_unit_inputs_run_definition_cid(inputs) ==
    captured_definition_cid &&
    @strategy.captured_effect_local_unit_result_export_retained(
      inputs, exported,
    )
  }
  if !current() ||
    !@strategy.captured_effect_local_unit_result_export_matches_receipt(
      inputs, exported, receipt,
    ) ||
    !@strategy.captured_effect_local_result_export_matches_computed_unit(
      exported,
      owner.graph,
      unit,
    ) {
    return Err(ForeignExport)
  }
  let fund_body = (kind, geometry) => fund([(kind, geometry)]) && current()
  let invocation = match
    issue_source_free_effect_unit_invocation(
      owner,
      unit,
      None,
      max_bytes,
      max_nodes,
      max_depth,
      before_body=Some(fund_body),
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignInvocation)
  }
  let scope = match
    @publication.issue_empty_acquisition_scope(
      max_bytes,
      max_nodes,
      max_depth,
      before_body=Some(fund_body),
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignInvocation)
  }
  let geometry = match
    measure_client_effect_unit_result_artifact(
      owner,
      invocation,
      [],
      scope,
      retention,
      policy,
      name,
      receipt,
      allowed.admission,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !fund(geometry) || !current() {
    return Err(ForeignExport)
  }
  let definition = match
    issue_client_effect_local_result_definition(
      owner, unit, name, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignDefinition)
  }
  build_client_effect_local_result_artifact(
    AcquiredUnit(inputs),
    ResultSource(borrow, definition),
    invocation,
    receipt,
    None,
    retention,
    @publication.publication_contract_identity(scope),
    policy,
    @publication.run_publication_execution_context(allowed.admission),
    [],
    max_bytes,
    max_nodes,
    max_depth,
    scope=Some(scope),
  ).map(artifact => (invocation, artifact, scope))
}
