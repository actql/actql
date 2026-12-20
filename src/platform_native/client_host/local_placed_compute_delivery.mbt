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
) -> Bool {
  physical_equal(host, self.authority.host) &&
  start.require_current(
    host.journal,
    self.request,
    () => self.authority.current_for(host.journal, self.request),
    reads=Some(reads),
    observe_fresh_run=true,
  )
  is Ok(_)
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
  stage : (@sqlite.NativeStoreWrite) -> Result[
    T,
    @journal.NativeRemoteJournalIssue,
  ],
) -> Result[T, NativeLocalPublisherBindingIssue] {
  guard self.owns_placed_compute(request) else { return Err(SelectionMismatch) }
  self.with_original_borrowed_journal((host, operations, loan) => {
    let reads = Some(operations.reads)
    host.journal
    .transaction_with_reads(
      () => {
        if !self.placed_start_current(host, operations.reads, start) {
          return Err(AuthorizationDenied)
        }
        stage(loan.rows).map_err(placed_delivery_journal_issue)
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
fn NativeLocalPublisherBinding::claim_original_placed_compute(
  self : Self,
  start : NativeClientWorkFirstStart,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  dispatch : @host.ClientCapturedSiteDispatch,
  site_current : (@remote_site.RemoteRetainedInputDestination) -> Bool,
) -> Result[String?, NativeLocalPublisherBindingIssue] {
  let destination = dispatch.destination
  let request = @remote_site.coordinator_dispatch_admission_request(
    dispatch.admission,
  )
  let expected_delivery = if @remote_site.coordinator_dispatch_intent_kind(
      dispatch.admission,
    )
    is @remote_site.NewDispatch {
    match
      self.with_placed_compute_write(start, request, write => {
        @journal.insert_coordinator_dispatch_delivery_in_original_write(
          write,
          dispatch.admission,
          dispatch.wire,
        )
      }) {
      Ok(_) => None
      // The failed insert has rolled back. Compare the concurrent writer's
      // saved envelope in the same read that grants the initial send.
      Err(Journal(Physical(@sqlite.Collision))) => Some(dispatch.wire)
      Err(issue) => return Err(issue)
    }
  } else {
    Some(dispatch.wire)
  }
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
      )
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
pub fn NativeLocalPublisherBinding::record_original_placed_compute_response(
  self : Self,
  start : NativeClientWorkFirstStart,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  request : @remote_site.DispatchRequest,
  response : @remote_site.RemoteDispatchResponse,
) -> Result[
  @remote_site.CoordinatorDispatchIntentRecord,
  NativeLocalPublisherBindingIssue,
] {
  let (record, transition) = match
    self.with_placed_compute_write(start, request, write => {
      @journal.stage_coordinator_dispatch_response_in_original_write(
        write, coordinator, request, response,
      )
    }) {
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
      if !self.placed_start_current(host, operations.reads, start) {
        return Err(AuthorizationDenied)
      }
      read(loan.rows.read_access()).map_err(issue => {
        Journal(placed_delivery_journal_issue(issue))
      })
    },
    snapshot=true,
  )
}
