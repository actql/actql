///|
// Immutable Direct Source provenance on the same generic lookup. It has no
// Native transport/profile/activation or physical cleanup claim.
priv struct ClientEffectKeyedGenericSource {
  identity : @query.CapturedSourceRelationIdentity
  logical : @publication.RunEvidenceValue
  observation : @publication.RunEvidenceValue
  relation : @publication.PublicationContract
  ordering : @publication.PublicationContract
  scope : @publication.PublicationContract
  retention : @publication.PublicationContract
  request : @encode.EncodedDocument
  request_cid : String
}

///|
priv struct ClientEffectKeyedGenericCompletion {
  observation : ClientKeyedLookupObservation
  relation : @publication.PublicationContract
  ordering : @publication.PublicationContract
  relation_scope : @publication.PublicationContract
  lookup_relation : @publication.PublicationContract
  lookup_ordering : @publication.ResultOrderingEvidence
  lookup_retention : @publication.PublicationContract
  scope : @publication.PublicationContract
  retention : @publication.PublicationContract
  response_request_cids : Array[String]
}

///|
// SAME Source original/lookup custody. Completed Rows and each actual RowRun
// remain on lookup.known; Store content_ref custody remains on its real Store.
priv struct ClientEffectKeyedGenericState {
  lookup : ClientKeyedLookupInput
  sources : Array[ClientEffectKeyedGenericSource]
  retention : @publication.PublicationContract
  mut observed_at : String?
  mut completed : ClientEffectKeyedGenericCompletion?
  mut bodies : Array[@publication.CapturedEffectDependencyBody]?
}

///|
// Both keyed completions bind the observed original Request value. The
// protocol's attempt, activation and transport have separate CIDs.
fn client_keyed_observed_request_cids(
  lookup : ClientKeyedLookupInput,
) -> Array[String]? {
  let cids = Array(capacity=lookup.known.length())
  for (wire, _, _) in lookup.known {
    match @sha.text_hex(wire) {
      Ok(value) => cids.push("sha256:" + value)
      Err(_) => return None
    }
  }
  Some(cids)
}

///|
fn client_effect_keyed_generic_metadata_phase(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  index : Int32,
  identifying~ : Bool = false,
) -> Bool {
  (match parent.generic {
    None => index == 0
    Some(state) =>
      physical_equal(state.lookup, lookup) &&
      state.sources.length() == index &&
      state.observed_at is None
  }) &&
  !lookup.closed &&
  lookup.growing == identifying &&
  lookup.identifying == identifying &&
  lookup.left.lookup_issue is None &&
  lookup.left.requests == 0L &&
  lookup.left.attempts == 0L &&
  lookup.planned_requests is None &&
  lookup.accepted == 0 &&
  lookup.completed is None &&
  lookup.holding is None &&
  @resources.reservation_open(lookup.reservation)
}

///|
/// Bind the original Direct capture once, before any keyed dispatch. This
/// constructs Source metadata only; no Native protocol or attempt is invented.
pub fn prepare_client_effect_keyed_generic_source_metadata(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  original_retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_source_metadata~ : Int64,
  index~ : Int32 = 0,
) -> Result[@publication.PublicationContract, ClientKeyedRequestIssue] {
  guard max_bytes > 0 &&
    max_nodes > 0 &&
    max_depth > 0 &&
    client_effect_keyed_generic_metadata_phase(parent, lookup, index) &&
    client_effect_keyed_lookup_matches_parent(lookup, parent, parent.ledger) &&
    lookup.left.composed is Some(composed) &&
    composed.sources.get(index) is Some(source) &&
    @query.captured_source_relation_identity_matches_source(identity, source) &&
    @query.captured_source_relation_dependency_bodies(identity, source)
    is Some(_) else {
    return Err(Assembly("foreign_generic_source_metadata"))
  }
  guard client_invocation_source_metadata_fits(
    [source_evidence],
    [logical],
    max_bytes,
    max_nodes,
    max_depth,
    retained_source_metadata,
  ) else {
    return Err(Assembly("generic_source_metadata_capacity"))
  }
  guard @publication.result_retention_intervals_valid(original_retention) else {
    return Err(Assembly("foreign_generic_retention"))
  }
  guard client_effect_keyed_generic_metadata_phase(parent, lookup, index) else {
    return Err(Assembly("claimed_generic_source_metadata"))
  }
  lookup.identifying = true
  defer {
    lookup.identifying = false
  }
  let arrays = if index == 0 {
    guard @execution.preparation_array_representation(
        1L,
        composed.sources.length().to_int64(),
        false,
      )
      is Some(value) else {
      return Err(Assembly("capacity_overflow"))
    }
    value
  } else {
    @execution.preparation_array_representation(0L, 0L, false).unwrap()
  }
  let controls = @execution.preparation_representation_cost({
    // Fund the complete fixed-capacity source vector at its first entry.
    record_headers: 8L + arrays.record_headers,
    reference_slots: 29L + arrays.reference_slots,
    scalar_words: 6L + arrays.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  match
    keyed_lookup_body_grow(
      lookup,
      lookup.retained_bytes,
      lookup.execution_bytes,
      controls,
      None,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let original : ClientInferSourceOriginal = if @row_host.row_captured_input_requirement_at(
      composed.captures,
      index,
    )
    is Some(requirement) {
    Query(requirement)
  } else if @row_host.row_captured_inputs_source_original_at(
      composed.captures,
      index,
    )
    is Some(acquisition) {
    Whole(acquisition)
  } else {
    return Err(Assembly("missing_generic_source_original"))
  }
  guard keyed_captured_source_evidence_facts(original) is Some(facts) else {
    return Err(Assembly("generic_source_facts"))
  }
  let document = match original {
    Query(requirement) =>
      @planning.query_material_request(
        @planning.query_requirement_material(requirement),
      )
    Whole(acquisition) => {
      // The original typed Request emitter supplies its exact constructor
      // geometry. Grow the existing reservation before constructing its wire.
      let shape = match
        @acquisition.parameterized_request_canonical_geometry(
          @acquisition.source_acquisition_request(acquisition),
          max_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Wire(issue))
      }
      let constructed = with_keyed_protocol_construction(
        lookup,
        Int32::max(1, shape.bytes),
        shape.nodes.to_int64(),
        max_nodes,
        max_depth,
        fn(_) {
          let document = match
            @acquisition.parameterized_request_canonical_document(
              @acquisition.source_acquisition_request(acquisition),
              shape.bytes,
              shape.nodes,
              shape.depth,
            ) {
            Ok(value) => value
            Err(issue) => return Err(Wire(issue))
          }
          Ok(
            keyed_protocol_built(document, texts=[
              @encode.document_text(document),
            ]),
          )
        },
        _ => Ok(()),
      )
      match constructed {
        Ok(settled) => settled.value
        Err(issue) => return Err(issue)
      }
    }
  }
  let request_cid = match original {
    Query(requirement) =>
      @planning.query_material_cids(
        @planning.query_requirement_material(requirement),
      ).0
    Whole(_) =>
      match @sha.text_hex(@encode.document_text(document)) {
        Ok(value) => "sha256:" + value
        Err(_) => return Err(Assembly("generic_source_request_encoding"))
      }
  }
  let component = parent.plan.component
  let units = @publication.run_evidence_value_json(logical).length().to_int64() +
    @publication.run_evidence_value_json(source_evidence).length().to_int64() +
    facts.source_ref.length().to_int64() +
    @publication.publication_contract_json(original_retention)
    .length()
    .to_int64() +
    component.original.response_data_policy_cid.length().to_int64()
  guard @execution.checked_preparation_add_product(4096L, units, 6L)
    is Some(bound) else {
    return Err(Assembly("capacity_overflow"))
  }
  let bytes = Int64::min(bound, max_bytes.to_int64()).to_int()
  let constructed = with_keyed_protocol_construction(
    lookup,
    bytes,
    18L,
    max_nodes,
    max_depth,
    fn(_) {
      guard client_effect_keyed_generic_metadata_phase(
        parent,
        lookup,
        index,
        identifying=true,
      ) else {
        return Err(Assembly("retired_generic_source_metadata"))
      }
      match
        @publication.admit_completed_source_input_logical(
          logical,
          @query.captured_source_relation_logical_cid(identity),
          @query.captured_source_relation_schema_cid(identity),
          facts.source_contract_cid,
          "{\"stable\":false,\"keys\":[]}",
          max_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(SourceLogical(Admission(issue)))
      }
      if @publication.admit_completed_source_observation_binding(
          source_evidence,
          logical,
          facts.source_ref,
          facts.source_contract_cid,
          client_request_authority_scope_cid(parent.request),
          facts.source_data_policy_cid,
          max_bytes,
          max_nodes,
          max_depth,
        )
        is Err(_) {
        return Err(Assembly("foreign_generic_source_observation"))
      }
      let retention = match
        @publication.issue_result_retention_for_data_policy(
          original_retention,
          component.original.response_data_policy_cid,
          bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Identity(@publication.Contract(issue)))
      }
      let (relation, ordering, scope, source_retention) = match
        issue_keyed_captured_source_contracts(
          identity,
          logical,
          source_evidence,
          request_cid,
          facts.source_data_policy_cid,
          retention,
          bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let source = {
        identity,
        logical,
        observation: source_evidence,
        relation,
        ordering,
        scope,
        retention: source_retention,
        request: document,
        request_cid,
      }
      if parent.generic is Some(state) &&
        @publication.publication_contract_identity(state.retention) !=
        @publication.publication_contract_identity(retention) {
        return Err(Assembly("foreign_generic_retention"))
      }
      Ok(
        keyed_protocol_built(
          (source, retention),
          contracts=[retention, source_retention, relation, ordering, scope],
          texts=[request_cid],
        ),
      )
    },
    pair => {
      let (source, retention) = pair
      match parent.generic {
        None => {
          let sources = Array(capacity=composed.sources.length())
          sources.push(source)
          parent.generic = Some({
            lookup,
            sources,
            retention,
            observed_at: None,
            completed: None,
            bodies: None,
          })
        }
        Some(state) => state.sources.push(source)
      }
      Ok(())
    },
    copies=6,
  )
  let (source, _) = match constructed {
    Ok(settled) => settled.value
    Err(issue) => return Err(issue)
  }
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    parent.generic is Some(state) &&
    state.sources.get(index) is Some(same) &&
    physical_equal(same, source) else {
    return Err(Assembly("retired_generic_source_metadata"))
  }
  Ok(state.retention)
}

///|
/// Finish the real generic lookup under its SAME open reservation. Its source
/// observation and complete dependency closure exist before holding conversion.
pub fn finish_client_effect_keyed_generic_publication_input(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
  observed_at : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@execution.SuppliedRelationRead, ClientKeyedRequestIssue] {
  guard parent.generic is Some(state) &&
    physical_equal(state.lookup, lookup) &&
    lookup.left.composed is Some(original) &&
    state.sources.length() == original.sources.length() &&
    !lookup.closed &&
    !lookup.growing &&
    !lookup.identifying &&
    lookup.left.lookup_issue is None &&
    client_effect_keyed_lookup_matches_parent(lookup, parent, parent.ledger) &&
    @values.timestamp_epoch_milliseconds(observed_at) is Some(_) else {
    return Err(Assembly("foreign_generic_completion"))
  }
  if state.completed is Some(_) {
    return finish_client_keyed_lookup_input(lookup)
  }
  guard state.observed_at is None &&
    lookup.holding is None &&
    @resources.reservation_open(lookup.reservation) else {
    return Err(Assembly("late_generic_completion_purpose"))
  }
  let controls = @execution.preparation_representation_cost({
    // Purpose tuple/Option and retained observation-time Option. The caller's
    // exact UTC String is borrowed, not reencoded or copied here.
    record_headers: 3L,
    reference_slots: 3L,
    scalar_words: 5L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  match
    keyed_lookup_body_grow(
      lookup,
      lookup.retained_bytes,
      lookup.execution_bytes,
      controls,
      None,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  state.observed_at = Some(observed_at)
  finish_client_keyed_lookup_publication_input(
    lookup,
    max_bytes,
    max_nodes,
    max_depth,
    retain_body=true,
    generic_completion=Some((observed_at, max_bytes, max_nodes, max_depth)),
  )
}

///|
/// Lend the completed lookup's retained Source observation to publication.
pub fn client_effect_keyed_generic_completed_observation(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
) -> @publication.RunEvidenceValue? {
  client_effect_keyed_generic_observation_original(parent, lookup).map(observation => {
    observation.source
  })
}

///|
/// Lend the actual retained observation with its original input and lookup.
pub fn client_effect_keyed_generic_observation_original(
  parent : ClientEffectKeyedOriginal,
  lookup : ClientKeyedLookupInput,
) -> ClientKeyedLookupObservation? {
  guard client_effect_keyed_source_completed(parent, lookup) &&
    parent.generic is Some(state) &&
    state.completed is Some(completed) else {
    return None
  }
  Some(completed.observation)
}

///|
fn prepare_client_effect_keyed_generic_completion(
  lookup : ClientKeyedLookupInput,
  observed_at : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, ClientKeyedRequestIssue] {
  guard lookup.identifying &&
    !lookup.closed &&
    lookup.holding is None &&
    lookup.left.lookup_issue is None &&
    lookup.left.composed is Some(original) &&
    original.origin is SourceEffectOrigin(parent) &&
    parent.generic is Some(state) &&
    physical_equal(state.lookup, lookup) &&
    state.completed is None &&
    state.bodies is None &&
    state.observed_at == Some(observed_at) &&
    lookup.identity_receipt is Some(receipt) &&
    lookup.identity_bodies is Some(_) &&
    lookup.publication_identity is Some(requests) &&
    lookup.completed is Some(_) else {
    return Err(Assembly("unavailable_generic_completion_originals"))
  }
  let component = parent.plan.component
  match lookup.replayed {
    Some((CapturedRows(count), current, recorded)) => {
      guard count == lookup.known.length() &&
        recorded == observed_at &&
        current() else {
        return Err(Assembly("foreign_generic_response_history"))
      }
    }
    Some((NativePages(_), _, _)) =>
      return Err(Assembly("foreign_generic_response_history"))
    None =>
      for (_, read, history) in lookup.known {
        guard read is Some(read) &&
          history is Some(history) &&
          history._retained_capture is Some(capture) &&
          history.request.io_complete &&
          history.request.attempts > 0L &&
          @row_host.keyed_row_capture_matches_request(
            capture,
            history.request.request,
          ) &&
          @execution.supplied_relation_read_available(read) else {
          return Err(Assembly("incomplete_generic_response_history"))
        }
      }
  }
  let logical_cid = @execution.logical_relation_cid(
    @execution.completed_relation_export_identity(receipt),
  )
  let schema_cid = @execution.relation_schema_cid(
    @execution.completed_relation_export_schema_identity(receipt),
  )
  let snapshot = @execution.output_stream_identity(
      @execution.completed_relation_export_content(receipt),
    ).0
  let request_count = lookup.known.length().to_int64()
  guard @shape.reference_array_retained_extent(1L, request_count)
    is Some(request_array) &&
    @execution.preparation_representation_cost({
      // Observation H1/R4, completion H1/R10, its Some H1/R1/W1,
      // Source-input/evidence pair, relation/order/scope tuple and the
      // two original inputs of the lookup derivation. The exact response
      // Requests share one CID per captured request with dependency admission.
      record_headers: 10L + request_array.record_headers + request_count,
      reference_slots: 26L + request_array.reference_slots,
      scalar_words: 6L + request_array.scalar_words,
      owned_utf16_units: 71L * request_count,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    return Err(Assembly("capacity_overflow"))
  }
  let units = logical_cid.length().to_int64() +
    schema_cid.length().to_int64() +
    snapshot.length().to_int64() +
    observed_at.length().to_int64() +
    @publication.publication_contract_json(state.retention).length().to_int64() +
    requests.static_request_cid.length().to_int64() +
    client_request_authority_scope_cid(parent.request).length().to_int64()
  guard @execution.checked_preparation_add_product(8192L, units, 6L)
    is Some(bound) else {
    return Err(Assembly("capacity_overflow"))
  }
  let bytes = Int64::min(bound, max_bytes.to_int64()).to_int()
  let constructed = with_keyed_protocol_construction(
    lookup,
    bytes,
    48L,
    max_nodes,
    max_depth,
    fn(_) {
      guard client_keyed_observed_request_cids(lookup)
        is Some(response_request_cids) else {
        return Err(Dependency(Dependency(InvalidBody)))
      }
      let rows = @execution.output_stream_identity(
          @execution.completed_relation_export_content(receipt),
        ).3
      let (input, source) = match
        build_keyed_lookup_source_observation(
          lookup,
          logical_cid,
          schema_cid,
          snapshot,
          client_request_authority_scope_cid(parent.request),
          observed_at,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let (relation, ordering, relation_scope) = match
        @publication.issue_captured_source_input_relation(
          input,
          source,
          requests.static_request_cid,
          rows,
          state.retention,
          bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Identity(issue))
      }
      let policy = component.original.output_policy.cid
      let authority = client_request_authority_scope_cid(parent.request)
      let lookup_retention = match
        @publication.issue_result_retention_for_data_policy(
          state.retention,
          policy,
          bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Identity(Contract(issue)))
      }
      let relations = state.sources.map(input => {
        @publication.publication_contract_identity(input.relation)
      })
      relations.push(@publication.publication_contract_identity(relation))
      let lookup_ordering = match
        @publication.issue_local_result_occurrence_evidence(
          component.original.output_contract_cid,
          logical_cid,
          schema_cid,
          component.barrier.logical_cid,
          relations,
          @publication.publication_contract_identity(requests.scope),
          policy,
          "actql-common-host",
          authority,
          bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Derivation(issue))
      }
      let lookup_relation = match
        @publication.issue_computed_input_relation(
          lookup_ordering,
          requests.scope,
          lookup_retention,
          rows,
          "complete",
          bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Identity(issue))
      }
      let observation = {
        lookup,
        input,
        source,
        logical_relation_cid: logical_cid,
      }
      let completed = {
        observation,
        relation,
        ordering,
        relation_scope,
        lookup_relation,
        lookup_ordering,
        lookup_retention,
        scope: requests.scope,
        retention: state.retention,
        response_request_cids,
      }
      let contracts = [
        relation,
        ordering,
        relation_scope,
        lookup_relation,
        @publication.result_ordering_derivation_contract(lookup_ordering),
        @publication.result_ordering_evidence_contract(lookup_ordering),
      ]
      if !physical_equal(state.retention, lookup_retention) {
        contracts.push(lookup_retention)
      }
      Ok(keyed_protocol_built(completed, contracts~, evidence=[input, source]))
    },
    completed => {
      state.completed = Some(completed)
      Ok(())
    },
    copies=6,
    extra_controls=controls,
  )
  let completed = match constructed {
    Ok(settled) => settled.value
    Err(issue) => return Err(issue)
  }
  prepare_client_effect_keyed_generic_dependencies(
    parent, lookup, state, completed, max_nodes, max_depth,
  )
}
