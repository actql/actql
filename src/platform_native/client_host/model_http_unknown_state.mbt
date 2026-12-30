///|
/// The scheduler defers while File Work still owns physical children. Its
/// failed exit can retain an unknown Model outcome without claiming stop.
fn native_model_file_stop_proof(
  children_closed : Bool?,
  at_file_exit~ : Bool = false,
) -> Bool? {
  match (at_file_exit, children_closed.unwrap_or(true)) {
    (false, true) => Some(true)
    (true, false) => Some(false)
    _ => None
  }
}

///|
fn NativeClientMockModelWork::observe_scheduled_model_terminal(
  self : Self,
  children_closed : Bool?,
  observe : (Self, Bool) -> Unit,
) -> Unit {
  if native_model_file_stop_proof(children_closed) is Some(proof) {
    observe(self, proof)
  }
}

///|
/// Observe the physical terminal once on the original Work. Its writer runs
/// under the returned publication Read and rechecks the original evidence.
/// A failed observation keeps the original physical evidence and reports the
/// recording issue to the same owner.
pub fn[T] NativeClientMockModelWork::observe_original_http_terminal(
  self : Self,
  publisher : NativeLocalPublisherBinding?,
  reference : NativeClientSubmissionReference,
  connection : String,
  clock : () -> String,
  retain_issue : (NativeClientMockModelIssue) -> Unit,
  with_read : (
    () -> Result[@publication.BoundModelHttpFailure?, NativeLocalAdoptionIssue],
  ) -> T,
  physical_stop_confirmed~ : Bool = true,
) -> T? {
  guard publisher is Some(publisher) else { return None }
  let evidence = self.terminal_evidence()
  match evidence {
    Some(UnknownResponse) =>
      retain_issue(Model(@infer.Model(@model.UnknownCalls)))
    Some(SettledFailure(_) | DispatchRefusal(_)) if physical_stop_confirmed =>
      ()
    _ => return None
  }
  Some(
    with_read(() => {
      let at = clock()
      let observed = match @values.timestamp_epoch_milliseconds(at) {
        Some(now) =>
          self.retain_http_terminal_in_original_read(
            publisher,
            reference,
            connection,
            at,
            now.to_double(),
            physical_stop_confirmed,
            effect=None,
            returned_source_credentials=[],
          )
        None => Err(Encoding)
      }
      // The original terminal transaction has already been attempted. Keep
      // its acknowledgement (or refusal) rather than issuing another Write.
      if evidence is Some(DispatchRefusal(_)) && self.resumption is None {
        self.dispatch_terminal = Some(
          (reference.wire, observed.map(pair => pair.1)),
        )
      }
      observed
      .map(pair => pair.0)
      .map_err(issue => {
        retain_issue(Original(issue))
        issue
      })
    }),
  )
}

///|
fn NativeClientMockModelWork::claimed_model_resume(
  self : Self,
) -> NativeClaimedModelResume? {
  match self.resumption {
    Some({ mode: ClaimedModel, owner: CheckpointOwner(claim), .. }) =>
      Some(claim)
    _ => None
  }
}

///|
/// Keep the acknowledged claim's observation window without retaining any
/// Model inputs, capability or Work after physical return.
pub fn NativeClientMockModelWork::model_resume_observation_window(
  self : Self,
) -> (Int64, Int64)? {
  self
  .claimed_model_resume()
  .map(claim => {
    (claim.lease.observation_revision(), claim.acknowledged_expiry_ms)
  })
}

///|
fn NativeClientMockModelWork::has_unsettled_entered_call(self : Self) -> Bool {
  self.entry_recorded &&
  !(self.active is Some(active) &&
  @infer.execution_stopped(active) &&
  !@infer.unknown_calls(active))
}

///|
/// The single initial or resumed Model Work and its original Run publication.
/// The step still needs a live stop and a current Read.
pub struct NativeOriginalModelCancellation {
  work : NativeClientMockModelWork
  publisher : NativeLocalPublisherBinding
  reference : NativeClientSubmissionReference
}

///|
priv enum NativeStoppedFileModelEntry {
  OriginalEntry(@publication.BoundModelInvocationScope, Int32, String)
  DependentEntry(NativeDependentModelEnteredOriginal)
}

///|
priv struct NativeStoppedFileModelEvidence {
  entry : NativeStoppedFileModelEntry
  receipt : @infer.StoppedUnknownModelOriginal?
}

///|
priv enum NativeFileModelTerminalObservation {
  FailedModel(NativeValuesWorkStart, @publication.BoundModelHttpFailure)
  UnknownModel(NativeValuesWorkStart, NativeStoppedFileModelEvidence)
  AcknowledgedCancellation
}

///|
priv struct NativeFileModelStopNotice {
  operation : NativeLocalStoreOperation
  start : NativeClientWorkFirstStart
  publisher : NativeLocalPublisherBinding
  reference : NativeClientSubmissionReference
}

///|
struct NativeFileModelTerminal {
  capture : NativeLocalJournalCapture
  publisher : NativeLocalPublisherBinding
  reference : NativeClientSubmissionReference
  compiled : @host.ClientCompiledRun
  clock : () -> String
  observation : NativeFileModelTerminalObservation
}

///|
fn NativeClientMockModelWork::file_model_terminal(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  observation : NativeFileModelTerminalObservation,
) -> NativeFileModelTerminal {
  {
    capture: self.capture,
    publisher,
    reference,
    compiled: self.compiled,
    clock: self.current_time,
    observation,
  }
}

///|
fn NativeFileModelTerminal::retain_after_file_return(
  self : Self,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  let capture = self.capture
  capture
  .with_original_read(_ => {
    let names = @host.client_compiled_run_result_names(self.compiled)
    let at = (self.clock)()
    match self.observation {
      FailedModel(start, proof) =>
        capture.retain_original_work_failure_in_original_read(
          start,
          self.publisher,
          self.reference,
          names,
          at,
          model_failure=Some(proof),
          returned_models=None,
          returned_source_credentials=[],
        )
      UnknownModel(start, entry) =>
        capture.retain_original_work_failure_in_original_read(
          start,
          self.publisher,
          self.reference,
          names,
          at,
          execution_unknown=true,
          stopped_http_entry=Some(entry),
          returned_models=None,
          returned_source_credentials=[],
        )
      AcknowledgedCancellation =>
        capture.retain_acknowledged_model_cancellation(
          self.publisher,
          self.reference,
          at,
          names,
        )
    }
  })
  .bind(result => result)
}

///|
fn NativeLocalJournalCapture::retain_acknowledged_model_cancellation(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  at : String,
  names : Array[String],
  resumed~ : NativeClaimedModelResume? = None,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  self
  .retain_cancelled_save_in_original_read(
    publisher,
    reference,
    at,
    names,
    (_, run, _) => {
      if run.effect_material_originals is None &&
        (match resumed {
          Some(claim) => claim.owns_recorded_model_response(run, at)
          None => run.checkpoint is None
        }) {
        Ok(false)
      } else {
        Err(CustodyLost)
      }
    },
    model_settled=true,
    returned_source_credentials=[],
  )
  .map(result => result.state())
}

///|
pub enum NativeAcknowledgedModelCancellation {
  ObservedModelCancellation(NativeClientSavedRunState)
  DeferredFileModelCancellation
}

///|
/// A stopped attempt is not necessarily a saved response. Check each
/// original Call's settlement ACK and transport return. Only the last
/// attempt can instead be a refusal before HTTP entry, recorded by the
/// same cooperative port when cancellation fenced its start.
fn NativeClientMockModelWork::acknowledged_http_stop(
  self : Self,
  active : @infer.Execution,
) -> Bool {
  guard @infer.execution_stopped(active) &&
    self.entry_recorded &&
    @infer.stopped_attempt_count(active) is Some(count) &&
    self.provider_role is PortableHttp(http) &&
    self.prepared is Some(prepared) &&
    self.scope is Some(scope) &&
    self.acknowledged_http_call is Some(last) &&
    self.entry is Some(entry) &&
    last.entry is Some(original) &&
    physical_equal(original, entry) &&
    entry.slot == count - 1 &&
    count <= http.cooperative_calls.length() &&
    self.restored_model_entries < count else {
    return false
  }
  if self.restored_model_entries > 0 {
    guard self.resumption is Some(resumed) &&
      resumed.inventory() is Some(saved) &&
      !saved.inventory.unresolved &&
      saved.inventory.entered_slots == self.restored_model_entries &&
      resumed.input() is Some(input) &&
      @publication.model_invocation_scope_cid(input.scope) ==
      @publication.model_invocation_scope_cid(scope) else {
      return false
    }
  }
  for slot in self.restored_model_entries..<count {
    guard http.cooperative_calls[slot] is Some(call) &&
      call.io is Stopped &&
      !call.interrupted_response &&
      call.entry is Some(issued) &&
      issued.slot == slot &&
      physical_equal(issued.prepared, prepared) &&
      call.call is Some(physical) else {
      return false
    }
    if slot == count - 1 {
      guard physical_equal(call, last) else { return false }
      if call.outcome is Some(@model.PhysicalRejected(@model.Cancelled, _)) {
        return !physical.settlement_acknowledged &&
          @infer.stopped_calls_resolved_except_unsent(active, entry)
      }
    }
    guard physical.settlement_acknowledged else { return false }
  }
  !@infer.unknown_calls(active)
}

///|
/// Settle only the stopped, acknowledged Model Work before returning the
/// same Business loan. The ordinary scheduler has already fenced advancement.
pub fn[Issue] NativeOriginalModelCancellation::finish_acknowledged_http_cancellation(
  self : Self,
  operation : NativeLocalStoreOperation,
  model_issue : (NativeClientMockModelIssue) -> Issue,
  operation_issue : (NativeLocalStoreOperationIssue) -> Issue,
  journal_issue : (NativeLocalAdoptionIssue) -> Issue,
  file~ : NativeLocalFileRun? = None,
) -> Result[NativeAcknowledgedModelCancellation?, Issue] {
  let work = self.work
  guard !work.closing &&
    !work.closed &&
    work.acknowledged_http_call is Some(call) &&
    call.io is Stopped &&
    work.entry is Some(entry) &&
    call.entry is Some(original_entry) &&
    physical_equal(entry, original_entry) &&
    work.active is Some(active) else {
    return Ok(None)
  }
  @infer.cancel(active) |> ignore
  if !@infer.execution_stopped(active) &&
    @infer.advance_cancelled(active, NATIVE_MODEL_TURN_STEPS) is Err(issue) {
    return Err(model_issue(Model(issue)))
  }
  guard work.acknowledged_http_stop(active) else { return Ok(None) }
  if file is Some(file) {
    guard file.model_terminal is None else { return Ok(None) }
    file.model_terminal = Some(
      Ok(
        work.file_model_terminal(
          self.publisher,
          self.reference,
          AcknowledgedCancellation,
        ),
      ),
    )
    return Ok(Some(DeferredFileModelCancellation))
  }
  work.with_scheduled_model_original_read(
    operation,
    () => {
      work.capture
      .retain_acknowledged_model_cancellation(
        self.publisher,
        self.reference,
        (work.current_time)(),
        @host.client_compiled_run_result_names(work.compiled),
        resumed=work.claimed_model_resume(),
      )
      .map(saved => Some(ObservedModelCancellation(saved)))
      .map_err(journal_issue)
    },
    operation_issue,
  )
}

///|
/// A scheduled Model uses its retained Store and publication Read for a
/// physical terminal, whether it was entered initially or after a checkpoint.
fn NativeClientMockModelWork::retain_scheduled_http_terminal(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  connection : String,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  physical_stop_confirmed : Bool,
) -> Unit {
  if physical_stop_confirmed &&
    self.resumption is Some({ owner: CheckpointOwner(claim), .. }) &&
    self.acknowledged_http_call is Some(call) &&
    call.outcome is Some(@model.PhysicalRejected(@model.Cancelled, _)) &&
    call.io is Stopped &&
    self.active is Some(active) &&
    self.acknowledged_http_stop(active) {
    self.with_scheduled_model_original_read(
      operation,
      () => {
        self.capture
        .retain_acknowledged_model_cancellation(
          publisher,
          reference,
          (self.current_time)(),
          @host.client_compiled_run_result_names(self.compiled),
          resumed=Some(claim),
        )
        .map_err(issue => model_issue(Original(issue)))
      },
      operation_issue,
    )
    |> ignore
    return
  }
  self.observe_original_http_terminal(
    Some(publisher),
    reference,
    connection,
    self.current_time,
    issue => ignore(model_issue(issue)),
    observe => {
      self.with_scheduled_model_original_read(
        operation,
        () => Ok(observe()),
        operation_issue,
      )
    },
    physical_stop_confirmed~,
  )
  |> ignore
}

///|
// Read only the entered transport retained by this Work. A reserved Run,
// missing response row or accepted cancellation is insufficient evidence.
fn NativeClientMockModelWork::http_unknown_observed(
  self : Self,
  awaiting_stop~ : Bool = false,
) -> Bool {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.entry_recorded &&
    self.entry is Some(entry) &&
    self.active is Some(active) &&
    @infer.execution_stopped(active) &&
    @infer.unknown_calls(active) &&
    self.provider_role is PortableHttp(http) else {
    return false
  }
  if http.installation.cooperative is Some(_) {
    return http.cooperative_calls
      .iter()
      .any(selected => {
        selected is Some(call) &&
        call.entry is Some(original) &&
        physical_equal(original, entry) &&
        (if awaiting_stop {
          call.io is (StopPending(_) | Stopping)
        } else {
          call.io is Stopped
        }) &&
        call.raw is None &&
        (
          call.outcome is Some(@model.PhysicalUnknown(_)) ||
          (call.interrupted_response && call.outcome is Some(_))
        )
      })
  }
  guard !awaiting_stop &&
    self.original_model_http_call(Some(http.installation.runtime)) is Ok(call) &&
    call.original is Some(original) &&
    original.terminal is Some(@model.PhysicalUnknown(_)) else {
    return false
  }
  call.started &&
  call.client is None &&
  !call.stop_scope_pending &&
  call.response is None &&
  call.raw_store is None &&
  call.outcome is Some(@model.PhysicalUnknown(_))
}

///|
// Capture the original attempt before Model close drops its Work. Only the
// matching entered transport's physical acknowledgement can prove the stop.
fn NativeClientMockModelWork::stopped_file_model_entry(
  self : Self,
  publisher : NativeLocalPublisherBinding,
) -> Result[NativeStoppedFileModelEvidence?, NativeClientRunJournalIssue] {
  guard self.http_unknown_observed() &&
    self.matches_model_publisher(publisher) &&
    self.provider_role is PortableHttp(http) else {
    return Ok(None)
  }
  guard self.scope is Some(scope) && self.entry_attempt is Some((slot, attempt)) else {
    return Err(CustodyLost)
  }
  let entry = match http.installation.run_policy.egress {
    NativeEgressPending(_) => {
      guard self.closed_dependent_model_entry() is Some(original) &&
        original.attempt_cid == attempt &&
        original.entry.slot == slot else {
        return Err(CustodyLost)
      }
      DependentEntry(original)
    }
    NativeEgressReady(_, _) => OriginalEntry(scope, slot, attempt)
  }
  self
  .stopped_registered_model_receipt()
  .map(receipt => Some({ entry, receipt, }))
}

///|
// The combined File Work can lend the stopped observation only when it has
// identified its one entered occurrence. Standalone Work already owns its slot.
fn NativeClientMockModelWork::stopped_single_file_model_entry(
  self : Self,
  publisher : NativeLocalPublisherBinding,
) -> Result[NativeStoppedFileModelEvidence?, NativeClientRunJournalIssue] {
  guard self.active is Some(active) &&
    @infer.stopped_attempt_count(active) == Some(1) &&
    self.entry_attempt is Some((slot, _)) &&
    @infer.stopped_attempt_slot(active, 0) == Some(slot) else {
    return Ok(None)
  }
  self.stopped_file_model_entry(publisher)
}

///|
fn NativeLocalStoreOperation::defer_unknown_http_stop(
  self : Self,
  work : NativeClientMockModelWork,
  start : NativeValuesWorkStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
) -> Bool {
  guard self.receiver.run_stop_after_return is None else { return false }
  let terminal = match work.stopped_single_file_model_entry(publisher) {
    Ok(None) => return false
    Ok(Some(stopped)) =>
      Ok(
        work.file_model_terminal(
          publisher,
          reference,
          UnknownModel(start, stopped),
        ),
      )
    Err(issue) => Err(NativeLocalAdoptionIssue::Journal(issue))
  }
  self.defer_file_model_terminal(terminal)
}

///|
/// Keep the authenticated response while the same File and Model children
/// return. The terminal writer will recheck the original Run and authority.
fn NativeLocalStoreOperation::defer_settled_http_failure(
  self : Self,
  work : NativeClientMockModelWork,
  start : NativeValuesWorkStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
) -> Bool {
  guard self.receiver.run_stop_after_return is None &&
    work.matches_model_publisher(publisher) &&
    @host.client_request_identity_relation(work.request, start.request())
    is @host.SameRequest else {
    return false
  }
  let matches_start = match start {
    FirstValuesStart(_) => work.resumption is None
    ResumedModelValuesStart({ owner: CheckpointOwner(claim), .. }) =>
      work.claimed_model_resume() is Some(original) &&
      physical_equal(claim, original)
    _ => false
  }
  guard matches_start else { return false }
  let terminal = work
    .bind_stopped_http_failure(publisher.store, publisher.definition)
    .map(proof => {
      work.file_model_terminal(publisher, reference, FailedModel(start, proof))
    })
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
  self.defer_file_model_terminal(terminal)
}

///|
fn NativeLocalStoreOperation::defer_file_model_terminal(
  self : Self,
  terminal : Result[NativeFileModelTerminal, NativeLocalAdoptionIssue],
) -> Bool {
  guard self.receiver.run_stop_after_return is None else { return false }
  self.receiver.run_stop_after_return = Some(() => {
    terminal
    .bind(saved => saved.retain_after_file_return())
    .map(state => {
      let returned = ReturnedUnpublished(state)
      if returned.returned_unpublished() is Some(_) {
        Some(returned)
      } else {
        None
      }
    })
  })
  true
}

///|
/// The live pre-entry refusal proves no journal write was attempted. An
/// ordinal, Entry or settlement in this same cut contradicts that proof.
fn require_absent_model_attempt(
  reads : NativeClientJournalReadAccess,
  scope : String,
  attempt : String,
  slot~ : Int32 = 0,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let ordinal = @model.model_call_entry_journal_scope_ordinal_key(scope, slot)
  for
    (table, key) in [
      (ordinal.namespace_name, ordinal.key),
      ("client_model_call_originals", attempt),
      ("client_model_call_settlements", attempt),
    ] {
    match (reads.read_bounded)(table, key, 1L) {
      Err(@sqlite.NotFound) => ()
      Ok(_) | Err(@sqlite.BodyTooLarge) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
    }
  }
  Ok(())
}

///|
fn require_original_model_ordinal(
  reads : NativeClientJournalReadAccess,
  scope_cid : String,
  slot : Int32,
  attempt : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let ordinal = @model.model_call_entry_journal_scope_ordinal_key(
    scope_cid, slot,
  )
  let indexed = match
    read_native_saved_model_row(
      reads,
      ordinal.namespace_name,
      ordinal.key,
      @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @model.read_model_call_recovery_ordinal(0L, indexed) is Ok(key) &&
    key == attempt else {
    return Err(CustodyLost)
  }
  Ok(())
}

///|
fn require_unsettled_model_ordinal(
  reads : NativeClientJournalReadAccess,
  scope_cid : String,
  slot : Int32,
  attempt : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match require_original_model_ordinal(reads, scope_cid, slot, attempt) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match (reads.read_bounded)("client_model_call_settlements", attempt, 1L) {
    Err(@sqlite.NotFound) => ()
    Ok(_) | Err(@sqlite.BodyTooLarge) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  Ok(())
}

///|
fn confirm_unsettled_file_model_entry(
  run : NativeClientRunRecord,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  attempt : String,
  maximum : Int64,
  reads : NativeClientJournalReadAccess,
  resumed_scope~ : @publication.BoundModelInvocationScope? = None,
) -> Result[
  (@publication.RunEvidenceValue, @publication.RunEvidenceValue),
  NativeClientRunJournalIssue,
] {
  match
    require_unsettled_model_ordinal(
      reads,
      @publication.model_invocation_scope_cid(scope),
      slot,
      attempt,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  read_native_saved_model_row(
    reads, "client_model_call_originals", attempt, maximum,
  ).bind(body => {
    read_native_saved_model_entry(
      run,
      reads,
      body,
      attempt,
      @publication.model_invocation_scope_cid(scope),
      slot,
      false,
      None,
      resumed_scope~,
    ).map(values => (values.1, values.2))
  })
}

///|
fn NativeClientMockModelWork::stopped_registered_model_receipt(
  self : Self,
) -> Result[@infer.StoppedUnknownModelOriginal?, NativeClientRunJournalIssue] {
  guard self.provider_role is PortableHttp(http) &&
    http.installation.cooperative is Some(RegisteredCooperative(_)) else {
    return Ok(None)
  }
  guard self.settlement is None &&
    self.active is Some(active) &&
    self.entry is Some(entry) &&
    self.entry_attempt is Some((slot, _)) &&
    entry.slot == slot else {
    return Err(CustodyLost)
  }
  @infer.prepare_stopped_unknown_model_original(active, entry)
  .map(proof => Some(proof))
  .map_err(_ => CustodyLost)
}

///|
// Both saved-state writers enter this with the original Journal transaction
// open. A dependent locator and any private receipt name that same Entry.
fn NativeStoppedFileModelEvidence::retain_in_terminal_write(
  self : Self,
  capture : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  publisher : NativeLocalPublisherBinding,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
  write : NativeClientBorrowedJournalWrite?,
  resumed_scope : @publication.BoundModelInvocationScope?,
) -> Result[(String, String)?, NativeClientRunJournalIssue] {
  let (scope, slot, attempt) = match self.entry {
    OriginalEntry(scope, slot, attempt) => (scope, slot, attempt)
    DependentEntry(original) =>
      (original.scope, original.entry.slot, original.attempt_cid)
  }
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  if resumed_scope is Some(claimed) &&
    @publication.model_invocation_scope_cid(claimed) != scope_cid {
    return Err(CustodyLost)
  }
  let stage = fn(
    read_entry : () -> Result[
      (@publication.RunEvidenceValue, @publication.RunEvidenceValue),
      NativeClientRunJournalIssue,
    ],
  ) -> Result[Unit, NativeClientRunJournalIssue] {
    guard self.receipt is Some(receipt) else { return Ok(()) }
    guard write is Some(write) else { return Err(CustodyLost) }
    read_entry().bind(original_entry => {
      capture.stage_stopped_model_receipt(
        host,
        publisher.store,
        run.definition,
        reads,
        write,
        scope,
        slot,
        receipt,
        original_entry,
      )
    })
  }
  match self.entry {
    OriginalEntry(_) =>
      confirm_unsettled_file_model_entry(
        run,
        scope,
        slot,
        attempt,
        capture.max_snapshot_bytes,
        reads,
        resumed_scope~,
      )
      .bind(original_entry => stage(() => Ok(original_entry)))
      .map(_ => None)
    DependentEntry(original) => {
      guard run.publication_binding == Some(publisher.store_binding) else {
        return Err(CustodyLost)
      }
      require_unsettled_model_ordinal(reads, scope_cid, slot, attempt)
      .bind(_ => {
        host.journal.read_confirmed_dependent_model_entry(original, reads)
      })
      .bind(body => {
        stage(() => {
          read_native_saved_model_entry(
            run,
            reads,
            body,
            attempt,
            scope_cid,
            slot,
            true,
            None,
            resumed_scope~,
          ).map(values => (values.1, values.2))
        })
      })
      .map(_ => Some((attempt, original.entry_digest)))
    }
  }
}

///|
fn NativeLocalJournalCapture::stage_stopped_model_receipt(
  self : Self,
  host : NativeLocalHostConnection,
  store : @publication_store.Store,
  definition : @publication.PublicationContract,
  reads : NativeClientJournalReadAccess,
  write : NativeClientBorrowedJournalWrite,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  receipt : @infer.StoppedUnknownModelOriginal,
  original_entry : (
    @publication.RunEvidenceValue,
    @publication.RunEvidenceValue,
  ),
) -> Result[Unit, NativeClientRunJournalIssue] {
  let (authority, _, _) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  let (saved, dispatch) = original_entry
  guard @infer.prepare_stopped_unknown_model_holdings(
      receipt, definition, authority, scope, slot, saved, dispatch,
    )
    is Some(holdings) else {
    return Err(CustodyLost)
  }
  let key = match self.read_saved_model_evidence_key(host, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for (address, leaf) in holdings {
    match
      store.stage_stopped_model_leaf_in_journal_write(
        write.rows,
        address,
        leaf,
        self.crypto,
        key,
        bytes => self.fund_model_captured_input_store(bytes),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(PublicationObservation(issue))
    }
  }
  Ok(())
}

///|
priv enum NativeModelTerminalEvidence {
  SettlementCapacity
  RawCapacity
  AwaitingStop
  UnknownResponse
  SettledFailure(@model.ModelExecutionIssue)
  DispatchRefusal(@local.LocalModelDispatchRefusal)
}

///|
// A live observation, never a cached right to write. Keep the owner until
// its exact evidence is checked again under the terminal transaction.
fn NativeClientMockModelWork::terminal_evidence(
  self : Self,
) -> NativeModelTerminalEvidence? {
  if self.has_capacity_refusal() {
    return Some(SettlementCapacity)
  }
  if self.refused_raw_capture() is Some(_) {
    return Some(RawCapacity)
  }
  if self.closed_http_failure() is Some(issue) {
    return Some(SettledFailure(issue))
  }
  if self.closed_http_dispatch_refusal() is Some(reason) {
    return Some(DispatchRefusal(reason))
  }
  if self.http_unknown_observed() {
    return Some(UnknownResponse)
  }
  if self.http_unknown_observed(awaiting_stop=true) {
    return Some(AwaitingStop)
  }
  None
}

///|
/// Confirm retirement of the original acknowledged strict failure. The
/// terminal writer must also recheck the retained Run/Store and typed proof.
fn NativeClientMockModelWork::closed_http_failure(
  self : Self,
) -> @model.ModelExecutionIssue? {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.entry_recorded &&
    self.provider_role is PortableHttp(_) &&
    self.active is Some(active) &&
    @infer.execution_stopped(active) &&
    self.settlement is Some(saved) &&
    saved.store_phase == ModelStoreAcknowledged &&
    saved.store_complete &&
    saved.journal_recorded else {
    return None
  }
  @model.retired_model_call_settlement_failure(saved.original)
}

///|
// Both physical transports consume this exact preflight only after Raw
// registration. A failed constructor must not pass for an untouched plan.
fn NativeClientModelHttpWork::raw_registration_unentered(self : Self) -> Bool {
  self.registration is None &&
  self.plans.get(0) is Some(Some(plan)) &&
  !plan.attempted &&
  plan.start is None &&
  (if self.installation.cooperative is Some(_) {
    self.cooperative_calls.get(0) is Some(None)
  } else {
    self.cooperative_calls.is_empty()
  })
}

///|
/// A Raw denial can refer only to the original unentered first slot. A
/// restored Work must carry the same admitted scope and untouched inventory.
fn NativeClientMockModelWork::raw_denial_scope(
  self : Self,
) -> @publication.BoundModelInvocationScope? {
  guard self.restored_model_entries == 0 && self.scope is Some(scope) else {
    return None
  }
  match self.resumption {
    None => Some(scope)
    Some(resumed) if self.claimed_model_resume() is Some(_) &&
      resumed.input() is Some(input) &&
      @publication.model_invocation_scope_cid(input.scope) ==
      @publication.model_invocation_scope_cid(scope) &&
      resumed.inventory() is Some(prefix) &&
      prefix.inventory.entered_slots == 0 &&
      !prefix.inventory.unresolved &&
      prefix.slots.get(0) is Some(Untouched) => Some(scope)
    Some(_) => None
  }
}

///|
fn NativeClientMockModelWork::closed_http_dispatch_refusal(
  self : Self,
) -> @local.LocalModelDispatchRefusal? {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.entry is Some(entry) &&
    self.active is Some(active) &&
    @infer.execution_stopped(active) &&
    self.provider_role is PortableHttp(http) else {
    return None
  }
  if self.entry_refusal is Some(RawDenied(_)) {
    guard entry.slot == 0 &&
      self.entry_recording &&
      !self.entry_recorded &&
      self.entry_issue is None &&
      self.entry_attempt is None &&
      self.acknowledged_http_call is None &&
      http.raw_registration_unentered() &&
      self.raw_denial_scope() is Some(_) &&
      @infer.stopped_attempt_count(active) == Some(0) &&
      !@infer.unknown_calls(active) else {
      return None
    }
    return Some(AuthorizationRefused)
  }
  guard self.entry_recorded &&
    @infer.stopped_calls_resolved_except_unsent(active, entry) else {
    return None
  }
  match self.original_unsent_model_dispatch() {
    Some(UnsentNative(call, reason)) if call.client is None => Some(reason)
    Some(UnsentCooperative(reason)) => Some(reason)
    _ => None
  }
}

///|
// Only the acknowledged waiting producer's stop can precede a resumed
// terminal save. The active locator owns that producer's exact revision.
fn NativeClaimedModelResume::require_waiting_model_producer_stop(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  observed_at : String,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard run.checkpoint is Some(checkpoint) &&
    self.lease.observes_saved_model_response(
      checkpoint,
      self.original.grant,
      observed_at,
    ) else {
    return Err(CustodyLost)
  }
  submitted.require_waiting_producer_stop(run, reads)
}

///|
/// Save the original unpublished portable HTTP observation. A reported
/// failure needs both the original settlement ACK and physical retirement.
/// Unknown keeps the entered-call evidence without a settlement.
fn NativeClientMockModelWork::retain_http_terminal_in_original_read(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  connection : String,
  observed_at : String,
  now : Double,
  physical_stop_confirmed : Bool,
  effect~ : NativeLocalEffectCompilation?,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[
  (@publication.BoundModelHttpFailure?, NativeClientSavedRunState),
  NativeLocalAdoptionIssue,
] {
  let (strict_failure, dispatch_refusal) = match self.terminal_evidence() {
    Some(SettledFailure(_)) if physical_stop_confirmed => (true, None)
    Some(DispatchRefusal(reason)) if physical_stop_confirmed =>
      (false, Some(reason))
    Some(UnknownResponse) => (false, None)
    _ => return Err(Journal(ForeignRun))
  }
  guard self.matches_model_publisher(publisher) &&
    self.provider_role is PortableHttp(http) else {
    return Err(Journal(ForeignRun))
  }
  let capture = self.capture
  let max_wire = 65536
  let max_nodes = 8192
  let max_depth = 64
  capture
  .prepare_unpublished_terminal_state_construction(
    max_wire, max_nodes, max_depth,
  )
  .bind(_ => {
    capture.with_original_model_settlement_journal((host, operations, borrowed) => {
      let authority = match
        native_local_policy_authority_for(
          host,
          capture.crypto,
          self.principal,
          connection,
          self.request,
          ReadRunMaterials,
          capture=Some(capture),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let journal = host.journal
      let current_read = () => {
        authority.current_for(journal, self.request) &&
        (match self.terminal_evidence() {
          Some(SettledFailure(_)) => strict_failure
          Some(DispatchRefusal(_)) => dispatch_refusal is Some(_)
          Some(UnknownResponse) => !strict_failure && dispatch_refusal is None
          _ => false
        })
      }
      match
        journal.lookup_submitted_intent_with_operations(
          host.epoch,
          reference,
          authority.scope,
          current_read(),
          now,
          operations~,
        ) {
        Ok(Submitted(_)) => ()
        Ok(_) => return Err(Journal(CustodyLost))
        Err(issue) => return Err(Journal(issue))
      }
      let stopped = if physical_stop_confirmed &&
        !strict_failure &&
        dispatch_refusal is None {
        match self.stopped_file_model_entry(publisher) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
      } else {
        None
      }
      let stopped_write = if stopped is Some({ receipt: Some(_), .. }) {
        guard borrowed is Some(write) else { return Err(Journal(CustodyLost)) }
        Some(write)
      } else {
        None
      }
      journal
      .transaction_with_reads(
        () => {
          let current = () => {
            current_read() && publisher.current_in_owned_transaction()
          }
          if !current() {
            return Err(AuthorizationDenied)
          }
          let (original, run) = match
            journal.saved_run_state_locked(
              reference,
              self.request,
              reads=Some(operations.reads),
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          if !self.matches_model_call_journal_run(run) ||
            run.run_observation_originals is None ||
            run.publication_binding != Some(publisher.store_binding) {
            return Err(CustodyLost)
          }
          match
            run.confirm_model_terminal_materials(
              journal,
              operations.reads,
              original,
              effect,
              initial=false,
            ) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
          let supersede_producer_stop = match
            (original.run_state_original, original.run_state_observation) {
            (None, Some((0L, None))) => {
              if self.claimed_model_resume() is Some(_) {
                return Err(CustodyLost)
              }
              false
            }
            _ => {
              guard self.resumption
                is Some({ owner: CheckpointOwner(claim), .. }) else {
                return Err(CustodyLost)
              }
              // Cancellation fences new dispatch. Only the stopped, entered
              // call may settle its unknown outcome against that cancellation.
              if run.cancellation_requested() {
                guard physical_stop_confirmed &&
                  !strict_failure &&
                  dispatch_refusal is None else {
                  return Err(CustodyLost)
                }
                match
                  journal.confirmed_save_cancellation(
                    run,
                    publisher.namespace_id,
                    operations.reads,
                  ) {
                  Ok(_) => ()
                  Err(issue) => return Err(issue)
                }
              }
              match
                claim.require_waiting_model_producer_stop(
                  original,
                  run,
                  observed_at,
                  operations.reads,
                ) {
                Ok(_) => true
                Err(issue) => return Err(issue)
              }
            }
          }
          let publication = match
            install_native_client_cancellation_publication(
              publisher.store,
              publisher.namespace_id,
              max_wire,
              max_nodes,
              max_depth,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          if publication.binding != run.publication_binding {
            return Err(CustodyLost)
          }
          match (publication.observe)(run, operations) {
            Ok(false) => ()
            Ok(true) => return Err(CustodyLost)
            Err(issue) => return Err(issue)
          }
          match journal.recheck_model_run_cut(self.request, operations.reads) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
          if self.entry_refusal is Some(RawDenied(attempt)) {
            guard self.raw_denial_scope() is Some(original_scope) &&
              dispatch_refusal is Some(AuthorizationRefused) else {
              return Err(CustodyLost)
            }
            let scope = @publication.model_invocation_scope_cid(original_scope)
            if self.resumption is Some(resumed) {
              guard supersede_producer_stop && resumed.input() is Some(input) else {
                return Err(CustodyLost)
              }
              match
                read_native_model_captured_input_scope_index(
                  operations.reads.read_bounded,
                  input.receipt.run_definition_cid,
                  (bytes, nodes, depth) => {
                    fund_native_saved_model_parse(
                      operations.reads,
                      bytes,
                      nodes,
                      depth,
                    )
                  },
                ) {
                Ok(Some((_, locations))) if locations.any(item => {
                    item.scope_cid == scope &&
                    item.input_cid == input.receipt.cid
                  }) => ()
                Ok(None) => return Err(Physical(@sqlite.NotFound))
                Ok(Some(_)) => return Err(CustodyLost)
                Err(issue) => return Err(issue)
              }
            }
            match
              require_absent_model_attempt(operations.reads, scope, attempt) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
          }
          let proof = if strict_failure {
            match
              self.bind_stopped_http_failure(publisher.store, run.definition) {
              Ok(value) => Some(value)
              Err(issue) => return Err(issue)
            }
          } else {
            None
          }
          let model_unknown = if stopped is Some(stopped) {
            let scope = self.scope
            match
              stopped.retain_in_terminal_write(
                capture,
                host,
                publisher,
                run,
                operations.reads,
                stopped_write,
                scope,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
          } else if strict_failure || dispatch_refusal is Some(_) {
            None
          } else {
            match
              self.read_closed_dependent_model_entry_locked(
                http,
                journal,
                operations.reads,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
          }
          let names = @host.client_compiled_run_result_names(self.compiled)
          let candidate = match proof {
            Some(value) =>
              @publication.issue_bound_model_http_failed_run_state_wire(
                run.definition,
                value,
                observed_at,
                names,
                max_wire,
                max_nodes,
                max_depth,
              )
            None => {
              guard @publication.run_definition_run_id(run.definition)
                is Ok(run_id) else {
                return Err(CustodyLost)
              }
              let (code, message) = match dispatch_refusal {
                Some(reason) => ModelDispatchFailure(reason).diagnostic()
                None => (None, None)
              }
              @publication.issue_effect_free_unpublished_run_state_wire(
                run_id,
                observed_at,
                names,
                run.dispatch_reserved,
                false,
                max_wire,
                max_nodes,
                max_depth,
                observed_terminal_outcome=dispatch_refusal.map(_ => {
                  @publication.Failed
                }),
                execution_unknown=dispatch_refusal is None,
                failure_code=code,
                failure_message=message,
              )
            }
          }
          let wire = match candidate {
            Ok(value) => value
            Err(_) => return Err(CustodyLost)
          }
          guard run.work_control(physical_stop_confirmed) is Some(control) else {
            return Err(CustodyLost)
          }
          match
            journal.retain_run_state_locked(
              original,
              run,
              wire,
              None,
              current,
              operations~,
              model_failure=proof,
              model_unknown~,
              control=Some(control),
              supersede_producer_stop~,
              returned_source_credentials~,
            ) {
            Ok(state) if current() => Ok((proof, state))
            Ok(_) => Err(AuthorizationDenied)
            Err(issue) => Err(issue)
          }
        },
        reads=Some(operations.reads),
      )
      .bind(retained => {
        guard stopped_write is Some(write) else { return Ok(retained) }
        // Retire pending names only after the terminal transaction committed.
        publisher.store
        .recover_model_evidence_before_journal_write(write.rows, bytes => {
          capture.fund_model_captured_input_store(bytes)
        })
        .map_err(issue => PublicationObservation(issue))
        .map(_ => retained)
      })
      .map_err(issue => Journal(issue))
    })
  })
  .map(pair => {
    let (proof, state) = pair
    // Only the original confirmed terminal Write can supply the public
    // response. A budget error by itself says nothing about publication.
    if proof is Some(_) &&
      self.resumption is None &&
      self.closed_http_failure() is Some(Ledger(TokenLimit)) &&
      self.settlement is Some(saved) {
      saved.overrun_terminal = Some(state)
    }
    pair
  })
}

///|
// The same Run transaction selects the exact gen0 Entry from the stopped
// transport's confirmed persistence. No B Raw or settlement is expected.
fn NativeClientMockModelWork::read_closed_dependent_model_entry_locked(
  self : Self,
  http : NativeClientModelHttpWork,
  journal : NativeClientRunJournal,
  reads : NativeClientJournalReadAccess,
) -> Result[(String, String)?, NativeClientRunJournalIssue] {
  guard http.installation.run_policy.egress is NativeEgressPending(_) else {
    return Ok(None)
  }
  guard self.closed_dependent_model_entry() is Some(original) else {
    return Err(CustodyLost)
  }
  journal
  .confirm_dependent_model_entry(original, reads)
  .map(value => Some(value))
}

///|
fn NativeClientMockModelWork::matches_model_publisher(
  self : Self,
  publisher : NativeLocalPublisherBinding,
) -> Bool {
  publisher.authority.capture is Some(capture) &&
  physical_equal(capture, self.capture) &&
  self.provider_role is PortableHttp(http) &&
  physical_equal(http.store, publisher.store) &&
  physical_equal(self.definition, publisher.definition) &&
  @host.client_request_identity_relation(self.request, publisher.request)
  is @host.SameRequest
}

///|
fn NativeClientMockModelWork::closed_dependent_model_entry(
  self : Self,
) -> NativeDependentModelEnteredOriginal? {
  guard self.http_unknown_observed() &&
    self.output_dependencies is Some(staged) &&
    staged.entered is Some(original) &&
    self.entry is Some(entry) &&
    physical_equal(entry, original.entry) &&
    self.scope is Some(scope) &&
    physical_equal(scope, original.scope) &&
    self.model_entry_dependency(@publication.model_invocation_scope_cid(scope))
    is Ok(Some(_)) &&
    original.extent > 0L &&
    original.extent <= self.capture.max_snapshot_bytes else {
    return None
  }
  Some(original)
}

///|
fn NativeClientRunJournal::confirm_dependent_model_entry(
  journal : Self,
  original : NativeDependentModelEnteredOriginal,
  reads : NativeClientJournalReadAccess,
) -> Result[(String, String), NativeClientRunJournalIssue] {
  journal
  .read_confirmed_dependent_model_entry(original, reads)
  .map(_ => (original.attempt_cid, original.entry_digest))
}

///|
fn NativeClientRunJournal::read_confirmed_dependent_model_entry(
  journal : Self,
  original : NativeDependentModelEnteredOriginal,
  reads : NativeClientJournalReadAccess,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  journal
  .read_dependent_model_entry_locked(
    original.attempt_cid,
    original.entry_digest,
    original.extent,
    reads,
  )
  .bind(body => {
    if body.length().to_int64() != original.extent {
      return Err(CustodyLost)
    }
    Ok(body)
  })
}

///|
// The original evidence stayed retained across Store/Journal ACK and actual
// physical stop. The same current transaction verifies its Store binding.
fn NativeClientMockModelWork::bind_stopped_http_failure(
  self : Self,
  store : @publication_store.Store,
  definition : @publication.PublicationContract,
) -> Result[@publication.BoundModelHttpFailure, NativeClientRunJournalIssue] {
  guard self.settlement is Some(saved) &&
    saved.store is Some(original_store) &&
    physical_equal(store, original_store) &&
    saved.leaves.get(5) is Some(raw) else {
    return Err(CustodyLost)
  }
  let (authority, _, _) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  let slot = match
    @publication.bind_model_slot_capture(saved.call, saved.leaves[4]) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  @publication.bind_retained_model_http_failure(
    definition,
    saved.scope_cid,
    authority,
    (saved.attempt_cid, @publication.run_evidence_value_identity(raw)),
    slot,
    saved.leaves[0],
    saved.leaves[1],
    saved.leaves[2],
    saved.leaves[3],
    raw,
  ).map_err(_ => CustodyLost)
}

///|
/// Once the cooperative transport returns, give the original terminal writer
/// the same Run and Store while the Work still holds its entered call.
pub fn NativeResumedModelPublication::retain_returned_http_terminal(
  self : Self,
  metadata : NativeLocalReadMetadata,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.awaiting_http_stop is Some(work) else { return Ok(()) }
  guard work.terminal_evidence() is Some(UnknownResponse) else {
    return Err(OriginalResourceScopePending)
  }
  let retained = work.observe_original_http_terminal(
    Some(self.publisher),
    self.reference,
    self.publisher.authority.connection,
    work.current_time,
    _ => (),
    observe => {
      self.operation.with_returned_business_stop_read(() => {
        self.journal
        .with_original_read(
          _ => observe().map(_ => ()),
          retained_metadata=metadata,
        )
        .bind(result => result)
      })
    },
  )
  match retained {
    Some(Ok(_)) | Some(Err(Journal(AuthorizationDenied))) => {
      self.awaiting_http_stop = None
      Ok(())
    }
    Some(Err(issue)) => Err(issue)
    None => Err(OriginalResourceScopePending)
  }
}
