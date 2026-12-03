///|
priv enum ClientStatusTransition[Update, Change] {
  RetainStatus(String)
  WriteStatus(Update, Change)
}

///|
priv enum ClientStatusCompletion[Cause] {
  RetryStatus
  CompletedStatus(Result[String, ClientStatusIssue[Cause]])
}

///|
/// The caller supplies the existing storage law for its retained layout. The
/// Host only runs physical requests and supplies evidence for that layout.
priv struct ClientStatusStorage[Original, Evidence, Update, Change, Cause] {
  prepare : (
    ClientStatusJournalRead[Original],
    ClientStatusJournalRead[Original],
    ClientStatusObservation[Evidence],
  ) -> Result[ClientStatusTransition[Update, Change], ClientStatusIssue[Cause]]
  confirm : (
    Update,
    ClientStatusJournalRead[Original],
    ClientJournalOriginalDataStamp?,
  ) -> Result[String, ClientStatusIssue[Cause]]
}

///|
async fn[Selection, Original, Evidence, Change, Attempt, Update, Cause] complete_client_status_observation(
  selection : Selection,
  journal : ClientStatusJournalPort[
    Selection,
    Original,
    Evidence,
    Change,
    Attempt,
    Cause,
  ],
  observer : ClientStatusObservationPort[Selection, Original, Evidence, Cause],
  storage : ClientStatusStorage[Original, Evidence, Update, Change, Cause],
  before : ClientStatusJournalRead[Original],
  observed : ClientStatusObservation[Evidence],
  read_only : Bool,
) -> ClientStatusCompletion[Cause] {
  if (observer.authorize)(selection) is Err(issue) {
    return CompletedStatus(Err(issue))
  }
  let current = match (journal.read_original)(selection) {
    Err(StatusObservationChanged) => return RetryStatus
    Err(issue) => return CompletedStatus(Err(issue))
    Ok(current) => current
  }
  if (observer.current)(selection, observed.evidence) is Err(issue) {
    return match issue {
      StatusObservationChanged => RetryStatus
      _ => CompletedStatus(Err(issue))
    }
  }
  let transition = match (storage.prepare)(before, current, observed) {
    Err(StatusObservationChanged) => return RetryStatus
    Err(issue) => return CompletedStatus(Err(issue))
    Ok(transition) => transition
  }
  match transition {
    RetainStatus(wire) =>
      match (observer.current)(selection, observed.evidence) {
        Ok(_) => CompletedStatus(Ok(wire))
        Err(StatusObservationChanged) => RetryStatus
        Err(issue) => CompletedStatus(Err(issue))
      }
    WriteStatus(_, _) if read_only => RetryStatus
    WriteStatus(update, change) => {
      if @async.is_being_cancelled() {
        return CompletedStatus(Err(StatusCancelled))
      }
      @async.protect_from_cancel(() => {
        let committed = match
          (journal.compare_exchange)(selection, {
            read: current,
            evidence: observed.evidence,
            change,
          }) {
          Err(StatusObservationChanged) => return RetryStatus
          Err(issue) => return CompletedStatus(Err(issue))
          Ok(committed) => committed
        }
        // Every result after the physical commit report is final for this call.
        // In particular, a stale confirmation cannot start another Write.
        CompletedStatus(
          confirm_client_status_commit(
            selection,
            journal,
            observer,
            storage,
            observed.evidence,
            update,
            committed,
          ),
        )
      })
    }
  }
}

///|
async fn[Selection, Original, Evidence, Change, Attempt, Update, Cause] confirm_client_status_commit(
  selection : Selection,
  journal : ClientStatusJournalPort[
    Selection,
    Original,
    Evidence,
    Change,
    Attempt,
    Cause,
  ],
  observer : ClientStatusObservationPort[Selection, Original, Evidence, Cause],
  storage : ClientStatusStorage[Original, Evidence, Update, Change, Cause],
  evidence : Evidence,
  update : Update,
  committed : ClientStatusCommitObservation[Attempt, Cause],
) -> Result[String, ClientStatusIssue[Cause]] {
  let commit_outcome = client_journal_transaction_disposition(
    Commit,
    committed.reply,
    committed.state,
  )
  if commit_outcome is TransactionAcknowledged {
    let successor = match (journal.read_original)(selection) {
      Err(issue) => return Err(issue)
      Ok(successor) => successor
    }
    if (observer.current)(selection, evidence) is Err(issue) {
      return Err(issue)
    }
    return (storage.confirm)(update, successor, committed.stamp)
  }
  // Reconciliation never turns an uncertain COMMIT into another Write.
  // A successful lookup must prove this attempt as well as this update.
  let unknown = StatusCommitUnknown(committed.cause)
  guard committed.attempt is Some(attempt) else { return Err(unknown) }
  let confirmed : Ref[String?] = Ref(None)
  guard (journal.read_attempt)(attempt, successor => {
      if (observer.current)(selection, evidence) is Ok(_) &&
        (storage.confirm)(update, successor, None) is Ok(wire) {
        confirmed.val = Some(wire)
        true
      } else {
        false
      }
    })
    is Ok(StatusAttemptObserved(_)) &&
    confirmed.val is Some(wire) else {
    return Err(unknown)
  }
  Ok(wire)
}

///|
async fn[Selection, Original, Evidence, Change, Attempt, Update, Cause] run_client_status_operation(
  selection : Selection,
  journal : ClientStatusJournalPort[
    Selection,
    Original,
    Evidence,
    Change,
    Attempt,
    Cause,
  ],
  observer : ClientStatusObservationPort[Selection, Original, Evidence, Cause],
  clock : ClientStatusClock[Cause],
  storage : ClientStatusStorage[Original, Evidence, Update, Change, Cause],
  read_only : Bool,
  reobservations : Int32,
) -> Result[String, ClientStatusIssue[Cause]] {
  let mut retries = reobservations
  while true {
    if (observer.authorize)(selection) is Err(issue) {
      return Err(issue)
    }
    let before = match (journal.read_original)(selection) {
      Err(issue) => return Err(issue)
      Ok(before) => before
    }
    let at = match (clock.read)(UnixMilliseconds) {
      Err(issue) => return Err(issue)
      Ok(at) => at
    }
    let observed = match (observer.observe)(selection, before.original, at) {
      Err(StatusObservationChanged) if !read_only && reobservations > 0 => {
        if retries == 0 {
          return Err(StatusObservationUnstable)
        }
        retries -= 1
        continue
      }
      Err(issue) => return Err(issue)
      Ok(observed) => observed
    }
    let released : Ref[Result[Unit, ClientStatusIssue[Cause]]?] = Ref(None)
    let completed = {
      defer {
        released.val = Some(
          @async.protect_from_cancel(() => (observer.release)(observed.evidence)),
        )
      }
      @async.handle_cancellation(() => {
        complete_client_status_observation(
          selection, journal, observer, storage, before, observed, read_only,
        )
      })
    }
    // Uncertain COMMIT retains its original cause if returning the evidence
    // fails as well. Release still ran under cancellation protection.
    if completed is Some(CompletedStatus(Err(StatusCommitUnknown(_) as issue))) {
      return Err(issue)
    }
    if released.val is Some(Err(issue)) {
      return Err(issue)
    }
    match completed {
      None => return Err(StatusCancelled)
      Some(RetryStatus) if !read_only && retries > 0 => retries -= 1
      Some(RetryStatus) if !read_only && reobservations > 0 =>
        return Err(StatusObservationUnstable)
      Some(RetryStatus) => return Err(StatusObservationChanged)
      Some(CompletedStatus(result)) => return result
    }
  }
  abort("unreachable status observation loop")
}

///|
/// Observe a saved Run through the existing Submitted and Run storage law.
/// The read-only profile may return an unchanged state without publishing.
pub async fn[Selection, Evidence, Attempt, Cause] client_status_saved_run(
  selection : Selection,
  journal : ClientStatusJournalPort[
    Selection,
    ClientSavedSubmissionSnapshot,
    Evidence,
    ClientStatusRowWrite,
    Attempt,
    Cause,
  ],
  observer : ClientStatusObservationPort[
    Selection,
    ClientSavedSubmissionSnapshot,
    Evidence,
    Cause,
  ],
  clock : ClientStatusClock[Cause],
  fund : (Int64, Int64) -> Bool,
  read_only~ : Bool = false,
  project_control~ : Bool = false,
  retain_unpublished~ : Bool = false,
) -> Result[String, ClientStatusIssue[Cause]] {
  let storage : ClientStatusStorage[
    ClientSavedSubmissionSnapshot,
    Evidence,
    ClientRunStateStorageUpdate,
    ClientStatusRowWrite,
    Cause,
  ] = {
    prepare: (before, current, observation) => {
      if observation.manifest is None && retain_unpublished {
        return match
          current_client_run_state_storage_original(
            before.original,
            current.original,
          ) {
          Err(issue) => Err(StatusStateFailure(issue))
          Ok(false) => Err(StatusObservationChanged)
          Ok(true) => Ok(RetainStatus(observation.value))
        }
      }
      guard client_saved_submission_run_identity(current.original)
        is Some((_, definition)) else {
        return Err(StatusOriginalUnavailable)
      }
      match
        prepare_client_run_state_storage_update(
          before.original,
          current.original,
          definition,
          observation.manifest,
          observation.value,
          fund,
          project_control~,
        ) {
        Err(issue) => Err(StatusStateFailure(issue))
        Ok(None) => Err(StatusObservationChanged)
        Ok(Some(update)) =>
          match client_run_state_storage_update_retained_wire(update) {
            Some(wire) => Ok(RetainStatus(wire))
            None => {
              let (guards, mutations) = client_run_state_storage_update_rows(
                update,
              )
              Ok(
                WriteStatus(update, {
                  guards: FixedArray::from_array(guards),
                  mutations: FixedArray::from_array(mutations),
                }),
              )
            }
          }
      }
    },
    confirm: (update, successor, acknowledged) => {
      confirm_client_run_state_storage_update(
        update,
        () => successor.original,
        acknowledged~,
        observed=successor.stamp,
      ).map_err(issue => StatusStateFailure(issue))
    },
  }
  match
    @async.handle_cancellation(() => {
      run_client_status_operation(
        selection, journal, observer, clock, storage, read_only, 0,
      )
    }) {
    Some(result) => result
    None => Err(StatusCancelled)
  }
}
