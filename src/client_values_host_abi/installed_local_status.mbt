///|
#export_name("clientInstalledLocalStatus")
pub fn client_installed_local_status(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  guard installed_local_run_ref(parsed) is Some(reference) else {
    return Err(Adoption(InvalidInput))
  }
  installed_local_saved_status_original(lease, reference, now).bind(
    installed_local_project_saved_status,
  )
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
  installed_local_with_saved_run(lease, reference, (
    journal,
    authority,
    selected,
    _,
  ) => {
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
async fn installed_local_refresh_publication_status(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  now : () -> Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  let original = lease.original
  guard original.runtime is Some(runtime) && original.saved_read is None else {
    return Err(SavedRead(ReadPending))
  }
  let read : InstalledLocalSavedRead = {
    connection: lease.connection,
    publication_store: local_store_access(),
    running: true,
    terminal: None,
  }
  original.saved_read = Some(read)
  let store = read.publication_store
  let clock : @host.ClientStatusClock[@installed_host.NativeClientStatusCause] = {
    read: _ => Ok(now().to_int64()),
  }
  let observation : @host.ClientStatusObservationPort[
    @host.ClientSavedSubmissionSnapshot,
    @installed_host.NativeClientStatusEvidence,
    @installed_host.NativeClientStatusCause,
  ] = {
    authorize: () => {
      if lease.connection.is_open() {
        Ok(())
      } else {
        Err(@host.StatusAccessDenied)
      }
    },
    observe: (_, sample) => {
      installed_local_with_saved_run(lease, reference, (
        capture,
        authority,
        selected,
        installation,
      ) => {
        let opened = match store.store {
          Some(actual) => Ok(actual)
          None =>
            store.open(runtime, capture, installation, original.root_primitives)
        }
        opened
        .map_err(issue => Submission(issue))
        .bind(actual => {
          guard store.operation is Some(operation) else {
            return Err(Adoption(CustodyLost))
          }
          Ok(
            capture.observe_status_original_in_original_read(
              authority,
              selected,
              actual,
              reference.namespace_id,
              operation,
              sample,
            ),
          )
        })
      })
      .map_err(installed_local_status_scope_issue)
      .bind(value => value)
    },
    current: evidence => {
      guard store.store is Some(actual) else {
        return Err(@host.StatusOriginalUnavailable)
      }
      evidence
      .check_store(actual, reference.namespace_id)
      .map_err(@installed_host.native_status_journal_issue)
    },
    release: _ => Ok(()),
  }
  let journal : @host.ClientOperationJournal[
    @host.ClientStatusReadPurpose[Unit],
    @host.ClientSavedStatusOriginal,
    Unit,
    @installed_host.NativeClientStatusEvidence,
    Unit,
    @installed_host.NativeClientStatusCause,
    @host.ClientStatusIssue[@installed_host.NativeClientStatusCause],
  ] = {
    read_original: _ => {
      installed_local_with_saved_run(lease, reference, (
        capture,
        authority,
        selected,
        _,
      ) => {
        capture
        .read_saved_submission_original_in_original_read(
          authority,
          selected,
          now(),
        )
        .map_err(issue => Adoption(issue))
      })
      .map_err(installed_local_status_scope_issue)
      .bind(snapshot => {
        snapshot.map_err(@installed_host.native_status_journal_issue)
      })
      .bind(snapshot => {
        guard snapshot is Some(snapshot) else {
          return Err(@host.StatusOriginalUnavailable)
        }
        Ok({
          original: { snapshot, stopped: None, matched_owner: false, },
          stamp: None,
        })
      })
    },
    compare_exchange: (plan, evidence) => {
      @installed_host.compare_exchange_native_journal_plan(
        write => {
          installed_local_with_saved_run(lease, reference, (capture, _, _, _) => {
            write(capture).map_err(issue => Adoption(issue))
          }).map_err(installed_local_status_scope_issue)
        },
        plan,
        () => {
          match store.store {
            Some(actual) => evidence.check_store(actual, reference.namespace_id)
            None => Err(@installed_host.CustodyLost)
          }
        },
        issue => {
          @installed_host.StatusSavedState(@installed_host.Journal(issue))
        },
        issue => {
          if issue is StatusJournalFailure(cause) {
            Some(cause)
          } else {
            None
          }
        },
      )
    },
    read_attempt: (_, _, _) => Ok(false),
  }
  let reply = @host.client_status_saved_run(
    journal,
    observation,
    clock,
    (retained, working) => {
      installed_local_with_saved_run(lease, reference, (capture, _, _, _) => {
        Ok(capture.fund_saved_result_read_metadata(retained, working))
      }).unwrap_or(false)
    },
    (_, _) => true,
  ).map_err(issue => {
    match issue {
      @host.StatusAccessDenied => Adoption(Journal(AuthorizationDenied))
      _ => SavedState(Unavailable)
    }
  })
  read.running = false
  match store.close() {
    Ok(_) => {
      original.saved_read = None
      reply
    }
    Err(issue) => reply.bind(_ => Err(Submission(issue)))
  }
}
