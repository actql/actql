///|
// Exact successful response history on the existing lookup, not a second
// acquisition or an admitted attempt receipt. Mutable attempt/completion facts
// stay on their original Request; the optional actual RowRun capture stays on
// its physical owner. The later protocol issuer must validate that original.
priv struct ClientKeyedResponseHistory {
  request : ClientKeyedRequest
  wire_bytes : Int32
  wire_nodes : Int32
  mut _retained_capture : @row_host.RowKeyedSourceCapture?
  mut _retained_activation : ClientKeyedNativeActivation?
  mut _retained_native_page : ClientKeyedNativePageState?
}

///|
/// Bounded assembly owned by the original captured-left use site. Per-key
/// RowRuns still own their physical readers and holdings. This continuation
/// borrows them into the ordinary Relation input buffer; it creates neither
/// a second acquisition ledger nor a Direct query receipt.
struct ClientKeyedLookupInput {
  left : ClientKeyedLeftRead
  ledger : @resources.Ledger
  reservation : @resources.Reservation
  max_bytes : Int32
  max_work : Int32
  mut retained_bytes : Int64
  mut execution_bytes : Int64
  mut growing : Bool
  mut identifying : Bool
  mut identity_scan : @execution.CompletedRelationIdentityScan?
  mut identity_output : @execution.CompletedOutput?
  mut identity_receipt : @execution.CompletedRelationExportReceipt?
  mut identity_bodies : (String, String)?
  mut native_left_receipt : @execution.CompletedRelationExportReceipt?
  mut native_left_identity : ClientKeyedNativeLeftIdentity?
  mut native_sources : ClientKeyedNativeSourceState?
  mut replayed : (Array[ClientLookupOriginalPage], () -> Bool, String)?
  mut native_started_at : String?
  mut native_issuer : String?
  mut native_completion : ClientKeyedNativeCompletion?
  mut native_left_work : Int64
  mut identity_work : Int64
  rows : Int32
  mut input : @execution.AdmittedInput?
  mut key_order : Array[Int32]
  mut selected_key_position : Int32
  mut known : Array[
    (String, @execution.SuppliedRelationRead?, ClientKeyedResponseHistory?),
  ]
  mut native_read_profile : @publication.PublicationContract?
  mut native_static_request : @encode.EncodedDocument?
  mut native_transport : @publication.PublicationContract?
  mut native_batch_plan : @publication.PublicationContract?
  mut planned_requests : Array[(ClientKeyedRequest, Int32)]?
  mut planned_order : Array[Int32]?
  mut planned_dispatch_order : Array[Int32]?
  mut pending_slot : Int32
  mut accepted : Int32
  mut completed_responses : Int32
  mut work : Int32
  mut retired_row_work : Int64
  mut copying : @execution.AdmittedOutputRowCursor?
  mut preparation : ClientKeyedRequestPreparation?
  mut preparation_work : Int32
  mut pending_key : String?
  mut pending_read : @execution.SuppliedRelationRead?
  mut pending_history : ClientKeyedResponseHistory?
  mut selected_request : ClientKeyedRequest?
  mut selected_key : String?
  mut selected_wire_bytes : Int32
  mut selected_wire_nodes : Int32
  mut selected_index : Int32?
  mut completed : @execution.CapturedRows?
  mut read : @execution.SuppliedRelationRead?
  mut with_response_read : ((() -> Unit) -> Bool)?
  mut holding : @resources.Holding?
  mut identity : String?
  mut publication_identity : ClientKeyedLookupRequestIdentity?
  mut closed : Bool
}

///|
fn keyed_lookup_layout_capacity(
  rows : Int64,
  max_bytes : Int32,
  max_work : Int32,
) -> (Int64, Int64)? {
  if rows < 0L || rows > 2147483647L || max_bytes < 1 || max_work < 1 {
    return None
  }
  // Initial controls and empty append buffers only. Policy ceilings and the
  // complete left row count allocate no payload here. The original request
  // cursor and each actual response grow this SAME reservation below.
  guard @execution.preparation_representation_cost({
      // Original left receipt/identity and optional Source cache fields, plus
      // consumed identity work. The Native-only cache body is funded on use.
      // Their later Some/token payloads are funded before construction below.
      // Two selected-wire scalar facts and one transient measured-extent
      // tuple/Some (H2/R3/W1) coexist at dependency admission. The old
      // selected key slot itself is unchanged; no Request gains a field.
      // One active synchronous protocol construction additionally owns its
      // original phase, built/settled/Result/Some records, four metadata array
      // headers and bounded callback captures (12H/32R/16W). Payload/extent
      // backing remains separately admitted before construction.
      // The synchronous response Read retains one optional loan callback and
      // uses a transient result cell while checking the captured responses.
      record_headers: 17L,
      reference_slots: 49L,
      scalar_words: 20L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    keyed_lookup_order_capacity(0) is Some(order) else {
    return None
  }
  Some((4096L + controls + order, 4096L + controls + order))
}

///|
/// Initial lookup machinery before the Direct Source is opened. Optional
/// estimates retain their own meaning; no rows or keys are invented for the
/// initial empty assembly, and no whole-key response allowance is reserved.
pub fn client_keyed_lookup_capacity(
  acquisition : ClientKeyedAcquisition,
  max_bytes : Int32,
  max_work : Int32,
) -> (Int64?, Int64?, Int64, Int64)? {
  guard keyed_lookup_layout_capacity(0L, max_bytes, max_work)
    is Some((retained, execution)) else {
    return None
  }
  let counts = @acquisition.lookup_bounds_at(
    acquisition.binding.bounds,
    acquisition.binding.index,
  )
  Some(
    (
      counts.map(v => v.input_rows),
      counts.map(v => v.distinct_keys),
      retained,
      execution,
    ),
  )
}

///|
pub fn start_client_keyed_lookup_input(
  left : ClientKeyedLeftRead,
  ledger : @resources.Ledger,
  max_bytes : Int32,
  max_work : Int32,
) -> Result[ClientKeyedLookupInput, ClientKeyedRequestIssue] {
  start_client_keyed_lookup_input_owned(left, ledger, max_bytes, max_work, None)
}

///|
// Original initialization adds only the existing opaque census prerequisite.
// Recheck it after producer liveness/count callbacks and before allocating the
// admitted input. No caller Bool, replacement Ledger or permanent field.
fn start_client_keyed_lookup_input_owned(
  left : ClientKeyedLeftRead,
  ledger : @resources.Ledger,
  max_bytes : Int32,
  max_work : Int32,
  original : @resources.OriginalLedgerIdentity?,
  prefix~ : @resources.Reservation? = None,
  max_nodes~ : Int32 = max_work,
) -> Result[ClientKeyedLookupInput, ClientKeyedRequestIssue] {
  if max_bytes < 1 ||
    max_work < 1 ||
    max_nodes < 1 ||
    left.assembly_started ||
    left.lookup_issue is Some(_) ||
    !client_keyed_left_available(left) {
    return Err(Assembly("unavailable"))
  }
  let rows = @execution.producer_read_row_count(left.read)
  if original is Some(identity) &&
    !@resources.original_ledger_captured_preparation_available(
      identity,
      prefix~,
    ) {
    return Err(Assembly("original_custody_changed"))
  }
  // The original completed producer supplies the actual assembly length.
  // A present checked bound still constrains it; an absent estimate neither
  // invents a count nor requires a second acquisition of the same Source.
  if @acquisition.lookup_bounds_at(
      left.acquisition.binding.bounds,
      left.acquisition.binding.index,
    )
    is Some(counts) &&
    rows.to_int64() > counts.input_rows {
    return Err(Assembly("input_rows"))
  }
  guard keyed_lookup_layout_capacity(rows.to_int64(), max_bytes, max_work)
    is Some((retained_bytes, execution_bytes)) else {
    return Err(Assembly("capacity_overflow"))
  }
  let owner = left.acquisition.owner
  let index = match
    @query.keyed_response_input_index(owner, left.acquisition.binding.join) {
    Ok(value) => value
    Err(_) => return Err(Assembly("foreign_response_port"))
  }
  // Admit the existing layout/workspace envelope before materializing the
  // input buffer. The original per-key holdings are independent live owners.
  let reserve = match
    @resources.reserve_attempt(
      ledger,
      0L,
      retained_bytes,
      execution_bytes,
      quantities=@resources.quantity_neutral_amounts(ledger),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  let input = match
    @execution.prepare_bounded_admitted_input(owner, index, rows, {
      max_work,
      max_nodes,
      max_depth: 100,
      max_text_bytes: max_bytes,
    }) {
    Ok(value) => value
    Err(issue) => {
      // Failed preparation has no escaped input or physical reader. Retire
      // this exact attempt, without refunding its spent attempt identity.
      @resources.settle_reservation(ledger, reserve) |> ignore
      return Err(InputCapture(issue))
    }
  }
  if !@execution.charge_admitted_input_external_work(input, 1) {
    @execution.cancel_admitted_input(input) |> ignore
    @resources.settle_reservation(ledger, reserve) |> ignore
    return Err(LookupLimit("work"))
  }
  left.assembly_started = true
  Ok({
    left,
    ledger,
    reservation: reserve,
    max_bytes,
    max_work,
    retained_bytes,
    execution_bytes,
    growing: false,
    identifying: false,
    identity_scan: None,
    identity_output: None,
    identity_receipt: None,
    identity_bodies: None,
    native_left_receipt: None,
    native_left_identity: None,
    native_sources: None,
    replayed: None,
    native_started_at: None,
    native_issuer: None,
    native_completion: None,
    native_left_work: 0L,
    identity_work: 0L,
    rows,
    input: Some(input),
    known: [],
    key_order: [],
    selected_key_position: -1,
    native_read_profile: None,
    native_static_request: None,
    native_transport: None,
    native_batch_plan: None,
    planned_requests: None,
    planned_order: None,
    planned_dispatch_order: None,
    pending_slot: -1,
    accepted: 0,
    completed_responses: 0,
    work: 1,
    retired_row_work: 0L,
    copying: None,
    preparation: None,
    preparation_work: 0,
    pending_key: None,
    pending_read: None,
    pending_history: None,
    selected_request: None,
    selected_key: None,
    selected_wire_bytes: 0,
    selected_wire_nodes: 0,
    selected_index: None,
    completed: None,
    read: None,
    with_response_read: None,
    holding: None,
    identity: None,
    publication_identity: None,
    closed: false,
  })
}

///|
// The existing SourceView cursor reports the NEXT actual construction before
// emitting it. Keep the original policy/node/depth limits; grow only its real
// cursor/fragment and accumulated key, with no second serializer or Ledger.
fn keyed_lookup_request_wire(
  state : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
) -> Result[String, ClientKeyedRequestIssue] {
  if !client_keyed_request_matches_acquisition(request, state.left.acquisition) {
    return Err(ForeignLeft)
  }
  let mut wire = ""
  let start = @acquisition.keyed_request_wire_start_inventory()
  match keyed_lookup_grow_wire(state, start, 0) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let cursor = match
    @acquisition.start_keyed_request_wire(
      request.request,
      state.max_bytes,
      10000,
      100,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Wire(issue))
  }
  defer @acquisition.cancel_keyed_request_wire(cursor)
  while true {
    guard @acquisition.keyed_request_wire_next_inventory(cursor) is Some(next) else {
      return Err(Assembly("wire_closed"))
    }
    match keyed_lookup_grow_wire(state, next, wire.length()) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    match @acquisition.advance_keyed_request_wire(cursor) {
      @acquisition.WireContinue => ()
      @acquisition.WireFragment(fragment) => wire += fragment
      @acquisition.WireComplete(bytes, nodes, _) => {
        if state.closed ||
          state.left.lookup_issue is Some(_) ||
          !client_keyed_request_matches_acquisition(
            request,
            state.left.acquisition,
          ) {
          return Err(Assembly("wire_unavailable"))
        }
        // The SAME original wire cursor measured this completed preimage.
        // These are DATA only, retained on this lookup until its exact
        // selected Request is transferred to the already-funded history.
        state.selected_wire_bytes = bytes
        state.selected_wire_nodes = nodes
        return Ok(wire)
      }
      @acquisition.WireFailed(issue) => return Err(Wire(issue))
    }
  } nobreak {
    Err(Assembly("wire_unavailable"))
  }
}

///|
fn keyed_lookup_grow_wire(
  state : ClientKeyedLookupInput,
  next : @acquisition.KeyedRequestWireInventory,
  accumulated : Int32,
) -> Result[Unit, ClientKeyedRequestIssue] {
  if state.closed || state.growing || state.left.lookup_issue is Some(_) {
    return Err(Assembly("wire_unavailable"))
  }
  let text = accumulated.to_int64() + next.fragment_bytes.to_int64()
  guard @execution.preparation_representation_cost({
      record_headers: next.record_headers + 3L,
      reference_slots: next.reference_slots + 3L,
      scalar_words: next.scalar_words + 3L,
      owned_utf16_units: next.owned_utf16_units + 3L * text,
      owned_wire_bytes: 0L,
    })
    is Some(construction) else {
    return Err(Assembly("capacity_overflow"))
  }
  keyed_lookup_grow_execution(state, 4096L + construction)
}

///|
fn keyed_lookup_grow_execution(
  state : ClientKeyedLookupInput,
  construction : Int64,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let needed = Int64::max(state.execution_bytes, construction)
  if needed == state.execution_bytes {
    return Ok(())
  }
  state.growing = true
  let grown = @resources.grow_execution_reservation_capacity(
    state.ledger,
    state.reservation,
    state.retained_bytes,
    needed,
  )
  state.growing = false
  match grown {
    Err(issue) => return keyed_lookup_fail(state.left, Physical(issue))
    Ok(_) => state.execution_bytes = needed
  }
  if state.closed ||
    state.left.lookup_issue is Some(_) ||
    !client_keyed_left_available(state.left) {
    return keyed_lookup_fail(state.left, Assembly("wire_unavailable"))
  }
  Ok(())
}

///|
fn charge_keyed_lookup_input_work(
  state : ClientKeyedLookupInput,
  units : Int32,
) -> Bool {
  guard state.input is Some(input) &&
    @execution.charge_admitted_input_external_work(input, units) else {
    keyed_lookup_fail(state.left, LookupLimit("work")) |> ignore
    return false
  }
  state.work += units
  true
}

///|
/// A physical verification scan consumes one logical unit per examined byte,
/// under this same original lookup allowance. The installed Host calls this
/// before bounded checksum chunks; neither bytes transferred nor rereading a
/// counter implies billing permission. No foreign/reused/completed Request can
/// charge or renew this allowance, and cleanup never refunds its consumed work.
pub fn charge_client_keyed_lookup_verification(
  state : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
  bytes : Int32,
) -> Result[Unit, ClientKeyedRequestIssue] {
  guard !state.closed &&
    state.completed is None &&
    state.copying is None &&
    state.preparation is None &&
    state.selected_request is Some(selected) &&
    physical_equal(selected, request) &&
    physical_equal(request.left, state.left) &&
    state.selected_index is Some(-1) &&
    request.attempts > 0L &&
    !request.io_complete &&
    state.left.lookup_issue is None &&
    bytes > 0 else {
    return Err(Assembly("invalid_verification_observation"))
  }
  if !charge_keyed_lookup_input_work(state, bytes) {
    return Err(LookupLimit("work"))
  }
  Ok(())
}

///|
/// Preparation is the original request cursor with this assembly's remaining
/// shared allowance, not a fresh per-key budget. Failed poll work is retained.
pub fn start_client_keyed_lookup_request(
  state : ClientKeyedLookupInput,
  row : Int32,
) -> Result[ClientKeyedRequestPreparation, ClientKeyedRequestIssue] {
  if state.closed ||
    state.copying is Some(_) ||
    state.preparation is Some(_) ||
    state.selected_request is Some(_) ||
    state.completed is Some(_) ||
    (match state.planned_requests {
      None => row != state.accepted
      Some(requests) =>
        state.planned_order is Some(_) || row != requests.length()
    }) ||
    row >= state.rows ||
    state.left.lookup_issue is Some(_) {
    return Err(Assembly("unavailable_request"))
  }
  guard state.input is Some(input) else { return Err(Assembly("closed_input")) }
  let remaining = state.max_work -
    state.work -
    @execution.admitted_input_work(input)
  let preparation = match
    start_client_keyed_row_request(state.left, row, {
      max_work: remaining,
      max_pairs: 100,
      values: {
        max_nodes: 10000,
        max_depth: 100,
        max_text_bytes: state.max_bytes,
      },
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let work = client_keyed_request_preparation_work(preparation)
  if !charge_keyed_lookup_input_work(state, work) {
    cancel_client_keyed_row_request(preparation)
    return Err(LookupLimit("work"))
  }
  state.preparation = Some(preparation)
  state.preparation_work = work
  Ok(preparation)
}

///|
pub fn advance_client_keyed_lookup_request(
  state : ClientKeyedLookupInput,
  preparation : ClientKeyedRequestPreparation,
) -> ClientKeyedRequestPoll {
  if state.closed ||
    state.left.lookup_issue is Some(_) ||
    !(state.preparation is Some(owned) && physical_equal(owned, preparation)) {
    return ClientKeyedRequestFailed(
      Assembly("foreign_or_stopped_preparation"),
      work=client_keyed_request_preparation_work(preparation),
    )
  }
  let poll = advance_client_keyed_row_request(preparation)
  let work = client_keyed_request_preparation_work(preparation)
  if work < state.preparation_work ||
    !charge_keyed_lookup_input_work(state, work - state.preparation_work) {
    cancel_client_keyed_row_request(preparation)
    return ClientKeyedRequestFailed(LookupLimit("work"), work~)
  }
  state.preparation_work = work
  match poll {
    ClientKeyedRequestComplete(request, ..) => {
      request.assembly_accounting = Some(state)
      if state.planned_requests is Some(_) {
        state.selected_request = Some(request)
      }
      state.preparation = None
    }
    ClientKeyedRequestFailed(issue, ..) =>
      keyed_lookup_fail(state.left, issue) |> ignore
    ClientKeyedRequestContinue(..) => ()
  }
  poll
}

///|
fn keyed_lookup_input_request(
  state : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
) -> Result[String, ClientKeyedRequestIssue] {
  if state.closed ||
    state.copying is Some(_) ||
    state.preparation is Some(_) ||
    state.completed is Some(_) ||
    (
      state.planned_requests is Some(_) &&
      (state.planned_order is None || state.selected_request is None)
    ) ||
    !physical_equal(request.left, state.left) ||
    request.row != keyed_lookup_next_original_row(state) ||
    state.accepted >= state.rows ||
    state.left.lookup_issue is Some(_) ||
    !client_keyed_request_matches_acquisition(request, state.left.acquisition) {
    return Err(Assembly("foreign_or_unavailable_request"))
  }
  if state.selected_request is Some(selected) {
    if physical_equal(selected, request) {
      return Ok(state.selected_key.unwrap())
    }
    return Err(Assembly("unfinished_request"))
  }
  match request.assembly_accounting {
    Some(owner) =>
      if !physical_equal(owner, state) {
        return Err(Assembly("foreign_request_accounting"))
      }
    None => {
      if !charge_keyed_lookup_input_work(state, request.work) {
        return Err(LookupLimit("work"))
      }
      request.assembly_accounting = Some(state)
    }
  }
  let wire = match keyed_lookup_request_wire(state, request) {
    Ok(wire) => wire
    Err(issue) => return Err(issue)
  }
  if !charge_keyed_lookup_input_work(state, wire.length()) {
    return Err(LookupLimit("work"))
  }
  state.selected_request = Some(request)
  state.selected_key = Some(wire)
  Ok(wire)
}

///|
/// Canonical request data uses the same admitted key contracts and exact
/// original SourceView. No NFC, URI normalization or provider key replaces it.
/// The returned index is private Host plumbing, not an acquisition receipt.
pub fn find_client_keyed_lookup_response(
  state : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
) -> Result[Int32, ClientKeyedRequestIssue] {
  let wire = match keyed_lookup_input_request(state, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if state.selected_index is Some(index) {
    return Ok(index)
  }
  let (index, position) = match keyed_lookup_order_find(state, wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  state.selected_index = Some(index)
  state.selected_key_position = position
  Ok(index)
}

///|
/// Borrow the response already admitted by this Read. Repeated left
/// occurrences reuse one right row and remain separate left rows in the JOIN.
pub fn reuse_client_keyed_lookup_response(
  state : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
  index : Int32,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let wire = match keyed_lookup_input_request(state, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard state.known.get(index) is Some((key, Some(read), _)) &&
    key == wire &&
    @execution.supplied_relation_read_available(read) &&
    request.attempts == 0L else {
    return Err(Assembly("unavailable_reuse"))
  }
  state.accepted += 1
  request.io_complete = true
  state.selected_request = None
  state.selected_key = None
  state.selected_wire_bytes = 0
  state.selected_wire_nodes = 0
  state.selected_index = None
  state.selected_key_position = -1
  Ok(())
}

///|
/// The installed bridge verifies the exact successful RowRun/Request before
/// entering. Foreign right ports and responses remain rejected by this owner.
pub fn begin_client_keyed_lookup_response(
  state : ClientKeyedLookupInput,
  request : ClientKeyedRequest,
  read : @execution.SuppliedRelationRead,
  capture~ : @row_host.RowKeyedSourceCapture? = None,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let index = match find_client_keyed_lookup_response(state, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if index >= 0 {
    return Err(Assembly("duplicate_response"))
  }
  let wire = match keyed_lookup_input_request(state, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let planned_slot = match state.planned_requests {
    None => -1
    Some(requests) => {
      guard requests.get(request.row) is Some((original, slot)) &&
        physical_equal(original, request) &&
        state.known.get(slot) is Some((_, None, Some(history))) &&
        physical_equal(history.request, request) else {
        return Err(Assembly("foreign_planned_response"))
      }
      slot
    }
  }
  let order_extra = if planned_slot >= 0 {
    0L
  } else {
    match
      keyed_lookup_order_insert_capacity(state, state.selected_key_position) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  let acquisition = state.left.acquisition
  let response_input = match
    @query.keyed_response_input_index(
      acquisition.owner,
      acquisition.binding.join,
    ) {
    Ok(value) => value
    Err(_) => return Err(Assembly("foreign_response_port"))
  }
  if state.growing ||
    !request.io_complete ||
    request.attempts == 0L ||
    !@execution.supplied_relation_read_matches_input(
      read,
      acquisition.owner,
      response_input,
    ) ||
    @execution.supplied_relation_read_row_count(read) != 1 {
    return Err(Assembly("unverified_response"))
  }
  guard state.input is Some(input) else { return Err(Assembly("closed_input")) }
  let schema = @execution.supplied_relation_read_schema(read)
  let columns = @schema.field_count(schema).to_int64()
  let conditional = !@schema.all_fields_required(schema)
  // The actual row layout precedes its cursor: required cells borrow Values;
  // conditional cells additionally retain their original Some/presence slots.
  // Use the collection owner's append/backing overlap, not a policy ceiling.
  // Existing fixed controls cover the two outer array wrappers; their actual
  // per-row slots, cached key/read carriers and key Text are retained here.
  guard @acquisition.keyed_row_request_retained_inventory(request.request)
    is Some(request_layout) &&
    @shape.collection_construction_extent({
      records: if conditional {
        columns + 3L
      } else {
        2L
      },
      record_references: if conditional {
        columns + 4L
      } else {
        3L
      },
      record_words: if conditional {
        columns + 1L
      } else {
        1L
      },
      reference_arrays: 1L,
      reference_items: columns,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(layout) &&
    @execution.preparation_representation_cost({
      // Request execution wrapper: 1H/3R/4W + its original accounting
      // Some: 1H/1R/1W; history: 1H with request/capture/activation/page options.
      // Optional capture/Some is 2H/3R/1W.
      // The previous request Some and existing tuple/read carriers remain;
      // the same typed request payload is not charged a second time.
      record_headers: layout.record_headers +
      (if planned_slot >= 0 {
        2L + (if capture is Some(_) { 2L } else { 0L })
      } else {
        request_layout.record_headers +
        1L +
        (if capture is Some(_) { 5L } else { 3L })
      }),
      reference_slots: layout.reference_slots +
      (if planned_slot >= 0 {
        4L + (if capture is Some(_) { 3L } else { 0L })
      } else {
        request_layout.reference_slots +
        10L +
        (if capture is Some(_) { 9L } else { 5L })
      }),
      scalar_words: layout.scalar_words +
      (if planned_slot >= 0 {
        1L + (if capture is Some(_) { 1L } else { 0L })
      } else {
        request_layout.scalar_words + 9L
      }),
      owned_utf16_units: if planned_slot >= 0 {
        0L
      } else {
        wire.length().to_int64()
      },
      owned_wire_bytes: 0L,
    })
    is Some(row_extra) &&
    @execution.checked_preparation_add_product(row_extra, order_extra, 1L)
    is Some(extra) else {
    return Err(Assembly("capacity_overflow"))
  }
  if extra > 9223372036854775807L - state.retained_bytes {
    return Err(Assembly("capacity_overflow"))
  }
  state.growing = true
  defer {
    state.growing = false
  }
  let grown = @resources.grow_execution_reservation_capacity(
    state.ledger,
    state.reservation,
    state.retained_bytes + extra,
    state.execution_bytes,
  )
  state.growing = false
  match grown {
    Err(issue) => {
      keyed_lookup_fail(state.left, Physical(issue)) |> ignore
      return Err(Physical(issue))
    }
    Ok(_) => state.retained_bytes += extra
  }
  // The original current callback can stop the assembly or its input. Retain
  // a completed debit on failure, but never publish a row after that change.
  if state.closed ||
    state.copying is Some(_) ||
    state.completed is Some(_) ||
    state.left.lookup_issue is Some(_) ||
    !client_keyed_left_available(state.left) ||
    !@execution.supplied_relation_read_available(read) ||
    !(state.input is Some(original) && physical_equal(original, input)) ||
    !(state.selected_request is Some(original) &&
    physical_equal(original, request)) ||
    state.selected_key != Some(wire) {
    return keyed_lookup_fail(state.left, Assembly("unavailable_response"))
  }
  state.pending_history = if planned_slot >= 0 {
    let history = state.known[planned_slot].2.unwrap()
    history._retained_capture = capture
    state.known[planned_slot].2
  } else {
    Some({
      request,
      wire_bytes: state.selected_wire_bytes,
      wire_nodes: state.selected_wire_nodes,
      _retained_capture: capture,
      _retained_activation: None,
      _retained_native_page: None,
    })
  }
  state.pending_slot = planned_slot
  let cursor = match
    @execution.start_admitted_presence_input_row(input, state.max_work, column => {
      @execution.supplied_relation_read_presence_cell(read, 0, column)
    }) {
    Ok(cursor) => cursor
    Err(issue) => return Err(Row(issue))
  }
  state.copying = Some(cursor)
  state.pending_key = Some(wire)
  state.pending_read = Some(read)
  // The same original history already retains its typed Request and actual
  // RowRun capture; no second per-key request/capture table is introduced.
  state.selected_request = None
  state.selected_key = None
  state.selected_wire_bytes = 0
  state.selected_wire_nodes = 0
  state.selected_index = None
  Ok(())
}

///|
pub fn advance_client_keyed_lookup_input(
  state : ClientKeyedLookupInput,
  quantum : Int32,
) -> Result[Bool, ClientKeyedRequestIssue] {
  if state.closed ||
    quantum <= 0 ||
    state.left.lookup_issue is Some(_) ||
    !client_keyed_left_available(state.left) {
    return Err(Assembly("unavailable"))
  }
  guard state.input is Some(_) else { return Err(Assembly("closed_input")) }
  if state.completed is Some(_) {
    return Ok(true)
  }
  for _ in 0..<quantum {
    if state.copying is Some(cursor) {
      if !charge_keyed_lookup_input_work(state, 1) {
        return Err(LookupLimit("work"))
      }
      guard state.pending_read is Some(read) &&
        @execution.supplied_relation_read_available(read) else {
        return Err(Assembly("response_closed"))
      }
      guard @execution.admitted_output_row_next_construction(cursor)
        is Some(units) &&
        @execution.preparation_representation_cost(units) is Some(construction) else {
        return Err(Assembly("row_workspace_unavailable"))
      }
      match keyed_lookup_grow_execution(state, 4096L + construction) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      match @execution.advance_admitted_input_row(cursor) {
        Err(issue) => {
          keyed_lookup_fail(state.left, Row(issue)) |> ignore
          return Err(Row(issue))
        }
        Ok(false) => continue
        Ok(true) => {
          if !@execution.cleanup_admitted_input_row(cursor) {
            return Err(Assembly("row_cleanup"))
          }
          let key = state.pending_key.unwrap()
          if state.pending_slot >= 0 {
            state.known[state.pending_slot] = (
              key,
              Some(read),
              state.pending_history,
            )
          } else {
            let slot = state.known.length()
            state.known.push((key, Some(read), state.pending_history))
            state.key_order.insert(state.selected_key_position, slot)
          }
          state.selected_key_position = -1
          state.pending_slot = -1
          state.completed_responses += 1
          state.accepted += 1
          state.copying = None
          state.pending_key = None
          state.pending_read = None
          state.pending_history = None
        }
      }
    } else {
      return Ok(true)
    }
  }
  Ok(state.copying is None)
}

///|
pub fn finish_client_keyed_lookup_input(
  state : ClientKeyedLookupInput,
) -> Result[@execution.SuppliedRelationRead, ClientKeyedRequestIssue] {
  if state.planned_requests is Some(_) && state.completed is None {
    return Err(Assembly("planned_publication_required"))
  }
  if state.closed ||
    state.growing ||
    state.identifying ||
    state.copying is Some(_) ||
    state.accepted != state.rows ||
    state.left.lookup_issue is Some(_) ||
    !client_keyed_left_available(state.left) {
    return Err(Assembly("incomplete"))
  }
  if state.completed is None ||
    (state.identity is None && state.publication_identity is Some(_)) {
    guard state.input is Some(input) else {
      return Err(Assembly("closed_input"))
    }
    // Admission has already counted the actual value nodes, names and text.
    // Its consumed work bounds the hashing writer's simultaneously live keys;
    // the complete policy ceiling allocates no Map. Empty inputs still need
    // their actual schema permutation. Both grow BEFORE finishing/hashing.
    let response_input = @query.keyed_response_input_index(
      state.left.acquisition.owner,
      state.left.acquisition.binding.join,
    ).unwrap()
    let columns = @schema.field_count(
      @lower.preparation_input_schema(
        @lower.bound_preparation(state.left.acquisition.owner),
        response_input,
      ).unwrap(),
    )
    let nodes = Int32::max(@execution.admitted_input_work(input), columns)
    guard @encode.hash_writer_construction_inventory(nodes, 100) is Some(hash) &&
      @execution.preparation_representation_cost({
        record_headers: hash.record_headers,
        reference_slots: hash.reference_slots,
        scalar_words: hash.scalar_words,
        owned_utf16_units: hash.owned_utf16_units,
        owned_wire_bytes: hash.owned_wire_bytes,
      })
      is Some(identity_bytes) else {
      return Err(Assembly("capacity_overflow"))
    }
    match keyed_lookup_grow_execution(state, 4096L + identity_bytes) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    let rows = match state.completed {
      Some(rows) => rows
      None => {
        let rows = match @execution.finish_admitted_input(input) {
          Ok(value) => value
          Err(issue) => return Err(InputCapture(issue))
        }
        state.completed = Some(rows)
        rows
      }
    }
    let wire = match
      @execution.identify_captured_rows(rows, {
        max_bytes: state.max_bytes,
        max_nodes: state.max_work,
        max_columns: state.max_work,
        max_order_work: state.max_work,
        max_depth: 100,
      }) {
      Ok(value) => value
      Err(_) => return Err(Assembly("wire_limit"))
    }
    let holding = match
      @resources.retain_allocation(
        state.ledger,
        state.reservation,
        state.retained_bytes,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Physical(issue))
    }
    state.holding = Some(holding)
    state.identity = Some(@execution.row_wire_cid(wire))
  }
  if @resources.reservation_open(state.reservation) {
    match @resources.settle_reservation(state.ledger, state.reservation) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  if state.holding is None {
    return Err(Assembly("unretained"))
  }
  if state.read is Some(read) {
    if @execution.supplied_relation_read_available(read) {
      return Ok(read)
    }
    return Err(Assembly("closed_response"))
  }
  keyed_lookup_supplied_read(state)
}

///|
fn keyed_lookup_supplied_read(
  state : ClientKeyedLookupInput,
) -> Result[@execution.SuppliedRelationRead, ClientKeyedRequestIssue] {
  if state.read is Some(read) {
    return Ok(read)
  }
  let response_input = match
    @query.keyed_response_input_index(
      state.left.acquisition.owner,
      state.left.acquisition.binding.join,
    ) {
    Ok(value) => value
    Err(_) => return Err(Assembly("foreign_response_port"))
  }
  let read = match
    @execution.prepare_supplied_relation_read(
      state.left.acquisition.owner,
      response_input,
      state.completed.unwrap(),
      () => {
        !state.closed &&
        state.left.lookup_issue is None &&
        client_keyed_left_available(state.left) &&
        keyed_lookup_responses_current(state) &&
        !state.closed &&
        state.left.lookup_issue is None
      },
      synchronous_join=state.with_response_read is Some(_),
    ) {
    Ok(read) => read
    Err(issue) => return Err(Read(issue))
  }
  state.read = Some(read)
  Ok(read)
}

///|
/// Lend the original Work's Read only after all responses have been admitted
/// and before the captured right input is exposed to the bounded JOIN.
pub fn bind_client_keyed_response_read(
  acquisition : ClientKeyedAcquisition,
  lookup : ClientKeyedLookupInput,
  with_read : (() -> Unit) -> Bool,
) -> Bool {
  guard physical_equal(lookup.left.acquisition, acquisition) &&
    !lookup.closed &&
    lookup.left.lookup_issue is None &&
    lookup.accepted == lookup.rows &&
    lookup.read is None &&
    lookup.with_response_read is None else {
    return false
  }
  lookup.with_response_read = Some(with_read)
  true
}

///|
fn keyed_lookup_responses_current(state : ClientKeyedLookupInput) -> Bool {
  if state.replayed is Some((pages, current, _)) {
    return pages.length() == state.known.length() && current()
  }
  let observe = () => {
    state.known.all(entry => {
      entry.1.map(@execution.supplied_relation_read_available).unwrap_or(false)
    })
  }
  match state.with_response_read {
    Some(with_read) if !state.known.is_empty() => {
      let mut observed = None
      let returned = with_read(() => {
        observed = Some(observed is None && observe())
      })
      returned && observed is Some(true)
    }
    _ => observe()
  }
}

///|
pub fn client_keyed_lookup_input_work(state : ClientKeyedLookupInput) -> Int64 {
  state.work.to_int64() +
  state.identity_work +
  state.native_left_work +
  state.input
  .map(input => @execution.admitted_input_work(input).to_int64())
  .unwrap_or(state.retired_row_work)
}

///|
pub fn client_keyed_lookup_acquisition(
  state : ClientKeyedLookupInput,
) -> ClientKeyedAcquisition {
  state.left.acquisition
}

///|
/// Open the original checked task graph with its verified Direct prefix and
/// sealed keyed input on the caller's existing ledger. The keyed input is not
/// a fabricated Source capture or task completion. Borrowed holdings remain
/// the acquisition caller's responsibility through the final consumer stop.
pub fn open_client_keyed_lookup_dag(
  prepared : PreparedClientProgram,
  lookup : ClientKeyedLookupInput,
  ledger : @resources.Ledger,
) -> Result[@strategy.CapturedDAG, ClientKeyedRequestIssue] {
  let acquisition = client_keyed_lookup_acquisition(lookup)
  guard physical_equal(ledger, lookup.ledger) &&
    client_keyed_pending_dag_input(prepared, acquisition) is Some(task) else {
    return Err(ForeignLeft)
  }
  let read = match finish_client_keyed_lookup_input(lookup) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard lookup.left.composed is None && lookup.left.source is Some(source) else {
    return Err(ForeignLeft)
  }
  @strategy.open_captured_dag(prepared.graph, source, ledger, supplied_reads=[
    (task, 1, read),
  ]).map_err(_ => Assembly("ForeignCapturedGraph"))
}

///|
/// Give the sealed lookup to the right input already bound by the original Plan.
pub fn complete_client_keyed_lookup_dag_input(
  lookup : ClientKeyedLookupInput,
  run : @strategy.CapturedDAG,
  lookup_index : Int32,
) -> Result[Unit, ClientKeyedRequestIssue] {
  let acquisition = client_keyed_lookup_acquisition(lookup)
  let graph = @strategy.captured_dag_graph(run)
  guard physical_equal(@strategy.captured_dag_ledger(run), lookup.ledger) &&
    acquisition.program is KeyedPure(prepared) &&
    graph.bound_source_decisions() is Ok(decisions) &&
    decisions.at(lookup_index) is Some(planned) &&
    physical_equal(planned.original, acquisition.check) &&
    planned.delivery is @strategy_view.Lookup(_, _, _) &&
    @strategy_view.graph_has_original_task_bindings(graph, prepared.graph) else {
    return Err(ForeignLeft)
  }
  let current = match (lookup.left.composed, lookup.left.source) {
    (Some(original), None) =>
      original.origin is SourceReadOrigin(owner, same, selected) &&
      physical_equal(owner, prepared) &&
      physical_equal(same, run) &&
      selected == lookup_index &&
      client_composed_keyed_original_current(original)
    (None, Some(source)) =>
      decisions.lookup_left_acquisitions(lookup_index)
      .map(left => {
        left.any(index => {
          decisions.at(index) is Some(dependency) &&
          dependency.delivery is @strategy_view.Completed(completed, _) &&
          @strategy.captured_task_source_matches(run, completed.task, source)
        })
      })
      .unwrap_or(false)
    _ => false
  }
  guard current else { return Err(ForeignLeft) }
  finish_client_keyed_lookup_input(lookup).bind(read => {
    @strategy.complete_captured_supplied_input(run, lookup_index, read).map_err(_ => Assembly("ForeignCapturedGraph"))
  })
}

///|
pub(all) enum ClientKeyedDAGInput {
  CapturedLeft(Int32)
  CompletedLeftPrefix(Int32)
}

///|
pub fn ClientKeyedDAGInput::task(self : Self) -> Int32 {
  match self {
    CapturedLeft(task) | CompletedLeftPrefix(task) => task
  }
}

///|
/// The installed Plan supplies the one checked Join port. Only a graph
/// with a completed left computation needs the composed prefix borrow.
pub fn client_keyed_installed_dag_input(
  prepared : PreparedClientProgram,
  acquisition : ClientKeyedAcquisition,
) -> ClientKeyedDAGInput? {
  guard client_keyed_acquisition_matches_program(acquisition, prepared) else {
    return None
  }
  if client_keyed_pending_dag_input(prepared, acquisition) is Some(task) {
    guard client_keyed_direct_acquisition_coordinates(acquisition) is Some(_) else {
      return None
    }
    return Some(CapturedLeft(task))
  }
  guard client_keyed_acquisition_coordinates(acquisition)
    is Some((_, consumer, _)) &&
    @strategy_view.graph_keyed_source_plan_input(prepared.graph) is Some(slot) &&
    consumer == slot.consumer else {
    return None
  }
  Some(CompletedLeftPrefix(consumer))
}

///|
/// The checked keyed Join has one direct prefix and one declared right input.
pub fn client_keyed_pending_dag_input(
  prepared : PreparedClientProgram,
  acquisition : ClientKeyedAcquisition,
) -> Int32? {
  guard client_keyed_acquisition_matches_program(acquisition, prepared) &&
    client_keyed_acquisition_coordinates(acquisition) is Some((_, task, step)) &&
    @strategy.graph_task_selected_step(prepared.graph, task) == Some(step) &&
    @strategy.graph_captured_prefix(prepared.graph) == 1 &&
    @strategy.graph_task_prefix_end(prepared.graph, 0) == Some(1) &&
    prepared.graph.supplied_slots_count() == 1 &&
    prepared.graph.supplied_slots_at(0) is Some(slot) &&
    slot.consumer == task &&
    slot.input == 1 else {
    return None
  }
  Some(task)
}

///|
pub fn client_keyed_lookup_dag_matches(
  lookup : ClientKeyedLookupInput,
  run : @strategy.CapturedDAG,
) -> Bool {
  let prepared = match lookup.left.acquisition.program {
    KeyedPure(value) => value
    KeyedEffect(value) => client_effect_program_view(value)
  }
  physical_equal(@strategy.captured_dag_ledger(run), lookup.ledger) &&
  (
    physical_equal(@strategy.captured_dag_graph(run), prepared.graph) ||
    (
      lookup.left.composed is Some(original) &&
      original.origin is SourceEffectOrigin(_) &&
      original.host is Some(host) &&
      @strategy.captured_effect_run_matches_preparation(
        host,
        run,
        prepared.graph,
      )
    ) ||
    (
      lookup.left.composed is Some(original) &&
      original.origin is SourceReadOrigin(owner, same, _) &&
      physical_equal(owner, prepared) &&
      physical_equal(same, run) &&
      @strategy.source_inputs_dag_matches_original(
        @strategy.captured_dag_graph(run),
        prepared.graph,
      )
    )
  )
}

///|
/// Borrow the exact original JOIN inputs only after the whole key-set barrier.
/// Equal schemas, an acquisition prefix, or another Program's generated
/// sequence cannot complete this operation. Selection retains the original
/// expression contexts but does not replay WHERE or projection.
pub fn prepare_client_keyed_lookup_join_inputs(
  state : ClientKeyedLookupInput,
  generated : @execution.GeneratedSequence,
) -> Result[
  (
    @execution.GeneratedSequence,
    @execution.ProducerRead,
    @execution.SuppliedRelationRead,
  ),
  ClientKeyedRequestIssue,
] {
  let acquisition = state.left.acquisition
  if !physical_equal(
      @execution.generated_sequence_owner(generated),
      acquisition.owner,
    ) {
    return Err(Assembly("foreign_join_owner"))
  }
  let step = @acquisition.keyed_join_step(acquisition.binding.join)
  guard @execution.select_generated_sequence_step(generated, step)
    is Some(selected) &&
    @execution.producer_read_matches_operation_input(
      state.left.read,
      acquisition.owner,
      step,
      0,
    ) else {
    return Err(Assembly("foreign_join_left"))
  }
  let right = match finish_client_keyed_lookup_input(state) {
    Ok(right) => right
    Err(issue) => return Err(issue)
  }
  if !@execution.supplied_relation_read_matches_operation_input(
      right,
      acquisition.owner,
      step,
      1,
    ) {
    return Err(Assembly("foreign_join_right"))
  }
  Ok((selected, state.left.read, right))
}

///|
/// Bind the same sealed key-set to the original serialization prefix. This
/// does not transfer custody: the caller keeps the lookup and Direct capture
/// until the dependent provider has physically stopped and cleaned up.
pub fn prepare_client_keyed_serialization_inputs(
  prepared : PreparedClientProgram,
  state : ClientKeyedLookupInput,
  source : @query.CapturedInputSource,
  ledger : @resources.Ledger,
  generated : @execution.GeneratedSequence,
) -> Result[
  (@execution.ProducerRead, @execution.SuppliedRelationRead),
  ClientKeyedRequestIssue,
] {
  guard client_keyed_acquisition_matches_program(
      state.left.acquisition,
      prepared,
    ) &&
    client_keyed_left_single_source_matches(state.left, source) &&
    physical_equal(ledger, state.ledger) else {
    return Err(ForeignLeft)
  }
  prepare_client_keyed_lookup_join_inputs(state, generated).map(value => {
    (value.1, value.2)
  })
}

///|
pub fn client_keyed_lookup_input_identity(
  state : ClientKeyedLookupInput,
) -> String? {
  if state.closed ||
    state.left.lookup_issue is Some(_) ||
    state.holding is None ||
    @resources.reservation_open(state.reservation) ||
    !client_keyed_left_available(state.left) ||
    !(state.read is Some(read) &&
    @execution.supplied_relation_read_available(read)) {
    None
  } else {
    state.identity
  }
}

///|
/// Invalidate reads without reclaiming capacity before physical child cleanup.
pub fn stop_client_keyed_lookup_input(state : ClientKeyedLookupInput) -> Unit {
  state.closed = true
  state.with_response_read = None
  if state.preparation is Some(preparation) {
    cancel_client_keyed_row_request(preparation)
    state.preparation = None
  }
}

///|
/// Stop assembly only. The caller still closes every original physical RowRun
/// and keeps their failed/pending cleanup handles. No borrowed source is erased.
pub fn cleanup_client_keyed_lookup_input(
  state : ClientKeyedLookupInput,
  quantum : Int32,
) -> Result[Bool, ClientKeyedRequestIssue] {
  stop_client_keyed_lookup_input(state)
  if quantum <= 0 || state.growing || state.identifying {
    return Ok(false)
  }
  clear_keyed_lookup_identity_bodies(state)
  state.publication_identity = None
  state.planned_order = None
  state.native_read_profile = None
  state.native_static_request = None
  state.native_transport = None
  if state.copying is Some(cursor) {
    @execution.cleanup_admitted_input_row(cursor) |> ignore
    state.copying = None
  }
  state.pending_key = None
  state.pending_read = None
  state.pending_history = None
  state.pending_slot = -1
  state.selected_request = None
  state.selected_key = None
  state.selected_wire_bytes = 0
  state.selected_wire_nodes = 0
  state.selected_index = None
  state.selected_key_position = -1
  if state.input is Some(input) &&
    !@execution.reclaim_admitted_input(input, quantum) {
    if @resources.reservation_open(state.reservation) {
      match @resources.mark_cleanup_pending(state.ledger, state.reservation) {
        Ok(_) => ()
        Err(issue) => return Err(Physical(issue))
      }
    }
    return Ok(false)
  }
  if state.planned_requests is Some(requests) {
    for _ in 0..<quantum {
      if requests.is_empty() {
        break
      }
      requests.pop() |> ignore
    }
    if !requests.is_empty() {
      return Ok(false)
    }
    state.planned_requests = None
  }
  state.planned_dispatch_order = None
  state.native_batch_plan = None
  for _ in 0..<quantum {
    if state.known.is_empty() {
      break
    }
    state.known[state.known.length() - 1] = ("", None, None)
    state.known.pop() |> ignore
    state.key_order.pop() |> ignore
  }
  if !state.known.is_empty() {
    return Ok(false)
  }
  state.known = []
  state.replayed = None
  // Pop may retain the Native backing. Drop this same index container before
  // releasing the original reservation; no old keys or scalar capacity remain.
  state.key_order = []
  state.completed_responses = 0
  if state.input is Some(input) {
    state.retired_row_work = @execution.admitted_input_work(input).to_int64()
  }
  state.input = None
  state.completed = None
  state.read = None
  if state.holding is Some(holding) {
    match @resources.release_allocation(state.ledger, holding) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
    state.holding = None
  }
  if @resources.reservation_open(state.reservation) {
    match @resources.settle_reservation(state.ledger, state.reservation) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  Ok(true)
}
