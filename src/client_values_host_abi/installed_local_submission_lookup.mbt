///|
fn InstalledLocalRuntime::active_run_control_store(
  self : Self,
) -> InstalledLocalStoreAccess? {
  match self.foreground_submission() {
    Some(submission) => Some(submission.publication_store)
    None =>
      self.checkpoint_answer.bind(work => {
        if work.registered_effect is Some(effect) && effect.active {
          Some(work.publication_store)
        } else {
          None
        }
      })
  }
}

///|
fn InstalledLocalRuntime::active_target_checkpoint(self : Self) -> String? {
  guard self.foreground_submission() is Some(submission) &&
    submission.effect_work is Some(work) else {
    return None
  }
  work.active_target_checkpoint()
}

///|
priv enum InstalledLocalSubmissionPhase {
  Executing
  AwaitingModel
  Returning
  ReturnBlocked
}

///|
priv struct InstalledLocalSubmissionSlot {
  mut work : InstalledLocalSubmission
  mut stage : InstalledLocalSubmissionPhase
}

///|
fn InstalledLocalSubmissionSlot::phase(
  self : Self,
) -> InstalledLocalSubmissionPhase {
  if self.stage is Executing &&
    self.work.publication_store.operation is Some(operation) &&
    operation.waiting_without_journal() {
    AwaitingModel
  } else {
    self.stage
  }
}

///|
fn InstalledLocalRuntime::foreground_submission(
  self : Self,
) -> InstalledLocalSubmission? {
  for slot in self.submissions {
    if slot.phase() is (Executing | ReturnBlocked) {
      return Some(slot.work)
    }
  }
  None
}

///|
fn InstalledLocalRuntime::submission_return_blocked(self : Self) -> Bool {
  self.submissions.iter().any(slot => slot.stage is ReturnBlocked)
}

///|
fn InstalledLocalRuntime::has_yielded_submission(self : Self) -> Bool {
  for slot in self.submissions {
    if slot.phase() is (AwaitingModel | Returning) {
      return true
    }
  }
  false
}

///|
fn InstalledLocalRuntime::retained_carrier_cleanup(
  self : Self,
) -> InstalledLocalSubmission? {
  for slot in self.submissions {
    if slot.phase() is Returning {
      return Some(slot.work)
    }
  }
  None
}

///|
fn InstalledLocalRuntime::retained_carrier_bound_store(
  self : Self,
) -> InstalledLocalStoreAccess? {
  self
  .retained_carrier_cleanup()
  .bind(submission => {
    let store = submission.publication_store
    guard store.operation is Some(operation) &&
      operation.journal_route_is_bound() else {
      return None
    }
    Some(store)
  })
}

///|
fn InstalledLocalRuntime::retain_submission(
  self : Self,
  work : InstalledLocalSubmission,
) -> InstalledLocalSubmissionSlot {
  let slot : InstalledLocalSubmissionSlot = { work, stage: Executing, }
  self.submissions.push(slot)
  slot
}

///|
fn InstalledLocalRuntime::submission_slot(
  self : Self,
  work : InstalledLocalSubmission,
) -> InstalledLocalSubmissionSlot? {
  for slot in self.submissions {
    if physical_equal(work, slot.work) {
      return Some(slot)
    }
  }
  None
}

///|
fn InstalledLocalRuntime::forget_submission(
  self : Self,
  work : InstalledLocalSubmission,
) -> Unit {
  for index, slot in self.submissions {
    if physical_equal(work, slot.work) {
      ignore(self.submissions.remove(index))
      if self.journal is Some(journal) {
        journal.notify_original_read_return()
      }
      return
    }
  }
}

///|
// Both transports borrow the active Run's exact control Read. Idle requests
// still read the installed journal under their own current Policy.
fn[T] InstalledLocalRuntime::with_installed_source_control_read(
  self : Self,
  observe : (@installed_host.NativeLocalJournalCapture) -> T,
  transfer~ : @installed_host.NativeLocalReadTransfer? = None,
  retained_metadata? : @installed_host.NativeLocalReadMetadata,
) -> Result[T, @installed_host.NativeLocalAdoptionIssue] {
  guard self.journal is Some(journal) else { return Err(Closed) }
  match self.active_run_control_store() {
    None => {
      if journal.original_read_is_entered() {
        return Err(
          journal.original_read_return_issue().unwrap_or(OriginalReadContended),
        )
      }
      journal.with_original_read(
        _ => observe(journal),
        transfer~,
        retained_metadata?,
      )
    }
    Some(store) => {
      guard store.operation is Some(operation) else {
        return Err(OriginalResourceScopePending)
      }
      match transfer {
        None =>
          operation.with_original_source_control_read(
            observe,
            retained_metadata?,
          )
        Some(read) =>
          operation
          .with_original_source_control_read(
            capture => read.with_original_read(capture, () => observe(capture)),
            retained_metadata?,
          )
          .bind(reply => reply)
      }
    }
  }
}

///|
fn InstalledLocalRuntime::installed_read_return_issue(
  self : Self,
  original : @installed_host.NativeLocalJournalCapture,
) -> @installed_host.NativeLocalAdoptionIssue? {
  guard self.journal is Some(current) && physical_equal(current, original) else {
    return Some(Closed)
  }
  if self.submission_return_blocked() {
    return Some(OriginalResourceScopePending)
  }
  original.original_read_return_issue()
}

///|
async fn InstalledLocalRuntime::await_installed_original_read_return(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  available : () -> Bool,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  journal
  .wait_for_original_read_return(available, abort=() => {
    self.installed_read_return_issue(journal)
  })
  .map_err(issue => Adoption(issue))
}

///|
#export_name("clientInstalledLocalLookupRequest")
pub fn client_installed_local_lookup_request(
  lease : InstalledLocalSdkLease,
  request_id : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    guard lease.connection.is_open() else {
      return Err("ClientConnectionDenied")
    }
    lookup_installed_request(
      lease.original,
      request_id,
      Some(lease.connection),
      None,
      decide,
    )
  })
}

///|
#export_name("clientInstalledConfiguredHttpsLookupRequest")
pub fn client_installed_configured_https_lookup_request(
  original : InstalledLocalRuntime,
  principal : String,
  account : () -> Bytes?,
  request_id : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) else {
      return Err("ClientConnectionDenied")
    }
    lookup_installed_request(
      original,
      request_id,
      None,
      Some((principal, account)),
      decide,
    )
  })
}

///|
async fn lookup_installed_request(
  original : InstalledLocalRuntime,
  request_id : String,
  connection : @host.ClientLocalConnectionLease?,
  https : (String, () -> Bytes?)?,
  decide : NodeConfiguredSourceDecision,
) -> Result[String, String] {
  guard @installed_host.native_local_request_lookup_subject(request_id)
    is Some(subject) else {
    return Err("ClientHostFailure")
  }
  original.with_read_transfer(
    connection,
    https,
    subject,
    None,
    None,
    decide,
    issue => {
      match issue.primary_operation_issue() {
        Adoption(original) => installed_local_submission_lookup_issue(original)
        _ => "ClientConnectionDenied"
      }
    },
    transfer => {
      original
      .with_installed_source_control_read(
        journal => {
          let https_subject = match https {
            None => None
            Some((peer, current)) => {
              guard current() is Some(wire) else {
                return Err(
                  @installed_host.NativeLocalAdoptionIssue::Journal(
                    AuthorizationDenied,
                  ),
                )
              }
              Some((peer, wire))
            }
          }
          journal.lookup_installed_request_in_original_read(
            request_id, https_subject,
          )
        },
        transfer~,
      )
      .bind(value => value)
      .map_err(installed_local_submission_lookup_issue)
    },
  )
}

///|
fn installed_local_submission_lookup_issue(
  issue : @installed_host.NativeLocalAdoptionIssue,
) -> String {
  match issue {
    Journal(
      AuthorizationDenied
      | Epoch(AuthorizationDenied | ScopeMismatch | Unverifiable),
    ) => "ClientConnectionDenied"
    _ => "ClientHostFailure"
  }
}

///|
fn installed_local_submission_lookup_projection(
  journal : @installed_host.NativeLocalJournalCapture,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  ref_json : Json,
  observed : @installed_host.NativeClientSubmittedIntentLookup,
  namespace_id : String,
  scope : String,
) -> Result[Json, String] {
  guard observed is Submitted(record) else {
    guard @host.client_submission_lookup_problem_code(None) is Some(code) else {
      return Err("ClientHostFailure")
    }
    return Ok({
      "kind": "unresolvable",
      "submissionRef": ref_json,
      "problem": { "code": code },
    })
  }
  installed_local_recorded_submission_projection(
    journal,
    ref_json,
    record,
    namespace_id,
    scope,
    AdmissionReadChecked(policy),
  )
}

///|
priv enum InstalledLocalSubmissionProjectionRead {
  // The original reference lookup invoked before_run for admitted records.
  AdmissionReadChecked(@installed_host.NativeLocalRunPolicyBinding)
  CheckAtProjection(@installed_host.NativeLocalRunPolicyBinding)
}

///|
fn installed_local_recorded_submission_projection(
  journal : @installed_host.NativeLocalJournalCapture,
  ref_json : Json,
  record : @installed_host.NativeClientSubmittedIntentRecord,
  namespace_id : String,
  scope : String,
  read : InstalledLocalSubmissionProjectionRead,
  refusal_report~ : ((String, String), Json)? = None,
) -> Result[Json, String] {
  let policy = match read {
    AdmissionReadChecked(policy) | CheckAtProjection(policy) => policy
  }
  let require_current_run_read = () => {
    journal
    .require_submitted_run_read_in_original_read(policy, scope)
    .map_err(installed_local_submission_lookup_issue)
  }
  let intent = @installed_host.native_client_submitted_intent(record)
  let outcome = match
    @installed_host.native_local_submission_record_phase(record) {
    AlreadyAdmitted(admission) => {
      if read is CheckAtProjection(_) {
        match require_current_run_read() {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      // The Native Submission reader has already validated this stored
      // admission and its original Run in the selected Journal.
      installed_local_ready_outcome(
        journal,
        admission,
        @installed_host.native_client_submitted_intent_reference(record),
        intent,
        namespace_id,
        scope,
      ).map_err(_ => "ClientHostFailure")
    }
    HeldPreparation => installed_local_held_outcome(journal, ref_json, record)
    AwaitingAdmission =>
      Ok({
        "kind": "preparing",
        "submissionRef": ref_json,
        "intentCid": @host.client_submitted_intent_cid(intent),
      })
    PreparationRefused =>
      journal
      .read_policy_preparation_refusal_in_original_read(policy, scope, record)
      .map_err(installed_local_submission_lookup_issue)
      .map(refusal => {
        installed_local_preparation_problem_outcome(
          ref_json,
          intent,
          refusal.problem,
          refusal_report=match refusal_report {
            Some((problem, report)) if problem == refusal.problem =>
              Some(report)
            _ => None
          },
          phase=refusal.phase,
        )
      })
  }
  outcome.bind(reply => {
    guard @installed_host.native_client_submitted_restart_history(record)
      is Some((prior, acknowledgement)) else {
      return Ok(reply)
    }
    guard reply is Object(fields) else { return Err("ClientHostFailure") }
    let previous = @json.parse(prior) catch {
      _ => return Err("ClientHostFailure")
    }
    fields["unresolvedHistory"] = {
      "submissionRef": previous,
      "acknowledgement": acknowledgement,
    }
    Ok(reply)
  })
}

///|
fn installed_local_preparation_problem_outcome(
  reference : Json,
  intent : @host.ClientSubmittedIntent,
  problem : (String, String),
  phase~ : String = "preparation_failed",
  refusal_report~ : Json? = None,
) -> Json {
  let (code, classification) = @host.client_submission_problem_view(
    problem.0,
    problem.1,
    report_admitted=refusal_report is Some(_),
  )
  let outcome : Json = {
    "kind": Json::string(phase),
    "submissionRef": reference,
    "intentCid": Json::string(@host.client_submitted_intent_cid(intent)),
    "problem": {
      "code": Json::string(code),
      "classification": Json::string(classification),
    },
  }
  if outcome is Object(fields) && refusal_report is Some(report) {
    fields["checkObservation"] = report
  }
  outcome
}

///|
#export_name("clientInstalledLocalLookupSubmission")
pub fn client_installed_local_lookup_submission(
  lease : InstalledLocalSdkLease,
  wire : String,
  clock : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    guard lease.connection.is_open() else {
      return Err("ClientConnectionDenied")
    }
    lookup_installed_submission(
      lease.original,
      AdoptedLocal,
      Some(lease.connection),
      wire,
      clock,
      decide,
    )
  })
}

///|
#export_name("clientInstalledConfiguredHttpsLookupSubmission")
pub fn client_installed_configured_https_lookup_submission(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  installed_realization : String,
  current_account : () -> Bytes?,
  wire : String,
  clock : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) else {
      return Err("ClientConnectionDenied")
    }
    lookup_installed_submission(
      original,
      ConfiguredHttps(
        authenticated_principal, installed_realization, current_account,
      ),
      None,
      wire,
      clock,
      decide,
    )
  })
}

///|
async fn lookup_installed_submission(
  original : InstalledLocalRuntime,
  authority : InstalledLocalSubmitAuthority,
  connection : @host.ClientLocalConnectionLease?,
  wire : String,
  clock : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> Result[String, String] {
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidSubmissionRef")
  }
  guard parsed is Object(request) &&
    request.get("submissionRef") is Some(ref_json) &&
    @installed_host.admit_native_client_submission_reference(
      ref_json.stringify(),
    )
    is Ok(reference) else {
    return Err("InvalidSubmissionRef")
  }
  let https = match authority {
    AdoptedLocal => None
    ConfiguredHttps(peer, _, current) => Some((peer, current))
  }
  let subject = @installed_host.native_client_submission_request_id(reference)
  original.with_read_transfer(
    connection,
    https,
    subject,
    None,
    None,
    decide,
    issue => {
      match issue.primary_operation_issue() {
        Adoption(original) => installed_local_submission_lookup_issue(original)
        _ => "ClientConnectionDenied"
      }
    },
    transfer => {
      let now = clock()
      original
      .with_installed_source_control_read(
        journal => {
          let policy = match
            installed_local_submit_policy(
              journal,
              authority,
              ObserveRetainedSubmission,
            ) {
            Ok(value) => value
            Err(
              Journal(issue)
              | ConfiguredHttpsWrite(ConfiguredHttpsWriteAdoption(issue)),
            ) => return Err(installed_local_submission_lookup_issue(issue))
            Err(
              ConfiguredHttpsWrite(
                ConfiguredHttpsWriteDenied
                | ConfiguredHttpsWriteDecision(_),
              ),
            ) => return Err("ClientConnectionDenied")
            Err(_) => return Err("ClientHostFailure")
          }
          guard policy.sdk_publication_store() is Some(installation) else {
            return Err("ClientHostFailure")
          }
          let (principal, connection) = policy.subjects()
          let https_write = policy.configured_https_write()
          let scope = match
            https_write
            .map(selected => Ok(selected.0))
            .unwrap_or_else(() => {
              journal.authority_scope_cid_in_original_read(
                principal, connection,
              )
            }) {
            Ok(value) => value
            Err(issue) =>
              return Err(installed_local_submission_lookup_issue(issue))
          }
          journal
          .lookup_submitted_intent_in_original_read(
            principal,
            connection,
            scope,
            reference,
            now,
            https_write=https_write.map(selected => selected.1),
            namespace_id=Some(installation.namespace_id),
            run_read_policy=Some(policy),
          )
          .map_err(installed_local_submission_lookup_issue)
          .bind(observed => {
            installed_local_submission_lookup_projection(
              journal,
              policy,
              ref_json,
              observed,
              installation.namespace_id,
              scope,
            ).map(reply => reply.stringify())
          })
        },
        transfer~,
      )
      .map_err(issue => {
        match (authority, issue) {
          (AdoptedLocal, OriginalResourceScopePending | OriginalReadContended) =>
            "ClientConnectionDenied"
          _ => installed_local_submission_lookup_issue(issue)
        }
      })
      .bind(reply => reply)
    },
  )
}

///|
fn installed_local_named_existing_reply(
  journal : @installed_host.NativeLocalJournalCapture,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  submitted : InstalledLocalSubmissionReference,
  scope : String,
  selected : Result[
    @installed_host.NativeClientNamedSubmissionLookup,
    @installed_host.NativeLocalSubmissionRecordIssue,
  ],
  defer_recovery~ : Bool = false,
) -> Result[String?, InstalledLocalSubmissionIssue] {
  guard submitted.name is Some((name, intent_cid)) &&
    policy.sdk_publication_store() is Some(installation) else {
    return Err(Configuration)
  }
  match selected {
    Ok(UnresolvedName) => Ok(None)
    Ok(UnresolvedNamedSubmissionHistory) => Err(PublicationUnavailable)
    Ok(NamedSubmission(fresh, record)) => {
      if defer_recovery && !fresh {
        let (principal, connection) = policy.subjects()
        match
          journal.resume_retained_submission_in_original_read(
            record,
            scope,
            principal,
            connection,
            https_write=policy.configured_https_write().map(pair => pair.1),
          ) {
          Ok(true) => return Ok(None)
          Ok(false) => ()
          Err(issue) => return Err(Journal(issue))
        }
      }
      let original = @installed_host.native_client_submitted_intent_reference(
        record,
      )
      let reference = @json.parse(
        @installed_host.native_client_submission_reference_wire(original),
      ) catch {
        _ => return Err(InvalidInput)
      }
      installed_local_recorded_submission_projection(
        journal,
        reference,
        record,
        installation.namespace_id,
        scope,
        CheckAtProjection(policy),
      )
      .map(outcome => {
        Some(installed_local_submit_reply(submitted, "observed", outcome))
      })
      .map_err(_ => PublicationUnavailable)
    }
    Err(Journal(Journal(ChangedIntent))) =>
      installed_local_submit_conflict(submitted, intent_cid, "intent").map(value => {
        Some(value)
      })
    Err(JournalCapacity(CapacityExceeded) | Journal(Journal(CapacityExceeded))) =>
      Ok(
        Some(
          installed_local_named_refusal(
            submitted, name, intent_cid, "admission_capacity",
          ),
        ),
      )
    Err(Journal(Journal(SubmissionEpochRejected(Expired)))) =>
      Ok(
        Some(
          installed_local_named_refusal(
            submitted, name, intent_cid, "epoch_expired",
          ),
        ),
      )
    Err(Journal(Journal(SubmissionEpochRejected(NotYetValid)))) =>
      Ok(
        Some(
          installed_local_named_refusal(
            submitted, name, intent_cid, "epoch_not_yet_valid",
          ),
        ),
      )
    Err(Authority) => Err(PublicationUnavailable)
    Err(JournalCapacity(issue)) => Err(JournalCapacity(issue))
    Err(Journal(issue)) => Err(Journal(issue))
  }
}

///|
fn installed_local_named_refusal(
  submitted : InstalledLocalSubmissionReference,
  name : String,
  intent_cid : String,
  reason : String,
) -> String {
  let refusal : Json = {
    "kind": "refused",
    "requestName": name,
    "intentCid": intent_cid,
    "attemptRef": { "operation": "submit", "attemptId": submitted.attempt },
    "guarantee": "attempt_uncommitted_unconsumed",
    "reason": reason,
  }
  refusal.stringify()
}
