///|
#export_name("clientInstalledLocalStatus")
pub fn client_installed_local_status(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : () -> Double,
) -> @js_async.Promise[Result[String, InstalledLocalRuntimeIssue]] {
  @js_async.Promise::from_async(() => {
    let parsed = @json.parse(wire) catch {
      _ => return Err(Adoption(InvalidInput))
    }
    guard installed_local_run_ref(parsed) is Some(reference) else {
      return Err(Adoption(InvalidInput))
    }
    installed_local_observe_status(lease, reference, now)
  })
}

///|
async fn installed_local_observe_status(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  now : () -> Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  match installed_local_saved_status_original(lease, reference, now()) {
    Ok(state) if state.has_published_manifest() &&
      !state.cancellation_requested() =>
      refresh_original_publication_status(
        lease.original,
        Some(lease.connection),
        LocalStatus(lease),
        reference,
        now,
      )
    other => other.bind(installed_local_project_saved_status)
  }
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
fn installed_local_saved_status_original(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  now : Double,
) -> Result[
  @installed_host.NativeClientSavedRunState,
  InstalledLocalRuntimeIssue,
] {
  InstalledPublicationStatusOwner::LocalStatus(lease).saved_status(
    reference, now,
  )
}

///|
fn InstalledPublicationStatusOwner::saved_status(
  self : Self,
  reference : InstalledLocalRunRef,
  now : Double,
) -> Result[
  @installed_host.NativeClientSavedRunState,
  InstalledLocalRuntimeIssue,
] {
  self.with_saved_run(reference, (journal, authority, selected, _) => {
    journal
    .restore_status_original_in_original_read(authority, selected, now)
    .map_err(issue => Adoption(issue))
    .bind(observed => observed.map_err(issue => SavedState(issue)))
  })
}

///|
fn[T] installed_local_with_saved_run(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  observe : (
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPolicyAuthority,
    @installed_host.NativeClientOriginalRunSelection,
    @client.ClientLocalRunInstallationData,
  ) -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  let original = lease.original
  guard lease.connection.is_open() &&
    original.journal is Some(journal) &&
    original.submission is None else {
    return Err(Adoption(Closed))
  }
  journal
  .with_original_read(_ => {
    installed_local_adopted_run(journal, reference).bind(result => {
      let (policy, installation, selected, _) = result
      let (principal, connection) = policy.subjects()
      let authority = match
        journal.admit_run_read_in_original_read(principal, connection) {
        Ok(value) => value
        Err(RunReadUnavailable) => return Err(Adoption(CustodyLost))
        Err(RunReadDenied) => return Err(Adoption(Journal(AuthorizationDenied)))
        Err(RunReadScope(issue)) => return Err(Adoption(issue))
      }
      observe(journal, authority, selected, installation)
    })
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value)
}

///|
priv enum InstalledPublicationStatusOwner {
  LocalStatus(InstalledLocalSdkLease)
  ConfiguredHttpsStatus(InstalledLocalRuntime, String, () -> Bytes?)
}

///|
fn InstalledPublicationStatusOwner::current(self : Self) -> Bool {
  match self {
    LocalStatus(lease) => lease.connection.is_open()
    ConfiguredHttpsStatus(original, _, _) => original.journal is Some(_)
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
) -> Result[T, InstalledLocalRuntimeIssue] {
  match self {
    LocalStatus(lease) =>
      installed_local_with_saved_run(lease, reference, (
        journal,
        authority,
        run,
        installation,
      ) => observe(journal, authority, run, () => Ok(installation)))
    ConfiguredHttpsStatus(original, principal, account) => {
      guard original.runtime is Some(runtime) &&
        original.configured_https_scope is Some(_) &&
        self.current() else {
        return Err(Adoption(Closed))
      }
      original
      .with_configured_https_control_read(journal => {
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
          let (authority, run, _) = selected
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
      })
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
  current_account : () -> Bytes?,
  wire : String,
  now : () -> Double,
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
    observe_configured_https_original_status(
      original,
      None,
      ConfiguredHttpsStatus(original, authenticated_principal, current_account),
      reference,
      now,
    ).map_err(issue => {
      configured_https_run_read_issue(issue, "RunStateObservationUnavailable")
    })
  })
}

///|
async fn observe_configured_https_original_status(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  owner : InstalledPublicationStatusOwner,
  reference : InstalledLocalRunRef,
  now : () -> Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  if original.retained_carrier_cleanup is Some(submission) &&
    submission.work_failure is Some(failure) &&
    failure.retained_carrier_run_definition() == Some(reference.definition_cid) {
    // The saved unpublished observation has no Result index to refresh.
    // Query it without opening or returning the parked task's Store loan.
    return owner
      .saved_status(reference, now())
      .bind(installed_local_project_saved_status)
  }
  refresh_original_publication_status(
    original, connection, owner, reference, now,
  )
}

///|
fn configured_https_run_read_issue(
  issue : InstalledLocalRuntimeIssue,
  fallback : String,
) -> (String, InstalledLocalRuntimeIssue) {
  let code = match issue {
    Adoption(Journal(AuthorizationDenied)) => "ClientConnectionDenied"
    _ => fallback
  }
  (code, issue)
}

///|
/// The read-only reconciliation of an ordinary Run uses the same original
/// saved observation as Local. This entry never claims or resumes Model Work.
#export_name("clientInstalledConfiguredHttpsReconcile")
pub fn client_installed_configured_https_reconcile(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account : () -> Bytes?,
  wire : String,
  now : Double,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  let parsed = @json.parse(wire) catch {
    _ => return Err(("RunStateObservationUnavailable", Adoption(InvalidInput)))
  }
  guard installed_local_run_ref(parsed) is Some(reference) else {
    return Err(("RunStateObservationUnavailable", Adoption(InvalidInput)))
  }
  ConfiguredHttpsStatus(original, authenticated_principal, current_account)
  .saved_status(reference, now)
  .bind(installed_local_project_saved_status)
  .map_err(issue => {
    configured_https_run_read_issue(issue, "RunStateObservationUnavailable")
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
async fn refresh_original_publication_status(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  owner : InstalledPublicationStatusOwner,
  reference : InstalledLocalRunRef,
  now : () -> Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard original.runtime is Some(runtime) &&
    original.journal is Some(journal) &&
    original.saved_read is None else {
    return Err(SavedRead(ReadPending))
  }
  let read : InstalledLocalSavedRead = {
    connection,
    publication_store: local_store_access(),
    running: true,
    terminal: None,
  }
  original.saved_read = Some(read)
  let live = match owner {
    ConfiguredHttpsStatus(_, _, _) if original.submission is Some(active) =>
      Some(active)
    _ => original.retained_carrier_cleanup
  }
  let store = live
    .map(submission => submission.publication_store)
    .unwrap_or(read.publication_store)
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
          owner
          .with_saved_run(reference, (capture, _, _, _) => {
            write(capture).map_err(issue => Adoption(issue))
          })
          .map_err(installed_local_status_scope_issue)
        },
        observe: (project, _) => {
          owner
          .with_saved_run(reference, (capture, authority, selected, install) => {
            let opened = match store.store {
              Some(actual) => Ok(actual)
              None =>
                install().bind(installation => {
                  store
                  .open(
                    runtime,
                    capture,
                    installation,
                    original.root_primitives,
                  )
                  .map_err(issue => Submission(issue))
                })
            }
            opened.bind(actual => {
              guard store.operation is Some(operation) else {
                return Err(Adoption(CustodyLost))
              }
              Ok(project(capture, authority, selected, actual, operation))
            })
          })
          .map_err(installed_local_status_scope_issue)
          .bind(value => value)
        },
        store: () => store.store,
        current: () => owner.current(),
        now,
        fund: (retained, working) => {
          let fund = (capture : @installed_host.NativeLocalJournalCapture) => {
            capture.fund_saved_result_read_metadata(retained, working)
          }
          (match owner {
            ConfiguredHttpsStatus(_, _, _) =>
              original.with_configured_https_control_read(fund)
            LocalStatus(_) => journal.with_original_read(_ => fund(journal))
          }).unwrap_or(false)
        },
      },
    )
    .map(reply => reply.0)
    .map_err(issue => {
      match issue {
        @host.StatusAccessDenied => Adoption(Journal(AuthorizationDenied))
        _ => SavedState(Unavailable)
      }
    })
  original.return_saved_read(read, reply)
}
