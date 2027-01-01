///|
/// Issue the completed Model's evidence against the same admitted Effect Plan.
pub fn prepare_installed_effect_model_unit_evidence(
  run : @input.ClientInstalledManagedRun,
  plan : @input.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  held : OutputUse,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
  originals : Array[PreconsumerModelUnitInput],
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  PreconsumerModelUnitEvidence,
  @input.ClientEffectUnitPreparationIssue,
] {
  let parent = match
    @input.installed_effect_model_unit_parent(
      run, plan, request, compiled, definition, graph,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Run(issue))
  }
  let mut failure : @input.ClientInstalledManagedRunIssue? = None
  let result = issue_preconsumer_original_model_acquired_evidence(
    held,
    originals,
    compiled,
    definition,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    parent_ledger=parent,
    before_inventory=fn(count) {
      guard @input.installed_effect_imported_model_evidence_frame_capacity(
          count, max_nodes, max_depth,
        )
        is Some(capacity) else {
        failure = Some(InsufficientCapacity)
        return false
      }
      match
        @input.reserve_effect_unit_publication_capacity(
          run, plan, request, capacity,
        ) {
        Ok(_) => true
        Err(issue) => {
          failure = Some(issue)
          false
        }
      }
    },
    before_body=fn(kind, shape) {
      if failure is Some(_) {
        return false
      }
      match
        @input.reserve_installed_effect_model_unit_body(
          run, plan, request, kind, shape,
        ) {
        Ok(_) => true
        Err(issue) => {
          failure = Some(issue)
          false
        }
      }
    },
  )
  if failure is Some(issue) {
    return Err(Run(issue))
  }
  guard @input.installed_effect_model_unit_parent(
      run, plan, request, compiled, definition, graph,
    )
    is Ok(actual) &&
    physical_equal(actual, parent) else {
    return Err(Run(Retired))
  }
  result.map_err(issue => {
    @input.ClientEffectUnitPreparationIssue::Evidence(issue)
  })
}

///|
/// Issue the producer Artifact after reserving its actual construction.
pub fn prepare_installed_effect_model_unit_artifact(
  run : @input.ClientInstalledManagedRun,
  plan : @input.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  owner : @publication_host.PreparedClientEffectComputation,
  original : PreconsumerModelUnitEvidence,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @relation.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectLocalResultArtifact,
  @input.ClientEffectUnitPreparationIssue,
] {
  let proof = match
    original.prepare_result_artifact(owner, inputs, exported, receipt) {
    Ok(value) => value
    Err(issue) => return Err(Artifact(issue))
  }
  let acquired = proof.acquisition()
  let result = @strategy.captured_effect_local_result_export_result(exported)
  let unit = @strategy.captured_effect_local_result_stage(result)
  let name = @relation.managed_result_occurrence_name(
    @strategy.captured_any_result_borrow_occurrence(
      @strategy.captured_effect_local_result_borrow(result),
    ),
  )
  let shapes = match
    @publication_host.client_effect_model_unit_artifact_construction_geometry(
      owner, acquired, name, receipt, admission, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Artifact(issue))
  }
  for (kind, shape) in shapes {
    match
      @input.reserve_installed_effect_model_unit_body(
        run, plan, request, kind, shape,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Run(issue))
    }
  }
  // Resource resize/current callbacks may retire the original Model. Fence
  // that actual boundary before constructing even its local Definition.
  guard preconsumer_model_unit_acquired_evidence(original) is Some(_) &&
    proof.current() else {
    return Err(Artifact(ForeignOwner))
  }
  let definition = match
    @publication_host.issue_client_effect_local_result_definition(
      owner, unit, name, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(Artifact(ForeignDefinition))
  }
  let result = @publication_host.issue_client_effect_model_unit_result_artifact(
    proof,
    definition,
    admission,
    original.definition,
    None,
    max_bytes,
    max_nodes,
    max_depth,
  )
  guard preconsumer_model_unit_acquired_evidence(original) is Some(_) else {
    return Err(Artifact(ForeignOwner))
  }
  result.map_err(issue => Artifact(issue))
}
