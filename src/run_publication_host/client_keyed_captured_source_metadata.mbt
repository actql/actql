///|
/// Bind the SAME already-captured Query metadata before request planning.
/// The actual original Source supplied identity/logical/observation once;
/// neither the Source scan nor its observation issuer is repeated here.
pub fn bind_client_keyed_query_source_metadata(
  lookup : ClientKeyedLookupInput,
  index : Int,
  requirement : @planning.QueryRequirement,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[ClientKeyedNativeSourceEvidence, ClientKeyedRequestIssue] {
  bind_client_keyed_captured_source_metadata(
    lookup,
    index,
    Query(requirement),
    identity,
    logical,
    observation,
    request,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    None,
  )
}

///|
/// Measure one adopted, completed Query capture on its current keyed lookup.
/// Keep its scan and reporting loans on that owner until Source Evidence binds.
pub fn prepare_client_keyed_query_source_capture(
  lookup : ClientKeyedLookupInput,
  index : Int,
  acquisition : @row_host.RowAcquisition,
  capture : @row_host.RowSourceCapture,
  limits : @row_host.RowInputLimits,
  max_work : Int,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  observed_at : String,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[ClientKeyedNativeSourceEvidence, ClientKeyedRequestIssue] {
  let requirement = @row_host.row_acquisition_requirement(acquisition)
  guard max_work > 0 &&
    max_work <= limits.retention.max_work &&
    max_bytes > 0 &&
    max_nodes > 0 &&
    max_depth > 0 &&
    native_source_metadata_phase(lookup, index) &&
    lookup.native_sources is Some(state) &&
    state.staged_listing is None &&
    state.retention_base is Some(original_retention) &&
    physical_equal(original_retention, retention) &&
    client_keyed_native_left_identity(lookup) is Some(_) &&
    lookup.left.composed is Some(composed) &&
    composed.origin is SourceEffectOrigin(parent) &&
    physical_equal(parent.request, request) &&
    composed.keyed.program is KeyedEffect(prepared) &&
    prepared_client_effect_request_scope(prepared, request) is Ok(_) &&
    @row_host.row_captured_input_requirement_at(composed.captures, index)
    is Some(original_requirement) &&
    physical_equal(requirement, original_requirement) &&
    composed.sources.get(index) is Some(source) &&
    @row_host.row_capture_source(capture) is Ok(original) &&
    physical_equal(source, original) &&
    // The Row owner consumed this work at transport finish. Use its retained
    // observation to admit this capture; the identity scan has its own budget.
    @row_host.row_capture_response_work(capture) is Some(response_work) &&
    response_work >= 0 &&
    @planning.query_requirement_source_evidence_facts(requirement)
    is Some(facts) &&
    client_keyed_left_available(lookup.left) else {
    return Err(Assembly("foreign_captured_source_metadata"))
  }
  let wire = limits.wire
  guard @query.captured_source_cell_identity_workspace_slots(
      source,
      limits.retention,
      wire,
      wire,
    )
    is Some(workspace) &&
    native_source_metadata_phase(lookup, index) else {
    return Err(Assembly("retired_captured_source_metadata"))
  }
  let controls = @execution.preparation_representation_cost({
    record_headers: 12L,
    reference_slots: 30L,
    scalar_words: 12L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  // Identification and the following Row loan share the same exclusive slot.
  // Record the completed identity on the lookup before executing another owner.
  lookup.identifying = true
  let issued = (fn() {
    defer {
      lookup.identifying = false
    }
    let identity = match
      retain_client_keyed_native_source_identity(
        lookup,
        state,
        source,
        limits.max_rows,
        limits.retention,
        wire,
        wire,
        {
          max_fields: wire.max_columns,
          max_bytes: wire.max_bytes,
          max_nodes: wire.max_nodes,
          max_depth: wire.max_depth,
        },
        max_work,
        workspace,
        controls,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let logical = match
      with_keyed_protocol_construction(
        lookup,
        4096,
        8L,
        128,
        16,
        fn(_) {
          let graph = @strategy.checked_effect_computation_graph(prepared.graph)
          match
            issue_captured_source_input_logical(
              graph,
              source,
              identity,
              requirement,
              task=index,
            ) {
            Err(issue) => Err(SourceLogical(issue))
            Ok(value) => Ok(keyed_protocol_built(value, evidence=[value]))
          }
        },
        _ => Ok(()),
        copies=3,
      ) {
      Ok(settled) => settled.value
      Err(issue) => return Err(issue)
    }
    guard native_source_metadata_phase(
      lookup,
      index,
      owned_identity=Some(identity),
      identifying=true,
    ) else {
      return Err(Assembly("retired_captured_source_metadata"))
    }
    let row_loan_controls = @execution.preparation_representation_cost({
      record_headers: 9L,
      reference_slots: 20L,
      scalar_words: 11L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
    match
      keyed_lookup_body_grow(
        lookup,
        lookup.retained_bytes,
        lookup.execution_bytes,
        row_loan_controls,
        None,
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    guard native_source_metadata_phase(
      lookup,
      index,
      owned_identity=Some(identity),
      identifying=true,
    ) else {
      return Err(Assembly("retired_captured_source_metadata"))
    }
    let mut listing = None
    let mut primary = None
    let observation = match
      @row_host.issue_row_source_evidence(
        acquisition,
        capture,
        identity,
        logical,
        client_request_authority_scope_cid(request),
        facts.source_data_policy_cid,
        observed_at,
        receive_listing_pages=loan => {
          match
            stage_client_keyed_query_source_listing_pages(
              lookup, index, request, loan, identity, max_bytes, max_nodes, max_depth,
            ) {
            Ok(value) => {
              listing = Some(value)
              Ok(())
            }
            Err(issue) => {
              primary = Some(issue)
              Err(@row_host.InvalidState)
            }
          }
        },
      ) {
      Ok(value) => value
      Err(issue) => return Err(primary.unwrap_or(SourceObservation(issue)))
    }
    Ok((identity, logical, observation, listing))
  })()
  let result = match issued {
    Ok((identity, logical, observation, listing)) =>
      bind_client_keyed_captured_source_metadata(
        lookup,
        index,
        Query(requirement),
        identity,
        logical,
        observation,
        request,
        retention,
        max_bytes,
        max_nodes,
        max_depth,
        listing,
        owned_identity=Some(identity),
      )
    Err(issue) => Err(issue)
  }
  if result is Err(issue) {
    keyed_lookup_fail(lookup.left, issue) |> ignore
  }
  result
}

///|
/// The original complete-input capture retains its SourceAcquisition. Derive
/// that original from the lookup's existing captured inventory, never a caller
/// Query substitute, reported coordinate or a reconstructed Source check.
pub fn bind_client_keyed_whole_source_metadata(
  lookup : ClientKeyedLookupInput,
  index : Int,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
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
    None,
  )
}

///|
fn bind_client_keyed_captured_source_metadata(
  lookup : ClientKeyedLookupInput,
  index : Int,
  original : ClientInferSourceOriginal,
  identity : @query.CapturedSourceRelationIdentity,
  logical : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  listing_pages : ClientKeyedListingPages?,
  owned_identity? : @query.CapturedSourceRelationIdentity? = None,
) -> Result[ClientKeyedNativeSourceEvidence, ClientKeyedRequestIssue] {
  guard max_bytes > 0 &&
    max_nodes > 0 &&
    max_depth > 0 &&
    native_source_metadata_phase(lookup, index, owned_identity~) &&
    client_keyed_native_left_identity(lookup) is Some(_) &&
    lookup.left.composed is Some(composed) &&
    composed.keyed.program is KeyedEffect(prepared) &&
    prepared_client_effect_request_scope(prepared, request) is Ok(_) &&
    client_composed_keyed_original_component(composed) is Some(component) &&
    @publication.read_profile_uses_installed_rows(component.original.profile) &&
    composed.sources.get(index) is Some(source) &&
    @row_host.row_captured_inputs_source_at(composed.captures, index)
    is Some(same_source) &&
    physical_equal(source, same_source) &&
    client_infer_source_tuple_matches(
      client_composed_keyed_original_program(composed),
      source,
      identity,
      original,
      index,
    ) &&
    client_keyed_left_available(lookup.left) else {
    return Err(Assembly("foreign_captured_source_metadata"))
  }
  // The final external current callback may retire or reenter this source.
  // Keep the original phase; an inner completed slot is never overwritten.
  guard native_source_metadata_phase(lookup, index, owned_identity~) else {
    return Err(Assembly("claimed_captured_source_metadata"))
  }
  guard owned_identity is None ||
    (owned_identity is Some(original) && physical_equal(identity, original)) else {
    return Err(Assembly("foreign_captured_source_identity"))
  }
  let identity_custody = if owned_identity is Some(_) {
    ScannedHere
  } else {
    BorrowedOriginal
  }
  let staged = match
    client_keyed_listing_stage_for_parent(
      lookup, index, observation, listing_pages,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  lookup.identifying = true
  defer {
    lookup.identifying = false
  }
  let state = match keyed_lookup_source_metadata_state(lookup, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let facts = match original {
    Query(requirement) =>
      @planning.query_requirement_source_evidence_facts(requirement)
    Whole(acquisition) =>
      @planning.source_acquisition_evidence_facts(acquisition)
  }
  guard facts is Some(facts) else {
    return Err(Assembly("missing_captured_source_facts"))
  }
  let request_bound = match original {
    Query(requirement) =>
      @encode.document_bytes(
        @planning.query_material_request(
          @planning.query_requirement_material(requirement),
        ),
      )
    Whole(acquisition) => {
      let original = @acquisition.source_acquisition_request(acquisition)
      // The selected unfiltered file Source has an empty typed Request. Its
      // required durable document is exactly {}, without a Value/Ref walk.
      // Existing nonempty request encoding retains its original codec limit.
      if @acquisition.parameterized_request_field_count(original) == 0 {
        2
      } else {
        max_bytes
      }
    }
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
    reference_slots: 24L +
    16L * (index.to_int64() + 1L) +
    ordering.reference_slots,
    scalar_words: 13L + ordering.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  guard @execution.checked_preparation_add_product(
      4096L,
      @publication.publication_contract_json(retention).length().to_int64() +
      facts.source_ref.length().to_int64() +
      @publication.run_evidence_value_json(logical).length().to_int64() +
      @publication.run_evidence_value_json(observation).length().to_int64() +
      request_bound.to_int64(),
      6L,
    )
    is Some(bound) else {
    return Err(Assembly("capacity_overflow"))
  }
  let bytes = Int64::min(bound, max_bytes.to_int64()).to_int()
  let constructed = with_keyed_protocol_construction(
    lookup,
    bytes,
    7L,
    max_nodes,
    max_depth,
    fn(_) {
      guard native_source_metadata_phase(
        lookup,
        index,
        owned_identity~,
        identifying=true,
        constructing=true,
      ) else {
        return Err(Assembly("retired_captured_source_metadata"))
      }
      // This Some and the new Source metadata are constructed only after the
      // same lookup has funded them. The original argument/capture stays borrowed
      // across growth; the identifying fence excludes reentrant slot creation.
      if owned_identity is None {
        state.source_identity_custody = BorrowedOriginal
        state.source_identity = Some(identity)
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
      let document = match original {
        Query(requirement) =>
          @planning.query_material_request(
            @planning.query_requirement_material(requirement),
          )
        Whole(acquisition) =>
          match
            @acquisition.parameterized_request_canonical_document(
              @acquisition.source_acquisition_request(acquisition),
              request_bound,
              max_nodes,
              max_depth,
            ) {
            Ok(value) => value
            Err(issue) => return Err(Wire(issue))
          }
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
      let request_cid = match original {
        Query(requirement) =>
          @planning.query_material_cids(
            @planning.query_requirement_material(requirement),
          ).0
        Whole(_) =>
          match @sha.text_hex(@encode.document_text(document)) {
            Ok(value) => "sha256:" + value
            Err(_) => return Err(Assembly("captured_source_request_encoding"))
          }
      }
      let source_retention = match
        @publication.issue_result_retention_for_data_policy(
          retention,
          facts.source_data_policy_cid,
          bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Identity(@publication.Contract(issue)))
      }
      let (relation, ordering, scope) = match
        @publication.issue_captured_source_input_relation(
          logical,
          observation,
          request_cid,
          @query.captured_source_relation_row_count(identity),
          source_retention,
          bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Identity(issue))
      }
      let result = {
        identity,
        identity_custody,
        logical,
        observation,
        listing_pages: staged.map(value => value.pages),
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
          contracts=[relation, ordering, scope, source_retention],
          texts=match original {
            Query(_) => [request_cid]
            Whole(_) => [@encode.document_text(document), request_cid]
          },
        ),
      )
    },
    result => {
      state.sources.push(result)
      if staged is Some(receipt) {
        receipt.marker.live = false
        state.staged_listing = None
      }
      state.source_identity = None
      Ok(())
    },
    copies=5,
    extra_controls=controls,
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
