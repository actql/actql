///|
/// The original complete-input capture retains its SourceAcquisition. Derive
/// that original from the lookup's existing captured inventory, never a caller
/// Query substitute, reported coordinate or a reconstructed Source check.
pub fn bind_client_keyed_whole_source_metadata(
  lookup : ClientKeyedLookupInput,
  index : Int32,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedNativeSourceEvidence, ClientKeyedRequestIssue] {
  guard lookup.left.composed is Some(composed) &&
    @row_host.row_captured_inputs_source_original_at(composed.captures, index)
    is Some(original) else {
    return Err(Assembly("foreign_whole_source_metadata"))
  }
  bind_client_keyed_captured_source_metadata(
    lookup,
    index,
    Whole(original),
    identity,
    logical,
    observation,
    request,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn bind_client_keyed_captured_source_metadata(
  lookup : ClientKeyedLookupInput,
  index : Int32,
  original : ClientInferSourceOriginal,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedNativeSourceEvidence, ClientKeyedRequestIssue] {
  guard max_bytes > 0 &&
    max_nodes > 0 &&
    max_depth > 0 &&
    native_source_metadata_phase(lookup, index) &&
    client_keyed_native_left_identity(lookup) is Some(_) &&
    lookup.left.composed is Some(composed) &&
    composed.keyed.program is KeyedEffect(prepared) &&
    prepared_client_effect_request_scope(prepared, request) is Ok(_) &&
    client_composed_keyed_original_component(composed) is Some(component) &&
    @publication.read_profile_uses_installed_rows(component.profile) &&
    composed.sources.get(index) is Some(source) &&
    @row_host.row_captured_inputs_source_at(composed.captures, index)
    is Some(same_source) &&
    physical_equal(source, same_source) &&
    select_client_direct_acquisition_occurrences(
      client_composed_keyed_original_program(composed),
      1000000,
    )
    is Ok(direct) &&
    client_keyed_native_direct_index(composed, index) is Some(direct_index) &&
    composed.captured_run() is Some(run) &&
    @strategy.captured_dag_graph(run).direct_source_decision(direct_index)
    is Ok(decision) &&
    client_infer_source_tuple_matches(
      client_composed_keyed_original_program(composed),
      source,
      identity,
      original,
      direct_index,
      direct,
      decision,
    ) &&
    client_keyed_left_available(lookup.left) else {
    return Err(Assembly("foreign_captured_source_metadata"))
  }
  // The final external current callback may retire or reenter this source.
  // Keep the original phase; an inner completed slot is never overwritten.
  guard native_source_metadata_phase(lookup, index) else {
    return Err(Assembly("claimed_captured_source_metadata"))
  }
  lookup.identifying = true
  defer {
    lookup.identifying = false
  }
  let state = match keyed_lookup_source_metadata_state(lookup, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard keyed_captured_source_evidence_facts(original) is Some(facts) else {
    return Err(Assembly("missing_captured_source_facts"))
  }
  let order_fields = match original {
    Query(_) => 0
    Whole(acquisition) =>
      @acquisition.parameterized_request_field_count(
        @acquisition.source_acquisition_request(acquisition),
      )
  }
  guard @execution.preparation_array_representation(
      if order_fields > 1 {
        1L
      } else {
        0L
      },
      if order_fields > 1 {
        order_fields.to_int64()
      } else {
        0L
      },
      true,
    )
    is Some(ordering) else {
    return Err(Assembly("capacity_overflow"))
  }
  let controls = @execution.preparation_representation_cost({
    record_headers: 12L + ordering.record_headers,
    reference_slots: 23L +
    16L * (index.to_int64() + 1L) +
    ordering.reference_slots,
    scalar_words: 13L + ordering.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  let constructed = with_measured_keyed_protocol_construction(
    lookup,
    7L,
    max_nodes,
    max_depth,
    order_fields,
    controls,
    funding => {
      guard !lookup.closed &&
        lookup.left.lookup_issue is None &&
        lookup.planned_requests is None &&
        state.sources.length() == index &&
        state.source_identity is None else {
        return Err(Assembly("retired_captured_source_metadata"))
      }
      // This Some and the new Source metadata are constructed only after the
      // same lookup has funded them. The original argument/capture stays borrowed
      // across growth; the identifying fence excludes reentrant slot creation.
      state.source_identity_custody = BorrowedOriginal
      state.source_identity = Some(identity)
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
      match
        @publication.admit_completed_source_observation_binding(
          observation,
          logical,
          facts.source_ref,
          facts.source_contract_cid,
          client_request_authority_scope_cid(request),
          facts.source_data_policy_cid,
          max_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(_) => ()
        Err(_) => return Err(Assembly("foreign_captured_source_observation"))
      }
      let (document, request_cid) = match
        funding.issue_request(
          original,
          max_bytes,
          max_nodes,
          max_depth,
          Assembly("captured_source_request_encoding"),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      // The original nonempty Request emitter may observe a Ref. No new protocol
      // body follows a reentered/retired original; an empty request invokes none.
      guard client_keyed_left_available(lookup.left) &&
        !lookup.closed &&
        lookup.left.lookup_issue is None &&
        lookup.planned_requests is None &&
        state.sources.length() == index else {
        return Err(Assembly("retired_captured_source_metadata"))
      }
      match
        funding.reserve_source_contracts(
          identity, logical, observation, retention, max_bytes, max_nodes, max_depth,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let (relation, ordering, scope, source_retention) = match
        issue_keyed_captured_source_contracts(
          identity,
          logical,
          observation,
          request_cid,
          facts.source_data_policy_cid,
          retention,
          max_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let result = {
        identity,
        identity_custody: BorrowedOriginal,
        logical,
        observation,
        relation,
        ordering,
        scope,
        retention: source_retention,
        request: document,
        request_cid,
      }
      Ok(
        keyed_protocol_built(
          result,
          contracts=if physical_equal(source_retention, retention) {
            [relation, ordering, scope]
          } else {
            [relation, ordering, scope, source_retention]
          },
          texts=match original {
            Query(_) => []
            Whole(_) => [@encode.document_text(document), request_cid]
          },
        ),
      )
    },
    result => {
      state.sources.push(result)
      state.source_identity = None
      Ok(())
    },
  )
  let result = match constructed {
    Ok(settled) => settled.value
    Err(issue) => return Err(issue)
  }
  // Workspace return may observe current. A retired/replaced original cannot
  // escape as a successful metadata binding after that last callback.
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.planned_requests is None &&
    state.sources.get(index) is Some(same) &&
    physical_equal(same, result) else {
    return Err(Assembly("retired_captured_source_metadata"))
  }
  Ok(result)
}

///|
fn keyed_captured_source_evidence_facts(
  original : ClientInferSourceOriginal,
) -> @planning.QuerySourceEvidenceFacts? {
  match original {
    Query(requirement) =>
      @planning.query_requirement_source_evidence_facts(requirement)
    Whole(acquisition) =>
      @planning.source_acquisition_evidence_facts(acquisition)
  }
}

///|
// The caller has checked its own capture and funded its existing construction.
// Issue the same retention and three contracts from the original Source facts.
fn issue_keyed_captured_source_contracts(
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  request_cid : String,
  source_policy_cid : String,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    @publication.PublicationContract,
    @publication.PublicationContract,
    @publication.PublicationContract,
    @publication.PublicationContract,
  ),
  ClientKeyedRequestIssue,
] {
  let source_retention = match
    @publication.issue_result_retention_for_data_policy(
      retention, source_policy_cid, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Identity(@publication.Contract(issue)))
  }
  match
    @publication.issue_captured_source_input_relation(
      logical,
      observation,
      request_cid,
      @query.captured_source_relation_row_count(identity),
      source_retention,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok((relation, ordering, scope)) =>
      Ok((relation, ordering, scope, source_retention))
    Err(issue) => Err(Identity(issue))
  }
}
