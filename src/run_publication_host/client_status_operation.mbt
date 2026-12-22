///|
type ClientSavedStatusJournal[Mark, Evidence, Attempt, Cause] = ClientOperationJournal[
  ClientStatusReadPurpose[Mark],
  ClientSavedStatusOriginal,
  Mark,
  Evidence,
  Attempt,
  Cause,
  ClientStatusIssue[Cause],
]

///|
type ClientSavedStatusObserver[Evidence, Cause] = ClientStatusObservationPort[
  ClientSavedSubmissionSnapshot,
  Evidence,
  Cause,
]

///|
priv struct ClientStatusReply {
  wire : String
  owner_observation : @publication.RunOwnerObservation?
}

///|
priv enum StatusReadProgress {
  NoObservedAdvance
  OriginalAdvancedBeforeWrite
}

///|
fn same_status_read_owner(
  before : ClientSavedSubmissionSnapshot,
  current : ClientSavedSubmissionSnapshot,
) -> Bool {
  guard before.inspection is Some(prior) && current.inspection is Some(next) else {
    return false
  }
  prior.request == next.request &&
  @publication.publication_contract_identity(prior.definition) ==
  @publication.publication_contract_identity(next.definition) &&
  client_submission_reference_record_wire(before.record.reference) ==
  client_submission_reference_record_wire(current.record.reference)
}

///|
fn[Cause] status_read_changed(
  before : ClientSavedSubmissionSnapshot,
  current : ClientSavedSubmissionSnapshot,
  progress : Ref[StatusReadProgress],
) -> ClientStatusIssue[Cause] {
  if same_status_read_owner(before, current) {
    progress.val = OriginalAdvancedBeforeWrite
  }
  StatusObservationChanged
}

///|
/// Observe a saved Run through the existing Submitted and Run storage law.
/// The read-only profile may return an unchanged state without publishing.
pub async fn[Mark, Evidence, Attempt, Cause] client_status_saved_run(
  journal : ClientSavedStatusJournal[Mark, Evidence, Attempt, Cause],
  observer : ClientSavedStatusObserver[Evidence, Cause],
  clock : ClientStatusClock[Cause],
  fund : (Int64, Int64) -> Bool,
  same_mark : (Mark, Mark) -> Bool,
  access~ : ClientSavedStatusAccess = RefreshSavedStatus,
  observe_owner~ : ((@publication.RunOwnerObservation) -> Unit)? = None,
) -> Result[String, ClientStatusIssue[Cause]] noraise {
  @async.handle_cancellation(() => {
    for pass = 0; ; pass = pass + 1 {
      if (observer.authorize)() is Err(issue) {
        return Err(issue)
      }
      let before = match (journal.read_original)(ReadStatusOriginal) {
        Err(issue) => return Err(issue)
        Ok(before) => before.original.snapshot
      }
      let at = match (clock.read)(UnixMilliseconds) {
        Err(issue) => return Err(issue)
        Ok(at) => at
      }
      let observed = match (observer.observe)(before, at) {
        Err(issue) => return Err(issue)
        Ok(observed) => observed
      }
      let released = Ref(Ok(()))
      let progress = Ref(NoObservedAdvance)
      let result = {
        defer {
          released.val = @async.protect_from_cancel(() => {
            (observer.release)(observed.evidence)
          })
        }
        @async.handle_cancellation(() => {
          complete_saved_status(
            journal, observer, before, observed, fund, access, same_mark, progress,
          )
        }).unwrap_or(Err(StatusCancelled))
      }
      // An uncertain COMMIT retains its original cause if release also fails.
      if result is Err(StatusCommitUnknown(_) as issue) {
        return Err(issue)
      }
      if released.val is Err(issue) {
        return Err(issue)
      }
      if pass == 0 &&
        progress.val is OriginalAdvancedBeforeWrite &&
        result is Err(StatusObservationChanged) {
        continue
      }
      return result.map(reply => {
        if observe_owner is Some(observe) &&
          reply.owner_observation is Some(owner) {
          observe(owner)
        }
        reply.wire
      })
    }
  }).unwrap_or(Err(StatusCancelled)) catch {
    cause => Err(StatusExecutionFailure(cause))
  }
}

///|
async fn[Mark, Evidence, Attempt, Cause] complete_saved_status(
  journal : ClientSavedStatusJournal[Mark, Evidence, Attempt, Cause],
  observer : ClientSavedStatusObserver[Evidence, Cause],
  before : ClientSavedSubmissionSnapshot,
  observed : ClientStatusObservation[Evidence],
  fund : (Int64, Int64) -> Bool,
  access : ClientSavedStatusAccess,
  same_mark : (Mark, Mark) -> Bool,
  progress : Ref[StatusReadProgress],
) -> Result[ClientStatusReply, ClientStatusIssue[Cause]] {
  if (observer.authorize)() is Err(issue) {
    return Err(issue)
  }
  let current = match (journal.read_original)(ReadStatusUpdate) {
    Err(issue) => return Err(issue)
    Ok(current) => current.original
  }
  let original = current.snapshot
  let check = () => (observer.current)(observed.evidence)
  if check() is Err(issue) {
    return Err(issue)
  }
  // A checkpoint transition already owns the saved Run state and its revision.
  if current.stopped is None &&
    observed.manifest is None &&
    (
      observed.basis is RestoredStatus ||
      before.inspection is Some({ checkpoint: Some(_), .. })
    ) {
    return match current_client_run_state_storage_original(before, original) {
      Err(issue) => Err(StatusStateFailure(issue))
      Ok(false) => Err(status_read_changed(before, original, progress))
      Ok(true) =>
        check().map(_ => { wire: observed.value, owner_observation: None, })
    }
  }
  guard client_saved_submission_run_identity(original) is Some((_, definition)) else {
    return Err(StatusOriginalUnavailable)
  }
  let (project_control, confirm_unclaimed_start, observe_current_time) = match
    observed.basis {
    RestoredStatus => (false, false, false)
    ResultAvailability => (false, false, true)
    RunControl => (true, false, false)
    RunControlAtCurrentTime(confirm_unclaimed_start~) =>
      (true, confirm_unclaimed_start, true)
  }
  let update = match
    prepare_client_run_state_storage_update(
      before,
      original,
      definition,
      observed.manifest,
      observed.value,
      fund,
      settle=current.stopped.map(proof => _ => proof),
      project_control~,
      confirm_unclaimed_start~,
      observe_current_time~,
    ) {
    Err(issue) => return Err(StatusStateFailure(issue))
    Ok(None) => return Err(status_read_changed(before, original, progress))
    Ok(Some(update)) => update
  }
  if client_run_state_storage_update_retained_wire(update) is Some(wire) {
    return check().map(_ => {
      wire,
      owner_observation: Some(update.update.owner_observation),
    })
  }
  if access is ReadSavedStatus {
    if observed.manifest is None &&
      current.stopped is None &&
      client_submitted_intent_execution_profile(original.record.intent) == Debug {
      // Inspect needs the exact Run revision in the projected control. Its
      // current-only read must not persist a pending Debug observation.
      return check().map(_ => {
        wire: client_saved_run_state_update_candidate_wire(update.update),
        owner_observation: Some(update.update.owner_observation),
      })
    }
    return Err(StatusObservationChanged)
  }
  if @async.is_being_cancelled() {
    return Err(StatusCancelled)
  }
  @async.protect_from_cancel(() => {
    let plan = client_run_state_storage_update_plan(update)
    let committed = (journal.compare_exchange)(plan, observed.evidence)
    confirm_saved_status_commit(journal, check, update, committed, same_mark).map(wire => {
        wire,
        owner_observation: Some(update.update.owner_observation),
      },
    )
  })
}

///|
async fn[Mark, Evidence, Attempt, Cause] confirm_saved_status_commit(
  journal : ClientSavedStatusJournal[Mark, Evidence, Attempt, Cause],
  check : () -> Result[Unit, ClientStatusIssue[Cause]],
  update : ClientRunStateStorageUpdate,
  committed : ClientJournalCommitObservation[
    Mark,
    Attempt,
    Cause,
    ClientStatusIssue[Cause],
  ],
  same_mark : (Mark, Mark) -> Bool,
) -> Result[String, ClientStatusIssue[Cause]] {
  let confirm = (
    successor : ClientJournalReadReply[ClientSavedStatusOriginal, Mark],
    acknowledged : Mark?,
  ) => {
    check().bind(_ => {
      if acknowledged is Some(written) &&
        successor.stamp is Some(current) &&
        same_mark(written, current) {
        return Ok(client_saved_run_state_update_candidate_wire(update.update))
      }
      confirm_client_run_state_storage_update(
        update,
        () => successor.original.snapshot,
        confirm_owner=Some(_ => successor.original.matched_owner),
      ).map_err(issue => StatusStateFailure(issue))
    })
  }
  match committed {
    Committed(stamp) =>
      (journal.read_original)(ReadStatusSuccessor(update.owner, stamp)).bind(successor => {
        confirm(successor, stamp)
      })
    Conflict(issue) | DefinitelyNotCommitted(issue) | Unavailable(issue) =>
      Err(issue)
    OutcomeUnknown(attempt, cause) => {
      let unknown = StatusCommitUnknown(cause)
      guard attempt is Some(attempt) else { return Err(unknown) }
      let confirmed : Ref[String?] = Ref(None)
      guard (journal.read_attempt)(
          attempt,
          ReadStatusSuccessor(update.owner, None),
          successor => {
            if confirm(successor, None) is Ok(wire) {
              confirmed.val = Some(wire)
              true
            } else {
              false
            }
          },
        )
        is Ok(true) &&
        confirmed.val is Some(wire) else {
        return Err(unknown)
      }
      Ok(wire)
    }
  }
}
