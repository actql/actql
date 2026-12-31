///|
// Completed Model tasks surrender execution reads. Request metadata remains
// borrowed from the same response holding and original Source inventory.
fn client_keyed_lookup_request_metadata_current(
  lookup : ClientKeyedLookupInput,
) -> Bool {
  if lookup.left.composed is Some(original) &&
    original.host is Some(host) &&
    client_composed_keyed_original_model_plan(original) is Some(plan) &&
    @strategy.captured_task_completed(
      @strategy.captured_effect_run_dag(host),
      plan.task,
    ) {
    return client_composed_keyed_retained_observation_sources_match(
      lookup,
      plan.occurrence,
      original.sources,
    )
  }
  client_keyed_lookup_input_identity(lookup) is Some(_)
}

///|
/// Immutable request-set metadata for one original checked lookup. Its
/// predispatch preparation and later completed publication reuse this SAME
/// value; it proves no response, attempt, access or physical cleanup.
struct ClientKeyedLookupRequestIdentity {
  original : ClientKeyedLookupInput
  keys : @publication.PublicationContract
  static_request : String
  static_request_cid : String
  scope : @publication.PublicationContract
}

///|
/// Borrow the completed assembly's actual checked request originals. The
/// caller's original capture operation backs late-issued metadata; the early
/// publication purpose instead retains the SAME metadata on its lookup. This
/// issues no request or reference and rechecks no input row, Model, Program or
/// provider response.
pub fn client_keyed_lookup_request_identity(
  lookup : ClientKeyedLookupInput,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedLookupRequestIdentity, ClientKeyedRequestIssue] {
  if !client_keyed_lookup_request_metadata_current(lookup) ||
    lookup.pending_history is Some(_) {
    return Err(Assembly("unavailable_request_identity"))
  }
  if lookup.publication_identity is Some(original) {
    return Ok(original)
  }
  build_client_keyed_lookup_request_identity(
    lookup, max_bytes, max_nodes, max_depth, false,
  ).map(value => value.0)
}

///|
fn build_client_keyed_lookup_request_identity(
  lookup : ClientKeyedLookupInput,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retain_order : Bool,
  funding? : KeyedSourceProtocolFunding,
) -> Result[
  (ClientKeyedLookupRequestIdentity, Array[Int32]),
  ClientKeyedRequestIssue,
] {
  let template = @acquisition.keyed_join_request(
    lookup.left.acquisition.binding.join,
  )
  let request = @acquisition.parameterized_keyed_request(template)
  let correlation = @acquisition.keyed_request_correlation(request)
  let count = @environment.source_correlation_pair_count(correlation)
  if count < 1 || count > max_nodes || lookup.known.length() > max_nodes / count {
    return Err(Assembly("request_identity_limit"))
  }
  let roles = Array::makei(count, index => {
    let role = @environment.source_correlation_pair_at(correlation, index).unwrap().request
    (role.name, role.contract)
  })
  roles.sort_by((a, b) => @canonical_value.compare_utf16(a.0, b.0))
  let tuples : Array[Array[@values.CheckedValue]] = []
  for (_, _, history) in lookup.known {
    guard history is Some(history) else {
      return Err(Assembly("missing_request_history"))
    }
    let original = history.request.request
    guard physical_equal(
      @acquisition.keyed_row_request_owner(original),
      template,
    ) else {
      return Err(Assembly("foreign_request_identity"))
    }
    let tuple = []
    for (role, _) in roles {
      guard @acquisition.keyed_row_request_field(original, role) is Some(value) else {
        return Err(Assembly("missing_request_identity_role"))
      }
      tuple.push(value)
    }
    tuples.push(tuple)
  }
  let selected = @acquisition.keyed_request_input(request)
  let schema = @environment.contract_identity(
      @environment.reference_contract(
        @environment.source_request_reference(
          @acquisition.selected_contract(selected),
        ),
      ),
    ).2
  let issued = if retain_order {
    @publication.issue_lookup_request_key_set_with_order(
      @acquisition.selected_cid(selected),
      schema,
      roles,
      tuples,
      max_bytes,
      max_nodes,
      max_depth,
      before_body?=funding.map(value => {
        (bytes, nodes, depth) => value.before_evidence(bytes, nodes, depth)
      }),
    )
  } else {
    @publication.issue_lookup_request_key_set(
      @acquisition.selected_cid(selected),
      schema,
      roles,
      tuples,
      max_bytes,
      max_nodes,
      max_depth,
    ).map(keys => (keys, []))
  }
  let (keys, order) = match issued {
    Ok(value) => value
    Err(issue) =>
      return Err(
        funding.bind(value => value.refusal).unwrap_or(Identity(issue)),
      )
  }
  if retain_order && (lookup.closed || lookup.left.lookup_issue is Some(_)) {
    return Err(Assembly("retired_publication_input"))
  }
  if funding is Some(owner) {
    let shape = match
      @acquisition.parameterized_keyed_static_request_geometry(
        template, max_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Wire(issue))
    }
    match owner.reserve_request(shape) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let static_document = match
    @acquisition.parameterized_keyed_static_request_document(
      template, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Wire(issue))
  }
  let static_request = @encode.document_text(static_document)
  // Static reference emission can invoke original current too. This is the
  // original post-emission boundary, before pure hash/scope construction.
  if retain_order {
    if !client_keyed_left_available(lookup.left) ||
      lookup.closed ||
      lookup.left.lookup_issue is Some(_) {
      return Err(Assembly("retired_publication_input"))
    }
  } else if !client_keyed_lookup_request_metadata_current(lookup) {
    return Err(Assembly("retired_request_identity"))
  }
  if lookup.native_read_profile is Some(_) {
    lookup.native_static_request = Some(static_document)
  }
  let static_request_cid = match @sha.text_hex(static_request) {
    Ok(hash) => "sha256:" + hash
    Err(_) => return Err(Assembly("static_request_encoding"))
  }
  let scope = match
    @publication.issue_keyed_source_acquisition_scope(
      @acquisition.selected_cid(selected),
      static_request_cid,
      keys,
      max_bytes,
      max_nodes,
      max_depth,
      before_body=funding.map(value => {
        (name, shape) => value.before_contract(name, shape)
      }),
    ) {
    Ok(scope) => scope
    Err(issue) =>
      return Err(
        funding.bind(value => value.refusal).unwrap_or(Identity(issue)),
      )
  }
  Ok(
    (
      { original: lookup, keys, static_request, static_request_cid, scope, },
      order,
    ),
  )
}

///|
/// Pure original-reference correspondence, not a physical-current observation.
pub fn client_keyed_lookup_request_identity_matches(
  value : ClientKeyedLookupRequestIdentity,
  lookup : ClientKeyedLookupInput,
) -> Bool {
  physical_equal(value.original, lookup)
}

///|
/// Read the already-issued metadata. No re-encoding, rehashing or callback;
/// actual access and publication still require the original live capture.
pub fn client_keyed_lookup_request_identity_parts(
  value : ClientKeyedLookupRequestIdentity,
) -> (
  @publication.PublicationContract,
  String,
  String,
  @publication.PublicationContract,
) {
  (value.keys, value.static_request, value.static_request_cid, value.scope)
}

///|
/// Complete the original one-response-per-request assembly in typed request
/// order before its first supplied read/logical identity escapes. The bounded
/// protocol constructor and actual tuple/row controls use the SAME lookup
/// reservation, not a whole-file ceiling or a second acquisition allowance.
/// Equal-key response identity remains the Source's declared response law;
/// the returned tuple order alone is never evidence of response admission.
pub fn finish_client_keyed_lookup_publication_input(
  lookup : ClientKeyedLookupInput,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retain_body~ : Bool = false,
  native_completion~ : ClientKeyedNativePublicationCompletion? = None,
  generic_completion~ : (String, Int32, Int32, Int32)? = None,
  defer_catalog~ : Bool = false,
) -> Result[@execution.SuppliedRelationRead, ClientKeyedRequestIssue] {
  if (native_completion is Some(_) || generic_completion is Some(_)) &&
    !retain_body {
    return Err(Assembly("native_completion_requires_original_body"))
  }
  if native_completion is Some(_) && generic_completion is Some(_) {
    return Err(Assembly("mixed_lookup_completion_purpose"))
  }
  if lookup.publication_identity is Some(_) {
    if lookup.planned_requests is Some(_) && lookup.completed is None {
      guard !lookup.closed &&
        !lookup.growing &&
        !lookup.identifying &&
        lookup.left.lookup_issue is None &&
        lookup.accepted == lookup.rows &&
        lookup.copying is None &&
        lookup.preparation is None &&
        lookup.pending_history is None &&
        lookup.input is Some(input) &&
        lookup.planned_order is Some(order) else {
        return Err(Assembly("unavailable_planned_publication"))
      }
      let completed = if lookup.native_batch_plan is Some(_) {
        // Physical singleton responses were already admitted in this frozen
        // canonical key order. Applying the original-slot permutation again
        // would reorder them twice. Left occurrence order remains upstream.
        if lookup.planned_dispatch_order is None ||
          lookup.completed_responses != order.length() {
          return Err(Assembly("incomplete_native_batch_responses"))
        }
        @execution.finish_admitted_input(input)
      } else {
        @execution.finish_ordered_admitted_input(input, order)
      }
      let rows = match completed {
        Ok(rows) => rows
        Err(issue) => return Err(InputCapture(issue))
      }
      lookup.completed = Some(rows)
    }
    return if retain_body {
      finish_keyed_lookup_identity_bodies(
        lookup,
        defer_catalog~,
        generic_completion~,
        native_completion=native_completion.map(value => {
          (value, max_bytes, max_nodes, max_depth)
        }),
      )
    } else {
      finish_client_keyed_lookup_input(lookup)
    }
  }
  if lookup.closed ||
    lookup.growing ||
    lookup.identifying ||
    lookup.completed is Some(_) ||
    lookup.copying is Some(_) ||
    lookup.preparation is Some(_) ||
    lookup.pending_history is Some(_) ||
    lookup.accepted != lookup.rows ||
    lookup.left.lookup_issue is Some(_) ||
    !client_keyed_left_available(lookup.left) {
    return Err(Assembly("unavailable_publication_input"))
  }
  guard lookup.input is Some(input) else {
    return Err(Assembly("closed_input"))
  }
  if lookup.closed || lookup.left.lookup_issue is Some(_) {
    return Err(Assembly("retired_publication_input"))
  }
  let (identity, order) = match
    prepare_keyed_lookup_request_metadata(
      lookup, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let rows = match @execution.finish_ordered_admitted_input(input, order) {
    Ok(rows) => rows
    Err(issue) => {
      keyed_lookup_fail(lookup.left, InputCapture(issue)) |> ignore
      return Err(InputCapture(issue))
    }
  }
  lookup.completed = Some(rows)
  lookup.publication_identity = Some(identity)
  if retain_body {
    finish_keyed_lookup_identity_bodies(
      lookup,
      defer_catalog~,
      generic_completion~,
      native_completion=native_completion.map(value => {
        (value, max_bytes, max_nodes, max_depth)
      }),
    )
  } else {
    finish_client_keyed_lookup_input(lookup)
  }
}

///|
fn prepare_keyed_lookup_request_metadata(
  lookup : ClientKeyedLookupInput,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (ClientKeyedLookupRequestIdentity, Array[Int32]),
  ClientKeyedRequestIssue,
] {
  guard lookup.input is Some(input) else {
    return Err(Assembly("closed_input"))
  }
  let template = @acquisition.keyed_join_request(
    lookup.left.acquisition.binding.join,
  )
  let request = @acquisition.parameterized_keyed_request(template)
  let role_count = @environment.source_correlation_pair_count(
    @acquisition.keyed_request_correlation(request),
  )
  if max_bytes < 1 ||
    max_nodes < 1 ||
    max_depth < 1 ||
    role_count < 1 ||
    role_count > max_nodes ||
    lookup.known.length() > max_nodes / role_count {
    return Err(Assembly("request_identity_limit"))
  }
  // Same finite protocol-metadata envelope used by the native publication
  // boundary. The row/reference/index overlap scales with ACTUAL stored
  // request slots. This occurs only at the explicit publication constructor,
  // never at Source startup and never from a file/output policy maximum.
  let slots = role_count.to_int64() * lookup.known.length().to_int64() +
    role_count.to_int64() +
    lookup.known.length().to_int64()
  // Typed key preparation sorts the actual selected occurrences before any
  // contract is emitted. Charge their borrowed vectors and key text; the
  // following issue calls independently measure each canonical writer.
  let fields = @acquisition.parameterized_keyed_request_field_count(template)
  let mut key_text = 0L
  for (_, _, saved) in lookup.known {
    guard saved is Some(history) &&
      @execution.checked_preparation_add_product(
        key_text,
        history.wire_bytes.to_int64(),
        3L,
      )
      is Some(next) else {
      return Err(Assembly("missing_request_history"))
    }
    key_text = next
  }
  guard @execution.preparation_representation_cost({
      record_headers: 16L + 5L * slots,
      reference_slots: 32L + 8L * slots,
      scalar_words: 16L + 4L * slots,
      owned_utf16_units: key_text,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    return Err(Assembly("capacity_overflow"))
  }
  with_measured_keyed_protocol_construction(
    lookup,
    slots,
    max_nodes,
    max_depth,
    fields,
    controls,
    funding => {
      // The existing builder retains static documents on this original and
      // returns the identity/order into the managed returning frame.
      let (identity, order) = match
        build_client_keyed_lookup_request_identity(
          lookup,
          max_bytes,
          max_nodes,
          max_depth,
          true,
          funding~,
        ) {
        Ok(value) => value
        Err(issue) => {
          keyed_lookup_fail(lookup.left, issue) |> ignore
          return Err(issue)
        }
      }
      Ok(
        keyed_protocol_built(
          (identity, order),
          contracts=[identity.keys, identity.scope],
          texts=[identity.static_request, identity.static_request_cid],
        ),
      )
    },
    _ => {
      if lookup.closed ||
        lookup.left.lookup_issue is Some(_) ||
        !(lookup.input is Some(original) && physical_equal(original, input)) {
        let issue = Assembly("retired_publication_input")
        keyed_lookup_fail(lookup.left, issue) |> ignore
        Err(issue)
      } else {
        Ok(())
      }
    },
  ).map(settled => settled.value)
}

///|
/// Close the actual checked key set/static request/scope before the first
/// provider dispatch. This DATA is not a batch or attempt receipt. The existing
/// transport/batch/activation owners still have to bind their actual history.
pub fn finish_client_keyed_lookup_request_plan(
  lookup : ClientKeyedLookupInput,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedLookupRequestIdentity, ClientKeyedRequestIssue] {
  guard !lookup.closed &&
    !lookup.growing &&
    !lookup.identifying &&
    lookup.planned_requests is Some(requests) &&
    requests.length() == lookup.rows &&
    lookup.planned_order is None &&
    lookup.publication_identity is None &&
    lookup.accepted == 0 &&
    lookup.selected_request is None &&
    lookup.preparation is None &&
    lookup.pending_history is None &&
    lookup.copying is None &&
    lookup.left.lookup_issue is None else {
    return Err(Assembly("unfinished_request_plan"))
  }
  let (identity, order) = match
    prepare_keyed_lookup_request_metadata(
      lookup, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Distinct wire requests for one typed equality key need a declared
  // canonical request mapping. Never pick an authorization envelope by input
  // enumeration merely because its semantic Ref identity is equal.
  if @publication.lookup_request_key_set_tuple_count(identity.keys) !=
    Some(lookup.known.length()) {
    let issue = Assembly("ambiguous_typed_request")
    keyed_lookup_fail(lookup.left, issue) |> ignore
    return Err(issue)
  }
  if lookup.native_read_profile is Some(_) {
    match
      prepare_client_keyed_native_transport(
        lookup, max_bytes, max_nodes, max_depth,
      ) {
      Err(issue) => {
        keyed_lookup_fail(lookup.left, issue) |> ignore
        return Err(issue)
      }
      Ok(_) => ()
    }
  }
  lookup.publication_identity = Some(identity)
  lookup.planned_order = Some(order)
  Ok(identity)
}

///|
/// Borrow the already-closed predispatch metadata, without re-encoding/hash or
/// current callbacks. Its original lookup still owns all access and cleanup.
pub fn client_keyed_lookup_planned_request_identity(
  lookup : ClientKeyedLookupInput,
) -> ClientKeyedLookupRequestIdentity? {
  if lookup.closed ||
    lookup.left.lookup_issue is Some(_) ||
    lookup.planned_order is None {
    None
  } else {
    lookup.publication_identity
  }
}

///|
/// Existing closed-protocol writer/parser construction quote. These quantities
/// are DATA only; the owning Run must fund them before encoding. Share the same
/// quote between keyed metadata and ordinary whole-Source Model evidence.
pub fn client_protocol_metadata_construction_bytes(
  max_bytes : Int32,
  slots : Int64,
  extra_controls~ : Int64 = 0L,
  copies~ : Int32 = 1,
) -> (Int64, Int64)? {
  guard copies > 0 &&
    @execution.checked_preparation_add_product(
      0L,
      16L * max_bytes.to_int64(),
      copies.to_int64(),
    )
    is Some(bodies) &&
    @execution.checked_preparation_add_product(0L, slots, 128L) is Some(fields) &&
    @execution.checked_preparation_add_product(fields, extra_controls, 1L)
    is Some(controls) &&
    @execution.checked_preparation_add_product(bodies, controls, 1L)
    is Some(metadata) else {
    return None
  }
  Some((metadata, controls))
}

///|
fn grow_keyed_lookup_protocol_metadata(
  lookup : ClientKeyedLookupInput,
  max_bytes : Int32,
  slots : Int64,
  extra_controls~ : Int64 = 0L,
  copies~ : Int32 = 1,
) -> Result[KeyedProtocolConstruction, ClientKeyedRequestIssue] {
  if lookup.closed || lookup.growing || lookup.left.lookup_issue is Some(_) {
    return Err(Assembly("unavailable_protocol_construction"))
  }
  guard client_protocol_metadata_construction_bytes(
      max_bytes,
      slots,
      extra_controls~,
      copies~,
    )
    is Some((metadata, controls)) else {
    return Err(Assembly("capacity_overflow"))
  }
  if metadata > 9223372036854775807L - lookup.retained_bytes ||
    metadata > 9223372036854775807L - lookup.execution_bytes {
    return Err(Assembly("capacity_overflow"))
  }
  let basis_retained = lookup.retained_bytes
  let basis_execution = lookup.execution_bytes
  let retained = lookup.retained_bytes + metadata
  let execution = lookup.execution_bytes + metadata
  lookup.growing = true
  let grown = @resources.grow_execution_reservation_capacity(
    lookup.ledger,
    lookup.reservation,
    retained,
    execution,
  )
  lookup.growing = false
  match grown {
    Err(issue) => {
      keyed_lookup_fail(lookup.left, Physical(issue)) |> ignore
      return Err(Physical(issue))
    }
    Ok(_) => {
      lookup.retained_bytes = retained
      lookup.execution_bytes = execution
    }
  }
  if lookup.closed ||
    lookup.left.lookup_issue is Some(_) ||
    !client_keyed_left_available(lookup.left) {
    let issue = Assembly("retired_publication_input")
    keyed_lookup_fail(lookup.left, issue) |> ignore
    return Err(issue)
  }
  Ok({ lookup, basis_retained, basis_execution, controls, finished: false, })
}

///|
// Price only the original closed protocol backing, using the shared tariff.
// Canonical nodes are conservatively charged as payload-bearing variants;
// FrozenArray/Array/backing and object entry tuples include spare slots.
// Contract/evidence control, optional wire-usage tuple and Strings remain.
pub fn publication_protocol_extent_cost(
  extent : @publication.PublicationRepresentationExtent,
) -> Int64? {
  @execution.canonical_preparation_retained_bytes(
    extent.canonical,
    3L * extent.contract_records + extent.contract_strings,
    7L * extent.contract_records,
    5L * extent.contract_records,
    extent.contract_text_utf16_units,
  )
}

///|
fn keyed_dependency_body_extent_cost(
  body : @publication.CapturedEffectDependencyBody,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Int64, ClientKeyedRequestIssue] {
  let (tree, controls, text) = match
    @publication.captured_effect_dependency_body_representation_extent(
      body, max_nodes, max_depth, 2147483647,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Identity(@publication.Contract(issue)))
  }
  match
    @execution.canonical_preparation_retained_bytes(
      tree,
      controls.record_headers,
      controls.reference_slots,
      controls.scalar_words,
      text,
    ) {
    Some(bytes) => Ok(bytes)
    None => Err(Assembly("capacity_overflow"))
  }
}

///|
// Called only after the actual writers/scans have returned and their outputs
// are retained on this same lookup (or the original returning frame). Failure
// keeps the construction peak. Success returns only unused codec workspace;
// all previous backing, actual bodies and call controls remain charged.
fn finish_keyed_lookup_protocol_metadata(
  lookup : ClientKeyedLookupInput,
  phase : KeyedProtocolConstruction,
  max_nodes : Int32,
  max_depth : Int32,
  contracts : Array[@publication.PublicationContract],
  evidence~ : Array[@publication.RunEvidenceValue] = [],
  texts~ : Array[String] = [],
  dependencies~ : KeyedProtocolDependencies = NoDependencies,
) -> Result[Unit, ClientKeyedRequestIssue] {
  if !physical_equal(phase.lookup, lookup) {
    return Err(Assembly("foreign_protocol_construction"))
  }
  if phase.finished {
    return Err(Assembly("retired_protocol_construction"))
  }
  if max_nodes < 1 || max_depth < 1 || lookup.closed || lookup.growing {
    return Err(Assembly("unavailable_protocol_workspace_return"))
  }
  if dependencies is Measured(completion) {
    match
      validate_keyed_dependency_cursor_owner(
        lookup,
        completion.lookup,
        completion.reservation,
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    if !physical_equal(phase, completion.phase) {
      return Err(Assembly("foreign_dependency_cursor"))
    }
  }
  // This construction attempt is consumed before any fallible measurement
  // or settlement. Cleanup retains the same reservation on failure; it never
  // retries construction or turns low-level absolute reduction single-use.
  phase.finished = true
  // Bound the existing immutable extent walk BEFORE allocating its depth
  // stack. No wire is re-encoded/hashed/admitted and no permission is observed.
  // Dependency bodies are visited sequentially. Only one body/extent/control
  // tuple and its Some/Result/arithmetic carriers coexist; no extent array.
  let dependency_frames = match dependencies {
    NoDependencies => 0L
    Unmeasured(_) => 20L
    // The ordered range walk also holds the witness cursor/index and
    // the original chunk and body operands during each identity check.
    Measured(_) => 34L + 3L
  }
  let frames = 4L * (max_depth.to_int64() + 1L) +
    4L * (contracts.length().to_int64() + evidence.length().to_int64() + 1L) +
    dependency_frames
  let scratch = @execution.preparation_representation_cost({
    record_headers: 12L + frames,
    reference_slots: 24L + 4L * frames,
    scalar_words: 16L + 4L * frames,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  match
    keyed_lookup_body_grow(
      lookup,
      lookup.retained_bytes,
      lookup.execution_bytes,
      scratch,
      None,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let mut retained = phase.controls
  for contract in contracts {
    let extent = match
      @publication.publication_contract_representation_extent(
        contract, max_nodes, max_depth, 2147483647,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Identity(@publication.Contract(issue)))
    }
    guard publication_protocol_extent_cost(extent) is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(total) else {
      return Err(Assembly("capacity_overflow"))
    }
    retained = total
  }
  for original in evidence {
    // Source observations can have a measured admission above the wire
    // baseline. Charge their actual retained tree before releasing scratch.
    let admitted_nodes = if @publication.run_evidence_value_name(original) ==
      "source_evidence" &&
      @publication.run_evidence_value_wire_usage(original)
      is Some((_, nodes, _)) {
      Int32::max(max_nodes, nodes)
    } else {
      max_nodes
    }
    let extent = match
      @publication.run_evidence_value_representation_extent(
        original, admitted_nodes, max_depth, 2147483647,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Identity(@publication.Contract(issue)))
    }
    guard publication_protocol_extent_cost(extent) is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(total) else {
      return Err(Assembly("capacity_overflow"))
    }
    retained = total
  }
  for text in texts {
    guard @execution.preparation_representation_cost({
        record_headers: 1L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: text.length().to_int64(),
        owned_wire_bytes: 0L,
      })
      is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(total) else {
      return Err(Assembly("capacity_overflow"))
    }
    retained = total
  }
  let dependency_bodies = match dependencies {
    NoDependencies => None
    Unmeasured(bodies) => Some(bodies)
    Measured(completion) => Some(completion.bodies)
  }
  if dependency_bodies is Some(bodies) {
    guard @shape.reference_array_retained_extent(
        1L,
        bodies.capacity().to_int64(),
      )
      is Some(array) &&
      @execution.preparation_representation_cost({
        // Retained array/current backing plus the owner's Some and field alias.
        record_headers: array.record_headers + 1L,
        reference_slots: array.reference_slots + 2L,
        scalar_words: array.scalar_words + 1L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
      is Some(storage) &&
      @execution.checked_preparation_add_product(retained, storage, 1L)
      is Some(total) else {
      return Err(Assembly("capacity_overflow"))
    }
    retained = total
    // Preserve the original order of unmeasured bodies and their failures.
    // The range bound follows the original Request, policy and Catalog sites.
    let ranges = match dependencies {
      Measured(completion) => {
        let ordered = Array(capacity=keyed_dependency_measured_range_capacity)
        let mut limit = bodies.length()
        if limit != completion.body_count {
          return Err(Assembly("foreign_dependency_body_extent"))
        }
        let mut current = completion.serial_range
        let mut witness = completion.serial_witness
        let mut witness_index = match witness {
          Some(chunk) => chunk.used
          None => 0
        }
        while current is Some(range) {
          let ReturnedKeyedDependencyRange(
            bodies=original,
            start~,
            end~,
            previous~,
            ..
          ) = range
          guard ordered.length() < keyed_dependency_measured_range_capacity &&
            physical_equal(original, bodies) &&
            start >= 0 &&
            start < end &&
            end <= limit else {
            return Err(Assembly("foreign_dependency_body_extent"))
          }
          for index = end - 1; index >= start; index = index - 1 {
            guard witness is Some(chunk) &&
              witness_index > 0 &&
              physical_equal(chunk.members[witness_index - 1], bodies[index]) else {
              return Err(Assembly("foreign_dependency_body_extent"))
            }
            witness_index -= 1
            if witness_index == 0 {
              witness = chunk.previous
              witness_index = match witness {
                Some(prior) => prior.used
                None => 0
              }
            }
          }
          ordered.push(range)
          limit = start
          current = previous
        }
        if witness is Some(_) || ordered.is_empty() {
          return Err(Assembly("foreign_dependency_body_extent"))
        }
        Some(ordered)
      }
      NoDependencies | Unmeasured(_) => None
    }
    let mut next_range = match ranges {
      Some(ordered) => ordered.length() - 1
      None => -1
    }
    let mut index = 0
    while index < bodies.length() {
      if next_range >= 0 &&
        ranges is Some(ordered) &&
        ordered[next_range]
        is ReturnedKeyedDependencyRange(start~, end~, bytes~, ..) &&
        start == index {
        guard @execution.checked_preparation_add_product(retained, bytes, 1L)
          is Some(next) else {
          return Err(Assembly("capacity_overflow"))
        }
        retained = next
        index = end
        next_range -= 1
        continue
      }
      let bytes = match
        keyed_dependency_body_extent_cost(bodies[index], max_nodes, max_depth) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @execution.checked_preparation_add_product(retained, bytes, 1L)
        is Some(total) else {
        return Err(Assembly("capacity_overflow"))
      }
      retained = total
      index += 1
    }
  }
  guard @execution.checked_preparation_add_product(
      phase.basis_retained,
      retained,
      1L,
    )
    is Some(r) &&
    @execution.checked_preparation_add_product(
      phase.basis_execution,
      retained,
      1L,
    )
    is Some(e) else {
    return Err(Assembly("capacity_overflow"))
  }
  // The collector is still behind the original Lookup mutation fence. Its
  // witness has no public alias and is discarded before returning its bytes.
  if dependencies is Measured(completion) {
    completion.serial_witness = None
    completion.serial_range = None
  }
  lookup.growing = true
  let reduced = @resources.reduce_execution_reservation_capacity(
    lookup.ledger,
    lookup.reservation,
    r,
    e,
  )
  match reduced {
    Err(issue) => {
      lookup.growing = false
      return Err(Physical(issue))
    }
    Ok(_) => {
      lookup.retained_bytes = r
      lookup.execution_bytes = e
    }
  }
  let available = client_keyed_left_available(lookup.left)
  lookup.growing = false
  if lookup.closed || lookup.left.lookup_issue is Some(_) || !available {
    return Err(Assembly("retired_publication_input"))
  }
  Ok(())
}
