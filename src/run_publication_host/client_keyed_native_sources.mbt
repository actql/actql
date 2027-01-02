///|
// Private cleanup ownership only; never a caller-supplied permission or proof.
priv enum ClientKeyedSourceIdentityCustody {
  ScannedHere
  BorrowedOriginal
}

///|
/// Captured Source metadata on the existing left/lookup owner. No Request,
/// Source, Account or cleanup owner is created by this borrowed original.
pub struct ClientKeyedNativeSourceEvidence {
  identity : @query.CapturedSourceRelationIdentity
  priv identity_custody : ClientKeyedSourceIdentityCustody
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
// Metadata on the SAME lookup cleanup owner. Never exposed as an authority,
// standing registry, allocation domain or independent physical cleanup handle.
priv struct ClientKeyedNativeSourceState {
  sources : Array[ClientKeyedNativeSourceEvidence]
  mut source_scan : @query.CapturedSourceCellIdentityScan?
  mut source_identity : @query.CapturedSourceRelationIdentity?
  mut source_identity_custody : ClientKeyedSourceIdentityCustody
  mut request : ClientRequestIdentity?
  mut relation : ClientKeyedNativeLeftRelation?
  mut dependency_bodies : Array[@publication.CapturedEffectDependencyBody]?
}

///|
pub struct ClientKeyedNativeLeftRelation {
  artifact : @publication.PublicationContract
  ordering : @publication.ResultOrderingEvidence
  scope : @publication.PublicationContract
  retention : @publication.PublicationContract
  response_retention : @publication.PublicationContract
}

///|
// Same pure no-dispatch phase before and after callbacks. The cache index is
// actual completed Source inventory, never a reported CID or caller Bool.
fn native_source_metadata_phase(
  lookup : ClientKeyedLookupInput,
  index : Int32,
) -> Bool {
  !lookup.closed &&
  !lookup.growing &&
  !lookup.identifying &&
  lookup.planned_requests is None &&
  lookup.left.requests == 0L &&
  lookup.left.attempts == 0L &&
  lookup.left.lookup_issue is None &&
  (match lookup.native_sources {
    None => index == 0
    Some(state) =>
      index == state.sources.length() &&
      state.source_scan is None &&
      state.source_identity is None &&
      state.relation is None
  })
}

///|
fn ClientComposedKeyedOriginal::captured_run(
  self : Self,
) -> @strategy.CapturedDAG? {
  match self.origin {
    SourceReadOrigin(_, run, _, _) => Some(run)
    ModelOrigin(_, _) | SourceEffectOrigin(_) =>
      self.host.map(@strategy.captured_effect_run_dag)
  }
}

///|
fn client_keyed_native_direct_index(
  original : ClientComposedKeyedOriginal,
  index : Int32,
) -> Int32? {
  guard original.captured_run() is Some(run) else { return None }
  let graph = @strategy.captured_dag_graph(run)
  guard bound_client_keyed_source_port(original.keyed, graph)
    is Some((lookup, _, decisions)) &&
    decisions.lookup_left_acquisitions(lookup) is Some(left) &&
    left.get(index) is Some(acquisition) else {
    return None
  }
  decisions.at(acquisition).bind(decision => decision.direct_read_index())
}

///|
fn client_keyed_left_uses_source_slot(
  lookup : ClientKeyedLookupInput,
  slot : Int32,
) -> Bool {
  guard lookup.left.composed is Some(original) else { return false }
  for rank in 0..<original.sources.length() {
    if client_keyed_native_direct_index(original, rank) == Some(slot) {
      return true
    }
  }
  false
}

///|
/// The source evidence order is the exact checked left ancestry. The host
/// uses its original Direct index to borrow the corresponding capture.
pub fn client_keyed_native_source_index(
  lookup : ClientKeyedLookupInput,
  rank : Int32,
) -> Int32? {
  guard lookup.left.composed is Some(original) &&
    original.sources.get(rank) is Some(_) else {
    return None
  }
  client_keyed_native_direct_index(original, rank)
}

///|
/// Identify and bind ONE actual already-captured Source before dispatch.
/// The same lookup backs each actual scan peak and closed protocol metadata.
/// No Model Read is claimed while later acquisition may still mutate its census.
pub fn prepare_client_keyed_native_source_evidence(
  lookup : ClientKeyedLookupInput,
  index : Int32,
  original : ClientInferSourceOriginal,
  capture : ClientLookupSourceOrigin,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  observed_at : String,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema : @execution.RelationSchemaIdentityLimits,
  max_work : Int32,
  workspace : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedNativeSourceEvidence, ClientKeyedRequestIssue] {
  guard client_keyed_native_left_identity(lookup) is Some(left) &&
    native_source_metadata_phase(lookup, index) &&
    lookup.left.composed is Some(composed) &&
    client_composed_keyed_original_request_matches(composed, request) &&
    composed.sources.get(index) is Some(source) &&
    (match original {
      Whole(acquired) =>
        @row_host.row_captured_inputs_source_original_at(
          composed.captures,
          index,
        )
        is Some(same_original) &&
        physical_equal(same_original, acquired) &&
        @query.captured_source_matches_input_acquisition(source, acquired)
      Query(requirement) =>
        @row_host.row_captured_input_requirement_at(composed.captures, index)
        is Some(actual) &&
        physical_equal(actual, requirement)
    }) &&
    (match capture {
      LiveWhole(row, _) | LiveQuery(row, _) =>
        @row_host.row_capture_source(row) is Ok(same) &&
        physical_equal(same, source)
      BorrowedQuery(row, _) | SavedInput(row, _, _, _) =>
        @row_host.row_captured_input_live_capture(row) is None &&
        @row_host.row_captured_input_source(row) is Some(same) &&
        physical_equal(same, source)
    }) &&
    select_client_direct_acquisition_occurrences(
      client_composed_keyed_original_program(composed),
      max_work,
    )
    is Ok(direct) &&
    client_keyed_native_direct_index(composed, index) is Some(direct_index) &&
    composed.captured_run() is Some(run) &&
    @strategy.captured_dag_graph(run).direct_source_decision(direct_index)
    is Ok(decision) &&
    decision.direct_opening_task() is Some(task) &&
    client_keyed_left_available(lookup.left) else {
    return Err(Assembly("foreign_native_source_metadata"))
  }
  // Pure final fence: a nested completed Source or started request plan wins.
  guard native_source_metadata_phase(lookup, index) else {
    return Err(Assembly("claimed_native_source_metadata"))
  }
  lookup.identifying = true
  let result = build_client_keyed_native_source_evidence(
    lookup, left, composed, source, task, index, direct_index, direct, decision,
    original, capture, request, retention, observed_at, values, payload_wire, logical_wire,
    schema, max_work, workspace, max_bytes, max_nodes, max_depth,
  )
  lookup.identifying = false
  match result {
    Ok(value) => Ok(value)
    Err(issue) => {
      keyed_lookup_fail(lookup.left, issue) |> ignore
      Err(issue)
    }
  }
}

///|
fn scan_client_keyed_native_source(
  lookup : ClientKeyedLookupInput,
  state : ClientKeyedNativeSourceState,
  source : @query.CapturedInputSource,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema : @execution.RelationSchemaIdentityLimits,
  max_work : Int32,
  workspace : Int32,
  grow : (@execution.ExecutionCapacity) -> Result[Unit, ClientKeyedRequestIssue],
) -> Result[@query.CapturedSourceRelationIdentity, ClientKeyedRequestIssue] {
  let scan = match
    @query.start_admitted_captured_source_cell_identity(
      source, values, payload_wire, logical_wire, schema, max_work, workspace, 16777216,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  state.source_scan = Some(scan)
  match
    @query.drive_captured_source_cell_identity(
      scan,
      grow,
      () => Assembly("native_source_next_capacity"),
      issue => Capture(issue),
      observe_work=delta => {
        if delta < 0L || delta > 9223372036854775807L - lookup.native_left_work {
          return Err(Assembly("native_source_work_overflow"))
        }
        lookup.native_left_work += delta
        Ok(())
      },
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let identity = match @query.finish_captured_source_cell_identity(scan) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  state.source_scan = None
  Ok(identity)
}

///|
fn build_client_keyed_native_source_evidence(
  lookup : ClientKeyedLookupInput,
  left : ClientKeyedNativeLeftIdentity,
  composed : ClientComposedKeyedOriginal,
  source : @query.CapturedInputSource,
  task : Int32,
  index : Int32,
  direct_index : Int32,
  direct : ClientDirectAcquisitionOccurrences,
  decision : @strategy_view.SourceDecision,
  original : ClientInferSourceOriginal,
  capture : ClientLookupSourceOrigin,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  observed_at : String,
  values : @execution.ValueLimits,
  payload_wire : @execution.RowWireLimits,
  logical_wire : @execution.RowWireLimits,
  schema : @execution.RelationSchemaIdentityLimits,
  max_work : Int32,
  workspace : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedNativeSourceEvidence, ClientKeyedRequestIssue] {
  let state = match keyed_lookup_source_metadata_state(lookup, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Entry record9R plus the retained EncodedDocument H1/R1/W3,
  // scan/identity/result/tuple/Some refusal frontiers, old/new
  // cache backing and the later Native borrowed identity/logical/observation
  // arrays. All counts use this actual Source index, not a policy maximum.
  let controls = @execution.preparation_representation_cost({
    record_headers: 25L,
    reference_slots: 39L + 16L * (index.to_int64() + 1L),
    scalar_words: 26L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  guard @query.captured_source_cell_identity_start_capacity(source)
    is Some(start) else {
    return Err(Assembly("native_source_start_capacity"))
  }
  let identity = match
    with_keyed_body_construction(
      lookup,
      start,
      controls,
      grow => {
        scan_client_keyed_native_source(
          lookup, state, source, values, payload_wire, logical_wire, schema, max_work,
          workspace, grow,
        )
      },
      identity => {
        state.source_identity_custody = ScannedHere
        state.source_identity = Some(identity)
        Ok(())
      },
      @query.captured_source_relation_identity_retained_capacity,
    ) {
    Ok(settled) => settled.value
    Err(issue) => return Err(issue)
  }
  // Existing metadata codec grows the same reservation before any body is
  // encoded. Keep completed identity/body backing alive beside these outputs.
  guard client_infer_source_tuple_matches(
    client_composed_keyed_original_program(composed),
    source,
    identity,
    original,
    direct_index,
    direct,
    decision,
  ) else {
    return Err(ForeignLeft)
  }
  let order_fields = match original {
    Query(_) => 0
    Whole(input) =>
      @acquisition.parameterized_request_field_count(
        @acquisition.source_acquisition_request(input),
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
    is Some(ordering) &&
    @execution.preparation_representation_cost(ordering) is Some(ordering_bytes) &&
    @execution.checked_preparation_add_product(controls, ordering_bytes, 1L)
    is Some(document_controls) else {
    return Err(Assembly("capacity_overflow"))
  }
  let constructed = with_measured_keyed_protocol_construction(
    lookup,
    7L,
    max_nodes,
    max_depth,
    order_fields,
    document_controls,
    funding => {
      let before_body = (bytes, nodes, depth) => {
        funding.before_evidence(bytes, nodes, depth)
      }
      guard !lookup.closed &&
        lookup.left.lookup_issue is None &&
        lookup.native_left_identity is Some(same) &&
        physical_equal(same, left) &&
        state.sources.length() == index else {
        return Err(Assembly("retired_native_source_metadata"))
      }
      let dag = client_composed_keyed_original_program(composed).graph
      let logical = match
        (match original {
          Whole(input) =>
            issue_captured_whole_source_input_logical(
              dag,
              source,
              identity,
              input,
              task~,
              before_body~,
            )
          Query(requirement) =>
            issue_captured_source_input_logical(
              dag,
              source,
              identity,
              requirement,
              task~,
              before_body~,
            )
        }) {
        Ok(value) => value
        Err(issue) =>
          return Err(funding.refusal.unwrap_or(SourceLogical(issue)))
      }
      guard (match original {
          Whole(input) => @planning.source_acquisition_evidence_facts(input)
          Query(requirement) =>
            @planning.query_requirement_source_evidence_facts(requirement)
        })
        is Some(facts) else {
        return Err(ForeignLeft)
      }
      let authority = client_request_authority_scope_cid(request)
      let observation = match capture {
        LiveWhole(row, acquisition) => {
          guard original is Whole(_) else { return Err(ForeignLeft) }
          match
            @row_host.issue_row_input_source_evidence(
              acquisition,
              row,
              identity,
              logical,
              authority,
              facts.source_data_policy_cid,
              observed_at,
              before_body~,
            ) {
            Ok(value) => value
            Err(issue) =>
              return Err(funding.refusal.unwrap_or(SourceObservation(issue)))
          }
        }
        LiveQuery(row, acquisition) => {
          guard original is Query(requirement) &&
            physical_equal(
              @row_host.row_acquisition_requirement(acquisition),
              requirement,
            ) else {
            return Err(ForeignLeft)
          }
          match
            @row_host.issue_row_source_evidence(
              acquisition,
              row,
              identity,
              logical,
              authority,
              facts.source_data_policy_cid,
              observed_at,
              before_body~,
            ) {
            Ok(value) => value
            Err(issue) =>
              return Err(funding.refusal.unwrap_or(SourceObservation(issue)))
          }
        }
        BorrowedQuery(row, issue) => {
          guard original is Query(requirement) &&
            @row_host.row_captured_query_matches(
              row,
              lookup.ledger,
              task,
              requirement,
            ) &&
            issue(
              identity,
              logical,
              authority,
              facts.source_data_policy_cid,
              observed_at,
              before_body,
            )
            is Some(value) &&
            @publication.admit_completed_source_observation_binding(
              value,
              logical,
              facts.source_ref,
              facts.source_contract_cid,
              authority,
              facts.source_data_policy_cid,
              max_bytes,
              max_nodes,
              max_depth,
            )
            is Ok(_) else {
            return Err(funding.refusal.unwrap_or(ForeignLeft))
          }
          value
        }
        SavedInput(_, started, saved_logical, saved_evidence) => {
          guard @publication.run_evidence_value_json(logical) == saved_logical else {
            return Err(ForeignLeft)
          }
          guard admit_client_invocation_source_evidence(
              saved_evidence, max_bytes, max_nodes, max_depth, before_body,
            )
            is Some(value) else {
            return Err(funding.refusal.unwrap_or(ForeignLeft))
          }
          guard @publication.admit_model_source_observation(
              value,
              logical,
              facts.source_ref,
              facts.source_contract_cid,
              client_request_authority_scope_cid(request),
              facts.source_data_policy_cid,
              started,
              observed_at,
            )
            is Ok(_) else {
            return Err(ForeignLeft)
          }
          value
        }
      }
      let (request_document, request_cid) = match
        funding.issue_request(
          original,
          max_bytes,
          max_nodes,
          max_depth,
          Assembly("native_source_request_encoding"),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      // Source issuance and reservation can return through the original
      // current observer. Revalidate that original before deriving contracts.
      guard client_keyed_left_available(lookup.left) &&
        !lookup.closed &&
        lookup.left.lookup_issue is None &&
        lookup.planned_requests is None &&
        state.sources.length() == index else {
        return Err(Assembly("retired_native_source_metadata"))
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
        identity_custody: ScannedHere,
        logical,
        observation,
        relation,
        ordering,
        scope,
        retention: source_retention,
        request: request_document,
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
          evidence=[logical, observation],
          texts=match original {
            Query(_) => []
            Whole(_) => [@encode.document_text(request_document), request_cid]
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
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.planned_requests is None &&
    lookup.left.attempts == 0L &&
    state.sources.get(index) is Some(same) &&
    physical_equal(same, result) else {
    return Err(Assembly("retired_native_source_metadata"))
  }
  Ok(result)
}

///|
/// Borrow the same original Source observation; no scan, reseal or callback.
pub fn client_keyed_native_source_evidence(
  lookup : ClientKeyedLookupInput,
  index : Int32,
) -> ClientKeyedNativeSourceEvidence? {
  let current = if client_keyed_lookup_task_completed(lookup) {
    lookup.left.composed is Some(original) &&
    client_composed_keyed_original_model_plan(original) is Some(plan) &&
    client_model_keyed_observation_sources_match(
      lookup,
      plan.occurrence,
      original.sources,
    )
  } else {
    client_keyed_native_left_identity(lookup) is Some(_)
  }
  guard current else { return None }
  guard lookup.native_sources is Some(state) else { return None }
  state.sources.get(index)
}

///|
pub fn client_keyed_native_source_evidence_at_occurrence(
  lookup : ClientKeyedLookupInput,
  slot : Int32,
) -> Result[ClientKeyedNativeSourceEvidence?, ClientKeyedRequestIssue] {
  guard lookup.left.composed is Some(original) else {
    return Err(Assembly("observation_unavailable"))
  }
  for rank in 0..<original.sources.length() {
    guard client_keyed_native_direct_index(original, rank)
      is Some(original_slot) else {
      return Err(Assembly("observation_unavailable"))
    }
    if original_slot == slot {
      return match client_keyed_native_source_evidence(lookup, rank) {
        Some(value) => Ok(Some(value))
        None => Err(Assembly("observation_unavailable"))
      }
    }
  }
  Ok(None)
}

///|
fn native_left_relation_phase(
  lookup : ClientKeyedLookupInput,
  state : ClientKeyedNativeSourceState,
  source_count : Int32,
) -> Bool {
  !lookup.growing && native_left_relation_original(lookup, state, source_count)
}

///|
// Callback-free original facts, also used inside the already-fenced managed
// construction. The public entry additionally requires no active growth.
fn native_left_relation_original(
  lookup : ClientKeyedLookupInput,
  state : ClientKeyedNativeSourceState,
  source_count : Int32,
) -> Bool {
  !lookup.closed &&
  !lookup.identifying &&
  lookup.planned_requests is None &&
  lookup.left.requests == 0L &&
  lookup.left.attempts == 0L &&
  lookup.left.lookup_issue is None &&
  state.sources.length() == source_count &&
  source_count > 0 &&
  state.source_scan is None &&
  state.source_identity is None &&
  state.relation is None
}

///|
/// Bind the actual completed left to ALL admitted contributing Source Relations
/// and the original checked left policy. This is not a Result publication or
/// an attempt/right-side coverage claim. Source authority/Journal remain Host duties.
pub fn prepare_client_keyed_native_left_relation(
  lookup : ClientKeyedLookupInput,
  request : ClientRequestIdentity,
  retention : @publication.PublicationContract,
  issuer : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedNativeLeftRelation, ClientKeyedRequestIssue] {
  guard client_keyed_native_left_identity(lookup) is Some(left) &&
    lookup.native_sources is Some(state) &&
    state.request is Some(same_request) &&
    client_request_identity_relation(same_request, request) is SameRequest &&
    lookup.left.composed is Some(composed) &&
    client_composed_keyed_original_request_matches(composed, request) &&
    client_composed_keyed_original_component(composed) is Some(component) &&
    component.original.policies.left is Some(policy) &&
    native_left_relation_phase(lookup, state, composed.sources.length()) else {
    return Err(Assembly("incomplete_native_left_sources"))
  }
  // The union borrows the already admitted, single-Source request entries.
  // Fund its temporary index (including CID sort keys) from their actual count.
  let source_count = state.sources.length().to_int64()
  guard @execution.checked_preparation_add_product(0L, source_count, 230L)
    is Some(sort_text) &&
    @execution.preparation_representation_cost({
      record_headers: 12L + 10L * source_count,
      reference_slots: 34L + 14L * source_count,
      scalar_words: 16L + 8L * source_count,
      owned_utf16_units: sort_text,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    return Err(Assembly("capacity_overflow"))
  }
  let constructed = with_measured_keyed_protocol_construction(
    lookup,
    source_count,
    max_nodes,
    max_depth,
    16,
    controls,
    funding => {
      let before_body = (name, shape) => funding.before_contract(name, shape)
      let before_occurrence = (bytes, nodes, depth) => {
        funding.before_evidence(bytes, nodes, depth)
      }
      guard native_left_relation_original(
          lookup,
          state,
          composed.sources.length(),
        ) &&
        lookup.native_left_identity is Some(same_left) &&
        physical_equal(same_left, left) else {
        return Err(Assembly("claimed_native_left_relation"))
      }
      lookup.identifying = true
      defer {
        lookup.identifying = false
      }
      let scope = match
        @publication.issue_combined_acquisition_scope(
          state.sources.map(value => value.scope),
          max_bytes,
          max_nodes,
          max_depth,
          before_body=Some((name, shape, _, _) => before_body(name, shape)),
        ) {
        Ok(value) => value
        Err(issue) => return Err(funding.refusal.unwrap_or(Identity(issue)))
      }
      let selected_retention = match
        funding.issue_retention(
          retention,
          policy.cid,
          max_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      // Rebind only the response policy. Both retain the accepted Run's
      // original clocks and custody, even when the two data policies differ.
      let response_policy = component.original.response_data_policy_cid
      let response_retention = if response_policy == policy.cid {
        selected_retention
      } else {
        match
          funding.issue_retention(
            retention, response_policy, max_bytes, max_nodes, max_depth,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
      }
      // Derivation inputs are a sorted distinct CID set (artifacts.md), while
      // state.sources and the checked computation retain every actual occurrence.
      // Assemble that set from admitted originals before issuing the new body;
      // never normalize or reseal an incoming evidence envelope.
      let inputs = state.sources.map(value => {
        @publication.publication_contract_identity(value.relation)
      })
      inputs.sort()
      let mut index = inputs.length() - 1
      while index > 0 {
        if inputs[index] == inputs[index - 1] {
          inputs.remove(index) |> ignore
        }
        index -= 1
      }
      let ordering = match
        @publication.issue_local_result_occurrence_evidence(
          left.producer_contract_cid,
          left.logical_value_cid,
          left.relation_schema_cid,
          left.computation_contract_cid,
          inputs,
          @publication.publication_contract_identity(scope),
          policy.cid,
          issuer,
          client_request_authority_scope_cid(request),
          max_bytes,
          max_nodes,
          max_depth,
          before_body=before_occurrence,
        ) {
        Ok(value) => value
        Err(issue) => return Err(funding.refusal.unwrap_or(Derivation(issue)))
      }
      let artifact = match
        @publication.issue_computed_input_relation(
          ordering,
          scope,
          selected_retention,
          left.rows,
          "complete",
          max_bytes,
          max_nodes,
          max_depth,
          before_body=Some((name, shape, _, _) => before_body(name, shape)),
        ) {
        Ok(value) => value
        Err(issue) => return Err(funding.refusal.unwrap_or(Identity(issue)))
      }
      let result = {
        artifact,
        ordering,
        scope,
        retention: selected_retention,
        response_retention,
      }
      let contracts = [
        artifact,
        scope,
        @publication.result_ordering_evidence_contract(ordering),
        @publication.result_ordering_derivation_contract(ordering),
      ]
      if !physical_equal(retention, selected_retention) {
        contracts.push(selected_retention)
      }
      if !physical_equal(selected_retention, response_retention) &&
        !physical_equal(retention, response_retention) {
        contracts.push(response_retention)
      }
      Ok(keyed_protocol_built(result, contracts~))
    },
    result => {
      state.relation = Some(result)
      Ok(())
    },
  )
  let result = match constructed {
    Ok(settled) => settled.value
    Err(issue) => return Err(issue)
  }
  guard !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.planned_requests is None &&
    lookup.left.attempts == 0L &&
    state.relation is Some(same) &&
    physical_equal(same, result) else {
    return Err(Assembly("retired_native_left_relation"))
  }
  Ok(result)
}

///|
pub fn client_keyed_native_left_relation(
  lookup : ClientKeyedLookupInput,
) -> ClientKeyedNativeLeftRelation? {
  guard client_keyed_native_left_identity(lookup) is Some(_) &&
    lookup.native_sources is Some(state) else {
    return None
  }
  state.relation
}

///|
// One original Source metadata inventory on the lookup for both installed
// declared-file and Native writers. This neither owns physical Sources nor
// issues another Request/current permission or a completed Model input.
fn keyed_lookup_source_metadata_state(
  lookup : ClientKeyedLookupInput,
  request : ClientRequestIdentity,
) -> Result[ClientKeyedNativeSourceState, ClientKeyedRequestIssue] {
  let state = match lookup.native_sources {
    Some(state) => {
      guard state.request is Some(same) &&
        client_request_identity_relation(same, request) is SameRequest else {
        return Err(Assembly("foreign_native_source_request"))
      }
      state
    }
    None => {
      let array = @shape.reference_array_retained_extent(1L, 0L).unwrap()
      let fixed = @execution.preparation_representation_cost({
        record_headers: 3L + array.record_headers,
        reference_slots: 10L + array.reference_slots,
        scalar_words: 3L + array.scalar_words,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }).unwrap()
      match
        keyed_lookup_body_grow(
          lookup,
          lookup.retained_bytes,
          lookup.execution_bytes,
          fixed,
          None,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      guard !lookup.closed &&
        lookup.native_sources is None &&
        lookup.planned_requests is None else {
        return Err(Assembly("claimed_native_source_state"))
      }
      let state = {
        sources: [],
        source_scan: None,
        source_identity: None,
        source_identity_custody: BorrowedOriginal,
        request: Some(request),
        relation: None,
        dependency_bodies: None,
      }
      lookup.native_sources = Some(state)
      state
    }
  }
  Ok(state)
}

///|
pub(all) enum ClientLookupSourceOrigin {
  BorrowedQuery(
    @row_host.RowCapturedInput,
    (
      @query.CapturedSourceRelationIdentity,
      @publication.RunEvidenceValue,
      String,
      String,
      String,
      (Int32, Int32, Int32) -> Bool,
    ) -> @publication.RunEvidenceValue?,
  )
  LiveWhole(@row_host.RowSourceCapture, @row_host.RowInputAcquisition)
  LiveQuery(@row_host.RowSourceCapture, @row_host.RowAcquisition)
  SavedInput(@row_host.RowCapturedInput, String, String, String)
}
