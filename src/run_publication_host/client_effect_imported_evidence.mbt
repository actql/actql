///|
#derive(Eq, Debug)
pub(all) enum ClientEffectImportedEvidenceIssue {
  Invocation(ClientEffectLocalInvocationIssue)
  MissingScope
  IncompatibleScope
  Relation(@publication.AcquisitionRelationIssue)
}

///|
/// Dependency edges originate in actual retained import observations. This
/// owner carries their bodies until Store custody is established.
struct ClientEffectImportedEvidence {
  owner : PreparedClientEffectComputation
  custody : ClientEffectLocalArtifactCustody
  invocation : ClientEffectLocalInvocation
  observations : Array[ClientEffectResultImportObservation]
  lookup : ClientEffectImportedLookupCustody?
  observed_requests : Array[ClientKeyedObservedRequest]
  direct_sources : Array[ClientEffectImportedDirectEvidence]
  relations : Array[@publication.PublicationContract]
  scope : @publication.PublicationContract
}

///|
priv enum ClientEffectUnitInputEvidence {
  ResultImportEvidence(ClientEffectResultImportObservation)
  KeyedLookupEvidence(ClientEffectImportedLookupEvidence)
  DirectSourceEvidence(ClientEffectImportedDirectEvidence)
}

///|
priv struct ClientEffectImportedDirectEvidence {
  custody : ClientEffectImportedDirectCustody
  contribution : ClientLocalSourceUnitContribution
}

///|
priv struct ClientEffectImportedDirectCustody {
  original : ClientEffectSourceUnitInputs
  captured : @strategy.CapturedEffectRunDAG
  slot : Int32
}

///|
fn ClientEffectImportedDirectCustody::current(self : Self) -> Bool {
  let run = @strategy.captured_effect_run_dag(self.captured)
  let source = self.original.source
  guard source.receipts.get(self.slot) is Some(receipt) else { return false }
  let capture = receipt.source
  match source.occurrences.bindings[self.slot] {
    CaptureTask(task) =>
      @strategy.captured_task_source_matches(run, task, capture)
    SupplyPort(task, input) =>
      @strategy.captured_source_input_original_matches(
        run,
        task,
        input,
        capture,
        after_completion=true,
      )
  }
}

///|
priv enum ClientEffectImportOriginal {
  PreviewUnit(
    PreparedClientEffectComputation,
    @strategy.CapturedEffectInputs,
    Int32,
  )
  PreconsumerUnit(ClientEffectPreconsumerInputProvenance)
}

///|
priv struct ClientEffectImportedLookupEvidence {
  source : @publication.RunEvidenceValue
  scope : @publication.PublicationContract
  relation : @publication.PublicationContract
  lookup : ClientKeyedLookupInput
  custody : ClientEffectImportedLookupCustody
}

///|
priv enum ClientEffectImportedLookupCustody {
  PreviewLookup(
    ClientEffectKeyedOriginal,
    ClientKeyedLookupInput,
    @strategy.CapturedEffectRunDAG,
    ClientEffectKeyedGenericCompletion,
  )
  PreconsumerLookup(
    @strategy.CapturedEffectRunDAG,
    ClientKeyedLookupInput,
    Int32,
    Int32,
    ClientKeyedNativeCompletion,
  )
}

///|
fn ClientEffectImportedLookupCustody::current(self : Self) -> Bool {
  match self {
    PreviewLookup(parent, lookup, host, completed) =>
      client_effect_preview_lookup_completed(parent, lookup, host, completed)
    PreconsumerLookup(host, lookup, task, slot, completed) => {
      guard lookup.left.composed is Some(original) &&
        client_composed_keyed_original_model_plan(original) is Some(plan) else {
        return false
      }
      client_composed_keyed_completed_input_matches(
        lookup,
        host,
        task,
        slot,
        completed,
        plan.occurrence,
        slot => client_keyed_source_at(original, original.sources, slot),
      )
    }
  }
}

///|
pub fn issue_client_effect_imported_evidence(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  unit : Int32,
  observations : Array[ClientEffectResultImportObservation],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)? = None,
) -> Result[ClientEffectImportedEvidence, ClientEffectImportedEvidenceIssue] {
  issue_effect_preview_input_evidence(
    owner,
    inputs,
    unit,
    observations,
    [],
    max_bytes,
    max_nodes,
    max_depth,
    before_body,
    None,
  )
}

///|
pub(all) enum ClientEffectCompletedLookupInput {
  RegisteredLookup(ClientEffectKeyedOriginal, ClientKeyedLookupInput)
  ManagedLookup(ClientKeyedLookupInput)
}

///|
pub(all) enum ClientEffectCompletedUnitInputs {
  CapturedPreview(
    PreparedClientEffectComputation,
    @strategy.CapturedEffectInputs,
    @strategy.CapturedEffectRunDAG,
    Int32,
    Array[ClientEffectResultImportObservation],
    ClientEffectSourceUnitInputs?,
    ClientEffectCompletedLookupInput?,
  )
  AcquiredProducer(
    ClientEffectPreconsumerInputProvenance,
    Array[ClientEffectPreconsumerInput],
    Int32,
  )
}

///|
/// Assembly is shared by the post-Run preview and the pinned producer that a
/// Model needs before the final Run invocation exists.
pub fn issue_completed_client_effect_unit_evidence(
  original : ClientEffectCompletedUnitInputs,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund : (
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool,
) -> Result[
  (ClientEffectLocalInvocation, ClientEffectImportedEvidence?),
  ClientEffectImportedEvidenceIssue,
] {
  match original {
    CapturedPreview(owner, inputs, captured, unit, observations, source, keyed) =>
      issue_completed_effect_preview_unit(
        owner, inputs, captured, unit, observations, source, keyed, retention, max_bytes,
        max_nodes, max_depth, fund,
      )
    AcquiredProducer(provenance, inputs, max_work) =>
      issue_completed_effect_preconsumer_unit(
        provenance, inputs, retention, max_bytes, max_nodes, max_depth, max_work,
        fund,
      ).map(evidence => (evidence.invocation, Some(evidence)))
  }
}

///|
fn issue_completed_effect_preview_unit(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
  observations : Array[ClientEffectResultImportObservation],
  source : ClientEffectSourceUnitInputs?,
  keyed : ClientEffectCompletedLookupInput?,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund : (
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool,
) -> Result[
  (ClientEffectLocalInvocation, ClientEffectImportedEvidence?),
  ClientEffectImportedEvidenceIssue,
] {
  let run = @strategy.captured_effect_run_dag(captured)
  guard @strategy.captured_effect_inputs_match_captured_run(inputs, run) &&
    @strategy.captured_effect_inputs_match_computation(inputs, owner.graph) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let lookup = match keyed {
    Some(RegisteredLookup(parent, lookup)) =>
      match client_keyed_acquisition_coordinates(parent.keyed) {
        Some((stage, _, _)) if stage == unit =>
          Some((parent.keyed, RegisteredLookup(parent, lookup)))
        _ => None
      }
    Some(ManagedLookup(lookup)) => {
      let acquisition = lookup.left.acquisition
      match client_keyed_acquisition_coordinates(acquisition) {
        Some((stage, _, _)) if stage == unit =>
          Some((acquisition, ManagedLookup(lookup)))
        _ => None
      }
    }
    None => None
  }
  let graph = @strategy.captured_dag_graph(run)
  let mut expected_direct = 0
  let mut expected_lookup = None
  for address in graph.source_occurrence_addresses() {
    match address {
      @strategy_view.DirectInput(stage~, ..) if stage == unit =>
        expected_direct += 1
      @strategy_view.LookupInput(stage~, ..) if stage == unit => {
        // Source-only Effect admission already rejects AmbiguousKeyedJoin.
        // Match its completed acquisition to this exact checked address.
        guard expected_lookup is None else {
          return Err(Invocation(MissingCapturedInput))
        }
        expected_lookup = Some(address)
      }
      _ => ()
    }
  }
  guard lookup.bind(pair => {
      @strategy_view.checked_source_occurrence_address(pair.0.check)
    }) ==
    expected_lookup else {
    return Err(Invocation(MissingCapturedInput))
  }
  let direct = []
  if source is Some(original) {
    guard physical_equal(original.owner, owner) &&
      @strategy.captured_effect_inputs_run_definition_cid(inputs) ==
      Some(original.run_definition_cid) else {
      return Err(Invocation(ForeignCapturedInput))
    }
    for slot in client_source_unit_slots(original.source.occurrences, unit) {
      guard direct.length() < max_nodes else {
        return Err(Invocation(Encoding))
      }
      let custody = ClientEffectImportedDirectCustody::{
        original,
        captured,
        slot,
      }
      guard custody.current() else {
        return Err(Invocation(ForeignSourceObservation))
      }
      match
        prepare_imported_client_effect_direct_source(
          custody, retention, max_bytes, max_nodes, max_depth, fund,
        ) {
        Ok(value) => direct.push(value)
        Err(Invocation(issue)) => return Err(Invocation(issue))
        Err(Relation(issue)) => return Err(Relation(issue))
        Err(_) => return Err(Invocation(ForeignSourceObservation))
      }
    }
  }
  guard direct.length() == expected_direct else {
    return Err(Invocation(MissingCapturedInput))
  }
  if observations.is_empty() && direct.is_empty() && lookup is None {
    return issue_source_free_effect_unit_invocation(
        owner,
        unit,
        EffectInputs(inputs),
        max_bytes,
        max_nodes,
        max_depth,
        before_body=Some(fund),
      )
      .bind(invocation => {
        if @strategy.captured_effect_inputs_match_captured_run(inputs, run) {
          Ok((invocation, None))
        } else {
          Err(ForeignCapturedInput)
        }
      })
      .map_err(issue => Invocation(issue))
  }
  let completed_lookup = match lookup {
    None => None
    Some((_, RegisteredLookup(parent, held))) => {
      guard physical_equal(owner, parent.prepared) &&
        parent.generic is Some(state) &&
        state.completed is Some(completed) &&
        client_effect_preview_lookup_completed(
          parent, held, captured, completed,
        ) else {
        return Err(Invocation(ForeignResultImport))
      }
      Some({
        source: completed.observation.source,
        scope: completed.scope,
        relation: completed.lookup_relation,
        lookup: held,
        custody: PreviewLookup(parent, held, captured, completed),
      })
    }
    Some((_, ManagedLookup(held))) => {
      guard checked_completed_model_lookup_evidence(owner, captured, unit, held)
        is Some(value) else {
        return Err(Invocation(ForeignResultImport))
      }
      Some(value)
    }
  }
  issue_effect_preview_input_evidence(
    owner,
    inputs,
    unit,
    observations,
    direct,
    max_bytes,
    max_nodes,
    max_depth,
    Some(fund),
    completed_lookup,
  ).map(evidence => (evidence.invocation, Some(evidence)))
}

///|
fn issue_effect_preview_input_evidence(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  unit : Int32,
  observations : Array[ClientEffectResultImportObservation],
  direct : Array[ClientEffectImportedDirectEvidence],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
  keyed : ClientEffectImportedLookupEvidence?,
) -> Result[ClientEffectImportedEvidence, ClientEffectImportedEvidenceIssue] {
  guard observations.length() <= max_nodes - direct.length() else {
    return Err(Invocation(IncompleteResultImports))
  }
  let evidence = observations.map(observation => {
    ClientEffectUnitInputEvidence::ResultImportEvidence(observation)
  })
  for completed in direct {
    evidence.push(DirectSourceEvidence(completed))
  }
  if keyed is Some(completed) {
    evidence.push(KeyedLookupEvidence(completed))
  }
  issue_original_effect_imported_evidence(
    PreviewUnit(owner, inputs, unit),
    evidence,
    max_bytes,
    max_nodes,
    max_depth,
    before_body,
  )
}

///|
fn issue_original_effect_imported_evidence(
  original : ClientEffectImportOriginal,
  inputs : Array[ClientEffectUnitInputEvidence],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Result[ClientEffectImportedEvidence, ClientEffectImportedEvidenceIssue] {
  // Each caller built this list from the original ports. The construction
  // callback receives geometry without access to the evidence list.
  let (owner, custody, unit) = match original {
    PreviewUnit(owner, inputs, unit) => (owner, EffectInputs(inputs), unit)
    PreconsumerUnit(input) =>
      (input.owner, AcquiredUnit(input.inputs), input.unit)
  }
  let invocation = match
    issue_imported_client_effect_local_invocation_body(
      owner, custody, unit, inputs, max_bytes, max_nodes, max_depth, before_body,
      original,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  // Retain each producer's exact scope on its Relation. The downstream
  // scope is the canonical request inventory of those captured imports,
  // not a union of access permissions or a caller-supplied source list.
  let scopes : Array[@publication.PublicationContract] = []
  let relations : Array[@publication.PublicationContract] = []
  let observations = []
  let direct_sources = []
  let mut keyed_completion = None
  for input in inputs {
    match input {
      ResultImportEvidence(observation) => {
        observations.push(observation)
        let artifact = observation.artifact
        guard artifact.scope is Some(input_scope) else {
          return Err(MissingScope)
        }
        scopes.push(input_scope)
        match
          append_effect_import_relation(
            relations, artifact, input_scope, max_bytes, max_nodes, max_depth, before_body,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Relation(issue))
        }
      }
      KeyedLookupEvidence(completed) => {
        guard keyed_completion is None && completed.custody.current() else {
          return Err(Invocation(ForeignSourceObservation))
        }
        keyed_completion = Some(completed)
        scopes.push(completed.scope)
        retain_effect_input_relation(relations, completed.relation)
      }
      DirectSourceEvidence(completed) => {
        guard completed.custody.current() else {
          return Err(Invocation(ForeignSourceObservation))
        }
        direct_sources.push(completed)
        scopes.push(completed.contribution.scope)
        retain_effect_input_relation(relations, completed.contribution.relation)
      }
    }
  }
  let (scope_bytes, scope_nodes, scope_depth) = match keyed_completion {
    None => (max_bytes, max_nodes, max_depth)
    Some(_) => {
      // This combined inventory also names each actual RowRun Request. Use
      // the existing Effect dependency limits and the same body reservation.
      let limits = client_standard_effect_computation_limits().effects
      (
        limits.max_admission_text_bytes,
        limits.max_admission_nodes,
        limits.max_admission_depth,
      )
    }
  }
  let observed_requests = match keyed_completion {
    None => []
    Some(completed) => {
      guard capture_keyed_observed_requests(
          completed.lookup,
          scope_bytes,
          scope_nodes,
          scope_depth,
          before_body,
        )
        is Some(requests) &&
        completed.custody.current() else {
        return Err(Invocation(ForeignSourceObservation))
      }
      requests
    }
  }
  let scope = match
    @publication.issue_combined_acquisition_scope(
      scopes,
      scope_bytes,
      scope_nodes,
      scope_depth,
      before_body=before_body.map(prepare => {
        (kind, shape, keys, largest) => {
          prepare(kind, shape, MeasuredKeys(keys, largest))
        }
      }),
      observed_requests=keyed_completion.map(completed => {
        (completed.scope, observed_requests.map(request => request.cid))
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Relation(issue))
  }
  relations.sort_by(fn(a, b) {
    @canonical_value.compare_utf16(
      @publication.publication_contract_identity(a),
      @publication.publication_contract_identity(b),
    )
  })
  let original = {
    owner,
    custody,
    invocation,
    observations,
    lookup: keyed_completion.map(completed => completed.custody),
    observed_requests,
    direct_sources,
    relations,
    scope,
  }
  if !client_effect_imported_evidence_current(original, owner, custody) {
    return Err(Invocation(ForeignResultImport))
  }
  Ok(original)
}

///|
pub fn client_effect_imported_invocation(
  value : ClientEffectImportedEvidence,
) -> ClientEffectLocalInvocation {
  value.invocation
}

///|
/// The derived Result references this exact combined scope. Retain its body
/// alongside the input Relations so recovery can close the evidence graph.
pub fn client_effect_imported_scope_json(
  value : ClientEffectImportedEvidence,
) -> String {
  @publication.publication_contract_json(value.scope)
}

///|
/// The body's census and retrieval use the same retained evidence inventory.
pub fn client_effect_imported_dependency_body_count(
  value : ClientEffectImportedEvidence,
) -> Int64 {
  1L +
  value.observed_requests.length().to_int64() +
  value.observations.length().to_int64() +
  value.relations.length().to_int64() +
  7L * value.direct_sources.length().to_int64()
}

///|
/// Lend the original preimages with the identities named in their evidence.
pub fn each_client_effect_imported_dependency_body(
  value : ClientEffectImportedEvidence,
  emit : (String, String, String) -> Unit raise?,
) -> Unit raise? {
  for observation in value.observations {
    emit(
      "result_import_observation",
      client_effect_result_import_observation_cid(observation),
      client_effect_result_import_observation_json(observation),
    )
  }
  emit(
    "acquisition_scope",
    @publication.publication_contract_identity(value.scope),
    @publication.publication_contract_json(value.scope),
  )
  for request in value.observed_requests {
    emit("request_values", request.cid, request.wire)
  }
  for relation in value.relations {
    emit(
      "acquisition_relation",
      @publication.publication_contract_identity(relation),
      @publication.publication_contract_json(relation),
    )
  }
  for source in value.direct_sources {
    each_effect_source_contribution_body(
      source.custody.original.source.receipts[source.custody.slot],
      source.contribution,
      emit,
    )
  }
}

///|
/// Retain the canonical empty scope if an observed producer actually used it.
pub fn client_effect_imported_source_free_scope(
  value : ClientEffectImportedEvidence,
  invocation : @publication.PublicationContract,
) -> @publication.PublicationContract? {
  for observed in value.observations {
    if source_free_effect_result_scope_for_run(
        observed.artifact,
        value.owner,
        invocation,
      )
      is Some(scope) {
      return Some(scope)
    }
  }
  None
}

///|
pub fn client_effect_imported_relation_count(
  value : ClientEffectImportedEvidence,
) -> Int32 {
  value.relations.length()
}

///|
pub fn client_effect_imported_observation_count(
  value : ClientEffectImportedEvidence,
) -> Int32 {
  value.observations.length()
}

///|
pub fn client_effect_imported_direct_source_catalog(
  value : ClientEffectImportedEvidence,
) -> ClientEffectSourceUnitCatalog? {
  if value.direct_sources.is_empty() {
    None
  } else {
    Some({ evidence: value, })
  }
}

///|
/// Measure the already issued evidence while its original construction
/// owner holds the codec peak and funds one depth-bounded extent walk.
/// Include only the new holder, its arrays, invocation, scope and Relations.
/// Each observation element and the checked owner/inputs are original borrows.
pub fn client_effect_imported_evidence_retained_bytes(
  value : ClientEffectImportedEvidence,
  max_nodes : Int32,
  max_depth : Int32,
) -> Int64? {
  let (lookup_headers, lookup_refs, lookup_words) = match value.lookup {
    None => (0L, 0L, 0L)
    Some(PreviewLookup(_, _, _, _)) => (2L, 5L, 0L)
    Some(PreconsumerLookup(_, _, _, _, _)) => (2L, 4L, 2L)
  }
  let request_count = value.observed_requests.length().to_int64()
  let mut observed_wire_units = 0L
  for request in value.observed_requests {
    observed_wire_units += request.owned_wire_units.to_int64()
  }
  guard @shape.reference_array_retained_extent(
      4L,
      value.observations.capacity().to_int64() +
      value.relations.capacity().to_int64() +
      value.direct_sources.capacity().to_int64() +
      value.observed_requests.capacity().to_int64(),
    )
    is Some(arrays) &&
    @execution.preparation_representation_cost({
      // Each Request contributes its pair and CID. Only a replayed wire is
      // an owned String; live wire text remains on the original Lookup.
      record_headers: 4L +
      lookup_headers +
      arrays.record_headers +
      2L * request_count,
      reference_slots: 13L +
      lookup_refs +
      arrays.reference_slots +
      2L * request_count,
      scalar_words: 1L + lookup_words + arrays.scalar_words + request_count,
      owned_utf16_units: value.invocation.cid.length().to_int64() +
      value.invocation.wire.length().to_int64() +
      71L * request_count +
      observed_wire_units,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    local_effect_contract_retained_bytes(value.scope, max_nodes, max_depth)
    is Some(scope) &&
    @execution.checked_preparation_add_product(controls, scope, 1L)
    is Some(base) else {
    return None
  }
  let mut retained = base
  let direct_count = value.direct_sources.length().to_int64()
  guard @execution.preparation_representation_cost({
      record_headers: 3L * direct_count,
      reference_slots: 10L * direct_count,
      scalar_words: 2L * direct_count,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(direct_controls) &&
    @execution.checked_preparation_add_product(retained, direct_controls, 1L)
    is Some(total) else {
    return None
  }
  retained = total
  for direct in value.direct_sources {
    for
      contract in [
        direct.contribution.retention,
        direct.contribution.ordering,
        direct.contribution.scope,
      ] {
      guard local_effect_contract_retained_bytes(contract, max_nodes, max_depth)
        is Some(bytes) &&
        @execution.checked_preparation_add_product(retained, bytes, 1L)
        is Some(total) else {
        return None
      }
      retained = total
    }
    if direct.custody.original.source.receipts[direct.custody.slot].original
      is Whole(_) {
      let request = direct.contribution.request
      let units = @encode.document_text(request).length().to_int64() +
        direct.contribution.request_cid.length().to_int64()
      guard @execution.checked_preparation_add_product(retained, units, 2L)
        is Some(total) else {
        return None
      }
      retained = total
    }
  }
  for relation in value.relations {
    guard local_effect_contract_retained_bytes(relation, max_nodes, max_depth)
      is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(total) else {
      return None
    }
    retained = total
  }
  Some(retained)
}

///|
pub fn issue_imported_client_effect_local_result_artifact(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  imported : ClientEffectImportedEvidence,
  definition : ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  retention : @publication.PublicationContract,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  run_invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  if !client_effect_imported_evidence_matches_owner(imported, owner, inputs) {
    return Err(ForeignOwner)
  }
  if !@strategy.captured_effect_local_result_export_matches_receipt(
      inputs, exported, receipt,
    ) {
    return Err(ForeignExport)
  }
  let result = @strategy.captured_effect_local_result_export_result(exported)
  let borrow = @strategy.captured_effect_local_result_borrow(result)
  if @strategy.captured_effect_local_result_stage(result) !=
    imported.invocation.unit ||
    !client_effect_local_result_definition_matches(
      definition,
      owner,
      imported.invocation.unit,
      @execution.managed_result_occurrence_name(
        @strategy.captured_any_result_borrow_occurrence(borrow),
      ),
    ) {
    return Err(ForeignDefinition)
  }
  if @strategy.captured_effect_inputs_run_definition_cid(inputs) !=
    Some(@publication.publication_contract_identity(run_definition)) ||
    @publication.check_run_publication_program_binding(
      admission,
      run_definition,
      prepared_client_effect_computation_definition_cid(owner),
      prepared_client_effect_computation_semantics_cid(owner),
      prepared_client_effect_computation_environment_cid(owner),
    )
    is Err(_) {
    return Err(ForeignRun)
  }
  let (_, policy, authority) = match
    @publication.resolve_run_local_result_evidence_refs(
      admission, run_definition, run_invocation, observation, retention,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Context(issue))
  }
  build_client_effect_local_result_artifact(
    EffectInputs(inputs),
    ResultSource(borrow, definition),
    imported.invocation,
    receipt,
    Some(run_invocation),
    retention,
    @publication.publication_contract_identity(imported.scope),
    policy,
    authority,
    imported.relations.map(@publication.publication_contract_identity),
    max_bytes,
    max_nodes,
    max_depth,
    scope=Some(imported.scope),
  )
}

///|
/// Both public Result and private Table exports retain the exact imported
/// Invocation and its live producer observations, without reissuing either.
fn client_effect_imported_evidence_matches_owner(
  imported : ClientEffectImportedEvidence,
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
) -> Bool {
  client_effect_imported_evidence_current(imported, owner, EffectInputs(inputs))
}

///|
fn client_effect_imported_evidence_current(
  imported : ClientEffectImportedEvidence,
  owner : PreparedClientEffectComputation,
  custody : ClientEffectLocalArtifactCustody,
) -> Bool {
  physical_equal(imported.owner, owner) &&
  effect_result_import_custody_matches(imported.custody, custody, owner) &&
  imported.observations.all(observed => {
    @strategy.captured_effect_result_import_consumer(observed.captured) ==
    imported.invocation.unit &&
    check_effect_result_import_current(
      custody,
      observed.captured,
      observed.artifact,
    )
    is Ok(_)
  }) &&
  imported.direct_sources.all(source => source.custody.current()) &&
  imported.lookup.map(lookup => lookup.current()).unwrap_or(true)
}

///|
/// Measure the original consumer Artifact, including its derived input
/// Relations. Publication admission and each exact original are rechecked
/// again at the actual Artifact site after the managed reservation.
pub fn client_effect_imported_result_artifact_construction_geometry(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  imported : ClientEffectImportedEvidence,
  result_name : String,
  receipt : @execution.CompletedRelationExportReceipt,
  retention : @publication.PublicationContract,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, @encode.EncodingConstructionGeometry)],
  ClientEffectLocalResultArtifactIssue,
] {
  if !client_effect_imported_evidence_matches_owner(imported, owner, inputs) {
    return Err(ForeignOwner)
  }
  let (_, policy, _) = match
    @publication.resolve_run_local_result_evidence_refs(
      admission, run_definition, invocation, observation, retention,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Context(issue))
  }
  measure_client_effect_unit_result_artifact(
    owner,
    imported.invocation,
    imported.relations,
    imported.scope,
    retention,
    policy,
    result_name,
    receipt,
    admission,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Each checked import retains its observation position. Only the derived
/// dependency is shared when two ports read the same original.
fn append_effect_import_relation(
  relations : Array[@publication.PublicationContract],
  artifact : ClientEffectLocalResultArtifact,
  input_scope : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Result[Unit, @publication.AcquisitionRelationIssue] {
  let relation = match
    @publication.issue_derived_input_relation(
      artifact.artifact,
      artifact.evidence,
      input_scope,
      artifact.retention,
      max_bytes,
      max_nodes,
      max_depth,
      before_body=before_body.map(prepare => {
        (kind, shape, keys, largest) => {
          prepare(kind, shape, MeasuredKeys(keys, largest))
        }
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  retain_effect_input_relation(relations, relation)
  Ok(())
}

///|
/// Distinct checked occurrences retain distinct observations. Result
/// Derivations reference each canonical Relation exactly once.
fn retain_effect_input_relation(
  relations : Array[@publication.PublicationContract],
  relation : @publication.PublicationContract,
) -> Unit {
  let cid = @publication.publication_contract_identity(relation)
  if !relations.any(value => {
      @publication.publication_contract_identity(value) == cid
    }) {
    relations.push(relation)
  }
}
