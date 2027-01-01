///|
/// Complete input provenance for one original Model Unit. Individual entries
/// remain ModelContribution and cannot become a whole-Unit Artifact. This
/// borrowed context neither owns the Model/Source nor authenticates custody.
struct ClientEffectModelAcquiredEvidence {
  compiled : ClientCompiledRun
  call_scope : ClientInferCallScope
  model : @publication.CapturedEffectDependencyBody
  unit : ClientEffectModelUnitEvidence
}

///|
/// Before a receiving task runs, only its already-bound producer ports
/// exist. The final publication instead borrows the pinned import inventory.
pub(all) enum ClientEffectModelUnitInputs {
  Captured((ClientEffectImportedEvidence, @execution.CompletedOutput)?)
  Bound(
    Int32,
    (Int32) -> (ClientEffectLocalResultArtifact, ClientEffectLocalManifest)?,
  )
}

///|
priv struct ClientEffectModelDirectInput {
  sources : ClientInferComposedSources
  input : ClientInferSourceInput
}

///|
// These are borrowed originals. Preparing a Model member does not issue a
// Unit Invocation, Relation, or acquisition scope.
priv struct ClientEffectModelMemberAcquisition {
  observations : Array[String]
  direct : Array[ClientEffectModelDirectInput]
  keyed : (ClientKeyedLookupInput, ClientKeyedNativeCompletion)?
  retained_keyed : (ClientKeyedLookupInput, ClientKeyedNativeCompletion)?
  imports : ClientEffectImportedEvidence?
}

///|
struct ClientEffectModelUnitEvidence {
  invocation : ClientEffectLocalInvocation
  direct : Array[ClientEffectAcquiredEvidence]
  keyed : Array[(ClientKeyedLookupInput, ClientKeyedNativeCompletion)]
  scope : @publication.PublicationContract
  retention : @publication.PublicationContract
  scope_imports : Array[ClientScopeResultImportObservation]
  pinned_imports : Array[ClientEffectImportedEvidence]
  import_relations : Array[@publication.PublicationContract]
}

///|
fn ClientEffectModelUnitEvidence::for_member(
  self : Self,
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
) -> ClientEffectModelAcquiredEvidence {
  { compiled, call_scope, model, unit: self, }
}

///|
pub(all) struct ClientEffectModelUnitMemberInput {
  scope : ClientInferCallScope
  sources : ClientInferComposedSources?
  inputs : ClientEffectModelUnitInputs
}

///|
fn issue_prepared_effect_model_unit_evidence(
  unit : EffectModelInvocationUnit,
  members : Array[ClientEffectModelMemberAcquisition],
  scope_imports : Array[ClientScopeResultImportObservation],
  models : Iter[@publication.CapturedEffectDependencyBody],
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Result[ClientEffectModelUnitEvidence, ClientEffectAcquiredEvidenceIssue] {
  let observations = []
  let seen_observations : Set[String] = Set([])
  let direct_inputs : Array[ClientEffectModelDirectInput] = []
  let keyed : Array[(ClientKeyedLookupInput, ClientKeyedNativeCompletion)] = []
  let (scopes, import_relations) = match
    model_scope_relations(
      scope_imports, max_bytes, max_nodes, max_depth, before_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let pinned = []
  for model_input in members {
    for cid in model_input.observations {
      if !seen_observations.contains(cid) {
        seen_observations.insert(cid)
        observations.push(cid)
      }
    }
    for source in model_input.direct {
      if !direct_inputs.any(original => {
          same_effect_model_source_original(
            original.input.observation,
            source.input.observation,
          )
        }) {
        direct_inputs.push(source)
      }
    }
    if model_input.keyed is Some(pair) &&
      !keyed.any(original => {
        physical_equal(original.0, pair.0) && physical_equal(original.1, pair.1)
      }) {
      guard pair.0.publication_identity is Some(identity) else {
        return Err(Invocation(ForeignSourceObservation))
      }
      keyed.push(pair)
      scopes.push(identity.scope)
    }
    if model_input.imports is Some(original) &&
      !pinned.any(existing => physical_equal(existing, original)) {
      pinned.push(original)
      scopes.push(original.scope)
      for relation in original.relations {
        let cid = @publication.publication_contract_identity(relation)
        if !import_relations.any(item => {
            @publication.publication_contract_identity(item) == cid
          }) {
          import_relations.push(relation)
        }
      }
    }
  }
  let invocation = match
    unit.issue(
      observations, models, max_bytes, max_nodes, max_depth, before_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  let direct = match
    build_model_effect_direct_sources(
      invocation,
      direct_inputs.iter(),
      retention,
      max_bytes,
      max_nodes,
      max_depth,
      before_body~,
    ) {
    Ok(sources) => sources
    Err(issue) => return Err(issue)
  }
  for source in direct {
    scopes.push(source.scope)
  }
  let scope = if scopes.is_empty() {
    @publication.issue_empty_acquisition_scope(
      max_bytes,
      max_nodes,
      max_depth,
      before_body=before_body.map(prepare => {
        (kind, shape, keys, largest) => {
          prepare(kind, shape, MeasuredKeys(keys, largest))
        }
      }),
    )
  } else {
    @publication.issue_combined_acquisition_scope(
      scopes,
      max_bytes,
      max_nodes,
      max_depth,
      before_body=before_body.map(prepare => {
        (kind, shape, keys, largest) => {
          prepare(kind, shape, MeasuredKeys(keys, largest))
        }
      }),
    )
  }
  guard members.all(model_input => {
    model_input.retained_keyed is None ||
    (
      model_input.retained_keyed is Some((lookup, completed)) &&
      model_effect_lookup_completion_current(lookup, completed)
    )
  }) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  scope
  .map_err(issue => ClientEffectAcquiredEvidenceIssue::Relation(issue))
  .map(scope => {
    invocation,
    direct,
    keyed,
    scope,
    retention,
    scope_imports,
    pinned_imports: pinned,
    import_relations,
  })
}

///|
/// Form the Unit proof once, using the already admitted acquisition context.
/// Each Model Result subsequently supplies its own checked output occurrence.
pub fn issue_effect_model_unit_acquisition(
  observations : ClientEffectModelUnitObservations,
  originals : Array[ClientEffectModelUnitMemberInput],
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Result[ClientEffectModelUnitAcquisition, ClientEffectAcquiredEvidenceIssue] {
  guard observations.members.length() == originals.length() &&
    observations.current() else {
    return Err(Invocation(ForeignCapturedInput))
  }
  for index, original in originals {
    if !physical_equal(original.scope, observations.members[index].0) {
      return Err(Invocation(ForeignCapturedInput))
    }
  }
  let funded = before_body.map(fund => {
    (kind, geometry, keys) => {
      fund(kind, geometry, keys) && observations.current()
    }
  })
  let compiled = observations.compiled
  let scoped_inputs = match
    collect_model_unit_result_input_originals(originals, max_nodes) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  let scope_imports = match
    encode_scope_result_import_observations(
      scoped_inputs.length(),
      observations.unit.definition,
      index => scoped_inputs.get(index),
      () => observations.current(),
      max_bytes,
      max_nodes,
      max_depth,
      funded,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  let scoped_by_interface : Map[String, ClientScopeResultImportObservation] = Map([],
  )
  for observed in scope_imports {
    scoped_by_interface[observed.input.interface.cid] = observed
  }
  let members = []
  for index, original in originals {
    let scope = original.scope
    let model = observations.members[index].1
    let imports = match original.inputs {
      Captured(value) => value
      Bound(_, _) => None
    }
    let scoped = []
    if imports is None {
      for input in scope.original_result_inputs {
        guard scoped_by_interface.get(input.interface.cid) is Some(observed) else {
          return Err(Invocation(IncompleteResultImports))
        }
        scoped.push(observed)
      }
    }
    let model_input = match
      (scope.saved_origin, original.sources, original.inputs) {
      (Some(saved), sources, Captured(Some((original, output)))) =>
        prepare_saved_model_member_acquisition(
          compiled,
          scope,
          saved,
          sources,
          model,
          scoped,
          max_nodes,
          max_depth,
          PinnedImports(original, output),
        )
      (Some(saved), sources, Bound(count, port)) if !scoped.is_empty() =>
        prepare_saved_model_member_acquisition(
          compiled,
          scope,
          saved,
          sources,
          model,
          scoped,
          max_nodes,
          max_depth,
          BoundPorts(count, port),
        )
      (saved, Some(sources), _) =>
        prepare_original_model_member_acquisition(
          compiled, scope, model, sources, scoped, max_nodes, max_depth, imports,
          saved,
        )
      (saved, None, _) => {
        if !@strategy.graph_has_checked_sources(compiled.owner.graph) &&
          !(@strategy.graph_source_free_inputs_complete(compiled.owner.graph) &&
          client_compiled_run_source_free_result_policy_body(compiled)
          is Some(_)) {
          return Err(Invocation(ForeignCapturedInput))
        }
        prepare_source_free_model_member_acquisition(
          compiled, scope, model, scoped, max_nodes, max_depth, imports, saved,
        )
      }
    }
    match model_input {
      Ok(value) => members.push(value)
      Err(issue) => return Err(issue)
    }
  }
  let result = issue_prepared_effect_model_unit_evidence(
    observations.unit,
    members,
    scope_imports,
    observations.models(),
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    funded,
  )
  guard observations.current() else {
    return Err(Invocation(ForeignCapturedInput))
  }
  for index, original in originals {
    if original.scope.saved_origin is Some(_) &&
      members[index].retained_keyed is Some((lookup, _)) &&
      !keyed_lookup_responses_current(lookup) {
      return Err(Invocation(ForeignCapturedInput))
    }
    if original.inputs is Bound(_, port) &&
      original.scope.saved_origin is Some(saved) &&
      !saved_model_bound_ports_current(original.scope, saved, port) {
      return Err(Invocation(ForeignResultImport))
    }
    if original.inputs is Captured(Some((imports, _))) &&
      !client_effect_imported_evidence_current(
        imports,
        imports.owner,
        imports.custody,
      ) {
      return Err(Invocation(ForeignResultImport))
    }
  }
  result.map(evidence => { observations, evidence, })
}

///|
fn prepare_source_free_model_member_acquisition(
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  scope_imports : Array[ClientScopeResultImportObservation],
  max_nodes : Int32,
  max_depth : Int32,
  imports : (ClientEffectImportedEvidence, @execution.CompletedOutput)?,
  saved_scope : ClientInferSavedCallScope?,
) -> Result[
  ClientEffectModelMemberAcquisition,
  ClientEffectAcquiredEvidenceIssue,
] {
  let occurrence = call_scope.plan.occurrence
  guard call_scope.plan.keyed is None &&
    call_scope.source is None &&
    call_scope.sources.is_empty() &&
    call_scope.named_sources.is_empty() else {
    return Err(Invocation(ForeignCapturedInput))
  }
  if client_infer_occurrence_has_checked_sources(occurrence) &&
    !(client_infer_required_direct_source_slots(occurrence) is Ok([]) &&
    client_infer_checked_keyed_source(occurrence) is Ok(None)) {
    return Err(Invocation(ForeignCapturedInput))
  }
  let current = () => {
    match (saved_scope, call_scope.saved_origin) {
      (None, None) =>
        client_infer_call_scope_matches(
          call_scope,
          compiled.owner,
          call_scope.input,
        )
      (Some(saved), Some(original)) =>
        physical_equal(saved, original) &&
        call_scope.result_inputs.is_empty() &&
        client_infer_result_input_inventory_current(call_scope) &&
        saved.result_inputs.is_empty() &&
        saved_model_imported_scope_matches(compiled, call_scope, saved)
      _ => false
    }
  }
  guard current() else { return Err(Invocation(ForeignCapturedInput)) }
  guard original_effect_model_scope_owner(compiled, call_scope) is Some(owner) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard effect_model_invocation_unit(owner, program, occurrence.stage)
    is Some(unit) else {
    return Err(Invocation(MissingUnit))
  }
  guard model_effect_imports_match(
    owner,
    call_scope,
    occurrence,
    imports.map(value => (value.0, None, value.1, max_depth, max_nodes)),
    scope_imports,
  ) else {
    return Err(
      Invocation(
        if imports is None {
          IncompleteResultImports
        } else {
          ForeignResultImport
        },
      ),
    )
  }
  guard effect_model_observation_matches_scope(unit, call_scope, model) else {
    return Err(Invocation(ForeignSourceObservation))
  }
  guard scope_imports.all(observed => {
      observed.input.original is Effect(artifact, _) &&
      artifact.scope is Some(scope) &&
      source_free_effect_result_scope_matches(scope)
    }) &&
    imports.map(value => source_free_effect_result_scope_matches(value.0.scope)) !=
    Some(false) else {
    return Err(Relation(@publication.WrongScope))
  }
  guard current() else { return Err(Invocation(ForeignCapturedInput)) }
  Ok({
    observations: model_effect_import_observation_cids(
      scope_imports,
      imports.map(value => value.0),
    ),
    direct: [],
    keyed: None,
    retained_keyed: None,
    imports: imports.map(value => value.0),
  })
}

///|
fn prepare_original_model_member_acquisition(
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  sources : ClientInferComposedSources,
  scope_imports : Array[ClientScopeResultImportObservation],
  max_nodes : Int32,
  max_depth : Int32,
  imports : (ClientEffectImportedEvidence, @execution.CompletedOutput)?,
  saved_scope : ClientInferSavedCallScope?,
) -> Result[
  ClientEffectModelMemberAcquisition,
  ClientEffectAcquiredEvidenceIssue,
] {
  guard physical_equal(compiled.owner, call_scope.owner) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  if call_scope.check_composed_sources(sources, saved_scope) is Err(issue) {
    return Err(issue)
  }
  if saved_scope is Some(saved) {
    let occurrence = call_scope.plan.occurrence
    let program = @strategy.graph_program(occurrence.owner.graph)
    guard imports is None &&
      (match sources.keyed {
        None => true
        Some((_, obs, _)) =>
          client_model_lookup_replayed_at(obs.lookup) is Some(_) &&
          keyed_lookup_responses_current(obs.lookup)
      }) &&
      !sources.observation_ports.is_empty() &&
      saved.result_inputs.is_empty() &&
      call_scope.original_result_inputs.is_empty() &&
      occurrence.input.provenance.result_import_ordinals().is_empty() &&
      sources.observation_ports.all(port => {
        model_effect_inline_source(
          program,
          occurrence.stage,
          sources.inputs[port.0].original,
        )
      }) &&
      saved_model_imported_scope_matches(compiled, call_scope, saved) else {
      return Err(Invocation(ForeignCapturedInput))
    }
  }
  if call_scope.named_sources.length() !=
    sources.observation_ports.length() +
    sources.keyed.map(value => value.0.length()).unwrap_or(0) {
    return Err(Invocation(ForeignSourceObservation))
  }
  let mut keyed_from_scope = false
  let retained_keyed = match sources.keyed {
    None => {
      if call_scope.plan.keyed is Some(_) {
        return Err(Invocation(MissingCapturedInput))
      }
      None
    }
    Some((receivers, observation, admitted)) => {
      let (lookup, completed) = match
        original_model_effect_lookup(
          compiled,
          call_scope,
          sources.occurrence,
          receivers,
          observation,
          admitted,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Invocation(issue))
      }
      if client_infer_occurrence_coordinates(sources.occurrence) ==
        client_infer_occurrence_coordinates(call_scope.plan.occurrence) {
        guard model_effect_lookup_receiver_matches(
          call_scope.plan,
          lookup.left.acquisition,
        ) else {
          return Err(Invocation(ForeignCapturedInput))
        }
      } else {
        // The prior Model's complete lookup is transitive provenance of the
        // actual imported Result, not this Model's own lookup, root or scope.
        keyed_from_scope = imports is None &&
          call_scope.original_result_inputs.any(input => {
            match input.original {
              Effect(artifact, _) =>
                model_effect_keyed_artifact_lends_original(
                  sources,
                  call_scope.plan.occurrence,
                  input.interface,
                  artifact,
                )
              Whole(_, _, _) => false
            }
          })
        guard call_scope.plan.keyed is None &&
          (
            keyed_from_scope ||
            imports.map(value => model_effect_imported_keyed(value.0, sources)) ==
            Some(true)
          ) else {
          return Err(Invocation(ForeignResultImport))
        }
      }
      Some((lookup, completed))
    }
  }
  let keyed = if client_infer_occurrence_coordinates(sources.occurrence) ==
    client_infer_occurrence_coordinates(call_scope.plan.occurrence) {
    retained_keyed
  } else {
    None
  }
  guard original_effect_model_scope_owner(compiled, call_scope) is Some(owner) &&
    client_infer_call_scope_matches(
      call_scope,
      compiled.owner,
      call_scope.input,
    ) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let occurrence = call_scope.plan.occurrence
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard effect_model_invocation_unit(owner, program, occurrence.stage)
    is Some(unit) else {
    return Err(Invocation(MissingUnit))
  }
  guard model_effect_imports_match(
    owner,
    call_scope,
    occurrence,
    imports.map(value => (value.0, Some(sources), value.1, max_depth, max_nodes)),
    scope_imports,
  ) else {
    return Err(
      Invocation(
        if imports is None {
          IncompleteResultImports
        } else {
          ForeignResultImport
        },
      ),
    )
  }
  guard effect_model_observation_matches_scope(unit, call_scope, model) else {
    return Err(Invocation(ForeignSourceObservation))
  }
  let observations = model_effect_import_observation_cids(
    scope_imports,
    imports.map(value => value.0),
  )
  append_model_effect_source_observations(
    observations,
    call_scope,
    Some(sources),
    scope_imports,
    imports.map(value => (value.0, Some(sources))),
    keyed.map(value => value.1),
    keyed_from_scope,
  )
  // A compact evidence position is never an acquisition ordinal.
  let direct = []
  for (ordinal, _) in sources.ports {
    let input = sources.inputs[ordinal]
    if !model_effect_scope_imported_source(scope_imports, input) &&
      imports.map(original => model_effect_imported_source(original.0, input)) !=
      Some(true) {
      direct.push({ sources, input, })
    }
  }
  if direct.is_empty() &&
    keyed is None &&
    imports is None &&
    scope_imports.is_empty() {
    return Err(Relation(@publication.WrongScope))
  }
  if saved_scope is Some(saved) &&
    !saved_model_imported_scope_matches(compiled, call_scope, saved) {
    return Err(Invocation(ForeignCapturedInput))
  }
  if !client_infer_result_input_inventory_current(call_scope) {
    return Err(Invocation(ForeignResultImport))
  }
  Ok({
    observations,
    direct,
    keyed,
    retained_keyed,
    imports: imports.map(value => value.0),
  })
}

///|
/// SAME original observation context, not a claim of Model execution/current
/// permission. client_infer_host retains those checks around this projection.
pub fn client_effect_model_acquired_matches(
  value : ClientEffectModelAcquiredEvidence,
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
) -> Bool {
  physical_equal(value.compiled, compiled) &&
  physical_equal(value.call_scope, scope) &&
  physical_equal(value.model, model) &&
  client_infer_result_input_inventory_current(scope)
}

///|
pub fn client_effect_model_acquired_invocation(
  value : ClientEffectModelAcquiredEvidence,
) -> ClientEffectLocalInvocation {
  value.unit.invocation
}

///|
/// Borrow the exact combined acquisition scope already retained by this Model
/// Unit. Its Artifact refers to this original scope, including keyed Content
/// and imported Sources. This neither reissues a scope nor grants access.
pub fn ClientEffectModelUnitEvidence::scope_json(self : Self) -> String {
  @publication.publication_contract_json(self.scope)
}

///|
pub fn ClientEffectModelUnitEvidence::invocation(
  self : Self,
) -> ClientEffectLocalInvocation {
  self.invocation
}

///|
pub fn ClientEffectModelAcquiredEvidence::unit_evidence(
  self : Self,
) -> ClientEffectModelUnitEvidence {
  self.unit
}

///|
/// Copy only the bounded pointer array; the original complete inventory stays
/// private even if a caller removes an entry from its returned view.
pub fn client_effect_model_acquired_direct_sources(
  value : ClientEffectModelAcquiredEvidence,
) -> Array[ClientEffectAcquiredEvidence] {
  value.unit.direct_sources()
}

///|
pub fn ClientEffectModelUnitEvidence::direct_sources(
  self : Self,
) -> Array[ClientEffectAcquiredEvidence] {
  self.direct.copy()
}

///|
/// Numerical funding for the original Model Artifact issuer. The first
/// callback backs the relation vector and measuring sinks; the second backs
/// the measured contracts while those controls are still owned.
pub(all) struct ClientEffectModelArtifactFunding {
  reserve_measurement : (Int64) -> Bool
  reserve_bodies : (Array[(String, @encode.EncodingConstructionGeometry)]) -> Bool
}

///|
/// One named Result borrows its whole Model Unit's acquisition and the
/// original completion of each Model. The Result's committed edges, not the
/// order of those Models, decide which outputs form its provenance.
struct ClientEffectModelUnitResultEvidence {
  owner : PreparedClientEffectComputation
  custody : ClientEffectLocalArtifactCustody
  exported : @strategy.CapturedEffectLocalResultExport
  receipt : @execution.CompletedRelationExportReceipt
  unit : ClientEffectModelUnitAcquisition
  outputs : Array[(Int32, @execution.CompletedOutput)]
}

///|
pub fn ClientEffectModelUnitResultEvidence::acquisition(
  self : Self,
) -> ClientEffectModelUnitEvidence {
  self.unit.evidence
}

///|
pub fn ClientEffectModelUnitResultEvidence::current(self : Self) -> Bool {
  let unit = self.unit
  let invocation = unit.evidence.invocation
  let observations = unit.observations
  if self.outputs.length() != observations.members.length() ||
    !effect_unit_export_matches_owner(
      self.owner,
      self.custody,
      invocation,
      self.exported,
    ) {
    return false
  }
  for index, (task, _) in self.outputs {
    if task != observations.members[index].0.plan.task {
      return false
    }
  }
  observations.current() &&
  @strategy.captured_effect_model_unit_result_matches(
    self.exported,
    self.owner.graph,
    invocation.unit,
    self.outputs,
    self.receipt,
  )
}

///|
fn require_client_effect_model_unit_result_evidence(
  value : ClientEffectModelUnitResultEvidence,
) -> Result[
  ClientEffectModelUnitResultEvidence,
  ClientEffectLocalResultArtifactIssue,
] {
  if value.current() {
    Ok(value)
  } else {
    Err(ForeignExport)
  }
}

///|
pub fn prepare_client_effect_model_unit_result_evidence(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
  unit : ClientEffectModelUnitAcquisition,
  outputs : Array[(Int32, @execution.CompletedOutput)],
) -> Result[
  ClientEffectModelUnitResultEvidence,
  ClientEffectLocalResultArtifactIssue,
] {
  require_client_effect_model_unit_result_evidence({
    owner,
    custody: EffectInputs(inputs),
    exported,
    receipt,
    unit,
    outputs,
  })
}

///|
pub fn prepare_preconsumer_effect_model_unit_result_evidence(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
  unit : ClientEffectModelUnitAcquisition,
  outputs : Array[(Int32, @execution.CompletedOutput)],
) -> Result[
  ClientEffectModelUnitResultEvidence,
  ClientEffectLocalResultArtifactIssue,
] {
  require_client_effect_model_unit_result_evidence({
    owner,
    custody: AcquiredUnit(inputs),
    exported,
    receipt,
    unit,
    outputs,
  })
}

///|
pub fn issue_client_effect_model_unit_result_artifact(
  original : ClientEffectModelUnitResultEvidence,
  definition : ClientEffectLocalResultDefinition,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  final_context : (
    @publication.PublicationContract,
    @publication.RunEvidenceValue,
  )?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  funding~ : ClientEffectModelArtifactFunding? = None,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  if !original.current() {
    return Err(ForeignExport)
  }
  let owner = original.owner
  let custody = original.custody
  let exported = original.exported
  let acquired = original.acquisition()
  let receipt = original.receipt
  let invocation = acquired.invocation
  let borrow = @strategy.captured_effect_local_result_borrow(
    @strategy.captured_effect_local_result_export_result(exported),
  )
  let context = match
    effect_local_export_context(
      owner, custody, borrow, invocation, definition, admission, run_definition,
      final_context,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let (_, policy, authority) = context
  let measured_relations = match funding {
    None => None
    Some(fund) => {
      let relation_count = match effect_model_acquired_relations(acquired) {
        Ok(relations) => relations.fold(init=0L, (total, _) => total + 1L)
        Err(issue) => return Err(issue)
      }
      if !(fund.reserve_measurement)(relation_count) {
        return Err(Evidence(IssuanceEncoding))
      }
      if !original.current() {
        return Err(ForeignExport)
      }
      let relations = match effect_model_acquired_relation_cids(acquired) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let retention_shape = match
        @publication.result_retention_policy_construction_geometry(
          acquired.retention,
          policy,
          max_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Scope(issue))
      }
      let logical = @execution.completed_relation_export_identity(receipt)
      let metadata = match
        @publication.local_result_metadata_construction_geometry(
          definition.cid,
          invocation.cid,
          @execution.logical_relation_cid(logical),
          @execution.relation_schema_cid(
            @execution.completed_relation_export_schema_identity(receipt),
          ),
          definition.unit_definition_cid,
          relations,
          @publication.publication_contract_identity(acquired.scope),
          policy,
          "actql-common-host",
          authority,
          // A replacement retention's checked self CID has the same width.
          @publication.publication_contract_identity(acquired.retention),
          @execution.logical_relation_usage(logical).2,
          max_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Evidence(issue))
      }
      let bodies = [
        ("derivation_evidence", metadata[0]),
        ("ordering_evidence", metadata[1]),
        ("result_artifact", metadata[2]),
      ]
      if retention_shape is Some(shape) {
        bodies.push(("result_retention_policy", shape))
      }
      if !(fund.reserve_bodies)(bodies) {
        return Err(Evidence(IssuanceEncoding))
      }
      if !original.current() {
        return Err(ForeignExport)
      }
      Some(relations)
    }
  }
  let artifact = finish_effect_unit_artifact(
    acquired,
    effect_model_acquired_relation_cids,
    measured_relations,
    acquired.retention,
    acquired.scope,
    custody,
    borrow,
    definition,
    invocation,
    receipt,
    context,
    max_bytes,
    max_nodes,
    max_depth,
  )
  guard original.current() else { return Err(ForeignExport) }
  artifact
}

///|
fn model_result_original_export_matches(
  owner : PreparedClientEffectComputation,
  custody : ClientEffectLocalArtifactCustody,
  exported : @strategy.CapturedEffectLocalResultExport,
  acquired : ClientEffectModelAcquiredEvidence,
  expected_output : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  let invocation = acquired.unit.invocation
  let model_task = acquired.call_scope.plan.task
  // Select using immutable identity, not a failed current observation or task
  // numbering. Preserve every old direct original; a declined direct branch
  // never retries through the suffix path.
  if @execution.completed_relation_export_has_output_identity(
      receipt, expected_output,
    ) {
    (match custody {
      EffectInputs(inputs) =>
        @strategy.captured_effect_local_result_export_matches_receipt(
          inputs, exported, receipt,
        )
      AcquiredUnit(inputs) =>
        @strategy.captured_effect_local_unit_result_export_matches_receipt(
          inputs, exported, receipt,
        )
    }) &&
    @execution.completed_relation_export_matches_output(
      receipt, expected_output,
    )
  } else {
    match custody {
      EffectInputs(inputs) =>
        @strategy.captured_effect_local_result_export_matches_model_suffix(
          exported,
          inputs,
          owner.graph,
          invocation.unit,
          model_task,
          expected_output,
          receipt,
        )
      AcquiredUnit(inputs) =>
        @strategy.captured_effect_local_unit_result_export_matches_model_suffix(
          exported,
          inputs,
          owner.graph,
          invocation.unit,
          model_task,
          expected_output,
          receipt,
        )
    }
  }
}

///|
fn effect_model_acquired_source_relations(
  acquired : ClientEffectModelUnitEvidence,
) -> Iter[@publication.PublicationContract] {
  acquired.import_relations
  .iter()
  .concat(acquired.direct.iter().map(source => source.relation))
}

///|
fn effect_model_acquired_relations(
  acquired : ClientEffectModelUnitEvidence,
) -> Result[
  Iter[@publication.PublicationContract],
  ClientEffectLocalResultArtifactIssue,
] {
  for (lookup, completed) in acquired.keyed {
    guard model_effect_lookup_completion_current(lookup, completed) else {
      return Err(ForeignOwner)
    }
  }
  Ok(
    effect_model_acquired_source_relations(acquired).concat(
      acquired.keyed.iter().map(pair => pair.1.relation),
    ),
  )
}

///|
fn effect_model_acquired_relation_cids(
  acquired : ClientEffectModelUnitEvidence,
) -> Result[Array[String], ClientEffectLocalResultArtifactIssue] {
  effect_model_acquired_relations(acquired).map(originals => {
    let cids = originals
      .map(@publication.publication_contract_identity)
      .collect()
    cids.sort_by(@canonical_value.compare_utf16)
    cids
  })
}

///|
/// Public Result provenance from the same complete Model/local Artifact
/// owner. The private local Definition/Invocation never substitutes for the
/// public Named Result. This projects originals without another Model call,
/// compilation, Source read, policy join or physical custody claim.
pub fn client_effect_model_public_result_evidence_refs(
  materials : ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  acquired : ClientEffectModelAcquiredEvidence,
  artifact : ClientEffectLocalResultArtifact,
  result : Int32,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
) -> Result[
  (String, Array[String], String, String, String),
  ClientEffectLocalResultArtifactIssue,
] {
  effect_public_result_evidence_refs(
    materials,
    inputs,
    acquired.unit,
    effect_model_acquired_relation_cids,
    acquired.unit.invocation,
    acquired.compiled,
    acquired.unit.scope,
    artifact,
    result,
    invocation,
    observation,
  )
}

///|
pub fn ClientEffectModelUnitEvidence::pinned_imports(
  self : Self,
) -> Iter[ClientEffectImportedEvidence] {
  self.pinned_imports.iter()
}

///|
pub fn ClientEffectModelUnitEvidence::scope_import_bodies(
  self : Self,
) -> Array[(String, String, String)] {
  let bodies : Array[(String, String, String)] = []
  for observed in self.scope_imports {
    bodies.push(("result_import_observation", observed.cid, observed.wire))
  }
  if !self.scope_imports.is_empty() {
    // The scoped import body projection also supplies the independent direct
    // originals for the retained, preconsumer Model dependency closure.
    for relation in effect_model_acquired_source_relations(self) {
      bodies.push(
        (
          "acquisition_relation",
          @publication.publication_contract_identity(relation),
          @publication.publication_contract_json(relation),
        ),
      )
    }
  }
  bodies
}

///|
/// Geometry from the same local Definition and Result evidence emitters, over
/// this actual completed Model's original Scope/import relations and receipt.
/// Future CID positions contribute only their fixed canonical width.
pub fn client_effect_model_unit_artifact_construction_geometry(
  owner : PreparedClientEffectComputation,
  acquired : ClientEffectModelUnitEvidence,
  result_name : String,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, @encode.EncodingConstructionGeometry)],
  ClientEffectLocalResultArtifactIssue,
] {
  effect_unit_result_geometry(
    owner,
    acquired,
    effect_model_acquired_relation_cids,
    acquired.invocation,
    acquired.scope,
    acquired.retention,
    result_name,
    receipt,
    admission,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn model_scope_relations(
  scope_imports : Array[ClientScopeResultImportObservation],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Result[
  (
    Array[@publication.PublicationContract],
    Array[@publication.PublicationContract],
  ),
  ClientEffectAcquiredEvidenceIssue,
] {
  let scopes = []
  let scope_relations : Array[@publication.PublicationContract] = []
  for observed in scope_imports {
    guard observed.input.original is Effect(artifact, _) &&
      artifact.scope is Some(original_scope) else {
      return Err(Relation(@publication.WrongScope))
    }
    scopes.push(original_scope)
    match
      append_effect_import_relation(
        scope_relations, artifact, original_scope, max_bytes, max_nodes, max_depth,
        before_body,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Relation(issue))
    }
  }
  Ok((scopes, scope_relations))
}
