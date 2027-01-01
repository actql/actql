///|
// The same lookup owns an occurrence -> exact original Request/key-slot map.
// Its existing distinct-key slots retain the first request and eventual
// response history. No second acquisition, Ledger or authority is created.
fn keyed_lookup_plan_storage(occurrences : Int32, keys : Int32) -> Int64? {
  guard @shape.collection_construction_extent({
      // Per occurrence: Request1H3R4W/accounting Some1H1R1W/map tuple1H1R1W.
      // Per key: cache tuple1H3R/history1H4R3W/history Some1H1R1W.
      // The three history words are the original encoder's byte/node/depth facts.
      records: 3L * occurrences.to_int64() + 3L * keys.to_int64(),
      record_references: 5L * occurrences.to_int64() + 8L * keys.to_int64(),
      record_words: 6L * occurrences.to_int64() + 4L * keys.to_int64(),
      reference_arrays: 2L,
      reference_items: occurrences.to_int64() + keys.to_int64(),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(layout) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: layout.record_headers,
    reference_slots: layout.reference_slots,
    scalar_words: layout.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
fn keyed_lookup_plan_grow(
  state : ClientKeyedLookupInput,
  extra : Int64,
) -> Result[Unit, ClientKeyedRequestIssue] {
  if extra < 0L || state.retained_bytes > 9223372036854775807L - extra {
    return Err(Assembly("capacity_overflow"))
  }
  state.growing = true
  let result = @resources.grow_execution_reservation_capacity(
    state.ledger,
    state.reservation,
    state.retained_bytes + extra,
    state.execution_bytes,
  )
  state.growing = false
  match result {
    Err(issue) => return keyed_lookup_fail(state.left, Physical(issue))
    Ok(_) => state.retained_bytes += extra
  }
  if state.closed ||
    state.left.lookup_issue is Some(_) ||
    !client_keyed_left_available(state.left) ||
    state.closed {
    return keyed_lookup_fail(state.left, Assembly("retired_request_plan"))
  }
  Ok(())
}

///|
/// Opt in before any request/response has escaped. The fixed empty controls
/// are constructed only after their same-lookup backing is admitted.
pub fn start_client_keyed_lookup_request_plan(
  state : ClientKeyedLookupInput,
  native_read_profile~ : @publication.PublicationContract? = None,
  native_start~ : (String, Int64, String)? = None,
) -> Result[Unit, ClientKeyedRequestIssue] {
  guard !state.closed &&
    !state.growing &&
    !state.identifying &&
    state.accepted == 0 &&
    state.known.is_empty() &&
    state.preparation is None &&
    state.selected_request is None &&
    state.completed is None &&
    state.planned_requests is None &&
    state.publication_identity is None &&
    state.left.lookup_issue is None else {
    return Err(Assembly("unavailable_request_plan"))
  }
  if native_read_profile is Some(profile) {
    match check_client_keyed_native_read_profile(state, profile) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  if native_start is Some((at, now_ms, issuer)) &&
    (
      native_read_profile is None ||
      at.length() != 24 ||
      @values.timestamp_epoch_milliseconds(at) is None ||
      now_ms < 0L ||
      issuer.is_empty() ||
      state.left.started_ms is Some(_) ||
      state.left.observed_ms > now_ms
    ) {
    return Err(InvalidObservation)
  }
  // One additional empty grow-only reference Array (3H13R2W) and its
  // original Some (1H1R1W). The existing known array is already backed.
  let initial = @execution.preparation_representation_cost({
    record_headers: 4L +
    (if native_read_profile is Some(_) { 1L } else { 0L }) +
    (if native_start is Some(_) { 5L } else { 0L }),
    reference_slots: 14L +
    (if native_read_profile is Some(_) { 1L } else { 0L }) +
    (if native_start is Some(_) { 2L } else { 0L }),
    scalar_words: 3L +
    (if native_read_profile is Some(_) { 1L } else { 0L }) +
    (if native_start is Some(_) { 3L } else { 0L }),
    owned_utf16_units: native_start
    .map(value => value.0.length().to_int64() + value.2.length().to_int64())
    .unwrap_or(0L),
    owned_wire_bytes: 0L,
  }).unwrap()
  match keyed_lookup_plan_grow(state, initial) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  state.native_read_profile = native_read_profile
  if native_start is Some((at, now_ms, issuer)) {
    // Observe the actual interval even when there are no request keys. The
    // monotonic clock is never converted into a fabricated UTC timestamp.
    state.native_started_at = Some(at)
    state.native_issuer = Some(issuer)
    state.left.started_ms = Some(now_ms)
    state.left.observed_ms = now_ms
  }
  state.planned_requests = Some([])
  Ok(())
}

///|
/// Retain the original request just completed by the same assembly cursor.
/// Each occurrence is prepared once; repeated exact keys share its old cache
/// slot, not its left occurrence or a newly issued Request/attempt allowance.
pub fn retain_client_keyed_lookup_planned_request(
  state : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
) -> Result[Unit, ClientKeyedRequestIssue] {
  guard !state.closed &&
    !state.growing &&
    !state.identifying &&
    state.planned_requests is Some(requests) &&
    state.planned_order is None &&
    state.accepted == 0 &&
    state.preparation is None &&
    state.selected_request is Some(selected) &&
    physical_equal(selected, request) &&
    request.row == requests.length() &&
    request.attempts == 0L &&
    !request.io_complete &&
    request.assembly_accounting is Some(owner) &&
    physical_equal(owner, state) &&
    state.left.lookup_issue is None else {
    return Err(Assembly("foreign_or_unavailable_planned_request"))
  }
  // A Ref encoder may reenter retirement. Keep the same originals/backing
  // until the synchronous wire borrow ends; owning stop remains observable.
  state.identifying = true
  let encoded = keyed_lookup_request_wire(state, request)
  state.identifying = false
  let wire = match encoded {
    Ok(wire) => wire
    Err(issue) => return Err(issue)
  }
  if state.closed || state.left.lookup_issue is Some(_) {
    return Err(Assembly("retired_request_plan"))
  }
  if !charge_keyed_lookup_input_work(state, wire.length()) {
    return Err(LookupLimit("work"))
  }
  let (found, position) = match keyed_lookup_order_find(state, wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut slot = found
  let distinct = slot < 0
  let order_extra = if distinct {
    match keyed_lookup_order_insert_capacity(state, position) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  } else {
    0L
  }
  guard @acquisition.keyed_row_request_retained_inventory(request.request)
    is Some(payload) &&
    keyed_lookup_plan_storage(requests.length(), state.known.length())
    is Some(previous) &&
    keyed_lookup_plan_storage(
      requests.length() + 1,
      state.known.length() + (if distinct { 1 } else { 0 }),
    )
    is Some(next) &&
    @execution.preparation_representation_cost({
      record_headers: payload.record_headers,
      reference_slots: payload.reference_slots,
      scalar_words: payload.scalar_words,
      owned_utf16_units: if distinct {
        wire.length().to_int64()
      } else {
        0L
      },
      owned_wire_bytes: 0L,
    })
    is Some(body) &&
    @execution.checked_preparation_add_product(next - previous, body, 1L)
    is Some(request_extra) &&
    @execution.checked_preparation_add_product(request_extra, order_extra, 1L)
    is Some(extra) else {
    return Err(Assembly("capacity_overflow"))
  }
  match keyed_lookup_plan_grow(state, extra) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !(state.selected_request is Some(original) &&
    physical_equal(original, request)) {
    return Err(Assembly("retired_request_plan"))
  }
  if distinct {
    slot = state.known.length()
    state.known.push(
      (
        wire,
        None,
        Some({
          request,
          wire_bytes: state.selected_wire_bytes,
          wire_nodes: state.selected_wire_nodes,
          wire_depth: state.selected_wire_depth,
          _retained_capture: None,
          _retained_activation: None,
          _retained_native_page: None,
        }),
      ),
    )
    state.key_order.insert(position, slot)
  }
  requests.push((request, slot))
  state.selected_request = None
  state.selected_wire_bytes = 0
  state.selected_wire_nodes = 0
  state.selected_wire_depth = 0
  Ok(())
}

///|
/// Select the SAME stored occurrence for ordinary capture after the entire
/// key set/static request/scope has been closed before dispatch.
pub fn client_keyed_lookup_planned_request(
  state : ClientKeyedLookupInput,
  row : Int32,
) -> Result[ClientKeyedRequest, ClientKeyedRequestIssue] {
  guard !state.closed &&
    !state.growing &&
    !state.identifying &&
    state.left.lookup_issue is None &&
    state.planned_order is Some(_) &&
    state.copying is None &&
    state.preparation is None &&
    state.completed is None &&
    row == keyed_lookup_next_original_row(state) &&
    client_keyed_left_available(state.left) &&
    !state.closed &&
    state.planned_requests is Some(requests) &&
    requests.get(row) is Some((request, slot)) &&
    state.known.get(slot) is Some((key, read, Some(history))) else {
    return Err(Assembly("unavailable_planned_request"))
  }
  if state.selected_request is Some(original) &&
    !physical_equal(original, request) {
    return Err(Assembly("unfinished_request"))
  }
  state.selected_request = Some(request)
  state.selected_key = Some(key)
  state.selected_wire_bytes = history.wire_bytes
  state.selected_wire_nodes = history.wire_nodes
  state.selected_wire_depth = history.wire_depth
  state.selected_index = Some(if read is Some(_) { slot } else { -1 })
  Ok(request)
}

///|
// Callback-free phase/original check used after the actual current callback.
// It cannot grant a read or create an attempt and leaves legacy callers intact.
fn keyed_lookup_request_dispatch_available(
  request : ClientKeyedRequest,
) -> Bool {
  match request.assembly_accounting {
    None => true
    Some(state) =>
      if state.closed {
        false
      } else {
        match state.planned_requests {
          None => true
          Some(requests) =>
            !state.closed &&
            state.planned_order is Some(_) &&
            (
              state.native_read_profile is None ||
              state.native_transport is Some(_)
            ) &&
            state.selected_index == Some(-1) &&
            state.selected_request is Some(selected) &&
            physical_equal(selected, request) &&
            requests.get(keyed_lookup_next_original_row(state))
            is Some((original, _)) &&
            physical_equal(original, request)
        }
      }
  }
}

///|
// Without the Native batch purpose the old occurrence order is unchanged.
// With it, accepted counts processed occurrences; Request.row still names its
// original left row, never a rewritten value or an index into the key set.
fn keyed_lookup_next_original_row(state : ClientKeyedLookupInput) -> Int32 {
  match state.planned_dispatch_order {
    None => state.accepted
    Some(order) => order.get(state.accepted).unwrap_or(-1)
  }
}

///|
/// Next original left occurrence under the frozen physical batch schedule.
/// Pure control projection only; current Source permission precedes dispatch.
pub fn client_keyed_lookup_next_planned_row(
  state : ClientKeyedLookupInput,
) -> Int32? {
  if state.closed ||
    state.left.lookup_issue is Some(_) ||
    state.planned_order is None ||
    state.accepted >= state.rows {
    return None
  }
  let row = keyed_lookup_next_original_row(state)
  if row < 0 {
    None
  } else {
    Some(row)
  }
}

///|
/// Freeze the actual canonical singleton dispatch order on the SAME lookup.
/// Repeated left occurrences keep their original Requests and multiplicity,
/// but reuse the one physical response for their canonical key. The original
/// prefix/left rows are never reordered. This DATA still needs durable
/// activation before its first physical call; it is not an attempt receipt.
pub fn prepare_client_keyed_native_batch_plan(
  state : ClientKeyedLookupInput,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.PublicationContract, ClientKeyedRequestIssue] {
  if max_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(Assembly("native_batch_plan_limits"))
  }
  guard !state.closed &&
    !state.growing &&
    !state.identifying &&
    state.accepted == 0 &&
    state.selected_request is None &&
    state.planned_requests is Some(requests) &&
    state.planned_order is Some(keys) &&
    state.native_transport is Some(transport) &&
    state.publication_identity is Some(identity) &&
    state.planned_dispatch_order is None &&
    state.native_batch_plan is None &&
    state.left.lookup_issue is None &&
    state.left.composed is Some(original) &&
    client_composed_keyed_original_component(original) is Some(component) &&
    physical_equal(original.keyed, state.left.acquisition) &&
    physical_equal(component.original.fragments.acquisition, original.keyed) else {
    return Err(Assembly("unavailable_native_batch_plan"))
  }
  // One scalar schedule array (including grow/old-new backing) and its Some,
  // in addition to the existing bounded publication writer/tree/hash overlap.
  guard @shape.collection_construction_extent({
      records: 1L,
      record_references: 1L,
      record_words: 1L,
      reference_arrays: 0L,
      reference_items: 0L,
      scalar_arrays: 1L,
      scalar_items: requests.length().to_int64(),
      maps: 0L,
      map_entries: 0L,
    })
    is Some(layout) &&
    @execution.preparation_representation_cost({
      record_headers: layout.record_headers,
      reference_slots: layout.reference_slots,
      scalar_words: layout.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    return Err(Assembly("native_batch_plan_capacity"))
  }
  with_measured_keyed_protocol_construction(
    state,
    keys.length().to_int64(),
    max_nodes,
    max_depth,
    8,
    controls,
    funding => {
      // This measured nested walk visits actual key/occurrence controls, not
      // provider Values or a policy quota. Spend work before constructing output.
      let work = keys.length().to_int64() * requests.length().to_int64()
      if work > 2147483647L ||
        !charge_keyed_lookup_input_work(state, work.to_int()) {
        return Err(LookupLimit("work"))
      }
      let plan = match
        @publication.issue_native_file_lookup_batch_plan(
          component.barrier.logical_cid,
          identity.keys,
          transport,
          max_bytes,
          max_nodes,
          max_depth,
          before_body=(bytes, nodes, depth) => {
            funding.before_evidence(bytes, nodes, depth)
          },
        ) {
        Ok(value) => value
        Err(issue) =>
          return Err(
            funding.refusal.unwrap_or(Identity(@publication.Contract(issue))),
          )
      }
      let order = []
      for slot in keys {
        for row, (_, original_slot) in requests {
          if original_slot == slot {
            order.push(row)
          }
        }
      }
      if state.closed ||
        state.left.lookup_issue is Some(_) ||
        order.length() != requests.length() {
        return Err(Assembly("retired_or_incomplete_native_batch_plan"))
      }
      Ok(keyed_protocol_built((plan, order), contracts=[plan]))
    },
    pair => {
      state.native_batch_plan = Some(pair.0)
      state.planned_dispatch_order = Some(pair.1)
      Ok(())
    },
  ).map(settled => settled.value.0)
}

///|
/// Close the installed file-capture schedule before selecting its first send.
/// Reuse every already prepared Request and the SAME lookup/parent. Native's
/// explicit two-step caller remains unchanged; this grants no attempt or IO.
pub fn finish_client_keyed_capture_request_plan(
  state : ClientKeyedLookupInput,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let identity = match
    finish_client_keyed_lookup_request_plan(
      state, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The existing typed protocol selection owns this distinction. Ordinary
  // Source-only planning has no file profile and keeps its old closed plan;
  // no failed preparation is treated as a fallback or as an IO grant.
  if state.native_read_profile is None {
    return Ok(())
  }
  guard @publication.lookup_request_key_set_tuple_count(identity.keys)
    is Some(count) &&
    @execution.checked_preparation_add_product(4096L, count.to_int64(), 128L)
    is Some(bound) else {
    return keyed_lookup_fail(state.left, Assembly("native_batch_plan_capacity"))
  }
  // This closed codec emits only three original CID strings, fixed names and
  // one {batch_index,key_indices:[index]} per actual key. 4096 covers its fixed
  // envelope;128 covers each bounded Int pair and fields. It never emits key
  // Values here. Retain the selected ceiling without reserving that ceiling's
  // bytes when the actual singleton schedule is tiny.
  let bytes = Int64::min(max_bytes.to_int64(), bound).to_int()
  match
    prepare_client_keyed_native_batch_plan(state, bytes, max_nodes, max_depth) {
    Ok(_) => Ok(())
    Err(issue) => keyed_lookup_fail(state.left, issue)
  }
}

///|
pub fn prepare_client_keyed_lookup_planned_request(
  lookup : ClientKeyedLookupInput,
  row : Int32,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let prepared = start_client_keyed_lookup_request(lookup, row)
  match prepared {
    Err(issue) => Err(issue)
    Ok(preparation) => {
      while true {
        match advance_client_keyed_lookup_request(lookup, preparation) {
          ClientKeyedRequestContinue(..) => ()
          ClientKeyedRequestComplete(request, ..) =>
            return retain_client_keyed_lookup_planned_request(lookup, request)
          ClientKeyedRequestFailed(issue, ..) => return Err(issue)
        }
      }
      Err(Assembly("original_lookup_request_unavailable"))
    }
  }
}
