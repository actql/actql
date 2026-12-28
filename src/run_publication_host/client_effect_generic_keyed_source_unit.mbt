///|
fn client_effect_keyed_generic_completed(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  state : ClientEffectKeyedGenericState,
) -> Bool {
  physical_equal(state.lookup, lookup) &&
  parent.generic is Some(same) &&
  physical_equal(same, state) &&
  state.completed is Some(_) &&
  state.bodies is Some(_) &&
  lookup.identity is Some(_) &&
  lookup.read is Some(read) &&
  lookup.holding is Some(holding) &&
  @resources.holding_available(parent.ledger, holding) &&
  client_effect_keyed_lookup_matches_parent(lookup, parent, parent.ledger) &&
  @execution.supplied_relation_read_available(read)
}

///|
fn prepare_client_effect_generic_keyed_source_unit(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  state : ClientEffectKeyedGenericState,
  host : @strategy.CapturedEffectRunDAG,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[ClientEffectKeyedSourceUnit, ClientEffectAcquiredEvidenceIssue] {
  guard client_effect_keyed_source_host_matches(parent, lookup, host) &&
    state.completed is Some(completed) &&
    state.sources is [source] &&
    lookup.publication_identity is Some(identity) &&
    physical_equal(identity.scope, completed.scope) &&
    @publication.result_retention_bounds_equal(completed.retention, retention) &&
    @publication.result_retention_bounds_equal(source.retention, retention) &&
    client_keyed_acquisition_coordinates(parent.keyed) is Some((unit, _, _)) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let program = @checked.effect_program_static_checked_computation(
    parent.prepared.candidate,
  )
  guard @checked.unit_definition_cid(program, unit) is Some(definition) &&
    @checked.unit_used_values_cid(program, unit) is Some(values) &&
    @checked.unit_contracts_cid(program, unit) is Some(contracts) &&
    @checked.unit_result_import_count(program, unit) == Some(0) &&
    @checked.unit_import_cid_count(program, unit) == Some(0) else {
    return Err(Invocation(MissingUnit))
  }
  let observations = [
    @publication.run_evidence_value_identity(source.observation),
    @publication.run_evidence_value_identity(completed.observation.source),
  ]
  // These requests belong to the same completed lookup. Equal Request bytes
  // may occur under a different Source, so preserve the original association.
  let scope = match
    @publication.issue_combined_acquisition_scope(
      [source.scope, completed.scope],
      max_bytes,
      max_nodes,
      max_depth,
      before_body~,
      observed_requests=Some((completed.scope, completed.response_request_cids)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Relation(issue))
  }
  let invocation = match
    issue_client_local_unit_invocation(
      parent.prepared,
      unit,
      definition,
      values,
      contracts,
      @checked.checked_local_policy_cid(program),
      observations,
      max_bytes,
      max_nodes,
      max_depth,
      before_body~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  let relations = [
    @publication.publication_contract_identity(source.relation),
    @publication.publication_contract_identity(completed.lookup_relation),
  ]
  relations.sort_by(@canonical_value.compare_utf16)
  guard client_effect_keyed_source_host_matches(parent, lookup, host) &&
    state.completed is Some(same) &&
    physical_equal(same, completed) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  Ok({
    parent,
    lookup,
    completed: GenericSourceCompleted(completed),
    host,
    invocation,
    scope,
    relations,
    retention,
  })
}

///|
/// Preview provenance uses the successful evidence that the original lookup
/// actually retained. Generic Source lookups retain the checked barrier and
/// completed Source observation together in their dependency closure.
pub(all) enum ClientKeyedPreviewProvenance {
  NativeLookupEvidence(String)
  GenericBarrierObservation(String, String)
}

///|
pub fn client_keyed_preview_provenance(
  lookup : ClientKeyedLookupInput,
  retention : @publication.PublicationContract,
) -> ClientKeyedPreviewProvenance? {
  if lookup.left.composed is Some(original) &&
    original.origin is SourceEffectOrigin(parent) &&
    parent.plan.component is GenericKeyedPlan(component) {
    guard parent.generic is Some(state) &&
      state.completed is Some(completed) &&
      client_effect_keyed_generic_cached_dependency_bodies(
        parent, lookup, state, retention,
      )
      is Some(_) else {
      return None
    }
    return Some(
      GenericBarrierObservation(
        component.barrier.logical_cid,
        @publication.run_evidence_value_identity(completed.observation.source),
      ),
    )
  }
  client_keyed_lookup_native_completion(lookup).map(completed => {
    NativeLookupEvidence(
      @publication.publication_contract_identity(completed.evidence),
    )
  })
}

///|
// Return the existing private Option/Array themselves after ONE current
// boundary. This neither reexports/admit DATA nor turns cache presence into ACK.
fn client_effect_keyed_generic_cached_dependency_bodies(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  state : ClientEffectKeyedGenericState,
  retention : @publication.PublicationContract,
) -> Array[@publication.CapturedEffectDependencyBody]? {
  guard !lookup.closed &&
    !lookup.growing &&
    !lookup.identifying &&
    lookup.left.lookup_issue is None &&
    state.bodies is Some(bodies) &&
    state.completed is Some(completed) &&
    @publication.result_retention_bounds_equal(state.retention, retention) &&
    client_effect_keyed_generic_completed(parent, lookup, state) else {
    return None
  }
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    parent.generic is Some(same_state) &&
    physical_equal(same_state, state) &&
    state.completed is Some(same) &&
    physical_equal(same, completed) &&
    state.bodies is Some(same_bodies) &&
    physical_equal(same_bodies, bodies) else {
    return None
  }
  state.bodies
}
