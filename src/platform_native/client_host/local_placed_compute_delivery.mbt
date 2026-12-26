///|
fn placed_delivery_journal_issue(
  issue : @journal.NativeRemoteJournalIssue,
) -> NativeClientRunJournalIssue {
  match issue {
    @journal.Physical(physical) => Physical(physical)
    @journal.Protocol(
      @remote_site.ForeignCoordinator
      | @remote_site.ForeignSite
      | @remote_site.StaleSiteGeneration,
    ) => AuthorizationDenied
    _ => CustodyLost
  }
}

///|
fn NativeLocalPublisherBinding::placed_start_current(
  self : Self,
  host : NativeLocalHostConnection,
  reads : NativeClientJournalReadAccess,
  start : NativeClientWorkFirstStart,
  admission~ : @journal.CoordinatorResponseAdmission = ExecutionObservation,
) -> Bool {
  guard physical_equal(host, self.authority.host) else { return false }
  let current = () => self.authority.current_for(host.journal, self.request)
  if admission is @journal.ExecutionObservation {
    return start.require_current(
        host.journal,
        self.request,
        current,
        reads=Some(reads),
        observe_fresh_run=true,
      )
      is Ok(_)
  }
  start.placed_cleanup_current(
    host.journal,
    self.request,
    self.namespace_id,
    reads,
    current,
  )
}

///|
fn NativeClientWorkFirstStart::placed_cleanup_current(
  self : Self,
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  namespace_id : String,
  reads : NativeClientJournalReadAccess,
  current : () -> Bool,
) -> Bool {
  // A committed cancellation ends execution authority. The same original
  // claimed Work may still return custody of its original remote dispatch.
  guard self.observe_original_claim(
      journal,
      request,
      () => native_source_work_authorization(current()),
      reads=Some(reads),
      observe_fresh_run=true,
    )
    is Ok(run) else {
    return false
  }
  !run.cancellation_requested() ||
  journal.confirmed_save_cancellation(run, namespace_id, reads) is Ok(_)
}

///|
fn NativeLocalPublisherBinding::owns_placed_compute(
  self : Self,
  request : @remote_site.DispatchRequest,
) -> Bool {
  let (definition, _) = @remote_site.dispatch_request_task_scope(request)
  definition == @publication.publication_contract_identity(self.definition) &&
  @remote_site.dispatch_request_journal_key(request)[0] == self.authority.scope
}

///|
fn[T] NativeLocalPublisherBinding::with_placed_compute_write(
  self : Self,
  start : NativeClientWorkFirstStart,
  request : @remote_site.DispatchRequest,
  stage : (@sqlite.NativeStoreWrite) -> Result[T, NativeClientRunJournalIssue],
  admission~ : @journal.CoordinatorResponseAdmission = ExecutionObservation,
) -> Result[T, NativeLocalPublisherBindingIssue] {
  guard self.owns_placed_compute(request) else { return Err(SelectionMismatch) }
  self.with_original_borrowed_journal((host, operations, loan) => {
    let reads = Some(operations.reads)
    host.journal
    .transaction_with_reads(
      () => {
        if !self.placed_start_current(host, operations.reads, start, admission~) {
          return Err(AuthorizationDenied)
        }
        stage(loan.rows)
      },
      reads~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// Loan a delivery body only after the original Journal acknowledges its
/// outcome-unknown transition. An existing attempt must match the retained
/// delivery. The Work sends only after regaining Business.
fn NativeLocalPublisherBinding::claim_original_placed_file(
  self : Self,
  start : NativeClientWorkFirstStart,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  dispatch : @host.ClientCapturedSiteDispatch,
  site_current : (@remote_site.RemoteRetainedInputDestination) -> Bool,
) -> Result[String?, NativeLocalPublisherBindingIssue] {
  let expected_delivery = match
    self.stage_original_placed_file_delivery(start, dispatch) {
    Ok(true) => None
    // Compare the concurrent writer's envelope in the initial-send claim.
    Ok(false) => Some(dispatch.wire)
    Err(issue) => return Err(issue)
  }
  self.claim_saved_placed_file(
    start,
    coordinator,
    dispatch,
    site_current,
    expected_delivery~,
  )
}

///|
/// True means this Write saved a new delivery. False means an original is
/// already present and its exact bytes still have to be observed.
fn NativeLocalPublisherBinding::stage_original_placed_file_delivery(
  self : Self,
  start : NativeClientWorkFirstStart,
  dispatch : @host.ClientCapturedSiteDispatch,
) -> Result[Bool, NativeLocalPublisherBindingIssue] {
  if @remote_site.coordinator_dispatch_intent_kind(dispatch.admission)
    is @remote_site.ExistingDispatch {
    return Ok(false)
  }
  let request = @remote_site.coordinator_dispatch_admission_request(
    dispatch.admission,
  )
  match
    self.with_placed_compute_write(start, request, write => {
      @journal.insert_coordinator_dispatch_delivery_in_original_write(
        write,
        dispatch.admission,
        dispatch.wire,
      ).map_err(placed_delivery_journal_issue)
    }) {
    Ok(_) => Ok(true)
    Err(Journal(Physical(@sqlite.Collision))) => Ok(false)
    Err(issue) => Err(issue)
  }
}

///|
/// Confirm the exact delivery that contains the admitted receiver receipt.
/// A concurrent or unconfirmed Write grants custody only after an exact Read.
fn NativeLocalPublisherBinding::save_original_placed_file_delivery(
  self : Self,
  start : NativeClientWorkFirstStart,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  dispatch : @host.ClientCapturedSiteDispatch,
) -> Result[Unit, NativeLocalPublisherBindingIssue] {
  let request = @remote_site.coordinator_dispatch_admission_request(
    dispatch.admission,
  )
  let unconfirmed = match
    self.stage_original_placed_file_delivery(start, dispatch) {
    Ok(true) => return Ok(())
    Ok(false) => None
    Err(Journal(issue)) if issue.requires_transaction_reconciliation() =>
      Some(NativeLocalPublisherBindingIssue::Journal(issue))
    Err(OriginalOperation(_, _) as issue) => Some(issue)
    Err(issue) => return Err(issue)
  }
  match
    self.read_original_placed_dispatch(start, request, read => {
      @journal.read_coordinator_dispatch_delivery_in_original_read(
        read, coordinator, request,
      ).bind(pair => {
        if pair.1 == dispatch.wire {
          Ok(())
        } else {
          Err(@journal.StateCollision)
        }
      })
    }) {
    Ok(_) => Ok(())
    Err(issue) => Err(unconfirmed.unwrap_or(issue))
  }
}

///|
fn NativeLocalPublisherBinding::claim_saved_placed_file(
  self : Self,
  start : NativeClientWorkFirstStart,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  dispatch : @host.ClientCapturedSiteDispatch,
  site_current : (@remote_site.RemoteRetainedInputDestination) -> Bool,
  expected_delivery~ : String? = None,
) -> Result[String?, NativeLocalPublisherBindingIssue] {
  let destination = dispatch.destination
  let request = @remote_site.coordinator_dispatch_admission_request(
    dispatch.admission,
  )
  if !site_current(destination) {
    return Err(AuthorizationDenied)
  }
  let wire = match
    self.with_placed_compute_write(start, request, write => {
      @journal.claim_coordinator_initial_delivery_in_original_write(
        write,
        coordinator,
        request,
        self.authority.scope,
        destination,
        true,
        false,
        expected_delivery~,
      ).map_err(placed_delivery_journal_issue)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard wire is Some(_) else { return Ok(None) }
  // The physical Write return and current Site observation may let a
  // concurrent cancellation or authority withdrawal become visible.
  if !site_current(destination) {
    return Err(AuthorizationDenied)
  }
  match
    self.with_original_journal_read((host, operations) => {
      if self.placed_start_current(host, operations.reads, start) {
        Ok(())
      } else {
        Err(AuthorizationDenied)
      }
    }) {
    Ok(_) => Ok(wire)
    Err(issue) => Err(issue)
  }
}

///|
/// Admit the authenticated response on the underlying Run's original Write.
/// The returned record becomes available only after the physical return.
fn NativeLocalPublisherBinding::record_original_placed_file_response(
  self : Self,
  start : NativeClientWorkFirstStart,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  request : @remote_site.DispatchRequest,
  response : @remote_site.RemoteDispatchResponse,
  admission~ : @journal.CoordinatorResponseAdmission = ExecutionObservation,
) -> Result[
  @remote_site.CoordinatorDispatchIntentRecord,
  NativeLocalPublisherBindingIssue,
] {
  let (record, transition) = match
    self.with_placed_compute_write(
      start,
      request,
      write => {
        @journal.stage_coordinator_dispatch_response_in_original_write(
          write,
          coordinator,
          request,
          response,
          admission~,
        ).map_err(placed_delivery_journal_issue)
      },
      admission~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @remote_site.commit_coordinator_dispatch_transition(transition, true)
  .map(_ => record)
  .map_err(issue => {
    Journal(placed_delivery_journal_issue(@journal.Protocol(issue)))
  })
}

///|
fn[T] NativeLocalPublisherBinding::read_original_placed_dispatch(
  self : Self,
  start : NativeClientWorkFirstStart,
  request : @remote_site.DispatchRequest,
  read : (@sqlite.NativeStoreRead) -> Result[
    T,
    @journal.NativeRemoteJournalIssue,
  ],
  admission~ : @journal.CoordinatorResponseAdmission = ExecutionObservation,
) -> Result[T, NativeLocalPublisherBindingIssue] {
  guard self.owns_placed_compute(request) else { return Err(SelectionMismatch) }
  self.with_original_borrowed_journal(
    (host, operations, loan) => {
      // The Publisher already entered the SQLite Read. Reuse it for the
      // fresh Start and Coordinator observations without opening a Write.
      let prior = host.journal.publication_read_locked
      host.journal.publication_read_locked = true
      defer {
        host.journal.publication_read_locked = prior
      }
      if !self.placed_start_current(host, operations.reads, start, admission~) {
        return Err(AuthorizationDenied)
      }
      read(loan.rows.read_access()).map_err(issue => {
        Journal(placed_delivery_journal_issue(issue))
      })
    },
    snapshot=true,
  )
}
