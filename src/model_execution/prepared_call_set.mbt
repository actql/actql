///|
/// A live view of the entire finite inventory after all no-I/O preparation.
/// It is issued once by this execution and becomes unusable at reclamation.
/// Retaining bytes with equal CIDs cannot manufacture the physical owner.
pub struct ModelPreparedCallSet {
  owner : ModelExecution
  mut scope : @publication.BoundModelInvocationScope?
  priv mut send_admission : ModelInvocationSendAdmission
  // One installed original admission, not a new Ledger or per-Run pool.
  mut io_access : @resources.ModelIoAccess?
}

///|
priv enum ModelInvocationSendAdmission {
  BeforeFirstEntry
  FirstEntryAdmitted(@publication_host.ClientInferDispatchAdmission)
  InvocationAdmitted(@publication_host.ClientInferDispatchAdmission)
}

///|
/// Issued only by the physical owner during entry preparation, then retained
/// across an admitted persistence wait. Historical attempt evidence remains
/// readable separately and cannot recreate this token or grant a new send.
pub struct ModelCallEntry {
  prepared : ModelPreparedCallSet
  progress : ModelSlotProgress
  slot : Int32
  trace : ModelAttemptTrace
  admission : @publication_host.ClientInferDispatchAdmission
  mut acknowledgement : ModelCallEntryAcknowledgement?
  mut persistence : ModelCallEntryPersistence?
  mut gate_issued : Bool
  mut send_started : Bool
}

///|
pub fn prepared_model_call_set(
  execution : ModelExecution,
) -> ModelPreparedCallSet? {
  let state = execution.state
  if state.reclaimed ||
    state.stop_requested ||
    !state.durable_calls ||
    !(state.progress.phase is DispatchSlot) ||
    state.call_scope is None ||
    state.requests.length() != @relation.prepared_infer_rows_count(state.rows) ||
    (
      state.physical_preflight is Some(_) &&
      state.physical_next_slot != state.requests.length()
    ) {
    return None
  }
  if state.prepared_call_set is Some(value) {
    return Some(value)
  }
  if check_model_original_resources_mutable(state) is Err(_) {
    return None
  }
  let prepared = {
    owner: execution,
    scope: None,
    send_admission: BeforeFirstEntry,
    io_access: None,
  }
  state.prepared_call_set = Some(prepared)
  Some(prepared)
}

///|
fn prepared_model_current(value : ModelPreparedCallSet) -> Bool {
  !value.owner.state.stop_requested && prepared_model_original(value)
}

///|
fn prepared_model_original(value : ModelPreparedCallSet) -> Bool {
  let state = value.owner.state
  !state.reclaimed &&
  state.prepared_call_set is Some(original) &&
  physical_equal(original, value) &&
  state.call_scope is Some(scope) &&
  @publication_host.client_infer_call_scope_matches_rows(
    scope,
    state.rows,
    state.fixed_request_cid,
  )
}

///|
/// Whether this original invocation has started using its send authority.
/// Native uses this only to omit the Account observation from plain Core
/// steps. It must still read the original Run for cancellation and custody.
pub fn prepared_model_send_authorized(value : ModelPreparedCallSet) -> Bool {
  prepared_model_current(value) && value.send_admission is InvocationAdmitted(_)
}

///|
pub fn prepared_model_call_count(value : ModelPreparedCallSet) -> Int32? {
  if prepared_model_current(value) {
    Some(value.owner.state.requests.length())
  } else {
    None
  }
}

///|
pub fn prepared_model_call_at(
  value : ModelPreparedCallSet,
  slot : Int32,
) -> @publication.RunEvidenceValue? {
  if !prepared_model_current(value) {
    return None
  }
  match value.owner.state.requests.get(slot) {
    Some(request) => request.call
    None => None
  }
}

///|
/// The original typed request, not a send capability or a reconstructed row.
pub fn prepared_model_request(
  value : ModelPreparedCallSet,
  slot : Int32,
) -> ModelRequest? {
  if !prepared_model_current(value) {
    return None
  }
  value.owner.state.requests.get(slot).map(item => item.request)
}

///|
/// A portable HTTP Client is required only after Core has entered the
/// selected physical response phase. Entry persistence and other provider
/// waits retain their separate ownership and must not select this port.
pub fn prepared_model_awaits_portable_http(
  value : ModelPreparedCallSet,
) -> Bool {
  let state = value.owner.state
  prepared_model_current(value) &&
  state.progress.phase is AwaitPhysicalResponse &&
  !(state.progress.call is Some(call) && call.settlement_acknowledged) &&
  state.physical_plans.get(state.progress.slot) is Some(plan) &&
  plan.invocation
  is (AsynchronousHttpChat(_, _) | AsynchronousMeasuredHttpChat(_, _))
}

///|
/// Retained provider-port originals after no-I/O preparation. Callers must
/// reserve copy custody and authorize capture before saving these strings.
pub fn prepared_model_physical_request(
  value : ModelPreparedCallSet,
  slot : Int32,
) -> (ModelRequest, ModelPhysicalRequestEvidence)? {
  guard prepared_model_request(value, slot) is Some(request) &&
    value.owner.state.physical_plans.get(slot) is Some(plan) &&
    physical_equal(request, plan.request) &&
    plan.evidence is Some(evidence) else {
    return None
  }
  Some((request, evidence))
}

///|
pub fn prepared_model_input_artifact(
  value : ModelPreparedCallSet,
) -> @publication.RunEvidenceValue? {
  if !prepared_model_current(value) {
    return None
  }
  value.owner.state.call_scope.map(
    @publication_host.client_infer_call_scope_artifact,
  )
}

///|
pub fn prepared_model_input(
  value : ModelPreparedCallSet,
) -> @relation.CompletedOutput? {
  if !prepared_model_current(value) {
    return None
  }
  match value.owner.state.call_scope {
    Some(scope) => @publication_host.client_infer_call_scope_input(scope)
    None => None
  }
}

///|
pub fn prepared_model_identities(
  value : ModelPreparedCallSet,
) -> (String, String, String)? {
  if !prepared_model_current(value) {
    return None
  }
  let state = value.owner.state
  Some(
    (
      @environment.model_task_connector(state.task),
      @environment.model_task_identity(state.task).2,
      state.fixed_request_cid,
    ),
  )
}

///|
/// Binding a declared scope also compares every actual prepared call. This
/// is the execution completeness proof missing from schema/CID admission.
pub fn bind_prepared_model_scope(
  value : ModelPreparedCallSet,
  scope : @publication.BoundModelInvocationScope,
) -> Result[Unit, ModelExecutionIssue] {
  if check_model_original_resources_mutable(value.owner.state) is Err(issue) {
    return Err(issue)
  }
  guard prepared_model_current(value) &&
    prepared_model_input_artifact(value) is Some(input) else {
    return Err(RequestIdentity)
  }
  if !(value.send_admission is BeforeFirstEntry) {
    return Err(RequestIdentity)
  }
  if value.owner.state.source is Provider(provider) &&
    provider.invocation is OriginalMock(original) &&
    !original_mock_scope_matches(original, scope) {
    return Err(RequestIdentity)
  }
  let slots = @publication.model_invocation_scope_slots(scope)
  if @publication.model_invocation_scope_input_cid(scope) !=
    @publication.run_evidence_value_identity(input) ||
    slots.length() != value.owner.state.requests.length() {
    return Err(RequestIdentity)
  }
  // Check the original provider selection before an Entry can be issued.
  let provider_cid = @publication.model_invocation_scope_provider_cid(scope)
  for index in 0..<slots.length() {
    if value.owner.state.physical_plans.get(index) is Some(plan) {
      let provider_matches = match plan.invocation {
        AsynchronousHttpChat(original, _)
        | AsynchronousMeasuredHttpChat(original, _) =>
          provider_cid ==
          @publication.run_evidence_value_identity(
            original.provider.capability.binding,
          )
        AsynchronousSavedStructured(capability, _, _) =>
          provider_cid ==
          @publication.run_evidence_value_identity(capability.binding)
        _ => true
      }
      if !provider_matches {
        return Err(RequestIdentity)
      }
    }
    guard prepared_model_call_at(value, index) is Some(call) &&
      @publication.run_evidence_value_identity(call) == slots[index] else {
      return Err(RequestIdentity)
    }
  }
  if value.scope is Some(original) &&
    @publication.model_invocation_scope_cid(original) !=
    @publication.model_invocation_scope_cid(scope) {
    return Err(RequestIdentity)
  }
  let state = value.owner.state
  if state.invocation_scope_capacity is Some(funded) && funded.execution > 0L {
    match
      @resources.shrink_capacity_reservation(
        state.ledger,
        funded.capacity,
        funded.retained,
        0L,
      ) {
      Err(issue) => return Err(Ledger(issue))
      Ok(_) => funded.execution = 0L
    }
  }
  value.scope = Some(scope)
  Ok(())
}

///|
pub fn bind_prepared_model_dispatch(
  value : ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
  enter : (ModelCallEntry) -> Bool,
) -> Result[Unit, ModelExecutionIssue] {
  if check_prepared_model_dispatch(value, admission) is Err(issue) {
    return Err(issue)
  }
  let state = value.owner.state
  state.dispatch_admission = Some(admission)
  state.enter_call = Some(enter)
  state.enter_persistence = None
  Ok(())
}

///|
/// Private-port connection, not installation of a funded Host capability.
/// The original owner retains one entry across Pending until a typed result.
pub fn bind_prepared_model_entry_persistence(
  value : ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
  begin : (ModelCallEntry) -> ModelCallEntryPersistence?,
) -> Result[Unit, ModelExecutionIssue] {
  if check_prepared_model_dispatch(value, admission) is Err(issue) {
    return Err(issue)
  }
  let state = value.owner.state
  state.dispatch_admission = Some(admission)
  state.enter_call = None
  state.enter_persistence = Some(begin)
  Ok(())
}

///|
fn check_prepared_model_dispatch(
  value : ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
) -> Result[Unit, ModelExecutionIssue] {
  let state = value.owner.state
  if check_model_original_resources_mutable(state) is Err(issue) {
    return Err(issue)
  }
  guard prepared_model_current(value) &&
    state.progress.phase is DispatchSlot &&
    value.send_admission is BeforeFirstEntry &&
    state.progress.entry is None &&
    state.progress.settlement is None &&
    value.scope is Some(scope) &&
    state.call_scope is Some(call_scope) &&
    @publication_host.client_infer_dispatch_matches_scope(admission, call_scope) &&
    @publication_host.client_infer_dispatch_subject(admission) ==
    @publication.model_invocation_scope_cid(scope) else {
    return Err(RequestIdentity)
  }
  for (_, plan) in state.physical_plans {
    if plan.invocation is AsynchronousHttpChat(_, None) {
      return Err(CallEntryRefused)
    }
  }
  Ok(())
}

///|
/// Fail closed outside the actual stack frame immediately before invoke.
/// The journal calls this before it commits EnteredUnknown, at its own time.
pub fn model_call_entry_current(
  entry : ModelCallEntry,
  prepared : ModelPreparedCallSet,
) -> Bool {
  let state = prepared.owner.state
  physical_equal(entry.prepared, prepared) &&
  prepared_model_current(prepared) &&
  !(state.progress.phase is FailAfterSettlement) &&
  model_slot_progress_owned(state, entry.progress) &&
  entry.progress.phase is DispatchSlot &&
  entry.progress.slot == entry.slot &&
  entry.progress.entry is Some(current) &&
  physical_equal(current, entry) &&
  state.dispatch_admission is Some(admission) &&
  physical_equal(admission, entry.admission)
}

///|
pub fn model_call_entry_originals(
  entry : ModelCallEntry,
) -> (Int32, String, String, String)? {
  if !model_call_entry_current(entry, entry.prepared) {
    return None
  }
  Some(
    (
      entry.slot,
      @publication.run_evidence_value_json(entry.trace.call),
      @publication.run_evidence_value_json(entry.trace.attempt),
      @publication.run_evidence_value_json(entry.trace.authority),
    ),
  )
}

///|
pub fn prepared_model_matches(
  value : ModelPreparedCallSet,
  execution : ModelExecution,
) -> Bool {
  physical_equal(value.owner, execution) && prepared_model_current(value)
}

///|
pub fn prepared_model_scope(
  value : ModelPreparedCallSet,
) -> @publication.BoundModelInvocationScope? {
  if prepared_model_current(value) {
    value.scope
  } else {
    None
  }
}

///|
/// One adopted call remains pinned at this explicit custody boundary. It is
/// not evidence that the entire INFER occurrence or its Result completed.
pub struct ModelCallSettlement {
  owner : ModelExecution
  progress : ModelSlotProgress
  slot : Int32
}

///|
pub fn model_call_settlement(
  execution : ModelExecution,
) -> ModelCallSettlement? {
  let state = execution.state
  guard !state.reclaimed &&
    state.progress.settlement is Some(slot) &&
    slot < state.progress.slot &&
    model_outcome_at(state, slot) is Some(_) else {
    return None
  }
  Some({ owner: execution, progress: state.progress, slot, })
}

///|
pub fn model_call_settlement_slot(value : ModelCallSettlement) -> Int32? {
  let state = value.owner.state
  if model_slot_progress_owned(state, value.progress) &&
    value.progress.settlement == Some(value.slot) &&
    value.slot < value.progress.slot {
    Some(value.slot)
  } else {
    None
  }
}

///|
/// Borrow the already accepted response and its fixed call even if a stop
/// closed dispatch. Only the exact pending settlement can use this path.
pub fn pending_model_call_settlement_original(
  prepared : ModelPreparedCallSet,
  settlement : ModelCallSettlement,
) -> (
  @publication.BoundModelInvocationScope,
  Int32,
  Int32,
  @publication.RunEvidenceValue,
)? {
  let state = prepared.owner.state
  guard physical_equal(settlement.owner, prepared.owner) &&
    prepared_model_original(prepared) &&
    model_call_settlement_slot(settlement) is Some(slot) &&
    prepared.scope is Some(scope) &&
    state.requests.get(slot) is Some({ call: Some(call), .. }) else {
    return None
  }
  Some((scope, slot, state.requests.length(), call))
}

///|
/// The installed custody adapter acknowledges only after exact Store originals
/// and the existing journal observation agree. This cannot start a send by itself.
pub fn acknowledge_model_call_settlement(value : ModelCallSettlement) -> Bool {
  let owner = value.owner
  guard !owner.advancing else { return false }
  // Resource currentness can reenter the owner. Keep the same settlement
  // exclusive until its acknowledgement and possible shrink both finish.
  owner.advancing = true
  defer {
    owner.advancing = false
  }
  if check_model_original_resources_mutable(owner.state) is Err(_) {
    return false
  }
  if model_call_settlement_slot(value) is None {
    return false
  }
  if value.progress.call is Some(call) {
    guard call.entry is Some(entry) && entry.slot == value.slot else {
      return false
    }
    // Physical cleanup callbacks run on a later advance. That return owns
    // the proof shrink for this original call.
    call.settlement_acknowledged = true
  } else if !retain_settled_model_attempt_proof(owner.state, value.slot) {
    // A synchronous response has already returned to its owner. Its exact
    // settlement can return construction backing without another I/O step.
    return false
  }
  value.progress.settlement = None
  true
}

///|
fn ModelCallSettlement::owns_refused_overrun(
  self : Self,
  state : ModelState,
  call : ModelPhysicalCall,
) -> Bool {
  physical_equal(self.owner.state, state) &&
  physical_equal(self.progress, state.progress) &&
  self.progress.phase is FailAfterSettlement &&
  self.progress.call is Some(original) &&
  physical_equal(call, original) &&
  call.io_observation is Some(_) &&
  !call.settlement_acknowledged &&
  model_outcome_at(state, self.slot)
  is Some(NoResponseFailure(TokenBudgetExceeded)) &&
  model_call_settlement_failure_raw(self) is Some(_)
}

///|
/// Consume a definitively refused overrun only for retirement. The original
/// transport receives cleanup(false), never a settlement acknowledgement.
/// FailAfterSettlement remains the only next step and cannot issue a call.
pub fn retire_refused_model_overrun(value : ModelCallSettlement) -> Bool {
  let state = value.owner.state
  guard check_model_original_resources_mutable(state) is Ok(_) &&
    value.progress.call is Some(call) &&
    value.owns_refused_overrun(state, call) &&
    cleanup_model_physical_call(state, refused=Some(RefusedOverrun(value))) else {
    return false
  }
  value.progress.settlement = None
  true
}

///|
priv enum RefusedModelPhysicalOutcome {
  RefusedOverrun(ModelCallSettlement)
  RefusedEvidence(ModelCallSettlement)
  RefusedRawCapture(ModelRawCaptureSave)
}

///|
fn ModelCallSettlement::owns_refused_evidence(
  self : Self,
  state : ModelState,
  call : ModelPhysicalCall,
) -> Bool {
  state.stop_requested &&
  physical_equal(self.owner.state, state) &&
  physical_equal(self.progress, state.progress) &&
  model_call_settlement_slot(self) is Some(slot) &&
  call.entry is Some(entry) &&
  entry.slot == slot &&
  self.progress.call is Some(original) &&
  physical_equal(original, call) &&
  call.io_observation is Some(_) &&
  !call.settlement_acknowledged
}

///|
/// Return the stopped Call after the original evidence owner confirms its
/// refusal. The unchanged physical cleanup receives false for settlement ACK.
pub fn retire_refused_model_evidence_settlement(
  value : ModelCallSettlement,
) -> Bool {
  let state = value.owner.state
  guard check_model_original_resources_mutable(state) is Ok(_) &&
    value.progress.call is Some(call) &&
    value.owns_refused_evidence(state, call) &&
    cleanup_model_physical_call(state, refused=Some(RefusedEvidence(value))) else {
    return false
  }
  value.progress.settlement = None
  true
}

///|
fn ModelRawCaptureSave::owns_refused_raw_capture(
  self : Self,
  state : ModelState,
  call : ModelPhysicalCall,
) -> Bool {
  guard state.stop_requested &&
    self.saved is None &&
    self.belongs_to_call(call) &&
    call.entry is Some(entry) &&
    physical_equal(entry.prepared.owner.state, state) &&
    model_raw_capture_call_owned(call) &&
    !call.settlement_acknowledged else {
    return false
  }
  let (_, eof, _) = @publication.model_raw_response_transport_facts(
    self.response,
  )
  eof
}

///|
/// The trusted Store caller invokes this only after the original Raw write
/// has definitively refused. Return the actual Call without acknowledging
/// persistence, and stop its existing owner without entering another slot.
pub fn retire_refused_model_raw_capture(value : ModelRawCaptureSave) -> Bool {
  let call = value.call
  guard call.entry is Some(entry) else { return false }
  let owner = entry.prepared.owner
  let state = owner.state
  guard check_model_original_resources_mutable(state) is Ok(_) &&
    state.progress.call is Some(original) &&
    physical_equal(original, call) &&
    value.owns_refused_raw_capture(state, call) &&
    cleanup_model_physical_call(state, refused=Some(RefusedRawCapture(value))) else {
    return false
  }
  @bounded.request_cancel(owner.control) |> ignore
  true
}

///|
priv struct ModelInvocationScopeCapacity {
  capacity : @resources.CapacityReservation
  retained : Int64
  mut execution : Int64
}

///|
/// Fund construction on this exact pre-Entry owner. The retained Scope and
/// its scratch use the original Ledger, alongside its existing proof holds.
pub fn fund_prepared_model_invocation_scope(
  prepared : ModelPreparedCallSet,
  retained : Int64,
  working : Int64,
) -> Result[Unit, ModelExecutionIssue] {
  guard prepared_model_current(prepared) &&
    prepared.scope is None &&
    prepared.send_admission is BeforeFirstEntry else {
    return Err(RequestIdentity)
  }
  reserve_original_model_invocation_scope(
    prepared.owner.state,
    retained,
    working,
  )
}

///|
fn reserve_original_model_invocation_scope(
  state : ModelState,
  retained : Int64,
  working : Int64,
) -> Result[Unit, ModelExecutionIssue] {
  guard state.invocation_scope_capacity is None &&
    state.original_startup is Some(startup) &&
    startup.used &&
    physical_equal(startup.ledger, state.ledger) &&
    state.prepared_capacity is Some(capacity) &&
    physical_equal(capacity, startup.capacity) &&
    retained > 0L &&
    working >= retained else {
    return Err(RequestIdentity)
  }
  check_original_mock_capacity(state, retained, working).bind(_ => {
    @resources.reserve_capacity(state.ledger, retained, working)
    .map_err(issue => Ledger(issue))
    .map(capacity => {
      state.invocation_scope_capacity = Some({
        capacity,
        retained,
        execution: working,
      })
    })
  })
}
