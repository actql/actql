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
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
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
fn ClientEffectModelUnitObservations::matches_original_roots(
  self : Self,
  root : ClientInferCallScope,
) -> Bool {
  self.member_body(root) is Some(_) &&
  self.members.all(selected => {
    let (scope, _) = selected
    scope.named_sources.all(actual => {
      root.named_sources.any(original => {
        actual.0 == original.0 && physical_equal(actual.1, original.1)
      })
    }) &&
    scope.original_result_inputs.all(actual => {
      physical_equal(actual.occurrence, scope.plan.occurrence) &&
      @execution.completed_output_same_occurrence(actual.input, scope.input) &&
      client_infer_result_artifact_original_current(actual) &&
      root.original_result_inputs.any(original => {
        guard physical_equal(original.interface, actual.interface) else {
          return false
        }
        match (original.original, actual.original) {
          (Effect(artifact, manifest), Effect(actual_artifact, actual_manifest)) =>
            physical_equal(artifact, actual_artifact) &&
            physical_equal(manifest, actual_manifest)
          _ => false
        }
      })
    })
  })
}

///|
fn ClientEffectModelUnitObservations::models(
  self : Self,
) -> Iter[@publication.CapturedEffectDependencyBody] {
  self.members.iter().map(selected => selected.1)
}

///|
pub fn ClientEffectModelUnitObservations::acquisition_root(
  self : ClientEffectModelUnitObservations,
) -> ClientInferCallScope? {
  for (scope, _) in self.members {
    if self.matches_original_roots(scope) {
      return Some(scope)
    }
  }
  None
}

///|
/// One issued owner for all Results of the checked Unit. Selecting a Model
/// only changes which original output the Artifact must prove.
struct ClientEffectModelUnitAcquisition {
  observations : ClientEffectModelUnitObservations
  acquired : ClientEffectModelAcquiredEvidence
}

///|
pub fn ClientEffectModelUnitAcquisition::for_scope(
  self : ClientEffectModelUnitAcquisition,
  scope : ClientInferCallScope,
) -> ClientEffectModelAcquiredEvidence? {
  guard self.observations.member_body(scope) is Some(model) &&
    self.observations.current() &&
    self.observations.matches_original_roots(self.acquired.call_scope) else {
    return None
  }
  if physical_equal(scope, self.acquired.call_scope) {
    Some(self.acquired)
  } else {
    Some({ ..self.acquired, call_scope: scope, model, })
  }
}

///|
/// Project one completed Model Unit's semantic identity. The retained compiler
/// and input Scope choose the Unit and its complete Source observation closure;
/// neither a Query requirement nor an input-free Unit is synthesized. The
/// admitted Model body is semantic DATA, not physical completion or permission.
/// The original Model owner supplies that body through its live output/issuer
/// wrapper. Result export, Store custody and Preview remain separate checks.
pub fn issue_single_model_client_effect_local_invocation(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientEffectLocalInvocation, ClientEffectLocalInvocationIssue] {
  issue_model_effect_local_invocation(
    compiled,
    scope,
    model,
    Some(model).iter(),
    None,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn issue_model_effect_local_invocation(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  models : Iter[@publication.CapturedEffectDependencyBody],
  lookup : ClientKeyedNativeCompletion?,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  imports~ : (ClientEffectImportedEvidence, ClientInferComposedSources)? = None,
  scope_imports~ : Array[ClientScopeResultImportObservation] = [],
  scope_sources~ : ClientInferComposedSources? = None,
  keyed_from_scope~ : Bool = false,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[ClientEffectLocalInvocation, ClientEffectLocalInvocationIssue] {
  guard original_effect_model_scope_owner(compiled, scope) is Some(owner) &&
    client_infer_call_scope_matches(scope, compiled.owner, scope.input) else {
    return Err(ForeignCapturedInput)
  }
  let occurrence = scope.plan.occurrence
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard effect_model_invocation_unit(owner, program, occurrence.stage)
    is Some(unit) else {
    return Err(MissingUnit)
  }
  if !model_effect_imports_match(
      owner, scope, occurrence, imports, scope_imports,
    ) {
    return Err(
      if imports is None {
        IncompleteResultImports
      } else {
        ForeignResultImport
      },
    )
  }
  if !effect_model_observation_matches_scope(unit, scope, model) {
    return Err(ForeignSourceObservation)
  }
  let observations = []
  for observed in scope_imports {
    observations.push(observed.cid)
  }
  if imports is Some((original, _)) {
    for observed in original.observations {
      observations.push(observed.cid)
    }
  }
  for source in client_infer_call_scope_source_observations(scope) {
    if scope_sources is Some(sources) &&
      sources.inputs.any(input => {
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
    if imports is Some((original, sources)) &&
      sources.inputs.any(input => {
        physical_equal(input.observation, source) &&
        model_effect_imported_source(original, input)
      }) {
      continue
    }
    if imports is Some((original, sources)) &&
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
    observations.push(
      @publication.publication_contract_identity(completed.evidence),
    )
  }
  unit.issue(
    observations, models, max_wire_bytes, max_nodes, max_depth, before_body,
  )
}

///|
// A count never admits an import. Every original input is bound to the SAME
// captured Run and actual producer through its existing typed import proof.
fn model_effect_imports_match(
  owner : PreparedClientEffectComputation,
  scope : ClientInferCallScope,
  occurrence : ClientInferOccurrence,
  imports : (ClientEffectImportedEvidence, ClientInferComposedSources)?,
  scope_imports : Array[ClientScopeResultImportObservation],
) -> Bool {
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard @checked.unit_result_import_count(program, occurrence.stage)
    is Some(count) &&
    @checked.unit_import_cid_count(program, occurrence.stage) == Some(count) else {
    return false
  }
  if count == 0 {
    return imports is None && scope_imports.is_empty()
  }
  if imports is None &&
    scope_imports.length() == count &&
    scope.result_inputs.length() == count {
    if !client_infer_result_input_inventory_current(scope) {
      return false
    }
    // Every checked port appears exactly once, including repeated imports of
    // the same producer Result under distinct original input labels.
    for index in 0..<count {
      guard @checked.unit_result_import_at(program, occurrence.stage, index)
        is Some(interface) else {
        return false
      }
      let mut matches = 0
      for observed in scope_imports {
        if physical_equal(observed.input.interface, interface) &&
          scope.original_result_inputs.any(original => {
            physical_equal(original, observed.input)
          }) {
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
    imports is Some((original, sources)) &&
    physical_equal(original.owner, owner) &&
    original.invocation.unit == occurrence.stage &&
    original.observations.length() == count &&
    physical_equal(sources.occurrence.owner, scope.owner) &&
    client_infer_composed_source_origin_matches(sources.occurrence, occurrence) &&
    original.custody is EffectInputs(inputs) &&
    @strategy.captured_effect_inputs_match_computation(inputs, owner.graph) else {
    return false
  }
  for observed in original.observations {
    let producer = @strategy.captured_effect_result_import_producer(
      observed.captured,
    )
    guard @strategy.captured_effect_result_import_matches(
      observed.captured,
      inputs,
      occurrence.stage,
      producer,
    ) else {
      return false
    }
  }
  for input in sources.inputs {
    if !scope.named_sources.any(entry => {
        entry.0 == input.name && physical_equal(entry.1, input.observation)
      }) ||
      !(model_effect_imported_source(original, input) ||
      model_effect_inline_source(program, occurrence.stage, input.original)) {
      return false
    }
  }
  @strategy.captured_effect_inputs_match_computation(inputs, owner.graph)
}
