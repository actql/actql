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
