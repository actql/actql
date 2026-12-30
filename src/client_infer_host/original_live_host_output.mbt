///|
/// Borrow the actual completed physical Model under its original output use.
/// This is not Saved restoration, another invocation, a provider entrance or
/// publication authority. The same Work/Scope retains execution and cleanup.
pub fn borrow_original_live_host_output(
  held : OutputUse,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
) -> (@relation.CompletedOutput, @model.ModelExecution)? {
  let active = held.owner
  guard original_host_output_matches(held, compiled, definition, plan) &&
    active.source is Physical(_) &&
    active.saved_call_scope is None &&
    active.call_scope is Some(scope) &&
    @input.client_infer_completed_input(active.input) is Some(input) &&
    @publication_host.client_infer_call_scope_matches(
      scope,
      active.occurrence.owner,
      input,
    ) else {
    return None
  }
  // The original input's availability may call out. Never return a borrow
  // whose exact output use/Model was retired during that observation.
  guard original_host_output_matches(held, compiled, definition, plan) &&
    active.model is Some(model) else {
    return None
  }
  Some(
    (
      @relation.restrict_completed_output(held.output, () => {
        original_host_output_matches(held, compiled, definition, plan) &&
        @publication_host.client_infer_call_scope_matches(
          scope,
          active.occurrence.owner,
          input,
        ) &&
        original_host_output_matches(held, compiled, definition, plan)
      }),
      model,
    ),
  )
}

///|
/// Borrow only the completed producer. Restoring a saved input does not
/// transfer its execution permission to the receiving Model.
pub fn borrow_original_completed_host_output(
  held : OutputUse,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
) -> (@relation.CompletedOutput, @model.ModelExecution)? {
  if held.owner.saved_call_scope is Some(_) {
    borrow_original_restored_host_output(held, compiled, definition, plan)
  } else {
    borrow_original_live_host_output(held, compiled, definition, plan)
  }
}

///|
/// A downstream Serialize may identify its actual Model input only while
/// this Run still owns the completed physical Work and its output use.
pub fn bind_original_model_serialization_input(
  held : OutputUse,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
  input : @publication_host.ClientSerializationInput,
  receipt : @relation.CompletedRelationExportReceipt,
  captured : @strategy.CapturedDAG,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientSerializationInputEvidence,
  @publication.RunEvidenceValueIssue,
] {
  let borrowed = borrow_original_completed_host_output(
    held, compiled, definition, plan,
  )
  guard borrowed is Some((output, _)) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("content_model_output"),
    )
  }
  @publication_host.bind_client_model_serialization_input_identity(
    compiled, plan, output, input, receipt, captured, max_wire_bytes, max_nodes,
    max_depth,
  )
}

///|
/// Project the actual physical execution's own retained admission. A
/// separately issued admission for the same checked Plan cannot supply the
/// producer classification.
pub fn original_whole_model_egress(
  held : OutputUse,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
  artifact : @publication_host.ClientWholeLocalResultArtifact,
  manifest : @publication_host.ClientWholeLocalResultManifest,
) -> Result[
  @publication_host.ClientWholeModelEgressOriginal,
  @publication_host.ClientInferEgressIssue,
] {
  let active = held.owner
  guard active.source is Physical(_) &&
    borrow_original_completed_host_output(held, compiled, definition, plan)
    is Some((borrowed, _)) &&
    @relation.completed_output_available(borrowed) &&
    active.call_scope is Some(call) &&
    active.egress_admission is Some(admission) else {
    return Err(ForeignOwner)
  }
  @publication_host.verify_client_whole_model_egress_original(
    admission,
    call,
    held.output,
    artifact,
    manifest,
  ).bind(original => {
    if @relation.completed_output_available(borrowed) &&
      original_host_output_matches(held, compiled, definition, plan) &&
      active.call_scope is Some(current) &&
      physical_equal(current, call) &&
      active.egress_admission is Some(admitted) &&
      physical_equal(admitted, admission) {
      Ok(original)
    } else {
      Err(ForeignOwner)
    }
  })
}

///|
/// Borrow the exact completed Effect Model's retained admission. The
/// preconsumer witness already couples its Scope and output to this Work.
pub fn preconsumer_effect_model_egress_original(
  unit : PreconsumerModelUnitEvidence,
  held : OutputUse,
  exported : @strategy.CapturedEffectLocalResultExport,
  artifact : @publication_host.ClientEffectLocalResultArtifact,
  manifest : @publication_host.ClientEffectLocalManifest,
) -> Result[
  @publication_host.ClientEffectModelEgressOriginal,
  @publication_host.ClientInferEgressIssue,
] {
  guard unit.outputs
    .iter()
    .find_first(output => physical_equal(output.input.held, held))
    is Some(output) &&
    unit.for_output(output) is Some(value) else {
    return Err(ForeignOwner)
  }
  let active = held.owner
  guard active.source is Physical(_) &&
    borrow_original_completed_host_output(
      held,
      value.compiled,
      value.definition,
      value.plan,
    )
    is Some((borrowed, _)) &&
    active.egress_admission is Some(admission) &&
    preconsumer_model_unit_acquired_evidence(value) is Some(acquired) else {
    return Err(ForeignOwner)
  }
  @publication_host.verify_client_effect_model_egress_original(
    admission,
    acquired,
    value.receipt,
    held.output,
    exported,
    artifact,
    manifest,
  ).bind(original => {
    // Egress observation can return the original saved input.
    if @relation.completed_output_available(borrowed) &&
      original_host_output_matches(
        held,
        value.compiled,
        value.definition,
        value.plan,
      ) &&
      active.egress_admission is Some(current) &&
      physical_equal(current, admission) {
      Ok(original)
    } else {
      Err(ForeignOwner)
    }
  })
}

///|
/// Recheck the nominal producer Work and selected occurrence before lending
/// its acquired Unit evidence to a separately checked receiving port.
pub fn preconsumer_model_unit_output_matches(
  value : PreconsumerModelUnitEvidence,
  held : OutputUse,
  plan : @publication_host.ClientInferPlanGraph,
) -> Bool {
  held.owner.source is Physical(_) &&
  value.outputs.any(output => {
    physical_equal(output.input.held, held) &&
    physical_equal(output.input.plan, plan)
  }) &&
  preconsumer_model_unit_acquired_evidence(value) is Some(_)
}

///|
/// The live or restored Work owns the upstream admission. A separately
/// prepared admission for the same Task cannot supply the captured floor.
pub fn original_internal_model_egress(
  held : OutputUse,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  plan : @publication_host.ClientInferPlanGraph,
  captured : @strategy.CapturedDAG,
  occurrence : @publication_host.ClientInferOccurrence,
  dependency : @publication_host.ClientInferDependencyEdge,
  read : @relation.ProducerRead,
  receipt : @relation.CompletedRelationExportReceipt,
  restored_input : @relation.CompletedRelationExportReceipt?,
  declared : @environment.DataClassification,
  max_work : Int32,
) -> Result[
  (
    @publication_host.ClientInferInternalOutputReaderOriginal,
    @publication_host.ClientInferEgressDependencyOriginal,
  ),
  @publication_host.ClientInferEgressIssue,
] {
  let active = held.owner
  guard borrow_original_model_observation_relations(
      held, compiled, definition, plan,
    )
    is Some((_, output)) &&
    active.call_scope is Some(scope) &&
    active.egress_admission is Some(admission) else {
    return Err(ForeignOwner)
  }
  @publication_host.verify_client_infer_internal_output_dependency(
    captured, occurrence, dependency, read, scope, admission, output, receipt, restored_input,
    declared, max_work,
  ).bind(original => {
    if original_host_output_matches(held, compiled, definition, plan) &&
      active.egress_admission is Some(current) &&
      physical_equal(current, admission) {
      Ok(original)
    } else {
      Err(ForeignOwner)
    }
  })
}
