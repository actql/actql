///|
// Retain every attempted transition before returning to the borrowed parent.
// An interrupted original callback must return before cleanup can own it.
fn NativeLocalStoreOperationReceiver::interrupt_business(
  self : NativeLocalStoreOperationReceiver,
  original : NativeLocalJournalOriginalResources,
  issue : NativeLocalStoreOperationIssue,
) -> NativeLocalStoreOperationIssue {
  self.refuse(issue) |> ignore
  original.interrupted = true
  if self.capture.read_operation_issue is None {
    self.capture.read_operation_issue = Some(
      journal_store_operation_issue(self.primary.unwrap_or(issue)),
    )
  }
  self.capture.notify_original_read_return()
  self.primary.unwrap_or(issue)
}

///|
/// Suspend only this original borrowed Read before entering its already-admitted
/// business installation. No Ledger, capacity or Account permission is issued.
pub fn NativeLocalStoreOperation::enter_business_from_original_read(
  self : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  guard receiver.domain is StoreBusinessDomain(execution) else {
    return Err(StoreOperationUnavailable)
  }
  guard self.bridge is Some(bridge) &&
    receiver.ready &&
    !receiver.closed &&
    !receiver.closing &&
    !receiver.borrowed_read &&
    receiver.capture.read_operation.is_entered() &&
    receiver.primary is None else {
    return Err(StoreOperationUnavailable)
  }
  match bridge.pending_scope() {
    Ok(false) => ()
    Ok(true) => return Err(StoreOperationUnavailable)
    Err(issue) => return Err(StoreOperationSqlite(issue))
  }
  let (_, original) = match receiver.originals(receiver.library, false) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if original.store_operation is Some(_) ||
    !(original.active_phase is Some(@arena.HostRead)) ||
    !(original.host.observe_domain_retained_execution_scope(execution)
    is Ok(@resources.RetainedReadUnentered)) {
    return Err(StoreOperationUnavailable)
  }
  match receiver.capture.check_current_in_original_read() {
    Err(issue) => return Err(StoreOperationCapture(issue))
    Ok(_) => ()
  }
  // The same receiver now owns return to its borrowed parent even when a later
  // leave/enter refuses. Neither an application exception nor a Bool drops it.
  receiver.return_acknowledged = false
  receiver.borrowed_read = true
  match original.host.leave_local_host_phase(original.pair) {
    Err(issue) =>
      return Err(
        receiver.interrupt_business(original, StoreOperationResources(issue)),
      )
    Ok(_) => original.active_phase = None
  }
  receiver.business_pending = true
  match original.host.enter_domain_retained_execution(execution) {
    Err(issue) =>
      Err(receiver.interrupt_business(original, StoreOperationExecution(issue)))
    Ok(_) => {
      receiver.business_pending = false
      Ok(())
    }
  }
}

///|
/// Return this same business scope to its original parent Read after child
/// operations settle. Failed/current/Unknown returns retain cleanup-only duty;
/// they do not enter a replacement Read or resume another business installation.
pub fn NativeLocalStoreOperation::return_business_to_original_read(
  self : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  guard receiver.domain is StoreBusinessDomain(execution) else {
    return Err(StoreOperationUnavailable)
  }
  guard self.bridge is Some(bridge) &&
    receiver.borrowed_read &&
    receiver.capture.read_operation.is_entered() &&
    !receiver.closed &&
    !receiver.closing else {
    return Err(StoreOperationUnavailable)
  }
  let (_, original) = match receiver.originals(receiver.library, true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match bridge.pending_scope() {
    Ok(false) => ()
    Ok(true) =>
      return Err(
        receiver.interrupt_business(original, StoreOperationUnavailable),
      )
    Err(issue) =>
      return Err(
        receiver.interrupt_business(original, StoreOperationSqlite(issue)),
      )
  }
  if original.store_operation is Some(_) ||
    original.active_phase is Some(_) ||
    receiver.primary is Some(_) {
    return Err(receiver.interrupt_business(original, StoreOperationUnavailable))
  }
  // This receiver attempted the original entry. An observation error cannot
  // infer inactivity; only the existing same-record leave can acknowledge it.
  let left = match
    original.host.observe_domain_retained_execution_scope(execution) {
    Ok(@resources.RetainedReadUnentered) => Ok(())
    Ok(@resources.RetainedReadEntered) | Err(_) =>
      original.host.leave_domain_retained_execution(execution)
  }
  match left {
    Err(issue) =>
      return Err(
        receiver.interrupt_business(original, StoreOperationExecution(issue)),
      )
    Ok(_) => receiver.business_pending = false
  }
  guard receiver.capture.opening is JournalAcquired(_) else {
    return Err(receiver.interrupt_business(original, StoreOperationUnavailable))
  }
  match receiver.capture.check_current_between_original_phases() {
    Err(issue) =>
      return Err(
        receiver.interrupt_business(original, StoreOperationCapture(issue)),
      )
    Ok(_) => ()
  }
  match original.host.enter_local_host_phase(original.pair, @arena.HostRead) {
    Err(issue) =>
      Err(receiver.interrupt_business(original, StoreOperationResources(issue)))
    Ok(_) => {
      original.active_phase = Some(@arena.HostRead)
      receiver.borrowed_read = false
      Ok(())
    }
  }
}

///|
/// An acquisition failure may end this Request while its Store still belongs
/// to the original Read. Keep the same receiver and return no business access.
fn NativeLocalStoreOperation::retire_source_execution_in_original_read(
  self : Self,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  guard receiver.domain is StoreBusinessDomain(execution) &&
    receiver.ready &&
    !receiver.closing &&
    receiver.primary is None &&
    self.pending_scope() is Ok(false) else {
    return Err(StoreOperationUnavailable)
  }
  let (_, original) = match receiver.originals(receiver.library, true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let capture = receiver.capture
  match capture.suspend_original_read_for_preparation() {
    Err(issue) => return Err(StoreOperationCapture(issue))
    Ok(_) => ()
  }
  let closed = original.host.close_domain_retained_execution(execution)
  if closed is Ok(_) {
    receiver.domain = StoreRunObservationDomain
  }
  let resumed = capture.resume_original_read_after_preparation()
  match (closed, resumed) {
    (Err(issue), _) => Err(StoreOperationExecution(issue))
    (Ok(_), Err(issue)) => Err(StoreOperationCapture(issue))
    (Ok(_), Ok(_)) => Ok(())
  }
}

///|
/// After this Store has returned the Source execution, cleanup must not
/// re-enter that execution to return an outstanding managed loan.
pub fn NativeLocalStoreOperation::source_execution_retired(self : Self) -> Bool {
  self.receiver.domain is StoreRunObservationDomain
}

///|
/// A failed return never replaces the operation's original failure.
pub fn[T, Issue] NativeLocalStoreOperation::finish_original_business(
  self : Self,
  result : Result[T, Issue],
  issue : (NativeLocalStoreOperationIssue) -> Issue,
  on_return~ : () -> Unit = () => (),
) -> Result[T, Issue] {
  let returned = self.return_business_to_original_read().map(_ => on_return())
  result.bind(value => returned.map(_ => value).map_err(issue))
}

///|
/// Resume the same original Read even when its business action fails.
pub async fn[T, Issue] NativeLocalStoreOperation::with_original_business_async(
  self : Self,
  action : async () -> Result[T, Issue] noraise,
  issue : (NativeLocalStoreOperationIssue) -> Issue,
  entered_business~ : (Bool) -> Unit = _ => (),
) -> Result[T, Issue] noraise {
  if self.enter_business_from_original_read() is Err(failure) {
    return Err(issue(failure))
  }
  entered_business(true)
  self.finish_original_business(action(), issue, on_return=() => {
    entered_business(false)
  })
}

///|
/// Return the existing business scope to its original Read for one
/// operation, then restore business. Keep a failed restoration separate from
/// the result so both public entries can retain their original diagnostics.
pub fn[T, Issue] NativeLocalStoreOperation::with_original_work_read(
  self : Self,
  step : (NativeLocalJournalCapture) -> Result[T, Issue],
  prepare_read : (NativeLocalJournalCapture) -> Result[
    Unit,
    NativeLocalStoreOperationIssue,
  ],
  reentering : () -> Unit,
) -> Result[
  (Result[T, Issue], Result[Unit, NativeLocalStoreOperationIssue]),
  NativeLocalStoreOperationIssue,
] {
  self
  .return_business_to_original_read()
  .bind(_ => {
    let capture = self.receiver.capture
    prepare_read(capture).map(_ => {
      let result = step(capture)
      reentering()
      (result, self.enter_business_from_original_read())
    })
  })
}

///|
fn NativeLocalStoreOperationReceiver::holds_original_work_read(
  self : Self,
  original : NativeLocalJournalOriginalResources,
) -> Bool {
  !self.borrowed_read &&
  original.active_phase is Some(@arena.HostRead) &&
  original.store_operation is None
}

///|
/// Return the HTTP child in the original Read, which the direct driver may
/// already have restored before asking for the transport's return ACK.
pub fn NativeLocalStoreOperation::return_original_work_http_transport(
  self : Self,
  close : () -> Bool,
) -> Bool {
  let receiver = self.receiver
  if !receiver.borrowed_read {
    guard receiver.originals(receiver.library, true) is Ok((_, original)) &&
      receiver.holds_original_work_read(original) else {
      return false
    }
    return close()
  }
  self.with_original_work_read(
    _ => (Ok(close()) : Result[Bool, Unit]),
    _ => Ok(()),
    () => (),
  )
  is Ok((Ok(true), Ok(_)))
}

///|
/// Lend the active Run's control Read while its driver is in Business.
pub async fn[T] NativeLocalStoreOperation::with_original_run_control(
  self : Self,
  namespace_id : String,
  scope : String,
  definition_cid : String,
  drive : async () -> T noraise,
  stop~ : (() -> Unit)? = None,
  publication_store? : @publication_store.Store,
) -> (T, Bool) noraise {
  let control : NativeLocalSourceControl = {
    key: { namespace_id, scope, definition_cid, },
    cancel: stop,
    return_physical: None,
    publication_store,
    reading: false,
    stop_requested: false,
  }
  self.receiver.source_control = Some(control)
  defer {
    self.receiver.source_control = None
  }
  let result = drive()
  (result, control.stop_requested)
}

///|
/// Lend status and cancellation the original Read while managed work can yield.
pub async fn[T, Issue] NativeLocalStoreOperation::with_original_controlled_work(
  self : Self,
  namespace_id : String,
  scope : String,
  definition_cid : String,
  drive : async () -> Result[T, Issue] noraise,
  issue : (NativeLocalStoreOperationIssue) -> Issue,
  entered_business~ : (Bool) -> Unit = _ => (),
  stop~ : (() -> Unit)? = None,
  finish_cancellation~ : (() -> Result[T?, Issue])? = None,
  publication_store? : @publication_store.Store,
) -> Result[T, Issue] noraise {
  self.with_original_business_async(
    async fn() noraise {
      let (result, stop_requested) = self.with_original_run_control(
        namespace_id,
        scope,
        definition_cid,
        drive,
        stop~,
        publication_store?,
      )
      guard stop_requested &&
        result is Err(_) &&
        finish_cancellation is Some(finish) else {
        return result
      }
      match finish() {
        Ok(Some(saved)) => Ok(saved)
        Ok(None) => result
        Err(issue) => Err(issue)
      }
    },
    issue,
    entered_business~,
  )
}

///|
/// Admit a separate authenticated operation while Run work is outside the
/// Journal. The same Store receiver exchanges its existing physical scopes.
pub fn[T] NativeLocalStoreOperation::with_original_source_control_read(
  self : Self,
  observe : (NativeLocalJournalCapture) -> T,
  retained_metadata? : NativeLocalReadMetadata,
) -> Result[T, NativeLocalAdoptionIssue] {
  let receiver = self.receiver
  let capture = receiver.capture
  if capture.original_read_return_issue() is Some(issue) {
    return Err(issue)
  }
  if receiver.primary is Some(issue) {
    return Err(journal_store_operation_issue(issue))
  }
  guard receiver.ready &&
    !receiver.closed &&
    !receiver.closing &&
    receiver.original is Some(original) &&
    capture.original_resources is Some(current) &&
    physical_equal(original, current) else {
    return Err(OriginalResourceScopePending)
  }
  guard receiver.source_control is Some(control) && !control.reading else {
    return Err(
      if capture.original_read_is_entered() {
        OriginalReadContended
      } else {
        OriginalResourceScopePending
      },
    )
  }
  let run_metadata = original.metadata_read
  let control_metadata = retained_metadata.unwrap_or_else(() => {
    original.lend_metadata()
  })
  original.metadata_read = None
  if (
      run_metadata is Some(current) && physical_equal(current, control_metadata)
    ) ||
    !original.use_metadata(control_metadata) {
    original.metadata_read = run_metadata
    return Err(OriginalResourceScopePending)
  }
  control.reading = true
  defer {
    original.metadata_read = run_metadata
    if retained_metadata is None {
      ignore(original.return_metadata(control_metadata))
    }
    control.reading = false
  }
  // A synchronous transport can already be borrowing the active Work's
  // original Read. Its send gate uses that same Read for its observation.
  if receiver.holds_original_work_read(original) {
    return Ok(observe(receiver.capture))
  }
  self
  .with_original_work_read(capture => Ok(observe(capture)), _ => Ok(()), () => {
    ()
  })
  .map_err(journal_store_operation_issue)
  .bind(pair => {
    pair.0.bind(value => {
      pair.1.map(_ => value).map_err(journal_store_operation_issue)
    })
  })
}

///|
/// Keep a synchronous preparation action outside the active Journal phase.
/// Restore the same Read even when the action is refused.
pub fn[T] NativeLocalJournalCapture::outside_original_read(
  self : Self,
  action : () -> T,
) -> Result[T, NativeLocalAdoptionIssue] {
  self
  .suspend_original_read_for_preparation()
  .bind(_ => {
    let value = action()
    self.resume_original_read_after_preparation().map(_ => value)
  })
}

///|
/// Latch a committed cancellation for this exact active Run before asking
/// its physical stop port. Only the Work's return can confirm the stop.
fn NativeLocalJournalCapture::signal_original_source_stop(
  self : Self,
  namespace_id : String,
  scope : String,
  definition_cid : String,
) -> Unit {
  guard self.original_resources is Some(resources) else { return }
  let key : NativeLocalSourceControlKey = {
    namespace_id,
    scope,
    definition_cid,
  }
  let address = match resources.waiting_model_controls.get(key) {
    Some(waiting) => Some(waiting)
    None =>
      resources.combined_store_operation.bind(operation => {
        operation.receiver.source_control
      })
  }
  if address is Some(control) {
    control.request_cancellation(key)
  }
}

///|
fn NativeLocalSourceControl::request_cancellation(
  self : Self,
  key : NativeLocalSourceControlKey,
) -> Unit {
  guard !self.stop_requested && key == self.key else { return }
  self.stop_requested = true
  self.request_physical_return()
  if self.cancel is Some(cancel) {
    cancel()
  }
}

///|
/// A provider wait retains its original Work and cancellation target after
/// returning the shared Journal Read and the exact idle Store route.
pub fn NativeLocalStoreOperation::waiting_without_journal(self : Self) -> Bool {
  self.receiver.waiting_model_read is Some(_)
}

///|
/// An independently executing Run may borrow the original writer lock while
/// a Model Work has returned the shared Journal route. The Store verifies
/// the exact database and physical root at the loan.
pub fn NativeLocalJournalCapture::waiting_model_publication_store(
  self : Self,
) -> @publication_store.Store? {
  guard self.read_operation.is_entered() &&
    self.original_resources is Some(resources) else {
    return None
  }
  for _, control in resources.waiting_model_controls {
    if control.publication_store is Some(store) {
      return Some(store)
    }
  }
  None
}

///|
fn NativeLocalStoreOperation::return_idle_pinned_journal_route(
  self : Self,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  guard receiver.original is Some(resources) &&
    receiver.pinned_database is Some(database) &&
    self.bridge is Some(bridge) &&
    resources.combined_store_operation is Some(bound) &&
    physical_equal(self, bound) &&
    database.matches_original_store_operation(bridge) &&
    !database.transaction_fenced() &&
    self.pending_scope() is Ok(false) else {
    return Err(StoreOperationUnavailable)
  }
  match database.return_pinned_store_operation(bridge) {
    Err(issue) => Err(StoreOperationSqlite(issue))
    Ok(_) => {
      resources.combined_store_operation = None
      receiver.retained_route_return_issue = None
      receiver.capture.notify_original_read_return()
      Ok(())
    }
  }
}

///|
fn NativeLocalStoreOperation::bind_idle_pinned_journal_route(
  self : Self,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  guard !receiver.closed &&
    receiver.original is Some(resources) &&
    receiver.pinned_database is Some(database) &&
    self.bridge is Some(bridge) else {
    return Err(StoreOperationUnavailable)
  }
  match resources.combined_store_operation {
    Some(bound) => {
      guard physical_equal(self, bound) &&
        database.matches_original_store_operation(bridge) else {
        return Err(StoreOperationForeignOriginal)
      }
      Ok(())
    }
    None =>
      database
      .bind_original_store_operation(bridge)
      .map_err(issue => StoreOperationSqlite(issue))
      .map(_ => resources.combined_store_operation = Some(self))
  }
}

///|
/// The physical carrier can remain with its Work after returning an idle
/// Journal route. Reattach that route only for this Work's next cleanup.
pub fn NativeLocalStoreOperation::suspend_retained_carrier_journal(
  self : Self,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  let returned = if receiver.capture.original_read_is_entered() {
    Err(StoreOperationUnavailable)
  } else {
    self.return_idle_pinned_journal_route()
  }
  if returned is Err(issue) && self.journal_route_is_bound() {
    receiver.retained_route_return_issue = Some(issue)
    receiver.capture.notify_original_read_return()
  }
  returned
}

///|
pub fn NativeLocalStoreOperation::resume_retained_carrier_journal(
  self : Self,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  guard !self.receiver.capture.original_read_is_entered() else {
    return Err(StoreOperationUnavailable)
  }
  self.bind_idle_pinned_journal_route()
}

///|
pub fn NativeLocalStoreOperation::journal_route_is_bound(self : Self) -> Bool {
  self.receiver.original is Some(resources) &&
  resources.combined_store_operation is Some(bound) &&
  physical_equal(self, bound)
}

///|
fn NativeLocalStoreOperation::return_for_model_wait(
  self : Self,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  let receiver = self.receiver
  let capture = receiver.capture
  // Command paths with a synchronous outer Read keep their existing scope.
  guard capture.async_read is Some(read) &&
    read.entry.ownership is Borrowed(_) &&
    receiver.pinned_database is Some(_) &&
    receiver.source_control is Some(control) else {
    return Ok(())
  }
  guard !read.returned &&
    receiver.waiting_model_read is None &&
    receiver.domain is StoreBusinessDomain(execution) &&
    capture.opening is JournalAcquired(host) &&
    receiver.original is Some(resources) &&
    resources.waiting_model_controls.get(control.key) is None else {
    return Err(StoreOperationForeignOriginal)
  }
  match self.return_business_to_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if resources.host.resize_retained_request_waiting_holdings(execution, true)
    is Err(issue) {
    let _ = self.enter_business_from_original_read()
    return Err(StoreOperationExecution(issue))
  }
  if self.return_idle_pinned_journal_route() is Err(issue) {
    let _ = self.enter_business_from_original_read()
    return Err(issue)
  }
  resources.waiting_model_controls[control.key] = control
  receiver.waiting_model_read = Some(read)
  capture
  .return_async_model_read(resources, host, read)
  .map_err(issue => StoreOperationCapture(issue))
}

///|
/// A retained carrier can fail to return its route with the original scope
/// still live. Wake the Model continuation with that failure so the same
/// carrier can be retried by cleanup.
async fn NativeLocalJournalCapture::wait_for_model_journal_route(
  self : Self,
  resources : NativeLocalJournalOriginalResources,
) -> Result[Unit, NativeLocalStoreOperationIssue] {
  while self.original_read_is_entered() ||
        resources.combined_store_operation is Some(_) {
    match resources.combined_store_operation {
      Some(operation) =>
        if operation.receiver.retained_route_return_issue is Some(issue) {
          return Err(issue)
        }
      None => ()
    }
    self.read_returned.wait()
  }
  Ok(())
}

///|
async fn NativeLocalStoreOperation::enter_after_model_wait(
  self : Self,
) -> Result[Unit, NativeLocalStoreOperationIssue] noraise {
  let receiver = self.receiver
  guard receiver.waiting_model_read is Some(read) else { return Ok(()) }
  let capture = receiver.capture
  guard receiver.source_control is Some(control) &&
    receiver.domain is StoreBusinessDomain(_) &&
    receiver.original is Some(resources) &&
    resources.waiting_model_controls.get(control.key) is Some(waiting) &&
    physical_equal(waiting, control) else {
    return Err(StoreOperationForeignOriginal)
  }
  defer {
    resources.waiting_model_controls.remove(control.key)
    receiver.waiting_model_read = None
  }
  @async.protect_from_cancel(async fn() {
    if capture.wait_for_model_journal_route(resources) is Err(issue) {
      return Err(issue)
    }
    match capture.enter_returned_async_model_read(read) {
      Err(issue) => return Err(StoreOperationCapture(issue))
      Ok(_) => ()
    }
    if self.bind_idle_pinned_journal_route() is Err(issue) {
      return Err(issue)
    }
    self.enter_business_from_original_read()
  }) catch {
    _ => Err(StoreOperationUnavailable)
  }
}
