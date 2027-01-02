///|
/// Resolve public Result provenance from the exact retained import owner and
/// original admitted Run. These references grant neither publication nor a
/// current Effect mutation permission. Callers must also retain physical input
/// custody and recheck current Site authority around output traversal.
pub fn client_effect_imported_result_evidence_refs(
  materials : ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  imported : ClientEffectImportedEvidence,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  retention : @publication.PublicationContract,
  result~ : (ClientEffectLocalResultArtifact, Int32)? = None,
) -> Result[
  (String, Array[String], String, String, String),
  ClientEffectLocalResultArtifactIssue,
] {
  let owner = materials.prepared
  let custody = match imported.custody {
    EffectInputs(_) => EffectInputs(inputs)
    AcquiredUnit(unit) if @strategy.captured_effect_local_unit_inputs_match_inputs(
        unit, inputs,
      ) => imported.custody
    _ => return Err(ForeignOwner)
  }
  if !client_effect_imported_evidence_current(imported, owner, custody) ||
    !physical_equal(materials.compilation, materials.allowed.compilation) ||
    !physical_equal(materials.compilation.owner, owner) ||
    !@strategy.captured_effect_inputs_match_computation(inputs, owner.graph) {
    return Err(ForeignOwner)
  }
  let graph = @strategy.checked_effect_computation_graph(owner.graph)
  let index = match result {
    None if @strategy.graph_result_count(graph) == 1 => 0
    Some((artifact, index)) if physical_equal(
        artifact.invocation,
        imported.invocation,
      ) &&
      client_effect_local_result_artifact_matches_public_result(
        owner, inputs, artifact, index,
      ) => index
    _ => return Err(ForeignDefinition)
  }
  guard @strategy.graph_result_task(graph, index) is Some(task) &&
    @strategy.graph_task_unit_index(graph, task) ==
    Some(imported.invocation.unit) else {
    return Err(ForeignDefinition)
  }
  let admission = materials.allowed.admission
  if @strategy.captured_effect_inputs_run_definition_cid(inputs) !=
    Some(@publication.publication_contract_identity(materials.run_definition)) ||
    @publication.check_run_publication_program_binding(
      admission,
      materials.run_definition,
      prepared_client_effect_computation_definition_cid(owner),
      prepared_client_effect_computation_semantics_cid(owner),
      prepared_client_effect_computation_environment_cid(owner),
    )
    is Err(_) {
    return Err(ForeignRun)
  }
  let (_, policy, authority) = match
    @publication.resolve_run_local_result_evidence_refs(
      admission,
      materials.run_definition,
      invocation,
      observation,
      retention,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Context(issue))
  }
  for observed in imported.observations {
    if check_client_effect_imported_producer_run(
        owner,
        inputs,
        observed.artifact,
        admission,
        materials.run_definition,
        invocation,
        observation,
      )
      is Err(issue) {
      return Err(issue)
    }
  }
  Ok(
    (
      @publication.publication_contract_identity(
        client_effect_compilation_compiled_plan(materials.compilation),
      ),
      imported.relations.map(@publication.publication_contract_identity),
      @publication.publication_contract_identity(imported.scope),
      policy,
      authority,
    ),
  )
}

///|
fn check_client_effect_imported_producer_run(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  artifact : ClientEffectLocalResultArtifact,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
) -> Result[Unit, ClientEffectLocalResultArtifactIssue] {
  if !client_effect_local_artifact_matches_inputs(artifact, inputs) {
    return Err(ForeignOwner)
  }
  if client_effect_local_artifact_run_definition_cid(artifact) !=
    Some(@publication.publication_contract_identity(definition)) {
    return Err(ForeignRun)
  }
  if artifact.custody is AcquiredUnit(_) {
    if bind_client_effect_unit_artifact_run_context(
        owner, inputs, artifact, admission, definition, invocation, observation,
      )
      is Err(issue) {
      return Err(issue)
    }
  }
  // The checked producer must belong to the actual published Run.
  if client_effect_local_artifact_run_invocation_cid(artifact) !=
    Some(@publication.publication_contract_identity(invocation)) {
    return Err(ForeignInvocation)
  }
  Ok(())
}
