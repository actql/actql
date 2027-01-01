///|
fn ClientInferCallScope::check_composed_sources(
  self : Self,
  sources : ClientInferComposedSources,
  saved_scope : ClientInferSavedCallScope?,
) -> Result[Unit, ClientEffectAcquiredEvidenceIssue] {
  // Scope admission already checked this immutable composed inventory. Keep
  // its exact original observation/Plan association; do not repeat Source
  // admission/current callbacks here. The Model original and later raw-body
  // borrow retain their own actual current boundaries.
  match (self.saved_origin, saved_scope) {
    (None, None) => ()
    (Some(original), Some(saved)) if physical_equal(original, saved) => ()
    _ => return Err(Invocation(ForeignCapturedInput))
  }
  if !physical_equal(self.owner, sources.occurrence.owner) ||
    !client_infer_occurrence_matches_plan(self.plan.occurrence, self.plan) ||
    !client_infer_composed_source_origin_matches(
      sources.occurrence,
      self.plan.occurrence,
    ) {
    return Err(Invocation(ForeignCapturedInput))
  }
  if !sources.ports.all(port => sources.inputs.contains(port.0)) {
    return Err(Invocation(ForeignSourceObservation))
  }
  for (slot, name) in sources.observation_ports {
    guard sources.inputs.get(slot) is Some(input) else {
      return Err(Invocation(ForeignSourceObservation))
    }
    if !self.named_sources.any(entry => {
        entry.0 == name && physical_equal(entry.1, input.observation)
      }) {
      return Err(Invocation(ForeignSourceObservation))
    }
  }
  Ok(())
}

///|
fn build_model_effect_direct_sources(
  invocation : ClientEffectLocalInvocation,
  originals : Iter[ClientEffectModelDirectInput],
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)? = None,
) -> Result[
  Array[ClientEffectAcquiredEvidence],
  ClientEffectAcquiredEvidenceIssue,
] {
  let entries = []
  for { sources, input, } in originals {
    let cached = sources.keyed.bind(value => {
      let lookup = value.1.lookup
      if lookup.closed || lookup.left.lookup_issue is Some(_) {
        return None
      }
      lookup.native_sources.bind(state => {
        state.sources
        .iter()
        .find_first(original => {
          physical_equal(original.identity, input.identity) &&
          physical_equal(
            original.logical,
            @publication.model_source_observation_originals(input.observation).1,
          ) &&
          physical_equal(
            original.observation,
            @publication.model_source_observation_originals(input.observation).0,
          )
        })
      })
    })
    if cached is Some(original) {
      if !@publication.result_retention_bounds_equal(
          original.retention,
          retention,
        ) {
        return Err(Relation(@publication.WrongRetention))
      }
      // Reuse the exact metadata completed before the Model Read. No second
      // Request encoding/hash, Source admission or Relation issuer is needed.
      entries.push({
        owner: invocation.owner,
        identity: input.identity,
        captured: input.source,
        purpose: ModelContribution,
        invocation,
        input: original.logical,
        observation: original.observation,
        request: original.request,
        request_cid: original.request_cid,
        retention: original.retention,
        publication_retention: retention,
        relation: original.relation,
        ordering: original.ordering,
        scope: original.scope,
      })
      continue
    }
    if before_body is Some(back) {
      if input.original is Whole(original) {
        let (shape, keys, largest) = match
          @acquisition.parameterized_request_canonical_key_geometry(
            @acquisition.source_acquisition_request(original),
            max_bytes,
            max_nodes,
            max_depth,
          ) {
          Ok(value) => value
          Err(_) => return Err(Invocation(Encoding))
        }
        if !back("request_values", shape, MeasuredKeys(keys, largest)) {
          return Err(Invocation(Encoding))
        }
      }
      let (source, logical, _, _) = @publication.model_source_observation_originals(
        input.observation,
      )
      let shapes = match
        @publication.source_unit_metadata_key_geometry(
          [source],
          [logical],
          [@query.captured_source_relation_row_count(input.identity)],
          retention,
          max_bytes,
          max_nodes,
          max_depth,
          include_union=false,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Relation(issue))
      }
      for (kind, (shape, keys, largest)) in shapes {
        if !back(kind, shape, MeasuredKeys(keys, largest)) {
          return Err(Invocation(Encoding))
        }
      }
    }
    let material = match input.original {
      Query(requirement) => {
        let material = @planning.query_requirement_material(requirement)
        Ok(
          (
            @planning.query_material_request(material),
            @planning.query_material_cids(material).0,
          ),
        )
      }
      Whole(original) =>
        client_effect_whole_source_request_material(
          original, max_bytes, max_nodes, max_depth,
        )
    }
    let (request, request_cid) = match material {
      Ok(value) => value
      Err(issue) => return Err(Invocation(issue))
    }
    let facts = match input.original {
      Query(requirement) =>
        @planning.query_requirement_source_evidence_facts(requirement)
      Whole(original) => @planning.source_acquisition_evidence_facts(original)
    }
    guard facts is Some(facts) else {
      return Err(Invocation(ForeignSourceObservation))
    }
    let source_retention = match
      @publication.issue_result_retention_for_data_policy(
        retention,
        facts.source_data_policy_cid,
        max_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Relation(@publication.Contract(issue)))
    }
    let (source, logical, _, _) = @publication.model_source_observation_originals(
      input.observation,
    )
    let (relation, ordering, acquisition_scope) = match
      @publication.issue_captured_source_input_relation(
        logical,
        source,
        request_cid,
        @query.captured_source_relation_row_count(input.identity),
        source_retention,
        max_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Relation(issue))
    }
    entries.push({
      owner: invocation.owner,
      identity: input.identity,
      captured: input.source,
      purpose: ModelContribution,
      invocation,
      input: logical,
      observation: source,
      request,
      request_cid,
      retention: source_retention,
      publication_retention: retention,
      relation,
      ordering,
      scope: acquisition_scope,
    })
  }
  Ok(entries)
}

///|
fn model_effect_lookup_completion_current(
  lookup : ClientKeyedLookupInput,
  completed : ClientKeyedNativeCompletion,
) -> Bool {
  client_keyed_lookup_native_completion(lookup)
  .map(original => physical_equal(original, completed))
  .unwrap_or(false)
}

///|
// A Model consumes the checked Lookup occurrence recorded in its Plan. Two
// Models can share that occurrence while retaining distinct Model plans.
fn model_effect_lookup_receiver_matches(
  plan : ClientInferPlanGraph,
  acquisition : ClientKeyedAcquisition,
) -> Bool {
  guard client_infer_plan_native_keyed_acquisition(plan) is Some(expected) else {
    return false
  }
  physical_equal(expected.check, acquisition.check) &&
  client_infer_occurrence_matches_keyed_source(plan.occurrence, acquisition)
}

///|
// The fulfilled Lookup is attached to a checked occurrence in this exact Run.
// Both initial and restored Unit issuers borrow its one completed observation.
fn original_model_effect_lookup(
  compiled : ClientCompiledRun,
  scope : ClientInferCallScope,
  occurrence : ClientInferOccurrence,
  receivers : Array[ClientInferSourceReceiver],
  observation : ClientKeyedLookupObservation,
  admitted : @publication.ModelSourceObservation,
) -> Result[
  (ClientKeyedLookupInput, ClientKeyedNativeCompletion),
  ClientEffectLocalInvocationIssue,
] {
  let lookup = observation.lookup
  if lookup.closed || lookup.left.lookup_issue is Some(_) {
    return Err(ForeignCapturedInput)
  }
  guard client_keyed_lookup_native_completion(lookup) is Some(completed) else {
    return Err(MissingCapturedInput)
  }
  guard lookup.left.composed is Some(original) &&
    physical_equal(original.compiled, compiled) &&
    physical_equal(original.keyed, lookup.left.acquisition) &&
    client_composed_keyed_original_model_plan(original) is Some(plan) &&
    model_effect_lookup_receiver_matches(plan, original.keyed) &&
    client_infer_occurrence_matches_keyed_source(occurrence, original.keyed) else {
    return Err(ForeignCapturedInput)
  }
  guard receivers.all(receiver => {
      scope.named_sources.any(entry => {
        entry.0 == receiver.name() && physical_equal(entry.1, admitted)
      })
    }) &&
    physical_equal(observation.source, completed.source) &&
    physical_equal(observation.input, completed.input) else {
    return Err(ForeignSourceObservation)
  }
  Ok((lookup, completed))
}
