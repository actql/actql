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
  index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> Bool {
  artifact.custody is AcquiredUnit(_) &&
  scope.saved_origin is Some(original) &&
  scope.original_result_inputs.get(index) is Some(bound) &&
  scope.result_inputs.get(index) is Some(current) &&
  physical_equal(bound, current) &&
  bound.original is Effect(producer, issued) &&
  physical_equal(producer, artifact) &&
  physical_equal(issued, manifest) &&
  physical_equal(original, saved) &&
  client_infer_saved_effect_result_artifact_matches(
    saved,
    scope.plan.occurrence,
    scope.plan,
    index,
    artifact,
    manifest,
  )
}

///|
/// The admitted provenance supplied for the checked inputs of a saved Model.
pub(all) enum ClientEffectSavedModelImportOriginals {
  DirectSourceOriginals(Array[ClientEffectAcquiredEvidence])
  RetainedResultOriginals
}

///|
/// A restored Model Unit whose external inputs are actual retained Results.
/// The imported owner supplies every checked producer, artifact and Scope;
/// historical Source observations alone cannot manufacture direct evidence.
/// This does not mix live Source admission into the restored input scheduler.
pub fn issue_restored_model_client_effect_imported_evidence(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  saved : ClientInferSavedCallScope,
  model : @publication.CapturedEffectDependencyBody,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  imports : ClientEffectImportedEvidence,
  originals : ClientEffectSavedModelImportOriginals,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  issue_saved_model_acquisition(
    compiled,
    scope,
    saved,
    model,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    PinnedImports(imports, originals),
    before_body,
  )
}

///|
/// Before the downstream task runs, the full Effect inventory cannot be
/// pinned. Only the already bound, checked producer ports may be borrowed.
pub fn issue_restored_model_unit_evidence(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  saved : ClientInferSavedCallScope,
  model : @publication.CapturedEffectDependencyBody,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  count : Int32,
  port : (Int32) -> (ClientEffectLocalResultArtifact, ClientEffectLocalManifest)?,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  issue_saved_model_acquisition(
    compiled,
    scope,
    saved,
    model,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    BoundPorts(count, port),
    before_body,
  )
}

///|
priv enum SavedModelImports {
  PinnedImports(
    ClientEffectImportedEvidence,
    ClientEffectSavedModelImportOriginals,
  )
  BoundPorts(
    Int32,
    (Int32) -> (ClientEffectLocalResultArtifact, ClientEffectLocalManifest)?,
  )
}

///|
fn issue_saved_model_acquisition(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  saved : ClientInferSavedCallScope,
  model : @publication.CapturedEffectDependencyBody,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  stage : SavedModelImports,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  guard compiled.compilation is Effects(allowed) &&
    physical_equal(scope.plan.owner, compiled.owner) &&
    allowed.compilation.compiled.infers.any(original => {
      physical_equal(original, scope.plan)
    }) &&
    client_infer_occurrence_matches_effect(
      scope.plan.occurrence,
      allowed.compilation.owner,
    ) &&
    scope.plan.keyed is None &&
    saved_model_imported_scope_matches(compiled, scope, saved) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let owner = allowed.compilation.owner
  let occurrence = scope.plan.occurrence
  let unit = occurrence.stage
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard @checked.unit_definition_cid(program, unit) is Some(definition) &&
    @checked.unit_used_values_cid(program, unit) is Some(values) &&
    @checked.unit_contracts_cid(program, unit) is Some(contracts) &&
    @checked.unit_result_import_count(program, unit) is Some(count) &&
    count > 0 &&
    @checked.unit_import_cid_count(program, unit) == Some(count) &&
    @publication.local_model_observation_matches_input(
      model,
      definition,
      occurrence.step,
      scope.artifact,
    ) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let current = () => {
    saved_model_imported_scope_matches(compiled, scope, saved) &&
    (match stage {
      PinnedImports(imports, _) =>
        @strategy.captured_effect_inputs_match_computation(
          imports.inputs,
          owner.graph,
        )
      BoundPorts(_, _) => client_infer_result_input_inventory_current(scope)
    })
  }
  let funded = before_body.map(fund => {
    (kind, shape) => fund(kind, shape) && current()
  })
  let observations = [@publication.captured_effect_dependency_body_cid(model)]
  let (imports, scope_imports, scopes, scope_relations) = match stage {
    BoundPorts(size, port) => {
      guard size == count &&
        saved.result_inputs.length() == count &&
        infer_all_result_ports(occurrence, count) else {
        return Err(Invocation(IncompleteResultImports))
      }
      let bound = match
        encode_scope_result_import_observations(
          count,
          definition,
          index => {
            guard port(index) is Some((artifact, manifest)) &&
              saved_model_retained_result_matches(
                scope, saved, index, artifact, manifest,
              ) else {
              return None
            }
            scope.original_result_inputs.get(index)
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
      (None, bound, scopes, relations)
    }
    PinnedImports(imports, originals) => {
      guard physical_equal(imports.owner, owner) &&
        client_effect_local_invocation_matches(imports.invocation, owner, unit) &&
        imports.observations.length() == count &&
        (match originals {
          RetainedResultOriginals => saved.result_inputs.length() == count
          DirectSourceOriginals(sources) =>
            sources.length() == count && scope.named_sources.length() == count
        }) &&
        @strategy.captured_effect_inputs_match_computation(
          imports.inputs,
          owner.graph,
        ) &&
        @strategy.captured_effect_inputs_run_definition_cid(imports.inputs) ==
        Some(@publication.publication_contract_identity(saved.definition)) else {
        return Err(Invocation(ForeignCapturedInput))
      }
      let seen : Map[String, Bool] = Map([])
      for index in 0..<imports.observations.length() {
        let observed = imports.observations[index]
        let producer = @strategy.captured_effect_result_import_producer(
          observed.captured,
        )
        let interface = @strategy.captured_effect_result_import_interface(
          observed.captured,
        )
        let producer_stage = @strategy.captured_effect_local_result_stage(
          producer,
        )
        guard observed.artifact.source
          is ResultSource(borrow, result_definition) &&
          physical_equal(observed.owner, owner) &&
          physical_equal(observed.inputs, imports.inputs) &&
          client_effect_local_artifact_matches_inputs(
            observed.artifact,
            imports.inputs,
          ) &&
          @strategy.captured_effect_result_import_matches(
            observed.captured,
            imports.inputs,
            unit,
            producer,
          ) &&
          @strategy.captured_any_result_borrows_share_view(
            borrow,
            @strategy.captured_effect_local_result_borrow(producer),
          ) &&
          client_effect_local_result_definition_matches(
            result_definition,
            owner,
            producer_stage,
            interface.result_name,
          ) &&
          client_effect_local_manifest_matches(
            observed.manifest,
            owner,
            observed.artifact.invocation,
            observed.manifest.artifacts,
          ) &&
          !seen.contains(interface.input_name) else {
          return Err(Invocation(ForeignResultImport))
        }
        match originals {
          RetainedResultOriginals => {
            guard @checked.unit_result_import_at(program, unit, index)
              is Some(expected) &&
              expected.input_name == interface.input_name &&
              saved_model_retained_result_matches(
                scope,
                saved,
                index,
                observed.artifact,
                observed.manifest,
              ) else {
              return Err(Invocation(ForeignResultImport))
            }
          }
          DirectSourceOriginals(sources) => {
            let source = sources[index]
            guard physical_equal(source.owner, owner) &&
              source.invocation.unit == producer_stage &&
              @strategy.captured_effect_inputs_acquired_source_matches(
                imports.inputs,
                producer_stage,
                source.identity,
              ) &&
              scope.named_sources.any(original => {
                original.0 == interface.input_name &&
                saved_model_imported_observation_matches(
                  original.1,
                  source.input,
                  source.observation,
                )
              }) else {
              return Err(Invocation(ForeignResultImport))
            }
          }
        }
        // The actual captured producer/interface/borrow determines this position.
        // A name, count, equal logical row set or CID never substitutes for it.
        seen[interface.input_name] = true
        observations.push(observed.cid)
      }

      (Some(imports), [], [imports.scope], [])
    }
  }
  observations.sort_by(@canonical_value.compare_utf16)
  let invocation = match
    issue_client_local_unit_invocation(
      owner,
      unit,
      definition,
      values,
      contracts,
      @checked.checked_local_policy_cid(program),
      observations,
      max_bytes,
      max_nodes,
      max_depth,
      before_body=funded,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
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
    PinnedImports(original, RetainedResultOriginals) =>
      if !original.observations.all(observed => {
          client_effect_local_artifact_matches_inputs(
            observed.artifact,
            original.inputs,
          )
        }) {
        return Err(Invocation(ForeignCapturedInput))
      }
    BoundPorts(_, port) =>
      for index, observed in scope_imports {
        guard observed.input.original is Effect(artifact, manifest) &&
          port(index) is Some((actual, live_manifest)) &&
          physical_equal(artifact, actual) &&
          physical_equal(manifest, live_manifest) &&
          client_infer_result_artifact_original_current(observed.input) else {
          return Err(Invocation(ForeignResultImport))
        }
      }
    _ => ()
  }
  Ok({
    compiled,
    call_scope: scope,
    model,
    invocation,
    direct: [],
    keyed: None,
    scope: combined,
    retention,
    imports,
    scope_imports,
    scope_relations,
  })
}
