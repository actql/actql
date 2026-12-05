///|
pub(all) enum LocalSavedReadWindowIssue[E] {
  InvalidSavedReadTarget
  ExhaustedSavedReadWindow
  ChangedSavedReadWindow
  SavedReadPhysicalIssue(E)
}

///|
pub(all) struct LocalSavedPayloadPort[Issue] {
  receive : async (async (Bytes) -> Result[Unit, Issue]) -> Result[Unit, Issue]
  grow : (Int32) -> Result[Unit, Issue]
  fund_rows : (FixedArray[String]) -> Result[Unit, Issue]
  check_cancellation : () -> Result[Unit, Issue]
  write : async (Bytes, Int64) -> Result[Unit, Issue]
  acknowledged : (Int64) -> Result[Unit, Issue]
}

///|
/// Drive the original reader with at most one output in flight. EOF is
/// offered only after the physical reader has returned successfully.
pub async fn[Issue] drive_local_saved_payload(
  encoding : LocalSDKPayloadEncoding,
  port : LocalSavedPayloadPort[Issue],
  encoding_issue : (LocalSDKPayloadEncodingIssue) -> Issue,
) -> Result[Int64, Issue] {
  let confirmed = Ref(0L)
  let offer = async fn(input : Bytes, eof : Bool) -> Result[Unit, Issue] {
    if (port.check_cancellation)() is Err(issue) {
      return Err(issue)
    }
    if (port.grow)(input.length()) is Err(issue) {
      return Err(issue)
    }
    let staged = match encoding.stage_chunk(input, eof) {
      Ok(value) => value
      Err(issue) => return Err(encoding_issue(issue))
    }
    if (port.fund_rows)(FixedArray::from_array(staged.rows()[:])) is Err(issue) {
      return Err(issue)
    }
    let bytes = match staged.encode() {
      Ok(value) => value
      Err(issue) => return Err(encoding_issue(issue))
    }
    if bytes.is_empty() {
      return encoding
        .observe_empty_output()
        .map(_ => ())
        .map_err(encoding_issue)
    }
    if (port.write)(bytes, confirmed.val) is Err(issue) {
      return Err(issue)
    }
    match encoding.confirm_chunk() {
      Ok(total) => {
        confirmed.val = total
        (port.acknowledged)(total)
      }
      Err(Sink(DeliverySinkHashFailure) as issue) => {
        // The byte count is already retained, even though the hash failed.
        ignore((port.acknowledged)(encoding.sink.confirmed_bytes()))
        Err(encoding_issue(issue))
      }
      Err(issue) => Err(encoding_issue(issue))
    }
  }
  if encoding.prepare_input() is Err(issue) {
    return Err(encoding_issue(issue))
  }
  if (port.receive)(chunk => {
      if offer(chunk, false) is Err(issue) {
        return Err(issue)
      }
      encoding.prepare_input().map_err(encoding_issue)
    })
    is Err(issue) {
    return Err(issue)
  }
  offer(b"", true).map(_ => confirmed.val)
}

///|
/// The first window may be smaller than the paid limit. Retry only an
/// exact geometry response, which contained no original body.
pub fn[E] read_local_sdk_saved_points(
  targets : FixedArray[@host.ClientJournalPhysicalBodyTarget],
  initial_capacity : Int64,
  maximum_capacity : Int64,
  read : (@host.ClientJournalPhysicalBodyBatch) -> Result[
    @host.ClientJournalPhysicalBodyBatchResult[E],
    E,
  ],
) -> Result[
  FixedArray[Result[@host.ClientJournalPhysicalRow?, E]],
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
  FixedArray[Result[@host.ClientJournalPhysicalRow?, E]],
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
    for index in 0..<count {
      if @utf8.encode(keys[index]).length() != 71 {
        return Err(InvalidSavedReadTarget)
      }
    }
    let targets : FixedArray[@host.ClientJournalPhysicalBodyTarget] = FixedArray::makei(
      count,
      index => {
        key: { namespace_name: "publication_contract", key: keys[index], },
        max_body_bytes: 262144L,
      },
    )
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
/// Select the complete bounded SDK body window before any physical copy.
/// Request positions have three u32 extents; the shared physical port owns
/// response geometry. The adapter still funds its own transport buffers.
pub fn local_sdk_ordered_body_window(
  coordinates : Array[(String, String, Int32)],
) -> (FixedArray[@host.ClientJournalPhysicalBodyTarget], Int32, Int32)? {
  let mut request_bytes = 0
  let mut key_bytes = 0L
  let mut body_bytes = 0L
  for (namespace_name, key, extent) in coordinates {
    guard extent >= 0 && extent <= 524288 else { return None }
    let table_size = @utf8.encode(namespace_name).length()
    let key_size = @utf8.encode(key).length()
    let request_extent = 12L + table_size.to_int64() + key_size.to_int64()
    guard request_extent <= (8192 - request_bytes).to_int64() else {
      return None
    }
    request_bytes += request_extent.to_int()
    key_bytes += key_size.to_int64()
    body_bytes += extent.to_int64()
  }
  guard @host.client_journal_physical_body_response_extent(
      coordinates.length(),
      key_bytes,
      body_bytes,
    )
    is Some(response_bytes) &&
    response_bytes <= 524288L else {
    return None
  }
  let targets : FixedArray[@host.ClientJournalPhysicalBodyTarget] = FixedArray::makei(
    coordinates.length(),
    index => {
      let (namespace_name, key, extent) = coordinates[index]
      { key: { namespace_name, key, }, max_body_bytes: extent.to_int64(), }
    },
  )
  Some((targets, request_bytes, response_bytes.to_int()))
}

///|
/// Lend one ordered physical window within the caller's synchronous operation.
/// No body is acquired until its first intended key is requested. Keep the
/// first load outcome even after a refusal. The leading namespace, when
/// selected, has its own physical reader and does not advance the body cursor.
pub fn[E] local_sdk_ordered_body_reader(
  targets : FixedArray[@host.ClientJournalPhysicalBodyTarget],
  load : () -> Result[FixedArray[Result[@host.ClientJournalPhysicalRow?, E]], E],
  unavailable : E,
  leading~ : (String, (String) -> Result[@host.ClientJournalPhysicalRow?, E])? = None,
) -> (String, String) -> Result[@host.ClientJournalPhysicalRow?, E] {
  let mut window = None
  let mut ordinal = 0
  (namespace_name, key) => {
    if window is None && leading is Some((name, read)) && name == namespace_name {
      return read(key)
    }
    guard ordinal < targets.length() &&
      targets[ordinal].key.namespace_name == namespace_name &&
      targets[ordinal].key.key == key else {
      return Err(unavailable)
    }
    let observed = match window {
      Some(observed) => observed
      None => {
        let observed = load()
        window = Some(observed)
        observed
      }
    }
    match observed {
      Err(issue) => Err(issue)
      Ok(rows) => {
        guard ordinal < rows.length() else { return Err(unavailable) }
        let row = rows[ordinal]
        ordinal += 1
        row
      }
    }
  }
}

///|
priv enum LocalSavedReadPlanState {
  PlanningSavedRead(Int32)
  AwaitingSavedRead
  ReadySavedRead(LocalSDKReadSource)
  RefusedSavedRead
}

///|
#derive(Eq)
pub(all) enum LocalSavedReadOperation {
  ReadResult
  ObserveDeliveryAttempt
}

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
  mut delivery : LocalSDKDeliveryPayloadProgress?
  mut observing : Bool
  mut state : LocalSavedReadPlanState
}

///|
const SAVED_READ_ADVANCE_QUANTUM : Int32 = 250000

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
  self.delivery = Some(sdk_delivery_payload_progress(first))
  true
}

///|
pub fn LocalSavedReadPlan::first_delivery(
  self : LocalSavedReadPlan,
) -> LocalSDKReadDeliveryPreparation? {
  self.delivery.map(progress => progress.first)
}

///|
pub fn LocalSavedReadPlan::begin_encoding(self : LocalSavedReadPlan) -> Bool {
  self.delivery.map(progress => progress.begin_payload()).unwrap_or(false)
}

///|
pub fn LocalSavedReadPlan::retain_encoding(
  self : LocalSavedReadPlan,
  encoding : LocalSDKPayloadEncoding,
) -> Bool {
  self.delivery
  .map(progress => progress.retain_payload(encoding))
  .unwrap_or(false)
}

///|
pub fn LocalSavedReadPlan::encoding(
  self : LocalSavedReadPlan,
) -> LocalSDKPayloadEncoding? {
  self.delivery.bind(progress => progress.payload_encoding())
}

///|
/// Mark the original encoder's terminal proposal after the preceding Read
/// returned. This records preparation, independently of any COMMIT reply.
pub fn LocalSavedReadPlan::retain_prepared_terminal(
  self : LocalSavedReadPlan,
  terminal : LocalSDKDeliveryTerminal,
) -> Bool {
  guard self.encoding() is Some(_) else { return false }
  self.delivery
  .map(progress => progress.retain_payload_terminal(terminal))
  .unwrap_or(false)
}

///|
pub fn LocalSavedReadPlan::terminal(
  self : LocalSavedReadPlan,
) -> LocalSDKDeliveryTerminal? {
  self.delivery.bind(progress => progress.payload_terminal())
}

///|
pub fn LocalSavedReadPlan::release_delivery(self : LocalSavedReadPlan) -> Unit {
  if self.delivery is Some(progress) {
    progress.release_payload()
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
) -> Result[(Int32, Int32, Int64), LocalSavedReadRouteIssue] {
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
  guard self.delivery is None else { return false }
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
