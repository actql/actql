///|
#export_name("clientInstalledLocalStatus")
pub fn client_installed_local_status(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : () -> Double,
  ports : InstalledLocalCheckpointPorts,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    let parsed = @json.parse(wire) catch {
      _ => return Err(installed_run_status_public_issue(Adoption(InvalidInput)))
    }
    guard installed_local_run_ref(parsed) is Some(reference) else {
      return Err(installed_run_status_public_issue(Adoption(InvalidInput)))
    }
    read_authorized_installed_status(
      LocalStatus(lease, None),
      reference,
      now,
      ports,
    ).map_err(installed_run_status_public_issue)
  })
}

///|
fn installed_local_project_saved_status(
  observed : @installed_host.NativeClientSavedRunState,
) -> Result[String, InstalledLocalRuntimeIssue] {
  if !observed.has_published_manifest() {
    return Ok(observed.wire())
  }
  match @host.client_status_journal_only_wire(observed.wire()) {
    Some(projected) => Ok(projected)
    None => Err(Adoption(Encoding))
  }
}

///|
fn InstalledPublicationStatusOwner::saved_status(
  self : Self,
  reference : InstalledLocalRunRef,
  now : Double,
  reconcile_unobserved_start~ : Bool = false,
  observe_selection~ : ((@installed_host.NativeClientOriginalRunSelection) -> Unit)? = None,
) -> Result[
  Result[
    @installed_host.NativeClientSavedRunState,
    @installed_host.NativeClientSavedRunStateIssue,
  ],
  InstalledLocalRuntimeIssue,
] {
  let (original, owner, current_peer) = match self {
    LocalStatus(lease, _) =>
      (lease.original, self, () => lease.connection.is_open())
    ConfiguredHttpsStatus(original, principal, account, transfer) => {
      let selected_account = Ref(None)
      let read_account = () => {
        let wire = account()
        selected_account.val = wire
        wire
      }
      (
        original,
        ConfiguredHttpsStatus(original, principal, read_account, transfer),
        () => selected_account.val is Some(wire) && account() == Some(wire),
      )
    }
  }
  let restore = (
    journal : @installed_host.NativeLocalJournalCapture,
    authority : @installed_host.NativeLocalPolicyAuthority,
    selected : @installed_host.NativeClientOriginalRunSelection,
  ) => {
    journal
    .restore_status_original_in_original_read(
      authority,
      selected,
      now,
      reconcile_unobserved_start~,
    )
    .map_err(issue => Adoption(issue))
  }
  original
  .with_checkpoint_maintenance(recovery => {
    owner.with_saved_run(reference, (journal, authority, selected, _) => {
      let first = restore(journal, authority, selected)
      if first is Ok(Ok(state)) &&
        state.owner_observation() is Some(observed) &&
        (
          observed.status == @publication.WaitingCheckpoint ||
          (
            observed.status == @publication.Cancelled &&
            observed.physical_stop_confirmed &&
            state.cancellation_requested()
          )
        ) &&
        original.runtime is Some(runtime) {
        return original
          .recover_installed_checkpoint_reviews_in_original_read(
            journal,
            runtime,
            () => {
              let policy = match owner {
                LocalStatus(_, _) =>
                  journal.bind_adopted_sdk_run_policy_in_original_read()
                ConfiguredHttpsStatus(_, _, _, _) =>
                  journal.bind_configured_https_read_policy_in_original_read(
                    authority,
                  )
              }
              policy.map(value => Some(value)).map_err(issue => Adoption(issue))
            },
            now,
            recovery,
            selected=Some((selected, authority, current_peer)),
          )
          .bind(retired => first.map(saved => (saved, selected, retired)))
      }
      first.map(saved => (saved, selected, false))
    })
  })
  .bind(pair => {
    let (saved, selected, retired) = pair
    if retired {
      return owner.with_saved_run(reference, (journal, authority, selected, _) => {
        restore(journal, authority, selected).map(saved => {
          if saved is Ok(_) && observe_selection is Some(observe) {
            observe(selected)
          }
          saved
        })
      })
    }
    if saved is Ok(_) && observe_selection is Some(observe) {
      observe(selected)
    }
    Ok(saved)
  })
}

///|
fn[T] installed_local_with_saved_run(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  transfer : @installed_host.NativeLocalReadTransfer?,
  observe : (
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPolicyAuthority,
    @installed_host.NativeClientOriginalRunSelection,
    @client.ClientLocalRunInstallationData,
    Int64,
  ) -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  let original = lease.original
  guard lease.connection.is_open() else { return Err(Adoption(Closed)) }
  original
  .with_installed_source_control_read(
    journal => {
      installed_local_adopted_run(journal, reference).bind(result => {
        let (policy, installation, selected, revision) = result
        let (principal, connection) = policy.subjects()
        let authority = match
          journal.admit_run_read_in_original_read(principal, connection) {
          Ok(value) => value
          Err(RunReadUnavailable) => return Err(Adoption(CustodyLost))
          Err(RunReadDenied) =>
            return Err(Adoption(Journal(AuthorizationDenied)))
          Err(RunReadScope(issue)) => return Err(Adoption(issue))
        }
        observe(journal, authority, selected, installation, revision)
      })
    },
    transfer~,
  )
  .map_err(issue => Adoption(issue))
  .bind(value => value)
}

///|
priv enum InstalledPublicationStatusOwner {
  LocalStatus(InstalledLocalSdkLease, @installed_host.NativeLocalReadTransfer?)
  ConfiguredHttpsStatus(
    InstalledLocalRuntime,
    String,
    () -> Bytes?,
    @installed_host.NativeLocalReadTransfer?,
  )
}

///|
fn InstalledPublicationStatusOwner::current(self : Self) -> Bool {
  match self {
    LocalStatus(lease, _) => lease.connection.is_open()
    ConfiguredHttpsStatus(original, _, _, _) => original.journal is Some(_)
  }
}

///|
fn[T] InstalledPublicationStatusOwner::with_saved_run(
  self : Self,
  reference : InstalledLocalRunRef,
  observe : (
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPolicyAuthority,
    @installed_host.NativeClientOriginalRunSelection,
    () -> Result[
      @client.ClientLocalRunInstallationData,
      InstalledLocalRuntimeIssue,
    ],
  ) -> Result[T, InstalledLocalRuntimeIssue],
  observe_revision~ : (Int64) -> Unit = _ => (),
) -> Result[T, InstalledLocalRuntimeIssue] {
  if self
    is (LocalStatus(_, Some(read)) | ConfiguredHttpsStatus(_, _, _, Some(read))) &&
    !read.matches(reference.definition_cid, None) {
    return Err(Adoption(Journal(AuthorizationDenied)))
  }
  match self {
    LocalStatus(lease, transfer) =>
      installed_local_with_saved_run(lease, reference, transfer, (
        journal,
        authority,
        run,
        installation,
        revision,
      ) => {
        observe_revision(revision)
        observe(journal, authority, run, () => Ok(installation))
      })
    ConfiguredHttpsStatus(original, principal, account, transfer) => {
      guard original.runtime is Some(runtime) &&
        original.configured_https_scope is Some(_) &&
        self.current() else {
        return Err(Adoption(Closed))
      }
      original
      .with_installed_source_control_read(
        journal => {
          guard account() is Some(wire) else {
            return Err(Adoption(Journal(AuthorizationDenied)))
          }
          journal
          .select_configured_https_saved_run_in_original_read(
            principal,
            wire,
            reference.namespace_id,
            reference.scope,
            reference.definition_cid,
          )
          .map_err(issue => Adoption(issue))
          .bind(selected => {
            let (authority, run, revision) = selected
            observe_revision(revision)
            observe(journal, authority, run, () => {
              journal
              .bind_configured_https_read_policy_in_original_read(authority)
              .bind(policy => {
                guard policy.sdk_publication_store() is Some(installation) else {
                  return Err(CustodyLost)
                }
                journal
                .bind_adopted_sdk_runtime_in_original_read(
                  runtime,
                  policy,
                  https_authority=Some(authority),
                )
                .map(_ => installation)
              })
              .map_err(issue => Adoption(issue))
            })
          })
        },
        transfer~,
      )
      .map_err(issue => Adoption(issue))
      .bind(value => value)
    }
  }
}

///|
#export_name("clientInstalledConfiguredHttpsStatus")
pub fn client_installed_configured_https_status(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  realization : String,
  current_account : () -> Bytes?,
  wire : String,
  now : () -> Double,
  ports : InstalledLocalCheckpointPorts,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    let parsed = @json.parse(wire) catch {
      _ =>
        return Err(("RunStateObservationUnavailable", Adoption(InvalidInput)))
    }
    guard original.configured_https_scope is Some(_) &&
      installed_local_run_ref(parsed) is Some(reference) else {
      return Err(("RunStateObservationUnavailable", Adoption(InvalidInput)))
    }
    read_authorized_installed_status(
      ConfiguredHttpsStatus(
        original,
        authenticated_principal,
        current_account,
        None,
      ),
      reference,
      now,
      ports,
      realization=Some(realization),
    ).map_err(installed_run_status_public_issue)
  })
}

///|
async fn read_authorized_installed_status(
  owner : InstalledPublicationStatusOwner,
  reference : InstalledLocalRunRef,
  now : () -> Double,
  ports : InstalledLocalCheckpointPorts,
  realization~ : String? = None,
) -> Result[String, InstalledLocalRuntimeIssue] {
  let (original, connection, _) = owner.read_authorization_context()
  let contended = Ref(None)
  let authorization : InstalledStatusAuthorization[InstalledLocalReadLoan] = {
    loan: None,
  }
  defer ignore(authorization.release(InstalledLocalReadLoan::release))
  let reply = while true {
    match
      read_installed_status_step(
        original,
        connection,
        owner,
        reference,
        now,
        ports,
        authorization,
        contended,
        realization~,
      ) {
      Ok(Some(wire)) => break Ok(wire)
      Err((_, issue)) => break Err(issue)
      Ok(None) => {
        let journal = contended.val.unwrap()
        let returned = wait_for_saved_status_store_return(
          original, journal, reference,
        )
        if returned is Err(issue) {
          break Err(issue)
        }
      }
    }
  } nobreak {
    Err(Adoption(Closed))
  }
  installed_operation_with_return(
    reply,
    installed_read_return_result(
      authorization.release(InstalledLocalReadLoan::release),
    ),
  )
}

///|
priv struct InstalledStatusAuthorization[Loan] {
  mut loan : Loan?
}

///|
fn[Loan] InstalledStatusAuthorization::release(
  self : Self[Loan],
  release : (Loan) -> Bool,
) -> Bool {
  match self.loan {
    None => true
    Some(loan) => {
      self.loan = None
      release(loan)
    }
  }
}

///|
/// Keep the answer across polls. Each observation still enters a fresh
/// original Read with its own current Account check.
async fn[Loan] InstalledStatusAuthorization::observe(
  self : Self[Loan],
  acquire : async () -> Result[Loan, InstalledLocalRuntimeIssue] noraise,
  read : async (Loan) -> Result[String, (String, InstalledLocalRuntimeIssue)],
  release : (Loan) -> Bool,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  let loan = match self.loan {
    Some(loan) => loan
    None =>
      match acquire() {
        Ok(loan) => {
          self.loan = Some(loan)
          loan
        }
        Err(issue) => return Err(("authorization", issue))
      }
  }
  let result = read(loan)
  if result is Err((stage, Adoption(OriginalReadContended) as issue)) {
    installed_operation_with_return(
      Err(issue),
      installed_read_return_result(self.release(release)),
    ).map_err(returned => (stage, returned))
  } else {
    result
  }
}

///|
/// Use the same live authorization for status and for successive wait reads.
/// Only actual Read contention releases it before the original Read returns.
async fn read_installed_status_step(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  owner : InstalledPublicationStatusOwner,
  reference : InstalledLocalRunRef,
  now : () -> Double,
  ports : InstalledLocalCheckpointPorts,
  authorization : InstalledStatusAuthorization[InstalledLocalReadLoan],
  contended : Ref[@installed_host.NativeLocalJournalCapture?],
  realization~ : String?,
) -> Result[String?, (String, InstalledLocalRuntimeIssue)] {
  if contended.val is Some(journal) {
    if original.installed_read_return_issue(journal) is Some(issue) {
      return Err(("watch", Adoption(issue)))
    }
    if journal.original_read_is_entered() ||
      original.select_status_store_loan(reference) is StatusStoreOwnerPending {
      return Ok(None)
    }
    contended.val = None
  }
  let journal = original.journal
  let (_, authorization_connection, https) = owner.read_authorization_context()
  let result = authorization.observe(
    () => {
      original.acquire_read_transfer(
        authorization_connection,
        https,
        reference.definition_cid,
        Some(reference.scope),
        None,
        ports.decide,
      )
    },
    loan => {
      guard original.journal is Some(current) &&
        physical_equal(current, loan.journal) else {
        return Err(("watch", Adoption(Closed)))
      }
      let selected = owner.with_selected_transfer(loan.transfer)
      observe_installed_original_status(
        original,
        connection,
        selected,
        reference,
        now,
        ports,
        realization~,
      )
    },
    InstalledLocalReadLoan::release,
  )
  if result is Err((stage, Adoption(OriginalReadContended))) &&
    journal is Some(journal) {
    if original.installed_read_return_issue(journal) is Some(issue) {
      return Err((stage, Adoption(issue)))
    }
    contended.val = Some(journal)
    return Ok(None)
  }
  result.map(wire => Some(wire))
}

///|
async fn InstalledPublicationStatusOwner::observe_saved_model_status(
  self : Self,
  reference : InstalledLocalRunRef,
  now : () -> Double,
  ports : InstalledLocalCheckpointPorts,
  realization : String?,
  reconcile_unobserved_start~ : Bool = false,
) -> Result[
  (
    @installed_host.NativeSavedRunStatusObservation,
    @installed_host.NativeClientOriginalRunSelection?,
  ),
  InstalledLocalRuntimeIssue,
] noraise {
  let read = () => {
    let selected = Ref(None)
    self
    .saved_status(
      reference,
      now(),
      reconcile_unobserved_start~,
      observe_selection=Some(run => selected.val = Some(run)),
    )
    .bind(saved => {
      @installed_host.native_saved_run_status_observation(saved)
      .map(observation => (observation, selected.val))
      .map_err(issue => SavedState(issue))
    })
  }
  let first = read()
  guard first is Ok((@installed_host.RetainedStatus(_), Some(original))) else {
    return first
  }
  let completed = self.complete_observed_model(original, realization, ports)
  @installed_host.reobserve_after_model_completion(first, completed, read)
}

///|
async fn observe_installed_original_status(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  owner : InstalledPublicationStatusOwner,
  reference : InstalledLocalRunRef,
  now : () -> Double,
  ports : InstalledLocalCheckpointPorts,
  realization~ : String? = None,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  let observation = owner.observe_saved_model_status(
    reference, now, ports, realization,
  )
  let (observation, selected) = match observation {
    Ok(value) => value
    Err(SavedState(Unavailable) as issue) =>
      return Err(("journal_selection", issue))
    Err(issue) => return Err(("watch", issue))
  }
  project_installed_status_observation(
    original, connection, owner, reference, now, observation,
  ).map(reply => {
    let (wire, observed_owner) = reply
    if observed_owner is Some(fact) {
      observe_installed_owner_fact(
        original,
        reference,
        fact,
        selected.bind(run => run.selected_rows()),
      )
    }
    wire
  })
}

///|
/// Only a fresh observation of the original Store can confirm Result
/// availability. Status and the reconciliation reply use the same Read.
async fn project_installed_status_observation(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  owner : InstalledPublicationStatusOwner,
  reference : InstalledLocalRunRef,
  now : () -> Double,
  observation : @installed_host.NativeSavedRunStatusObservation,
) -> Result[
  (String, @publication.RunOwnerObservation?),
  (String, InstalledLocalRuntimeIssue),
] noraise {
  match observation {
    @installed_host.RetainedStatus(state) =>
      installed_local_project_saved_status(state)
      .map(wire => (wire, state.owner_observation()))
      .map_err(issue => ("watch", issue))
    @installed_host.ReadPublishedStatus(_)
    | @installed_host.ReadModelTerminalStatus => {
      let observed_owner = Ref(None)
      refresh_original_publication_status(
        original,
        connection,
        owner,
        reference,
        now,
        observation is @installed_host.ReadPublishedStatus(_),
        observe_owner=fact => observed_owner.val = Some(fact),
      ).map(wire => (wire, observed_owner.val))
    }
  }
}

///|
fn observe_installed_owner_fact(
  original : InstalledLocalRuntime,
  reference : InstalledLocalRunRef,
  observation : @publication.RunOwnerObservation,
  selected_rows : Int32?,
) -> Unit {
  guard original.journal is Some(journal) &&
    journal.installed_run_observation() is Some(observer) else {
    return
  }
  (observer.emit)(
    {
      namespace_id: reference.namespace_id,
      authority_scope_cid: reference.scope,
      definition_cid: reference.definition_cid,
    },
    ObservedOwner(observation, selected_rows),
  )
  journal.flush_observation_callbacks()
}

///|
fn installed_run_status_public_issue(
  issue : InstalledLocalRuntimeIssue,
) -> (String, InstalledLocalRuntimeIssue) {
  match issue.primary_operation_issue() {
    Adoption(Journal(ForeignRun)) => ("RunStateAccessDenied", issue)
    _ =>
      installed_run_read_public_issue(issue, "RunStateObservationUnavailable")
  }
}

///|
fn installed_run_read_public_issue(
  issue : InstalledLocalRuntimeIssue,
  fallback : String,
) -> (String, InstalledLocalRuntimeIssue) {
  let code = match issue.primary_operation_issue() {
    Adoption(Journal(AuthorizationDenied)) => "ClientConnectionDenied"
    Submission(SourceWork(original)) if original.is_restored_execution_capacity_refusal() =>
      "ACTQL_E_EXECUTION_LIMIT"
    _ => fallback
  }
  (code, issue)
}

///|
fn installed_reconcile_public_issue(
  issue : InstalledLocalRuntimeIssue,
) -> (String, InstalledLocalRuntimeIssue) {
  match issue.primary_operation_issue() {
    EffectCheckpointAnswer(original) if original.public_application_refusal()
      is Some(refusal) => (refusal.code(), issue)
    _ =>
      installed_run_read_public_issue(issue, "RunStateObservationUnavailable")
  }
}

///|
/// Adopt the authenticated peer's lease on the same Host for reconciliation.
#export_name("clientInstalledConfiguredHttpsReconcile")
pub fn client_installed_configured_https_reconcile(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account : (String) -> Bytes?,
  wire : String,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
  realization : String,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) &&
      original.connections.connect() is Some(connection) else {
      return Err(("RunStateObservationUnavailable", Adoption(Closed)))
    }
    defer original.return_checkpoint_work_connection(connection)
    let lease = { original, connection, owns_runtime: false, }
    lease
    .reconcile_original_run(
      ConfiguredHttpsStatus(
        original,
        authenticated_principal,
        () => current_account(authenticated_principal),
        None,
      ),
      wire,
      now,
      yield_turn,
      ports,
      @installed_host.ConfiguredHttpsCheckpointAnswer(
        authenticated_principal, current_account, realization,
      ),
    )
    .map_err(installed_reconcile_public_issue)
  })
}

///|
fn installed_local_status_scope_issue(
  issue : InstalledLocalRuntimeIssue,
) -> @host.ClientStatusIssue[@installed_host.NativeClientStatusCause] {
  match issue {
    Adoption(Journal(AuthorizationDenied)) => @host.StatusAccessDenied
    Adoption(issue) =>
      @host.StatusJournalFailure(@installed_host.StatusAdoption(issue))
    _ => @host.StatusOriginalUnavailable
  }
}

///|
priv enum InstalledStatusStoreLoan {
  ObservationReadStore
  BorrowStatusStore(InstalledLocalStoreAccess)
  StatusStoreOwnerPending
  StatusStoreOwnerUnavailable
}

///|
fn InstalledLocalRuntime::select_status_store_loan(
  self : Self,
  reference : InstalledLocalRunRef,
) -> InstalledStatusStoreLoan {
  // An existing delivery owns its own Store and decides if it can lend it.
  if self.saved_read is Some(_) {
    return ObservationReadStore
  }
  let active = match self.active_run_control_store() {
    Some(_) as active => active
    None => self.retained_carrier_bound_store()
  }
  guard active is Some(store) else { return ObservationReadStore }
  guard store.operation is Some(operation) else {
    return StatusStoreOwnerUnavailable
  }
  match
    operation.status_store_loan(
      reference.namespace_id,
      reference.scope,
      reference.definition_cid,
    ) {
    StatusStoreReadable => BorrowStatusStore(store)
    StatusStoreAwaitingReturn => StatusStoreOwnerPending
    StatusStoreUnavailable => StatusStoreOwnerUnavailable
  }
}

///|
fn select_saved_run_observation_store(
  original : InstalledLocalRuntime,
  reference : InstalledLocalRunRef,
) -> Result[
  (@installed_host.NativeLocalPackagedRuntime, InstalledLocalStoreAccess?),
  InstalledLocalRuntimeIssue,
] {
  guard original.runtime is Some(runtime) && original.journal is Some(_) else {
    return Err(SavedRead(ReadPending))
  }
  let borrowed = match original.select_status_store_loan(reference) {
    ObservationReadStore => None
    BorrowStatusStore(store) => Some(store)
    // The existing status step releases its authorization loan and lets the
    // public wait loop observe its own deadline while the original Read returns.
    StatusStoreOwnerPending => return Err(Adoption(OriginalReadContended))
    StatusStoreOwnerUnavailable =>
      return Err(Adoption(OriginalResourceScopePending))
  }
  Ok((runtime, borrowed))
}

///|
async fn wait_for_saved_status_store_return(
  original : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  reference : InstalledLocalRunRef,
) -> Result[Unit, InstalledLocalRuntimeIssue] noraise {
  original.await_installed_original_read_return(journal, () => {
    !(original.select_status_store_loan(reference) is StatusStoreOwnerPending)
  }) catch {
    _ => Err(Adoption(OriginalReadContended))
  }
}

///|
fn InstalledLocalStoreAccess::open_saved_run_observation(
  self : Self,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  capture : @installed_host.NativeLocalJournalCapture,
  install : () -> Result[
    @client.ClientLocalRunInstallationData,
    InstalledLocalRuntimeIssue,
  ],
  root_primitives : @local_filesystem.LocalRootPrimitives,
) -> Result[
  (@local_store.Store, @installed_host.NativeLocalStoreOperation),
  InstalledLocalRuntimeIssue,
] {
  let opened = match self.store {
    Some(actual) => Ok(actual)
    None =>
      install().bind(installation => {
        self
        .open(runtime, capture, installation, root_primitives)
        .map_err(issue => Submission(issue))
      })
  }
  opened.bind(actual => {
    guard self.operation is Some(operation) else {
      return Err(Adoption(CustodyLost))
    }
    Ok((actual, operation))
  })
}

///|
fn installed_local_status_store_issue(
  issue : @host.ClientStatusIssue[@installed_host.NativeClientStatusCause],
) -> (String, InstalledLocalRuntimeIssue) {
  match issue {
    StatusAccessDenied => ("watch", Adoption(Journal(AuthorizationDenied)))
    StatusObservationFailure(StatusAdoption(OriginalReadContended)) =>
      ("store_observation", Adoption(OriginalReadContended))
    StatusOriginalUnavailable =>
      ("store_original_unavailable", SavedState(Unavailable))
    StatusForeignOriginal => ("store_foreign_original", SavedState(Unavailable))
    StatusJournalFailure(_) =>
      ("store_journal_failure", SavedState(Unavailable))
    StatusCommitUnknown(_) => ("store_commit_unknown", SavedState(Unavailable))
    _ => ("store_observation", SavedState(Unavailable))
  }
}

///|
async fn refresh_original_publication_status(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  owner : InstalledPublicationStatusOwner,
  reference : InstalledLocalRunRef,
  now : () -> Double,
  published : Bool,
  observe_owner~ : (@publication.RunOwnerObservation) -> Unit,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] noraise {
  let (runtime, borrowed) = match
    select_saved_run_observation_store(original, reference) {
    Ok(value) => value
    Err(issue) => return Err(("watch", issue))
  }
  // Status may use a published Store during terminal cleanup. Its loan
  // cannot perform a Write or return the delivery's retained Store.
  let (read, owned) = match
    original.acquire_saved_read(connection, read => {
      published && !read.running && read.terminal is Some(_)
    }) {
    Ok(value) => value
    Err(issue) => return Err(("watch", issue))
  }
  let store = borrowed.unwrap_or(read.publication_store)
  let reply = @installed_host.native_local_status_saved_run(
      reference.namespace_id,
      {
        read: receive => {
          owner
          .with_saved_run(reference, (capture, authority, selected, _) => {
            Ok(receive(capture, authority, selected))
          })
          .map_err(installed_local_status_scope_issue)
          .bind(value => value)
        },
        write: write => {
          guard owned else { return Err(@host.StatusOriginalUnavailable) }
          owner
          .with_saved_run(reference, (capture, _, _, _) => {
            write(capture).map_err(issue => Adoption(issue))
          })
          .map_err(installed_local_status_scope_issue)
        },
        observe: (project, _) => {
          owner
          .with_saved_run(reference, (capture, authority, selected, install) => {
            store
            .open_saved_run_observation(
              runtime,
              capture,
              install,
              original.root_primitives,
            )
            .map(opened => {
              project(capture, authority, selected, opened.0, opened.1)
            })
          })
          .map_err(issue => {
            // This port has not returned evidence for a status Write.
            match issue {
              Adoption(OriginalReadContended) =>
                @host.StatusObservationFailure(
                  @installed_host.StatusAdoption(OriginalReadContended),
                )
              _ => installed_local_status_scope_issue(issue)
            }
          })
          .bind(value => value)
        },
        store: () => store.store,
        current: () => owner.current(),
        now,
        fund: (retained, working) => {
          let fund = (capture : @installed_host.NativeLocalJournalCapture) => {
            capture.fund_saved_result_read_metadata(retained, working)
          }
          original.with_installed_source_control_read(fund).unwrap_or(false)
        },
      },
      observe_owner=Some(observe_owner),
    )
    .map(reply => reply.0)
    .map_err(installed_local_status_store_issue)
  let (stage, reply) = match reply {
    Ok(wire) => ("watch", Ok(wire))
    Err((stage, issue)) => (stage, Err(issue))
  }
  let returned = if owned {
    original.return_saved_read(read, reply)
  } else {
    reply
  }
  returned.map_err(issue => (stage, issue))
}
