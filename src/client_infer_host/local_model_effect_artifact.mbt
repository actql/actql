///|
/// Final Result imports carry the receiving saved Scope when restored.
/// Direct Source observations are never a substitute for the original port.
pub(all) enum ModelResultImports {
  LiveImports(@publication_host.ClientEffectImportedEvidence?)
  RestoredImports(
    @publication_host.ClientInferSavedCallScope,
    @publication_host.ClientEffectImportedEvidence,
  )
}

///|
/// The same accepted Run issuer owns each Model observation in the Unit.
/// The observation supplying the acquisition roots may differ from the
/// observation whose output produces the Result.
pub struct LocalModelUnitObservation {
  root : LocalModelObservation
  members : Array[LocalModelObservation]
  observations : @publication_host.ClientEffectModelUnitObservations
}

///|
pub fn prepare_original_local_model_unit_observation(
  selected : LocalModelObservation,
  members : Array[LocalModelObservation],
  max_nodes : Int32,
) -> Result[
  LocalModelUnitObservation,
  @publication_host.ClientEffectAcquiredEvidenceIssue,
] {
  guard members.length() <= max_nodes &&
    selected.held.owner.call_scope is Some(selected_scope) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let original_scopes = Array(capacity=members.length())
  for value in members {
    guard physical_equal(value.issued, selected.issued) &&
      original_local_model_observation_current(value.held, value.issued) &&
      value.held.owner.call_scope is Some(scope) else {
      return Err(Invocation(ForeignCapturedInput))
    }
    original_scopes.push((scope, value.body))
  }
  let observations = match
    @publication_host.prepare_client_effect_model_unit_observations(
      selected.issued.state.compiled,
      selected_scope,
      original_scopes,
      max_nodes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  guard observations.acquisition_root() is Some(root_scope) &&
    members
    .iter()
    .find_first(value => {
      value.held.owner.call_scope is Some(scope) &&
      physical_equal(scope, root_scope)
    })
    is Some(root) else {
    return Err(Invocation(IncompleteResultImports))
  }
  Ok({ root, members: members.copy(), observations, })
}

///|
pub fn original_local_model_unit_acquisition_root(
  value : LocalModelUnitObservation,
) -> LocalModelObservation {
  value.root
}

///|
pub fn issue_original_local_model_unit_acquired_evidence(
  value : LocalModelUnitObservation,
  retention : @publication.PublicationContract,
  imports : ModelResultImports,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[
  @publication_host.ClientEffectModelUnitAcquisition,
  @publication_host.ClientEffectAcquiredEvidenceIssue,
] {
  guard value.root.held.owner.call_scope is Some(scope) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let current = () => {
    value.members.all(original => {
      original_local_model_observation_current(original.held, original.issued)
    })
  }
  guard current() else { return Err(Invocation(ForeignCapturedInput)) }
  let original_imports = match imports {
    LiveImports(inputs) => inputs
    RestoredImports(saved, inputs) => {
      guard value.root.held.owner.saved_call_scope is Some(original) &&
        physical_equal(saved, original) else {
        return Err(Invocation(ForeignCapturedInput))
      }
      Some(inputs)
    }
  }
  let funded = before_body.map(fund => {
    (kind, geometry) => fund(kind, geometry) && current()
  })
  let result = @publication_host.issue_effect_model_unit_acquisition(
    value.observations,
    scope,
    value.root.held.owner.composed_sources,
    Captured(original_imports.map(inputs => (inputs, value.root.held.output))),
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    funded,
  )
  guard current() else { return Err(Invocation(ForeignCapturedInput)) }
  result
}

///|
/// Temporary census and owner for one Result proof. The underlying edge walk
/// keys every reached local operation as well as the original Model slots.
/// Reserve its same-Unit task inventory on the original Work.
pub fn original_model_unit_result_proof_capacity(
  dag : @strategy.CapturedDAG,
  unit : Int32,
  count : Int64,
) -> @relation.ExecutionCapacity? {
  guard @strategy.captured_model_unit_result_proof_task_slots(dag, unit)
    is Some(slots) &&
    @relation.preparation_array_representation(1L, count, true) is Some(outputs) &&
    @shape.map_construction_extent(1L, slots.to_int64()) is Some(model_slots) &&
    @relation.preparation_representation_cost({
      ..outputs,
      record_headers: outputs.record_headers +
      model_slots.record_headers +
      count +
      1L,
      reference_slots: outputs.reference_slots +
      model_slots.reference_slots +
      count +
      6L,
      scalar_words: outputs.scalar_words + model_slots.scalar_words + count,
    })
    is Some(bytes) else {
    return None
  }
  @relation.execution_capacity(0L, bytes)
}

///|
/// The complete Model observation issuer lends its ordered original Unit
/// to the named Result. The checked completed input edges decide its proof.
pub fn issue_original_local_model_unit_effect_artifact(
  unit : LocalModelUnitObservation,
  acquired : @publication_host.ClientEffectModelUnitAcquisition,
  materials : @publication_host.ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  definition : @publication_host.ClientEffectLocalResultDefinition,
  receipt : @relation.CompletedRelationExportReceipt,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  funding : @publication_host.ClientEffectModelArtifactFunding?,
) -> Result[
  @publication_host.ClientEffectLocalResultArtifact,
  @publication_host.ClientEffectLocalResultArtifactIssue,
] {
  let root = unit.root
  let issued = root.issued
  let current = () => {
    unit.members.all(value => {
      original_local_model_observation_current(value.held, value.issued)
    })
  }
  guard current() &&
    root.held.owner.call_scope is Some(scope) &&
    acquired.for_scope(scope) is Some(original) &&
    @publication_host.client_effect_model_acquired_matches(
      original,
      issued.state.compiled,
      scope,
      root.body,
    ) &&
    @publication.publication_contract_identity(materials.run_definition) ==
    @publication.publication_contract_identity(issued.state.definition) &&
    issued.state.observation is Some(observation) &&
    issued.state.invocation is Some(invocation) else {
    return Err(ForeignOwner)
  }
  let outputs = Array(capacity=unit.members.length())
  for value in unit.members {
    guard value.held.owner.call_scope is Some(scope) else {
      return Err(ForeignOwner)
    }
    outputs.push((scope.plan.task, value.held.output))
  }
  let proof = match
    @publication_host.prepare_client_effect_model_unit_result_evidence(
      materials.prepared,
      inputs,
      exported,
      receipt,
      acquired,
      outputs,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let funding : @publication_host.ClientEffectModelArtifactFunding? = funding.map(fund => {
      reserve_measurement: count => {
        (fund.reserve_measurement)(count) && current()
      },
      reserve_bodies: bodies => (fund.reserve_bodies)(bodies) && current(),
    },
  )
  let result = @publication_host.issue_client_effect_model_unit_result_artifact(
    proof,
    definition,
    @publication_host.client_effect_allowed_run_admission(materials.allowed),
    materials.run_definition,
    Some((invocation, observation)),
    max_bytes,
    max_nodes,
    max_depth,
    funding~,
  )
  guard current() else { return Err(ForeignOwner) }
  result
}

///|
pub(all) struct PreconsumerModelUnitInput {
  held : OutputUse
  plan : @publication_host.ClientInferPlanGraph
  receipt : @relation.CompletedRelationExportReceipt
  scan : @relation.CompletedRelationIdentityScan
}

///|
priv struct PreconsumerModelUnitOutput {
  input : PreconsumerModelUnitInput
  scope : @publication_host.ClientInferCallScope
  body : @publication.CapturedEffectDependencyBody
  outcomes : @relation.CompletedOutput
}

///|
fn PreconsumerModelUnitOutput::current(
  self : Self,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Bool {
  self.input.held.owner.call_scope is Some(scope) &&
  physical_equal(scope, self.scope) &&
  original_host_output_matches(
    self.input.held,
    compiled,
    definition,
    self.input.plan,
  ) &&
  @relation.completed_relation_export_matches_output(
    self.input.receipt,
    self.outcomes,
  )
}

///|
/// A preconsumer borrows the same complete Unit proof from the original
/// completed Outputs. The Run ObservationSet remains unissued.
pub fn issue_preconsumer_original_model_acquired_evidence(
  selected : OutputUse,
  originals : Array[PreconsumerModelUnitInput],
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : (String, @encode.EncodingConstructionGeometry) -> Bool,
  parent_ledger~ : @resources.Ledger,
) -> Result[
  PreconsumerModelUnitEvidence,
  @publication_host.ClientEffectAcquiredEvidenceIssue,
] {
  guard originals.length() <= max_nodes &&
    selected.owner.call_scope is Some(selected_scope) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let outputs = Array(capacity=originals.length())
  let scopes = Array(capacity=originals.length())
  for input in originals {
    let held = input.held
    guard held.owner.model is Some(model) &&
      @model.original_completed_model_matches_parent(model, parent_ledger) &&
      held.owner.call_scope is Some(scope) &&
      prepare_preconsumer_model_unit_observation(
        held,
        compiled,
        definition,
        input.plan,
        input.receipt,
        max_bytes,
        max_nodes,
        max_depth,
      )
      is Some(body) &&
      borrow_original_model_observation_relations(
        held,
        compiled,
        definition,
        input.plan,
      )
      is Some((_, outcomes)) else {
      return Err(Invocation(ForeignCapturedInput))
    }
    outputs.push({ input, scope, body, outcomes, })
    scopes.push((scope, body))
  }
  let observations = match
    @publication_host.prepare_client_effect_model_unit_observations(
      compiled, selected_scope, scopes, max_nodes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  guard observations.acquisition_root() is Some(root) &&
    outputs.iter().find_first(output => physical_equal(output.scope, root))
    is Some(owner) &&
    outputs
    .iter()
    .find_first(output => physical_equal(output.input.held, selected))
    is Some(producer) else {
    return Err(Invocation(IncompleteResultImports))
  }
  let current = () => {
    outputs.all(output => output.current(compiled, definition))
  }
  guard current() else { return Err(Invocation(ForeignCapturedInput)) }
  let funded = (kind, geometry) => before_body(kind, geometry) && current()
  let held = owner.input.held
  let result = @publication_host.issue_effect_model_unit_acquisition(
    observations,
    root,
    held.owner.composed_sources,
    Bound(held.owner.result_artifacts.length(), index => {
      guard owner.current(compiled, definition) &&
        held.owner.bound_result_at(index)
        is Some(EffectResult(_, artifact, manifest)) else {
        return None
      }
      Some((artifact, manifest))
    }),
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    Some(funded),
  )
  guard current() else { return Err(Invocation(ForeignCapturedInput)) }
  let group = match result {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard group.for_scope(producer.scope) is Some(acquired) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  Ok({
    held: selected,
    compiled,
    definition,
    plan: producer.input.plan,
    body: producer.body,
    receipt: producer.input.receipt,
    outcomes: producer.outcomes,
    acquired,
    group,
    outputs,
  })
}

///|
/// A borrowed association of an existing OutputUse and its one semantic body.
/// It owns no Resource, publication permission or independent cleanup duty.
struct PreconsumerModelUnitEvidence {
  held : OutputUse
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  plan : @publication_host.ClientInferPlanGraph
  body : @publication.CapturedEffectDependencyBody
  receipt : @relation.CompletedRelationExportReceipt
  outcomes : @relation.CompletedOutput
  acquired : @publication_host.ClientEffectModelAcquiredEvidence
  group : @publication_host.ClientEffectModelUnitAcquisition
  outputs : Array[PreconsumerModelUnitOutput]
}

///|
fn PreconsumerModelUnitEvidence::for_output(
  self : Self,
  output : PreconsumerModelUnitOutput,
) -> PreconsumerModelUnitEvidence? {
  guard self.group.for_scope(output.scope) is Some(acquired) else {
    return None
  }
  Some({
    ..self,
    held: output.input.held,
    plan: output.input.plan,
    body: output.body,
    receipt: output.input.receipt,
    outcomes: output.outcomes,
    acquired,
  })
}

///|
fn PreconsumerModelUnitEvidence::prepare_result_artifact(
  self : Self,
  owner : @publication_host.PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @relation.CompletedRelationExportReceipt,
) -> Result[
  @publication_host.ClientEffectModelUnitResultEvidence,
  @publication_host.ClientEffectLocalResultArtifactIssue,
] {
  guard preconsumer_model_unit_acquired_evidence(self) is Some(_) else {
    return Err(ForeignOwner)
  }
  let outputs = self.outputs.map(output => {
    (output.scope.plan.task, output.input.held.output)
  })
  @publication_host.prepare_preconsumer_effect_model_unit_result_evidence(
    owner,
    inputs,
    exported,
    receipt,
    self.group,
    outputs,
  )
}

///|
pub fn preconsumer_model_unit_acquired_evidence(
  value : PreconsumerModelUnitEvidence,
) -> @publication_host.ClientEffectModelAcquiredEvidence? {
  guard original_host_output_matches(
      value.held,
      value.compiled,
      value.definition,
      value.plan,
    ) &&
    value.outputs.all(output => output.current(value.compiled, value.definition)) &&
    value.held.owner.call_scope is Some(scope) &&
    @publication_host.client_effect_model_acquired_matches(
      value.acquired,
      value.compiled,
      scope,
      value.body,
    ) &&
    @relation.completed_relation_export_matches_output(
      value.receipt,
      value.outcomes,
    ) else {
    return None
  }
  if !original_host_output_matches(
      value.held,
      value.compiled,
      value.definition,
      value.plan,
    ) {
    return None
  }
  Some(value.acquired)
}

///|
pub fn original_local_model_observation_from_unit(
  unit : PreconsumerModelUnitEvidence,
  held : OutputUse,
  issued : ObservationIssuance,
) -> LocalModelObservation? {
  guard unit.outputs
    .iter()
    .find_first(output => physical_equal(output.input.held, held))
    is Some(original) &&
    physical_equal(unit.compiled, issued.state.compiled) &&
    physical_equal(unit.definition, issued.state.definition) &&
    original.current(unit.compiled, unit.definition) &&
    original_local_model_observation_current(held, issued) else {
    return None
  }
  Some({ held, issued, body: original.body, })
}

///|
pub fn preconsumer_model_unit_acquisition(
  unit : PreconsumerModelUnitEvidence,
) -> @publication_host.ClientEffectModelUnitAcquisition? {
  guard preconsumer_model_unit_acquired_evidence(unit) is Some(_) else {
    return None
  }
  Some(unit.group)
}

///|
/// Borrow each original semantic body and the input/outcome evidence held by
/// its own Work. A sibling Result cannot lend its scan to another Model.
pub fn preconsumer_model_unit_dependency_bodies(
  value : PreconsumerModelUnitEvidence,
) -> Array[(String, String, String)]? {
  guard preconsumer_model_unit_acquired_evidence(value) is Some(_) else {
    return None
  }
  let bodies = []
  for original in value.outputs {
    let held = original.input.held
    guard original_model_input_bodies(held) is Some(inputs) &&
      held.owner.identity is Some(scan) &&
      @relation.completed_relation_identity_scan_body_receipt(scan)
      is Some(input_receipt) &&
      @relation.completed_relation_identity_scan_body(
        original.input.scan,
        original.input.receipt,
      )
      is Some(outcome) else {
      return None
    }
    let logical = @relation.logical_relation_cid(
      @relation.completed_relation_export_identity(input_receipt),
    )
    let schema = @relation.relation_schema_cid(
      @relation.completed_relation_export_schema_identity(input_receipt),
    )
    bodies.push(
      (
        "local_model_observation",
        @publication.captured_effect_dependency_body_cid(original.body),
        @publication.captured_effect_dependency_body_json(original.body),
      ),
    )
    for (kind, wire) in inputs {
      bodies.push(
        (kind, if kind == "relation_value" { logical } else { schema }, wire),
      )
    }
    let outcome_schema = @relation.completed_relation_export_schema_identity(
      original.input.receipt,
    )
    bodies.push(
      (
        "relation_value",
        @relation.logical_relation_cid(
          @relation.completed_relation_export_identity(original.input.receipt),
        ),
        outcome,
      ),
    )
    bodies.push(
      (
        "relation_schema",
        @relation.relation_schema_cid(outcome_schema),
        @relation.relation_schema_wire(outcome_schema),
      ),
    )
  }
  Some(bodies)
}
