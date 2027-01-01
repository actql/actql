///|
priv struct EffectModelInvocationUnit {
  owner : PreparedClientEffectComputation
  unit : Int32
  definition : String
  values : String
  contracts : String
  policy : String
}

///|
fn effect_model_invocation_unit(
  owner : PreparedClientEffectComputation,
  program : @checked.CheckedProgram,
  unit : Int32,
) -> EffectModelInvocationUnit? {
  guard @checked.unit_definition_cid(program, unit) is Some(definition) &&
    @checked.unit_used_values_cid(program, unit) is Some(values) &&
    @checked.unit_contracts_cid(program, unit) is Some(contracts) else {
    return None
  }
  Some({
    owner,
    unit,
    definition,
    values,
    contracts,
    policy: @checked.checked_local_policy_cid(program),
  })
}

///|
fn EffectModelInvocationUnit::issue(
  self : Self,
  observations : Array[String],
  models : Iter[@publication.CapturedEffectDependencyBody],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Result[ClientEffectLocalInvocation, ClientEffectLocalInvocationIssue] {
  for model in models {
    observations.push(@publication.captured_effect_dependency_body_cid(model))
  }
  observations.sort_by(@canonical_value.compare_utf16)
  issue_client_local_unit_invocation(
    self.owner,
    self.unit,
    self.definition,
    self.values,
    self.contracts,
    self.policy,
    observations,
    max_wire_bytes,
    max_nodes,
    max_depth,
    before_body~,
  )
}

///|
fn original_effect_model_scope_owner(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
) -> PreparedClientEffectComputation? {
  guard compiled.compilation is Effects(allowed) &&
    physical_equal(compiled.owner, scope.owner) &&
    physical_equal(scope.plan.owner, compiled.owner) &&
    allowed.compilation.compiled.infers.any(original => {
      physical_equal(original, scope.plan)
    }) &&
    client_infer_occurrence_matches_effect(
      scope.plan.occurrence,
      allowed.compilation.owner,
    ) &&
    client_infer_occurrence_matches_plan(scope.plan.occurrence, scope.plan) else {
    return None
  }
  Some(allowed.compilation.owner)
}

///|
fn effect_model_observation_matches_scope(
  unit : EffectModelInvocationUnit,
  scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
) -> Bool {
  @publication.local_model_observation_matches_input(
    model,
    unit.definition,
    scope.plan.occurrence.step,
    scope.artifact,
  )
}

///|
/// Resolve each authored ordinal from the original operand's checked paths.
/// The same Unit may contain ports with different receiving Tasks.
priv enum EffectModelResultReceiver {
  OtherUnitInput
  ModelPort
  CommittedPredecessor
}

///|
fn effect_model_result_receiver(
  provenance : @strategy_view.CheckedOperandProvenance,
  task : Int32,
  ordinal : Int32,
) -> EffectModelResultReceiver {
  if !provenance.result_import_ordinals().contains(ordinal) {
    return OtherUnitInput
  }
  if provenance
    .result_imports()
    .iter()
    .any(port => port.ordinal == ordinal && port.receiver.consumer == task) {
    ModelPort
  } else {
    CommittedPredecessor
  }
}

///|
fn model_effect_captured_imports_match(
  owner : PreparedClientEffectComputation,
  scope : ClientInferCallScope,
  original : ClientEffectImportedEvidence,
  output : @execution.CompletedOutput,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  let occurrence = scope.plan.occurrence
  let program = @strategy.graph_program(occurrence.owner.graph)
  let provenance = occurrence.input.provenance
  guard @checked.unit_result_import_count(program, occurrence.stage)
    is Some(count) &&
    @checked.unit_import_cid_count(program, occurrence.stage) == Some(count) &&
    original.observations.length() == count &&
    physical_equal(original.owner, owner) &&
    client_effect_local_invocation_matches(
      original.invocation,
      owner,
      occurrence.stage,
    ) &&
    client_infer_result_input_inventory_current(scope) &&
    scope.saved_origin
    .map(saved => saved.result_inputs.length())
    .unwrap_or(scope.original_result_inputs.length()) ==
    scope.original_result_inputs.length() &&
    original.custody is EffectInputs(inputs) &&
    client_effect_imported_evidence_current(original, owner, original.custody) else {
    return false
  }
  let mut matched = 0
  for ordinal, observed in original.observations {
    let producer = @strategy.captured_effect_result_import_producer(
      observed.captured,
    )
    guard @checked.unit_result_import_at(program, occurrence.stage, ordinal)
      is Some(interface) &&
      physical_equal(
        @strategy.captured_effect_result_import_interface(observed.captured),
        interface,
      ) &&
      observed.artifact.source is ResultSource(borrow, definition) &&
      physical_equal(observed.owner, owner) &&
      effect_result_import_custody_matches(
        observed.custody,
        original.custody,
        owner,
      ) &&
      @strategy.captured_any_result_borrows_share_view(
        borrow,
        @strategy.captured_effect_local_result_borrow(producer),
      ) &&
      client_effect_local_result_definition_matches(
        definition,
        owner,
        @strategy.captured_effect_local_result_stage(producer),
        interface.result_name,
      ) &&
      client_effect_local_manifest_matches(
        observed.manifest,
        owner,
        observed.artifact.invocation,
        observed.manifest.artifacts,
      ) else {
      return false
    }
    match effect_model_result_receiver(provenance, occurrence.task, ordinal) {
      OtherUnitInput => continue
      ModelPort => ()
      CommittedPredecessor => {
        // Only a completed receiving path can lend a predecessor's port.
        guard @strategy.graph_task_count(occurrence.owner.graph) <= max_work &&
          provenance
          .result_imports()
          .iter()
          .any(port => {
            port.ordinal == ordinal &&
            @strategy.captured_effect_result_import_consumed_by_model(
              observed.captured,
              occurrence.owner.graph,
              occurrence.task,
              output,
              port.edge_index,
              max_depth,
              max_work,
            )
          }) else {
          return false
        }
      }
    }
    guard client_infer_scope_result_position(scope, ordinal) is Some(position) &&
      scope.original_result_inputs[position].original
      is Effect(artifact, manifest) &&
      physical_equal(artifact, observed.artifact) &&
      physical_equal(manifest, observed.manifest) else {
      return false
    }
    if scope.saved_origin is Some(saved) &&
      !saved_model_retained_result_matches(
        scope, saved, ordinal, artifact, manifest,
      ) {
      return false
    }
    matched += 1
  }
  matched == scope.original_result_inputs.length() &&
  @strategy.captured_effect_inputs_match_computation(inputs, owner.graph)
}

///|
/// The checked Unit owns the observations of its original Model occurrences.
/// Callers obtain the scope and body from each actual output owner. No order,
/// result name, matching body bytes, or Model count can substitute for a scope.
struct ClientEffectModelUnitObservations {
  compiled : ClientCompiledRun
  unit : EffectModelInvocationUnit
  members : Array[
    (ClientInferCallScope, @publication.CapturedEffectDependencyBody),
  ]
}

///|
fn ClientEffectModelUnitObservations::current(self : Self) -> Bool {
  self.members.all(selected => {
    let (scope, model) = selected
    client_infer_result_input_inventory_current(scope) &&
    effect_model_observation_matches_scope(self.unit, scope, model) &&
    (match scope.saved_origin {
      Some(saved) =>
        saved_model_imported_scope_matches(self.compiled, scope, saved)
      None =>
        client_infer_call_scope_matches(scope, self.compiled.owner, scope.input)
    })
  })
}

///|
pub fn prepare_client_effect_model_unit_observations(
  compiled : ClientCompiledRun,
  selected : ClientInferCallScope,
  observations : Array[
    (ClientInferCallScope, @publication.CapturedEffectDependencyBody),
  ],
  max_nodes : Int32,
) -> Result[ClientEffectModelUnitObservations, ClientEffectLocalInvocationIssue] {
  guard original_effect_model_scope_owner(compiled, selected) is Some(owner) else {
    return Err(ForeignCapturedInput)
  }
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard effect_model_invocation_unit(
      owner,
      program,
      selected.plan.occurrence.stage,
    )
    is Some(unit) else {
    return Err(MissingUnit)
  }
  guard observations.length() <= max_nodes &&
    compiled.compilation is Effects(allowed) else {
    return Err(Encoding)
  }
  let mut expected = 0
  let mut chosen = false
  let members = []
  for plan in allowed.compilation.compiled.infers {
    if plan.occurrence.stage != unit.unit {
      continue
    }
    guard observations.get(expected) is Some((scope, model)) &&
      physical_equal(scope.plan, plan) &&
      physical_equal(scope.owner, compiled.owner) else {
      return Err(ForeignCapturedInput)
    }
    chosen = chosen || physical_equal(selected, scope)
    members.push((scope, model))
    expected += 1
  }
  guard chosen && expected == observations.length() else {
    return Err(ForeignCapturedInput)
  }
  let prepared = { compiled, unit, members, }
  guard prepared.current() else { return Err(ForeignSourceObservation) }
  Ok(prepared)
}

///|
fn ClientEffectModelUnitObservations::member_body(
  self : Self,
  original : ClientInferCallScope,
) -> @publication.CapturedEffectDependencyBody? {
  for (scope, model) in self.members {
    if physical_equal(scope, original) {
      return Some(model)
    }
  }
  None
}

///|
// Sibling reads can independently bind a Model observation to the same
// captured evidence. Compare the retained leaves and interval, not the
// container created when an occurrence borrows them.
fn same_effect_model_source_original(
  left : @publication.ModelSourceObservation,
  right : @publication.ModelSourceObservation,
) -> Bool {
  let (source, input, started, completed) = @publication.model_source_observation_originals(
    left,
  )
  let (other_source, other_input, other_started, other_completed) = @publication.model_source_observation_originals(
    right,
  )
  physical_equal(source, other_source) &&
  physical_equal(input, other_input) &&
  started == other_started &&
  completed == other_completed
}

///|
fn same_effect_model_result_input_original(
  left : ClientInferResultArtifactInput,
  right : ClientInferResultArtifactInput,
) -> Bool {
  physical_equal(left.interface, right.interface) &&
  (match (left.original, right.original) {
    (Effect(artifact, manifest), Effect(other_artifact, other_manifest)) =>
      physical_equal(artifact, other_artifact) &&
      physical_equal(manifest, other_manifest)
    _ => false
  })
}

///|
// Select the actual original imports from each checked Model occurrence.
// Equal producer bodies on different receiving interfaces remain distinct.
fn collect_model_unit_result_input_originals(
  members : Array[ClientEffectModelUnitMemberInput],
  max_nodes : Int32,
) -> Result[
  Array[ClientInferResultArtifactInput],
  ClientEffectLocalInvocationIssue,
] {
  let scoped = []
  let by_interface : Map[String, ClientInferResultArtifactInput] = Map([])
  let encoded_interfaces : Set[String] = Set([])
  for original_model in members {
    let scope = original_model.scope
    let occurrence = scope.plan.occurrence
    let ordinals = occurrence.input.provenance.result_import_ordinals()
    guard scope.original_result_inputs.length() == ordinals.length() else {
      return Err(IncompleteResultImports)
    }
    for ordinal in ordinals {
      guard client_infer_scope_result_position(scope, ordinal) is Some(index) &&
        scope.original_result_inputs.get(index) is Some(input) &&
        physical_equal(input.occurrence, occurrence) &&
        @execution.completed_output_same_occurrence(input.input, scope.input) &&
        client_scope_result_import_original_matches(EffectScope, input) &&
        client_infer_result_artifact_original_current(input) else {
        return Err(ForeignResultImport)
      }
      if by_interface.get(input.interface.cid) is Some(original) {
        guard same_effect_model_result_input_original(original, input) else {
          return Err(ForeignResultImport)
        }
      } else {
        guard by_interface.length() < max_nodes else { return Err(Encoding) }
        by_interface[input.interface.cid] = input
      }
      if !(original_model.inputs is Captured(Some(_))) &&
        !encoded_interfaces.contains(input.interface.cid) {
        encoded_interfaces.insert(input.interface.cid)
        scoped.push(input)
      }
    }
  }
  Ok(scoped)
}

///|
fn ClientEffectModelUnitObservations::models(
  self : Self,
) -> Iter[@publication.CapturedEffectDependencyBody] {
  self.members.iter().map(selected => selected.1)
}

///|
/// Bound the original references before collecting the Unit inventory.
pub fn ClientEffectModelUnitObservations::input_count(
  self : ClientEffectModelUnitObservations,
) -> Int64? {
  let mut count = 0L
  for (scope, _) in self.members {
    let model_input = scope.named_sources.length().to_int64() +
      scope.sources.length().to_int64() +
      scope.original_result_inputs.length().to_int64() +
      (if scope.source is Some(_) { 1L } else { 0L })
    guard @execution.checked_preparation_add_product(count, model_input, 1L)
      is Some(next) else {
      return None
    }
    count = next
  }
  Some(count)
}

///|
/// One issued owner for all Results of the checked Unit. Selecting a Model
/// only changes which original output the Artifact must prove.
struct ClientEffectModelUnitAcquisition {
  observations : ClientEffectModelUnitObservations
  evidence : ClientEffectModelUnitEvidence
}

///|
pub fn ClientEffectModelUnitAcquisition::evidence(
  self : Self,
) -> ClientEffectModelUnitEvidence {
  self.evidence
}

///|
pub fn ClientEffectModelUnitAcquisition::matches_observations(
  self : ClientEffectModelUnitAcquisition,
  other : ClientEffectModelUnitObservations,
) -> Bool {
  let original = self.observations
  physical_equal(original.compiled, other.compiled) &&
  original.unit.unit == other.unit.unit &&
  original.members.length() == other.members.length() &&
  original.members
  .iter()
  .zip(other.members.iter())
  .all(pair => {
    let ((scope, model), (other_scope, other_model)) = pair
    physical_equal(scope, other_scope) && physical_equal(model, other_model)
  }) &&
  original.current()
}

///|
pub fn ClientEffectModelUnitAcquisition::for_scope(
  self : ClientEffectModelUnitAcquisition,
  scope : ClientInferCallScope,
) -> ClientEffectModelAcquiredEvidence? {
  guard self.observations.member_body(scope) is Some(model) &&
    self.observations.current() else {
    return None
  }
  Some(self.evidence.for_member(self.observations.compiled, scope, model))
}

///|
fn model_effect_import_observation_cids(
  scope_imports : Array[ClientScopeResultImportObservation],
  imports : ClientEffectImportedEvidence?,
) -> Array[String] {
  let observations = scope_imports.map(observed => observed.cid)
  if imports is Some(original) {
    for observed in original.observations {
      observations.push(observed.cid)
    }
  }
  observations
}

///|
fn append_model_effect_source_observations(
  observations : Array[String],
  scope : ClientInferCallScope,
  scope_sources : ClientInferComposedSources?,
  scope_imports : Array[ClientScopeResultImportObservation],
  imports : (ClientEffectImportedEvidence, ClientInferComposedSources?)?,
  lookup : ClientKeyedNativeCompletion?,
  keyed_from_scope : Bool,
) -> Unit {
  let occurrence = scope.plan.occurrence
  for source in client_infer_call_scope_source_observations(scope) {
    if scope_sources is Some(sources) &&
      sources.inputs
      .iter()
      .any(entry => {
        let input = entry.1
        physical_equal(input.observation, source) &&
        model_effect_scope_imported_source(scope_imports, input)
      }) {
      continue
    }
    if keyed_from_scope &&
      scope_sources
      .bind(sources => sources.keyed)
      .map(entry => physical_equal(entry.2, source)) ==
      Some(true) {
      continue
    }
    if imports is Some((original, Some(sources))) &&
      sources.inputs
      .iter()
      .any(entry => {
        let input = entry.1
        physical_equal(input.observation, source) &&
        model_effect_imported_source(original, input)
      }) {
      continue
    }
    if imports is Some((original, Some(sources))) &&
      client_infer_occurrence_coordinates(sources.occurrence) !=
      client_infer_occurrence_coordinates(occurrence) &&
      sources.keyed.map(entry => physical_equal(entry.2, source)) == Some(true) &&
      model_effect_imported_keyed(original, sources) {
      continue
    }
    let (evidence, _, _, _) = @publication.model_source_observation_originals(
      source,
    )
    // The complete Lookup observation replaces its narrower Source-only root.
    // Its actual captured Source body remains a transitive provenance selected.
    if lookup is Some(completed) && physical_equal(completed.source, evidence) {
      continue
    }
    let cid = @publication.run_evidence_value_identity(evidence)
    if !observations.contains(cid) {
      observations.push(cid)
    }
  }
  if lookup is Some(completed) {
    let cid = @publication.publication_contract_identity(completed.evidence)
    if !observations.contains(cid) {
      observations.push(cid)
    }
  }
}

///|
// A count never admits an import. Every original input is bound to the SAME
// captured Run and actual producer through its existing typed import proof.
fn model_effect_imports_match(
  owner : PreparedClientEffectComputation,
  scope : ClientInferCallScope,
  occurrence : ClientInferOccurrence,
  imports : (
    ClientEffectImportedEvidence,
    ClientInferComposedSources?,
    @execution.CompletedOutput,
    Int32,
    Int32,
  )?,
  scope_imports : Array[ClientScopeResultImportObservation],
) -> Bool {
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  let provenance = occurrence.input.provenance
  guard @checked.unit_result_import_count(program, occurrence.stage)
    is Some(count) &&
    @checked.unit_import_cid_count(program, occurrence.stage) == Some(count) else {
    return false
  }
  if count == 0 {
    return imports is None && scope_imports.is_empty()
  }
  let ordinals = provenance.result_import_ordinals()
  if imports is None &&
    scope_imports.length() == ordinals.length() &&
    scope.result_inputs.length() == ordinals.length() {
    if !client_infer_result_input_inventory_current(scope) {
      return false
    }
    // Every checked port appears exactly once, including repeated imports of
    // the same producer Result under distinct original input labels.
    for ordinal in ordinals {
      guard client_infer_scope_result_position(scope, ordinal) is Some(index) else {
        return false
      }
      let original = scope.original_result_inputs[index]
      let mut matches = 0
      for observed in scope_imports {
        if same_effect_model_result_input_original(original, observed.input) {
          matches += 1
        }
      }
      if matches != 1 {
        return false
      }
    }
    return true
  }
  guard scope_imports.is_empty() &&
    imports is Some((original, sources, output, max_depth, max_work)) &&
    original.custody is EffectInputs(inputs) &&
    model_effect_captured_imports_match(
      owner, scope, original, output, max_depth, max_work,
    ) else {
    return false
  }
  guard sources is Some(sources) else { return scope.named_sources.is_empty() }
  guard physical_equal(sources.occurrence.owner, scope.owner) &&
    client_infer_composed_source_origin_matches(sources.occurrence, occurrence) else {
    return false
  }
  for (slot, name) in sources.observation_ports {
    let input = sources.inputs[slot]
    if !scope.named_sources.any(entry => {
        entry.0 == name && physical_equal(entry.1, input.observation)
      }) ||
      !(model_effect_imported_source(original, input) ||
      model_effect_inline_source(program, occurrence.stage, input.original)) {
      return false
    }
  }
  @strategy.captured_effect_inputs_match_computation(inputs, owner.graph)
}
