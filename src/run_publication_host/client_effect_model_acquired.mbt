///|
/// Complete input provenance for one original Model Unit. Individual entries
/// remain ModelContribution and cannot become a whole-Unit Artifact. This
/// borrowed context neither owns the Model/Source nor authenticates custody.
struct ClientEffectModelAcquiredEvidence {
  compiled : ClientCompiledRun
  call_scope : ClientInferCallScope
  model : @publication.CapturedEffectDependencyBody
  invocation : ClientEffectLocalInvocation
  // Sources which contribute their own relation, excluding imported ancestry.
  direct : Array[ClientEffectAcquiredEvidence]
  keyed : (ClientKeyedLookupInput, ClientKeyedNativeCompletion)?
  scope : @publication.PublicationContract
  retention : @publication.PublicationContract
  scope_imports : Array[ClientScopeResultImportObservation]
  import_relations : Array[@publication.PublicationContract]
}

///|
/// Before a receiving task runs, only its already-bound producer ports
/// exist. The final publication instead borrows the pinned import inventory.
pub(all) enum ClientEffectModelUnitInputs {
  Captured(ClientEffectImportedEvidence?)
  Bound(
    Int32,
    (Int32) -> (ClientEffectLocalResultArtifact, ClientEffectLocalManifest)?,
  )
}

///|
/// Form the Unit proof once, using the already admitted acquisition context.
/// Each Model Result subsequently supplies its own checked output occurrence.
pub fn issue_effect_model_unit_acquisition(
  observations : ClientEffectModelUnitObservations,
  root : ClientInferCallScope,
  sources : ClientInferComposedSources?,
  inputs : ClientEffectModelUnitInputs,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[ClientEffectModelUnitAcquisition, ClientEffectAcquiredEvidenceIssue] {
  guard observations.member_body(root) is Some(model) &&
    observations.current() &&
    observations.matches_original_roots(root) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let funded = before_body.map(fund => {
    (kind, geometry) => fund(kind, geometry) && observations.current()
  })
  let compiled = observations.compiled
  let models = observations.models()
  let imports = match inputs {
    Captured(original) => original
    Bound(_, _) => None
  }
  let result = match (root.saved_origin, sources, inputs) {
    (Some(saved), _, Captured(Some(original))) =>
      issue_saved_model_acquisition(
        compiled,
        root,
        saved,
        model,
        retention,
        max_bytes,
        max_nodes,
        max_depth,
        PinnedImports(original),
        funded,
        models,
      )
    (Some(saved), _, Bound(count, port)) if count > 0 =>
      issue_saved_model_acquisition(
        compiled,
        root,
        saved,
        model,
        retention,
        max_bytes,
        max_nodes,
        max_depth,
        BoundPorts(count, port),
        funded,
        models,
      )
    (saved, Some(source), _) =>
      issue_original_model_acquisition(
        compiled, root, model, models, source, retention, max_bytes, max_nodes, max_depth,
        imports, saved, funded,
      )
    (saved, None, Captured(None) | Bound(_, _)) =>
      issue_original_source_free_model_acquisition(
        compiled, root, model, models, retention, max_bytes, max_nodes, max_depth,
        saved, funded,
      )
    _ => Err(Invocation(ForeignCapturedInput))
  }
  guard observations.current() && observations.matches_original_roots(root) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  result.map(acquired => { observations, acquired, })
}

///|
// External acquisitions and imported Results are independent inventories.
// Use the checked consumer ports even when the producer acquired no Sources.
fn live_model_scope_imports(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[
  Array[ClientScopeResultImportObservation],
  ClientEffectAcquiredEvidenceIssue,
] {
  if scope.result_inputs.is_empty() {
    return Ok([])
  }
  guard compiled.compilation is Effects(allowed) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  issue_scope_model_result_import_observations(
    allowed.compilation.owner,
    scope,
    max_bytes,
    max_nodes,
    max_depth,
    before_body~,
  ).map_err(issue => ClientEffectAcquiredEvidenceIssue::Invocation(issue))
}

///|
/// Seal the same Model invocation with its checked empty Source inventory.
pub fn issue_source_free_model_client_effect_evidence(
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  saved_scope~ : ClientInferSavedCallScope? = None,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  issue_original_source_free_model_acquisition(
    compiled,
    call_scope,
    model,
    Some(model).iter(),
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    saved_scope,
    before_body,
  )
}

///|
fn issue_original_source_free_model_acquisition(
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  models : Iter[@publication.CapturedEffectDependencyBody],
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  saved_scope : ClientInferSavedCallScope?,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  guard @strategy.graph_source_free_inputs_complete(compiled.owner.graph) &&
    client_compiled_run_source_free_result_policy_body(compiled) is Some(_) &&
    !client_infer_occurrence_has_checked_sources(call_scope.plan.occurrence) &&
    call_scope.source is None &&
    call_scope.sources.is_empty() &&
    call_scope.named_sources.is_empty() else {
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
  // Funding can retire the live producer or the saved Input. Neither the
  // local Invocation nor its empty acquisition scope can outlive that owner.
  let funded = before_body.map(fund => {
    (kind, geometry) => fund(kind, geometry) && current()
  })
  let scope_imports = match
    live_model_scope_imports(
      compiled, call_scope, max_bytes, max_nodes, max_depth, funded,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let invocation = match
    issue_model_effect_local_invocation(
      compiled,
      call_scope,
      model,
      models,
      None,
      max_bytes,
      max_nodes,
      max_depth,
      scope_imports~,
      before_body=funded,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        Invocation(if current() { issue } else { ForeignCapturedInput }),
      )
  }
  let (scopes, import_relations) = match
    model_scope_relations(
      scope_imports, max_bytes, max_nodes, max_depth, funded,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard scopes.all(source_free_effect_result_scope_matches) else {
    return Err(Relation(@publication.WrongScope))
  }
  let scope = @publication.issue_empty_acquisition_scope(
    max_bytes,
    max_nodes,
    max_depth,
    before_body=funded,
  ).map_err(issue => ClientEffectAcquiredEvidenceIssue::Relation(issue))
  guard current() else { return Err(Invocation(ForeignCapturedInput)) }
  scope.map(scope => {
    compiled,
    call_scope,
    model,
    invocation,
    direct: [],
    keyed: None,
    scope,
    retention,
    scope_imports,
    import_relations,
  })
}

///|
/// The original Model owner supplies its retained Scope and composed inputs.
/// No CID-only Source reconstruction, second request/Model, or contribution
/// upgrade is accepted. The caller backs these bounded metadata constructors.
pub fn issue_single_model_client_effect_acquired_evidence(
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  sources : ClientInferComposedSources,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  imports~ : ClientEffectImportedEvidence? = None,
  saved_scope~ : ClientInferSavedCallScope? = None,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  issue_original_model_acquisition(
    compiled,
    call_scope,
    model,
    Some(model).iter(),
    sources,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    imports,
    saved_scope,
    before_body,
  )
}

///|
fn issue_original_model_acquisition(
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  models : Iter[@publication.CapturedEffectDependencyBody],
  sources : ClientInferComposedSources,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  imports : ClientEffectImportedEvidence?,
  saved_scope : ClientInferSavedCallScope?,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[
  ClientEffectModelAcquiredEvidence,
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
      !sources.inputs.is_empty() &&
      saved.result_inputs.is_empty() &&
      call_scope.original_result_inputs.is_empty() &&
      @checked.unit_result_import_count(program, occurrence.stage) == Some(0) &&
      sources.inputs.all(input => {
        model_effect_inline_source(program, occurrence.stage, input.original)
      }) &&
      saved_model_imported_scope_matches(compiled, call_scope, saved) else {
      return Err(Invocation(ForeignCapturedInput))
    }
  }
  if call_scope.named_sources.length() !=
    sources.inputs.length() + (if sources.keyed is Some(_) { 1 } else { 0 }) {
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
    Some((name, observation, admitted)) => {
      let lookup = observation.lookup
      if lookup.closed || lookup.left.lookup_issue is Some(_) {
        return Err(Invocation(ForeignCapturedInput))
      }
      guard lookup.identity is Some(_) &&
        lookup.native_completion is Some(completed) else {
        return Err(Invocation(MissingCapturedInput))
      }
      guard lookup.left.composed is Some(original) &&
        physical_equal(original.compiled, compiled) &&
        client_composed_keyed_original_model_plan(original)
        is Some(original_plan) &&
        client_infer_occurrence_matches_plan(sources.occurrence, original_plan) else {
        return Err(Invocation(ForeignCapturedInput))
      }
      guard call_scope.named_sources.any(entry => {
          entry.0 == name && physical_equal(entry.1, admitted)
        }) &&
        physical_equal(observation.source, completed.source) &&
        physical_equal(observation.input, completed.input) else {
        return Err(Invocation(ForeignSourceObservation))
      }
      if client_infer_occurrence_coordinates(sources.occurrence) ==
        client_infer_occurrence_coordinates(call_scope.plan.occurrence) {
        guard physical_equal(original_plan, call_scope.plan) else {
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
            imports.map(value => model_effect_imported_keyed(value, sources)) ==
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
  let scope_imports = if imports is None {
    match
      live_model_scope_imports(
        compiled, call_scope, max_bytes, max_nodes, max_depth, before_body,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  } else {
    []
  }
  let invocation = match
    issue_model_effect_local_invocation(
      compiled,
      call_scope,
      model,
      models,
      keyed.map(value => value.1),
      max_bytes,
      max_nodes,
      max_depth,
      imports=imports.map(value => (value, sources)),
      scope_imports~,
      scope_sources=Some(sources),
      keyed_from_scope~,
      before_body~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  let direct = match
    build_model_effect_direct_sources(
      invocation,
      sources,
      retention,
      max_bytes,
      max_nodes,
      max_depth,
      before_body~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Static request encoding may invoke a Ref observer. Preserve the original
  // closure after that boundary; immutable equal-CID replacements do not win.
  if retained_keyed is Some((lookup, completed)) &&
    (
      lookup.closed ||
      lookup.left.lookup_issue is Some(_) ||
      !lookup.native_completion
      .map(value => physical_equal(value, completed))
      .unwrap_or(false)
    ) {
    return Err(Invocation(ForeignCapturedInput))
  }
  let (scopes, scope_relations) = match
    model_scope_relations(
      scope_imports, max_bytes, max_nodes, max_depth, before_body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut direct_count = 0
  for index, source in direct {
    if model_effect_scope_imported_source(scope_imports, sources.inputs[index]) {
      continue
    }
    if imports
      .map(original => {
        model_effect_imported_source(original, sources.inputs[index])
      })
      .unwrap_or(false) {
      continue
    }
    direct[direct_count] = source
    direct_count += 1
    scopes.push(source.scope)
  }
  let direct = if direct_count == 0 {
    []
  } else {
    direct.truncate(direct_count)
    direct.release_unused(placeholder=direct[0])
    direct
  }
  let import_relations = match imports {
    Some(original) => {
      scopes.push(original.scope)
      original.relations
    }
    None => scope_relations
  }
  if keyed is Some((lookup, _)) {
    guard lookup.publication_identity is Some(identity) else {
      return Err(Invocation(ForeignSourceObservation))
    }
    scopes.push(identity.scope)
  }
  let scope = match
    @publication.issue_combined_acquisition_scope(
      scopes,
      max_bytes,
      max_nodes,
      max_depth,
      before_body~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Relation(issue))
  }
  if saved_scope is Some(saved) &&
    !saved_model_imported_scope_matches(compiled, call_scope, saved) {
    return Err(Invocation(ForeignCapturedInput))
  }
  if !client_infer_result_input_inventory_current(call_scope) {
    return Err(Invocation(ForeignResultImport))
  }
  Ok({
    compiled,
    call_scope,
    model,
    invocation,
    direct,
    keyed,
    scope,
    retention,
    scope_imports,
    import_relations,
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
  value.invocation
}

///|
/// Borrow the exact combined acquisition scope already retained by this Model
/// Unit. Its Artifact refers to this original scope, including keyed Content
/// and imported Sources. This neither reissues a scope nor grants access.
pub fn client_effect_model_acquired_scope_json(
  value : ClientEffectModelAcquiredEvidence,
) -> String {
  @publication.publication_contract_json(value.scope)
}

///|
/// Copy only the bounded pointer array; the original complete inventory stays
/// private even if a caller removes an entry from its returned view.
pub fn client_effect_model_acquired_direct_sources(
  value : ClientEffectModelAcquiredEvidence,
) -> Array[ClientEffectAcquiredEvidence] {
  value.direct.copy()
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
/// Bind the named Result's exact export to the original completed Model host
/// output, directly or through its checked serial same-Unit suffix input.
/// The calling Model owner retains OutputUse/currentness; the captured
/// Run retains the same Result pin. No individual contribution can enter here
/// as a whole Unit, and equal rows or another completion are insufficient.
pub fn issue_model_client_effect_local_result_artifact(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  acquired : ClientEffectModelAcquiredEvidence,
  expected_output : @execution.CompletedOutput,
  definition : ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  run_invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  funding~ : ClientEffectModelArtifactFunding? = None,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  build_model_client_effect_local_result_artifact(
    owner,
    EffectInputs(inputs),
    exported,
    acquired,
    expected_output,
    definition,
    receipt,
    admission,
    run_definition,
    Some((run_invocation, observation)),
    max_bytes,
    max_nodes,
    max_depth,
    funding~,
  )
}

///|
/// Semantic Artifact of the actual completed Model Unit, before later Models.
/// The original Unit pins, full CallScope and output/suffix receipt remain the
/// issuer's custody. Final Run publication is unbound until its real completion.
pub fn issue_preconsumer_model_client_effect_unit_result_artifact(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  acquired : ClientEffectModelAcquiredEvidence,
  expected_output : @execution.CompletedOutput,
  definition : ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  build_model_client_effect_local_result_artifact(
    owner,
    AcquiredUnit(inputs),
    exported,
    acquired,
    expected_output,
    definition,
    receipt,
    admission,
    run_definition,
    None,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn build_model_client_effect_local_result_artifact(
  owner : PreparedClientEffectComputation,
  custody : ClientEffectLocalArtifactCustody,
  exported : @strategy.CapturedEffectLocalResultExport,
  acquired : ClientEffectModelAcquiredEvidence,
  expected_output : @execution.CompletedOutput,
  definition : ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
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
  let invocation = acquired.invocation
  if !effect_unit_export_matches_owner(owner, custody, invocation, exported) {
    return Err(ForeignOwner)
  }
  if !model_result_original_export_matches(
      owner, custody, exported, acquired, expected_output, receipt,
    ) {
    return Err(ForeignExport)
  }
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
      guard custody is EffectInputs(inputs) &&
        model_result_original_export_matches(
          owner, custody, exported, acquired, expected_output, receipt,
        ) &&
        @strategy.captured_effect_local_result_export_retained(inputs, exported) else {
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
      if !model_result_original_export_matches(
          owner, custody, exported, acquired, expected_output, receipt,
        ) ||
        !@strategy.captured_effect_local_result_export_retained(
          inputs, exported,
        ) {
        return Err(ForeignExport)
      }
      Some(relations)
    }
  }
  finish_effect_unit_artifact(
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
  let invocation = acquired.invocation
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
pub fn client_effect_model_acquired_matches_export(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  acquired : ClientEffectModelAcquiredEvidence,
  exported : @strategy.CapturedEffectLocalResultExport,
  expected_output : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  effect_unit_export_matches_owner(
    owner,
    EffectInputs(inputs),
    acquired.invocation,
    exported,
  ) &&
  model_result_original_export_matches(
    owner,
    EffectInputs(inputs),
    exported,
    acquired,
    expected_output,
    receipt,
  )
}

///|
pub fn client_effect_model_acquired_matches_unit_export(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  acquired : ClientEffectModelAcquiredEvidence,
  exported : @strategy.CapturedEffectLocalResultExport,
  expected_output : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Bool {
  effect_unit_export_matches_owner(
    owner,
    AcquiredUnit(inputs),
    acquired.invocation,
    exported,
  ) &&
  model_result_original_export_matches(
    owner,
    AcquiredUnit(inputs),
    exported,
    acquired,
    expected_output,
    receipt,
  )
}

///|
fn effect_model_acquired_source_relations(
  acquired : ClientEffectModelAcquiredEvidence,
) -> Iter[@publication.PublicationContract] {
  acquired.import_relations
  .iter()
  .concat(acquired.direct.iter().map(source => source.relation))
}

///|
fn effect_model_acquired_relations(
  acquired : ClientEffectModelAcquiredEvidence,
) -> Result[
  Iter[@publication.PublicationContract],
  ClientEffectLocalResultArtifactIssue,
] {
  let keyed = match acquired.keyed {
    None => Iter::empty()
    Some((lookup, completed)) => {
      guard !lookup.closed &&
        lookup.left.lookup_issue is None &&
        lookup.native_completion is Some(same) &&
        physical_equal(same, completed) else {
        return Err(ForeignOwner)
      }
      Some(completed.relation).iter()
    }
  }
  Ok(effect_model_acquired_source_relations(acquired).concat(keyed))
}

///|
fn effect_model_acquired_relation_cids(
  acquired : ClientEffectModelAcquiredEvidence,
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
    acquired,
    effect_model_acquired_relation_cids,
    acquired.invocation,
    acquired.compiled,
    acquired.scope,
    artifact,
    result,
    invocation,
    observation,
  )
}

///|
pub fn client_effect_model_acquired_scope_import_bodies(
  value : ClientEffectModelAcquiredEvidence,
) -> Array[(String, String, String)] {
  let bodies : Array[(String, String, String)] = []
  for observed in value.scope_imports {
    bodies.push(("result_import_observation", observed.cid, observed.wire))
  }
  if !value.scope_imports.is_empty() {
    // The scoped import body projection also supplies the independent direct
    // originals for the retained, preconsumer Model dependency closure.
    for relation in effect_model_acquired_source_relations(value) {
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
  acquired : ClientEffectModelAcquiredEvidence,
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
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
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
