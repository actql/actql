///|
// Authentication of the receiving Saved scope, not a new Source admission.
// The restored call scope must retain the SAME admitted artifact, effective
// inputs and named observations, in addition to its compiled Run and Plan.
fn saved_model_imported_scope_matches(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  saved : ClientInferSavedCallScope,
) -> Bool {
  if (scope.saved_origin is Some(owner) && !physical_equal(owner, saved)) ||
    !physical_equal(scope.owner, compiled.owner) ||
    !physical_equal(scope.plan, saved.plan) ||
    !physical_equal(scope.artifact, saved.artifact) ||
    !physical_equal(scope.effective, saved.effective) ||
    scope.named_sources.length() != saved.named_sources.length() {
    return false
  }
  for index in 0..<scope.named_sources.length() {
    let original = saved.named_sources[index]
    let retained = scope.named_sources[index]
    if retained.0 != original.0 {
      return false
    }
    if !physical_equal(retained.1, original.1) {
      // A restored input borrows observations from its captured DAG. Both
      // the exact retained Scope and its original Source leaves are required.
      guard scope.saved_origin is Some(owner) &&
        physical_equal(owner, saved) &&
        scope.sources.get(index) is Some(source) &&
        physical_equal(source, retained.1) &&
        saved_source_observation_matches(original.1, source) else {
        return false
      }
    }
  }
  client_infer_call_scope_matches(scope, compiled.owner, scope.input) &&
  client_infer_saved_call_scope_matches_originals(
    saved,
    compiled,
    saved.definition,
    scope.plan.occurrence,
    scope.plan,
  )
}

///|
// Only used after the actual imported producer has matched the nominal
// acquired Source identity. Evidence equality alone does not establish that
// ownership; this joins the authenticated Saved facts to that actual witness.
fn saved_model_imported_observation_matches(
  saved : @publication.ModelSourceObservation,
  input : @publication.RunEvidenceValue,
  source : @publication.RunEvidenceValue,
) -> Bool {
  let (original, _, _, _) = @publication.model_source_observation_originals(
    saved,
  )
  @publication.model_source_observation_matches_input(saved, input) &&
  @publication.run_evidence_value_identity(original) ==
  @publication.run_evidence_value_identity(source) &&
  @publication.run_evidence_value_json(original) ==
  @publication.run_evidence_value_json(source)
}

///|
// The restored Scope authenticates the original Result port and both body
// CIDs. The caller separately verifies the Artifact's live captured borrow.
fn saved_model_retained_result_matches(
  scope : ClientInferCallScope,
  saved : ClientInferSavedCallScope,
  ordinal : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> Bool {
  artifact.custody is AcquiredUnit(_) &&
  scope.saved_origin is Some(original) &&
  client_infer_scope_result_position(scope, ordinal) is Some(index) &&
  scope.original_result_inputs.get(index) is Some(bound) &&
  scope.result_inputs.get(index) is Some(current) &&
  physical_equal(bound, current) &&
  client_infer_result_artifact_original_current(bound) &&
  bound.original is Effect(producer, issued) &&
  physical_equal(producer, artifact) &&
  physical_equal(issued, manifest) &&
  physical_equal(original, saved) &&
  client_infer_saved_effect_result_artifact_matches(
    saved,
    scope.plan.occurrence,
    scope.plan,
    ordinal,
    artifact,
    manifest,
  )
}

///|
priv enum SavedModelImports {
  PinnedImports(ClientEffectImportedEvidence, @execution.CompletedOutput)
  BoundPorts(
    Int32,
    (Int32) -> (ClientEffectLocalResultArtifact, ClientEffectLocalManifest)?,
  )
}

///|
// Only the checked Sources received by the Model can add original leaves.
// A Source acquired in this Unit has its own evidence; an earlier Unit must
// lend the same Source through the actual imported Result.
fn saved_model_direct_source_inputs(
  program : @checked.CheckedProgram,
  unit : Int32,
  sources : ClientInferComposedSources,
  imported : (ClientInferSourceInput) -> Bool,
) -> Result[Array[ClientInferSourceInput], ClientEffectAcquiredEvidenceIssue] {
  let direct = []
  for (ordinal, _) in sources.ports {
    guard sources.inputs.get(ordinal) is Some(input) else {
      return Err(Invocation(ForeignSourceObservation))
    }
    if model_effect_inline_source(program, unit, input.original) {
      direct.push(input)
    } else if !imported(input) {
      return Err(Invocation(ForeignResultImport))
    }
  }
  Ok(direct)
}

///|
fn issue_saved_model_acquisition(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  saved : ClientInferSavedCallScope,
  sources : ClientInferComposedSources?,
  model : @publication.CapturedEffectDependencyBody,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  stage : SavedModelImports,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
  models : Iter[@publication.CapturedEffectDependencyBody],
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  guard original_effect_model_scope_owner(compiled, scope) is Some(owner) &&
    saved_model_imported_scope_matches(compiled, scope, saved) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  if sources is Some(original) &&
    scope.check_composed_sources(original, Some(saved)) is Err(issue) {
    return Err(issue)
  }
  let keyed = match (scope.plan.keyed, sources) {
    (None, _) => None
    (Some(_), Some(original)) => {
      guard original.keyed is Some((name, observation, admitted)) else {
        return Err(Invocation(MissingCapturedInput))
      }
      match
        original_model_effect_lookup(
          compiled,
          scope,
          original.occurrence,
          name,
          observation,
          admitted,
        ) {
        Ok((lookup, completed)) =>
          if !model_effect_lookup_receiver_matches(
              scope.plan,
              lookup.left.acquisition,
            ) ||
            lookup.left.composed.map(original => {
              infer_saved_call_scope_run_originals(
                saved,
                compiled,
                original.definition,
              )
            }) !=
            Some(true) ||
            client_model_lookup_replayed_at(lookup) is None ||
            !keyed_lookup_responses_current(lookup) {
            return Err(Invocation(ForeignCapturedInput))
          } else {
            Some((lookup, completed))
          }
        Err(issue) => return Err(Invocation(issue))
      }
    }
    (Some(_), None) => return Err(Invocation(MissingCapturedInput))
  }
  let occurrence = scope.plan.occurrence
  let unit = occurrence.stage
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  let provenance = occurrence.input.provenance
  guard effect_model_invocation_unit(owner, program, unit)
    is Some(invocation_unit) &&
    !provenance.result_import_ordinals().is_empty() &&
    effect_model_observation_matches_scope(invocation_unit, scope, model) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let current = () => {
    saved_model_imported_scope_matches(compiled, scope, saved) &&
    keyed
    .map(pair => {
      model_effect_lookup_completion_current(pair.0, pair.1) &&
      keyed_lookup_responses_current(pair.0)
    })
    .unwrap_or(true) &&
    (match stage {
      PinnedImports(imports, _) =>
        imports.custody is EffectInputs(inputs) &&
        @strategy.captured_effect_inputs_match_computation(inputs, owner.graph)
      BoundPorts(_, _) => client_infer_result_input_inventory_current(scope)
    })
  }
  let funded = before_body.map(fund => {
    (kind, shape) => fund(kind, shape) && current()
  })
  let observations = []
  let ordinals = provenance.result_import_ordinals()
  let count = ordinals.length()
  let (scope_imports, scopes, import_relations) = match stage {
    BoundPorts(size, port) => {
      guard size == count &&
        saved.result_inputs.length() == count &&
        infer_all_result_ports(occurrence, count) else {
        return Err(Invocation(IncompleteResultImports))
      }
      let bound = match
        encode_scope_result_import_observations(
          count,
          invocation_unit.definition,
          position => {
            let index = ordinals[position]
            guard client_infer_scope_result_position(scope, index)
              is Some(position) &&
              port(index) is Some((artifact, manifest)) &&
              saved_model_retained_result_matches(
                scope, saved, index, artifact, manifest,
              ) else {
              return None
            }
            scope.original_result_inputs.get(position)
          },
          current,
          max_bytes,
          max_nodes,
          max_depth,
          funded,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Invocation(issue))
      }
      for observed in bound {
        observations.push(observed.cid)
      }
      let (scopes, relations) = match
        model_scope_relations(bound, max_bytes, max_nodes, max_depth, funded) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      (bound, scopes, relations)
    }
    PinnedImports(imports, output) => {
      guard imports.custody is EffectInputs(inputs) &&
        @strategy.captured_effect_inputs_run_definition_cid(inputs) ==
        Some(@publication.publication_contract_identity(saved.definition)) else {
        return Err(Invocation(ForeignCapturedInput))
      }
      guard model_effect_captured_imports_match(
        owner, scope, imports, output, max_depth, max_nodes,
      ) else {
        return Err(Invocation(ForeignResultImport))
      }
      for observed in imports.observations {
        observations.push(observed.cid)
      }

      ([], [imports.scope], imports.relations)
    }
  }
  let direct_inputs = match sources {
    None => []
    Some(original) =>
      match
        saved_model_direct_source_inputs(program, unit, original, input => {
          match stage {
            BoundPorts(_, _) =>
              model_effect_scope_imported_source(scope_imports, input)
            PinnedImports(imports, _) =>
              model_effect_imported_source(imports, input)
          }
        }) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  for input in direct_inputs {
    let (source, _, _, _) = @publication.model_source_observation_originals(
      input.observation,
    )
    let cid = @publication.run_evidence_value_identity(source)
    if !observations.contains(cid) {
      observations.push(cid)
    }
  }
  if keyed is Some((lookup, completed)) {
    guard lookup.publication_identity is Some(identity) else {
      return Err(Invocation(ForeignSourceObservation))
    }
    observations.push(
      @publication.publication_contract_identity(completed.evidence),
    )
    scopes.push(identity.scope)
  }
  let invocation = match
    invocation_unit.issue(
      observations, models, max_bytes, max_nodes, max_depth, funded,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  let direct = match sources {
    None => []
    Some(original) =>
      match
        build_model_effect_direct_sources(
          invocation,
          original,
          direct_inputs.iter(),
          retention,
          max_bytes,
          max_nodes,
          max_depth,
          before_body=funded,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  for source in direct {
    scopes.push(source.scope)
  }
  let combined = match
    @publication.issue_combined_acquisition_scope(
      scopes,
      max_bytes,
      max_nodes,
      max_depth,
      before_body=funded,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Relation(issue))
  }
  if !current() {
    return Err(Invocation(ForeignCapturedInput))
  }
  match stage {
    PinnedImports(original, _) =>
      if !(original.custody is EffectInputs(inputs) &&
        original.observations.all(observed => {
          client_effect_local_artifact_matches_inputs(observed.artifact, inputs)
        })) {
        return Err(Invocation(ForeignCapturedInput))
      }
    BoundPorts(_, port) =>
      for position, observed in scope_imports {
        guard observed.input.original is Effect(artifact, manifest) &&
          port(ordinals[position]) is Some((actual, live_manifest)) &&
          physical_equal(artifact, actual) &&
          physical_equal(manifest, live_manifest) &&
          client_infer_result_artifact_original_current(observed.input) else {
          return Err(Invocation(ForeignResultImport))
        }
      }
  }
  Ok({
    compiled,
    call_scope: scope,
    model,
    invocation,
    direct,
    keyed,
    scope: combined,
    retention,
    scope_imports,
    import_relations,
  })
}
