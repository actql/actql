///|
pub(all) enum LocalSavedReadWindowIssue[E] {
  InvalidSavedReadTarget
  ExhaustedSavedReadWindow
  ChangedSavedReadWindow
  SavedReadPhysicalIssue(E)
}

///|
/// The first window may be smaller than the paid limit. Retry only an
/// exact geometry response, which contained no original body.
pub fn[E] read_local_sdk_saved_points(
  targets : Array[@host.ClientJournalPhysicalBodyTarget],
  initial_capacity : Int64,
  maximum_capacity : Int64,
  read : (@host.ClientJournalPhysicalBodyBatch) -> Result[
    @host.ClientJournalPhysicalBodyBatchResult[E],
    E,
  ],
) -> Result[
  Array[Result[@host.ClientJournalPhysicalRow?, E]],
  LocalSavedReadWindowIssue[E],
] {
  let first : @host.ClientJournalPhysicalBodyBatch = {
    targets,
    exact: [],
    max_response_bytes: initial_capacity,
  }
  let result = match read(first) {
    Ok(ResponseTooSmall(required)) => {
      if required <= initial_capacity || required > maximum_capacity {
        return Err(ChangedSavedReadWindow)
      }
      read({ ..first, max_response_bytes: required, })
    }
    other => other
  }
  match result {
    Ok(BodyRows(rows)) => Ok(rows)
    Ok(ResponseTooSmall(_)) => Err(ExhaustedSavedReadWindow)
    Ok(ExactRowsChanged | BodyWindowUnfunded) => Err(ChangedSavedReadWindow)
    Err(issue) => Err(SavedReadPhysicalIssue(issue))
  }
}

///|
/// Read a bounded prefix of the original publication dependencies. The
/// original transaction stays with the physical caller across all windows.
/// Insufficient capacity supplies geometry only.
pub fn[E] read_local_sdk_saved_publication_window(
  keys : Array[String],
  read : (@host.ClientJournalPhysicalBodyBatch) -> Result[
    @host.ClientJournalPhysicalBodyBatchResult[E],
    E,
  ],
) -> Result[
  Array[Result[@host.ClientJournalPhysicalRow?, E]],
  LocalSavedReadWindowIssue[E],
] {
  guard !keys.is_empty() && keys.length() <= 8 else {
    return Err(ExhaustedSavedReadWindow)
  }
  let initial_window = 65536L
  let maximum_window = 524288L
  let mut count = keys.length()
  let mut capacity = initial_window
  while count > 0 {
    let targets : Array[@host.ClientJournalPhysicalBodyTarget] = []
    for index in 0..<count {
      let key = keys[index]
      if @utf8.encode(key).length() != 71 {
        return Err(InvalidSavedReadTarget)
      }
      targets.push({
        key: { namespace_name: "publication_contract", key, },
        max_body_bytes: 262144L,
      })
    }
    match read({ targets, exact: [], max_response_bytes: capacity, }) {
      Err(issue) => return Err(SavedReadPhysicalIssue(issue))
      Ok(BodyRows(rows)) => return Ok(rows)
      Ok(ExactRowsChanged | BodyWindowUnfunded) =>
        return Err(ChangedSavedReadWindow)
      Ok(ResponseTooSmall(required)) => {
        if required <= capacity {
          return Err(ChangedSavedReadWindow)
        }
        if required > 10L * maximum_window + 24576L {
          return Err(ExhaustedSavedReadWindow)
        }
        if required <= maximum_window {
          capacity = required
        } else {
          count = count / 2
          capacity = initial_window
        }
      }
    }
  }
  Err(ExhaustedSavedReadWindow)
}

///|
priv enum LocalSavedReadPlanState {
  PlanningSavedRead(Int)
  AwaitingSavedRead
  ReadySavedRead(LocalSDKReadSource)
  RefusedSavedRead
}

///|
pub(all) enum LocalSavedReadOperation {
  ReadResult
  ObserveDeliveryAttempt
} derive(Eq)

///|
pub(all) struct LocalSavedReadRequest {
  operation : LocalSavedReadOperation
  result_name : String
  format : String
  attempt_id : String
}

///|
pub(all) enum LocalSavedReadPlanIssue {
  InactiveSavedRead
  ExhaustedSavedRead
  InvalidSavedRead
}

///|
/// The decoded original publication and its unique planning cursor belong to
/// one Read operation. Physical Hosts lend currentness after planning.
struct LocalSavedReadPlan {
  owner : @publication.PublicationCommitPreparation
  request : LocalSavedReadRequest
  mut view : @publication.PublicationCommitReadView?
  mut delivery_started : Bool
  mut delivery : LocalSDKReadDeliveryPreparation?
  mut encoding_started : Bool
  mut encoding : LocalSDKPayloadEncoding?
  mut terminal_prepared : Bool
  mut observing : Bool
  mut state : LocalSavedReadPlanState
}

///|
const SAVED_READ_ADVANCE_QUANTUM : Int = 250000

///|
pub fn local_saved_read_plan(
  owner : @publication.PublicationCommitPreparation,
  request : LocalSavedReadRequest,
) -> LocalSavedReadPlan {
  {
    owner,
    request,
    view: None,
    delivery_started: false,
    delivery: None,
    encoding_started: false,
    encoding: None,
    terminal_prepared: false,
    observing: false,
    state: PlanningSavedRead(SAVED_READ_ADVANCE_QUANTUM),
  }
}

///|
pub fn LocalSavedReadPlan::begin_delivery(self : LocalSavedReadPlan) -> Bool {
  guard self.state is ReadySavedRead(_) &&
    self.request.operation is ReadResult &&
    !self.delivery_started else {
    return false
  }
  self.delivery_started = true
  true
}

///|
pub fn LocalSavedReadPlan::request(
  self : LocalSavedReadPlan,
) -> LocalSavedReadRequest {
  self.request
}

///|
/// Keep the original Common first-delivery proposal with its Saved Read.
/// Physical validation and COMMIT still advance the proposal itself.
pub fn LocalSavedReadPlan::retain_first_delivery(
  self : LocalSavedReadPlan,
  first : LocalSDKReadDeliveryPreparation,
) -> Bool {
  guard self.state is ReadySavedRead(_) &&
    self.request.operation is ReadResult &&
    self.delivery_started &&
    self.delivery is None &&
    self.view is Some(view) &&
    physical_equal(first.view, view) &&
    first.result_name == self.request.result_name &&
    first.format == self.request.format &&
    first.attempt_key ==
    @publication.delivery_attempt_storage_key(self.request.attempt_id) else {
    return false
  }
  self.delivery = Some(first)
  true
}

///|
pub fn LocalSavedReadPlan::first_delivery(
  self : LocalSavedReadPlan,
) -> LocalSDKReadDeliveryPreparation? {
  self.delivery
}

///|
pub fn LocalSavedReadPlan::begin_encoding(self : LocalSavedReadPlan) -> Bool {
  guard self.delivery is Some(first) &&
    first.first_phase is CommittedFirstDelivery &&
    !self.encoding_started else {
    return false
  }
  self.encoding_started = true
  true
}

///|
pub fn LocalSavedReadPlan::retain_encoding(
  self : LocalSavedReadPlan,
  encoding : LocalSDKPayloadEncoding,
) -> Bool {
  guard self.delivery is Some(first) &&
    first.first_phase is CommittedFirstDelivery &&
    self.encoding_started &&
    self.encoding is None &&
    physical_equal(encoding.first, first) else {
    return false
  }
  self.encoding = Some(encoding)
  true
}

///|
pub fn LocalSavedReadPlan::encoding(
  self : LocalSavedReadPlan,
) -> LocalSDKPayloadEncoding? {
  self.encoding
}

///|
/// Mark the original encoder's terminal proposal after the preceding Read
/// returned. This records preparation, independently of any COMMIT reply.
pub fn LocalSavedReadPlan::retain_prepared_terminal(
  self : LocalSavedReadPlan,
  terminal : LocalSDKDeliveryTerminal,
) -> Bool {
  guard !self.terminal_prepared &&
    self.encoding is Some(encoding) &&
    encoding.terminal is Some(original) &&
    physical_equal(terminal, original) else {
    return false
  }
  self.terminal_prepared = true
  true
}

///|
pub fn LocalSavedReadPlan::terminal(
  self : LocalSavedReadPlan,
) -> LocalSDKDeliveryTerminal? {
  if self.terminal_prepared {
    self.encoding.bind(encoding => encoding.terminal)
  } else {
    None
  }
}

///|
pub fn LocalSavedReadPlan::release_delivery(self : LocalSavedReadPlan) -> Unit {
  if self.encoding is Some(encoding) {
    encoding.cancel_frames()
    self.encoding = None
  }
  self.delivery = None
}

///|
pub fn LocalSavedReadPlan::advance(
  self : LocalSavedReadPlan,
) -> Result[Bool, LocalSavedReadPlanIssue] {
  guard self.state is PlanningSavedRead(remaining) else {
    return Err(InactiveSavedRead)
  }
  self.state = RefusedSavedRead
  match
    self.owner.advance_stored_read(
      self.view,
      remaining,
      SAVED_READ_ADVANCE_QUANTUM,
    ) {
    @publication.StoredReadPending(view, left) => {
      self.view = view
      self.observing = view is Some(_)
      self.state = PlanningSavedRead(left)
      Ok(false)
    }
    @publication.StoredReadAwaitingCurrent(view) => {
      self.view = Some(view)
      self.observing = true
      self.state = AwaitingSavedRead
      Ok(true)
    }
    @publication.StoredReadRefused(view, observing, exhausted) => {
      self.view = view
      self.observing = observing
      Err(if exhausted { ExhaustedSavedRead } else { InvalidSavedRead })
    }
  }
}

///|
pub fn LocalSavedReadPlan::awaits_current(self : LocalSavedReadPlan) -> Bool {
  self.state is AwaitingSavedRead
}

///|
pub fn LocalSavedReadPlan::is_ready(self : LocalSavedReadPlan) -> Bool {
  self.state is ReadySavedRead(_)
}

///|
pub fn LocalSavedReadPlan::source(
  self : LocalSavedReadPlan,
) -> LocalSDKReadSource? {
  if self.state is ReadySavedRead(source) {
    Some(source)
  } else {
    None
  }
}

///|
pub fn LocalSavedReadPlan::context(
  self : LocalSavedReadPlan,
) -> (
  @publication.PublicationCommitPreparation,
  @publication.PublicationCommitReadView,
)? {
  self.view.map(view => (self.owner, view))
}

///|
pub fn LocalSavedReadPlan::publication_request(
  self : LocalSavedReadPlan,
) -> (@publication.PublicationContract, String)? {
  guard self.view is Some(view) &&
    self.owner.view_contract(view, 5) is Ok(request) &&
    self.owner.view_contract(view, 7) is Ok(index) &&
    @publication.project_public_index_read(index) is Ok(index_read) else {
    return None
  }
  Some((request, index_read.publication_request_cid))
}

///|
/// Reserve the accepted-policy construction on the original Read's ledger.
/// A refused late currentness check leaves the exact reservation registered
/// with the caller for its existing unwind.
pub fn[E] prepare_local_saved_read_source_with_budget(
  root : @resources.Ledger,
  held_policy : Ref[@resources.CapacityReservation?],
  selection : @publication.LocalSDKResultReadSelection,
  current : () -> Result[Unit, E],
  prepare : (((@host.ClientTaskPolicyConstructionStage) -> Bool)?) -> Result[
    LocalSDKReadSource,
    LocalSDKReadOriginalsIssue,
  ],
  capacity_issue~ : E,
  inactive_issue~ : E,
  invalid_issue~ : E,
) -> Result[(LocalSDKReadSource, Int64), E] {
  if !@publication.local_sdk_result_read_selection_uses_accepted_run_policy(
      selection,
    ) {
    return prepare(None).map(source => (source, 0L)).map_err(_ => invalid_issue)
  }
  guard held_policy.val is None else { return Err(inactive_issue) }
  guard @host.client_task_policy_construction_capacity(@host.Collection)
    is Some((control_retained, control_scratch)) &&
    @execution.checked_preparation_add_product(
      control_retained, control_scratch, 1L,
    )
    is Some(control_total) else {
    return Err(capacity_issue)
  }
  guard @resources.reserve_capacity(root, control_retained, control_total)
    is Ok(capacity) else {
    return Err(capacity_issue)
  }
  held_policy.val = Some(capacity)
  let mut held = control_retained
  let mut high = control_total
  let first_issue : Ref[E?] = Ref(None)
  let fund = stage => {
    guard first_issue.val is None else { return false }
    guard held_policy.val is Some(original) &&
      physical_equal(original, capacity) &&
      @host.client_task_policy_construction_capacity(stage)
      is Some((next_held, scratch)) &&
      @execution.checked_preparation_add_product(held, next_held, 1L)
      is Some(total) &&
      @execution.checked_preparation_add_product(total, scratch, 1L)
      is Some(peak) else {
      first_issue.val = Some(capacity_issue)
      return false
    }
    let peak = Int64::max(high, peak)
    if @resources.grow_capacity_reservation(root, capacity, total, peak)
      is Err(_) {
      first_issue.val = Some(capacity_issue)
      return false
    }
    held = total
    high = peak
    match current() {
      Ok(_) => true
      Err(issue) => {
        first_issue.val = Some(issue)
        false
      }
    }
  }
  match prepare(Some(fund)) {
    Ok(source) => Ok((source, held))
    Err(_) => Err(first_issue.val.unwrap_or(invalid_issue))
  }
}

///|
pub(all) enum LocalSavedReadRouteIssue {
  InvalidReadRouteChain
  ChangedReadRoute
  ExhaustedReadRoute
}

///|
/// Resolve the admitted payload route and deadline for the same current source.
/// The observed Store distinguishes a foreign source from a malformed chain.
pub fn LocalSavedReadPlan::original_payload_route(
  self : LocalSavedReadPlan,
  source : LocalSDKReadSource,
  account : @authorization.AdmittedAccountConfiguration,
  finite : @host.ClientLocalRunPolicyOriginal,
  result_name : String,
  store_authority_cid : String,
) -> Result[(Int, Int, Int64), LocalSavedReadRouteIssue] {
  guard self.view is Some(view) &&
    self.owner.observed_result_read_materials(view, result_name, 16)
    is Ok(materials) else {
    return Err(InvalidReadRouteChain)
  }
  if materials.read.store_authority_cid != store_authority_cid {
    return Err(ChangedReadRoute)
  }
  let mut has_binding = false
  for ordinal in 0..<16 {
    match self.owner.view_binding(view, ordinal) {
      Ok(value) if @publication.publication_contract_identity(value) ==
        materials.read.durable_result_binding_cid => {
        has_binding = true
        break
      }
      Ok(_) => ()
      Err(_) => break
    }
  }
  guard has_binding else { return Err(InvalidReadRouteChain) }
  guard local_sdk_saved_result_coordinates(
      source,
      account,
      self.owner,
      view,
      result_name,
    )
    is Ok((result_ordinal, binding_ordinal)) else {
    return Err(ChangedReadRoute)
  }
  guard result_ordinal >= 0 &&
    result_ordinal <= 7 &&
    binding_ordinal >= 0 &&
    binding_ordinal <= 7 &&
    @values.timestamp_epoch_milliseconds(
      @host.client_local_run_policy_original_read_expires_at(finite),
    )
    is Some(expires_at) else {
    return Err(ExhaustedReadRoute)
  }
  Ok((result_ordinal, binding_ordinal, expires_at))
}

///|
pub fn[E] LocalSavedReadPlan::confirm_current(
  self : LocalSavedReadPlan,
  check : () -> Result[LocalSDKReadSource, E],
  inactive : E,
) -> Result[Unit, E] {
  guard self.state is AwaitingSavedRead else { return Err(inactive) }
  self.state = RefusedSavedRead
  check().map(source => self.state = ReadySavedRead(source))
}

///|
pub fn LocalSavedReadPlan::refuse_awaiting(self : LocalSavedReadPlan) -> Unit {
  if self.state is AwaitingSavedRead {
    self.state = RefusedSavedRead
  }
}

///|
pub fn LocalSavedReadPlan::close(self : LocalSavedReadPlan) -> Bool {
  guard self.delivery is None && self.encoding is None else { return false }
  self.owner.cancel()
  if self.view is Some(view) {
    if self.observing {
      if self.owner.release_observed_commit(view) is Err(_) {
        return false
      }
      self.observing = false
    }
    if self.owner.release_view(view) is Err(_) {
      return false
    }
    self.view = None
  }
  self.state = RefusedSavedRead
  true
}
