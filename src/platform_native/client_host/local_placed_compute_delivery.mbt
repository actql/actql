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
fn[T] NativeLocalPublisherBinding::with_placed_compute_write(
  self : Self,
  start : NativeClientWorkFirstStart,
  request : @remote_site.DispatchRequest,
  stage : (@sqlite.NativeStoreWrite) -> Result[
    T,
    @journal.NativeRemoteJournalIssue,
  ],
) -> Result[T, NativeLocalPublisherBindingIssue] {
  let (definition, _) = @remote_site.dispatch_request_task_scope(request)
  guard definition ==
    @publication.publication_contract_identity(self.definition) &&
    @remote_site.dispatch_request_journal_key(request)[0] ==
    self.authority.scope else {
    return Err(SelectionMismatch)
  }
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
/// Persist the dispatch chosen from the captured Work under that Work's
/// original adopted Journal. No send is authorized by staging alone.
pub fn NativeLocalPublisherBinding::record_original_placed_compute_delivery(
  self : Self,
  start : NativeClientWorkFirstStart,
  dispatch : @host.ClientCapturedSiteDispatch,
) -> Result[Unit, NativeLocalPublisherBindingIssue] {
  let request = @remote_site.coordinator_dispatch_admission_request(
    dispatch.admission,
  )
  self.with_placed_compute_write(start, request, write => {
    @journal.insert_coordinator_dispatch_delivery_in_original_write(
      write,
      dispatch.admission,
      dispatch.wire,
    )
  })
}

///|
/// Withhold physical delivery until the original Journal acknowledges its
/// outcome-unknown transition. A refusal or lost Write return leaves the
/// original dispatch for reconciliation, without starting another send.
pub async fn[Reply] NativeLocalPublisherBinding::send_original_placed_compute(
  self : Self,
  start : NativeClientWorkFirstStart,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  request : @remote_site.DispatchRequest,
  destination : @remote_site.RemoteRetainedInputDestination,
  site_current : (@remote_site.RemoteRetainedInputDestination) -> Bool,
  send : async (String) -> Reply noraise,
) -> Result[Reply?, NativeLocalPublisherBindingIssue] noraise {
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
      )
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard wire is Some(body) else { return Ok(None) }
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
    Ok(_) => Ok(Some(send(body)))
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
