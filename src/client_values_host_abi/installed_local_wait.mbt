///|
let installed_run_observation_limits : @publication.CommittedPublicationLimits = {
  wire_bytes: 100000,
  nodes: 10000,
  depth: 64,
}

///|
// An acknowledged Work return can precede or follow the first observation.
priv struct InstalledLocalReturnedRunFailure {
  reference : InstalledLocalRunRef
  revision : Int64
  expires_ms : Int64
  issue : InstalledLocalRuntimeIssue
}

///|
fn live_returned_run_failures(
  failures : Array[InstalledLocalReturnedRunFailure],
  now : Int64,
) -> Array[InstalledLocalReturnedRunFailure] {
  if failures.iter().any(failure => now >= failure.expires_ms) {
    failures.filter(failure => now < failure.expires_ms)
  } else {
    failures
  }
}

///|
fn InstalledLocalRuntime::retain_returned_run_failure(
  self : Self,
  failure : InstalledLocalReturnedRunFailure,
  now : Int64,
) -> Unit {
  self.returned_run_failures = live_returned_run_failures(
    self.returned_run_failures,
    now,
  )
  if now < 0L ||
    now >= failure.expires_ms ||
    self.returned_run_failures
    .iter()
    .any(old => {
      old.reference == failure.reference && old.revision == failure.revision
    }) {
    return
  }
  self.returned_run_failures.push(failure)
}

///|
// The authorized saved state wins when reconciliation or a later claim has
// advanced the Run. An observation failure never replaces that state.
fn observe_returned_run_failure(
  state : Result[String, InstalledLocalRuntimeIssue],
  reference : InstalledLocalRunRef,
  limits : @publication.CommittedPublicationLimits,
  now : Int64,
  failures : Array[InstalledLocalReturnedRunFailure],
) -> Result[String, InstalledLocalRuntimeIssue] {
  state.bind(wire => {
    guard !failures.is_empty() &&
      now >= 0L &&
      @publication.decode_run_wait_state(
        wire,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
      is Ok(state) &&
      state.status is @publication.Resuming else {
      return Ok(wire)
    }
    let order = state.order()
    let revision = match order.control {
      Some({ cancellation_requested: true, .. }) => return Ok(wire)
      Some({ revision: @publication.ControlRevision(revision), .. }) => revision
      None => {
        let @publication.RunRevision(revision) = order.revision
        revision
      }
    }
    for failure in failures {
      if failure.reference == reference &&
        revision == failure.revision &&
        now < failure.expires_ms {
        return Err(failure.issue)
      }
    }
    Ok(wire)
  })
}

///|
fn installed_local_wait_issue(
  issue : @installed_host.NativeLocalStatusWatchIssue[
    InstalledLocalRuntimeIssue,
  ],
) -> String {
  let primary = match issue {
    Callback(issue) => @installed_host.Callback(issue.primary_operation_issue())
    _ => issue
  }
  match primary {
    InvalidSince => "InvalidWaitRevision"
    StateUnavailable
    | CheckpointUnavailable
    | StateReferenceUnavailable
    | ReferenceChanged
    | RevisionRegressed => "InvalidRunWaitState"
    Interrupted => "WaitAborted"
    TimedOut => "WaitTimeout"
    AccessDenied
    | Callback(
      Adoption(
        Journal(AuthorizationDenied | ForeignRun | ChangedIntent)
        | CustodyLost,
      ),
    ) => "RunStateAccessDenied"
    Callback(EffectCheckpointAnswer(original)) =>
      original
      .public_application_refusal()
      .map(refusal => refusal.code())
      .unwrap_or("RunStateObservationUnavailable")
    Callback(Submission(issue)) if installed_approval_capacity_issue(issue) =>
      "ACTQL_E_EXECUTION_LIMIT"
    ClockUnavailable | ProgressFailed | WaitUnavailable | Callback(_) =>
      "RunStateObservationUnavailable"
  }
}

///|
fn installed_approval_capacity_issue(
  issue : InstalledLocalSubmissionIssue,
) -> Bool {
  match issue {
    SourceWork(original) => original.is_restored_execution_capacity_refusal()
    Capacity(cause) => cause.initial_input_refusal() is Some(_)
    Journal(original) | ModelWork(Original(original)) =>
      original.is_approval_capacity_refusal()
    JournalCapacity(CapacityExceeded) => true
    SourceInstallationCapacity(limit)
    | RequestBody(Resource(limit))
    | Request(
      Capacity(Resource(limit))
      | SnapshotCapacityExceeded(Resource(limit), _)
      | Initial(Resource(limit)),
    )
    | RequestScope(Execution(Child(Resource(limit)))) =>
      @installed_host.native_local_ledger_byte_limit(limit)
    _ => false
  }
}

///|
fn InstalledLocalRuntime::pending_model_answer_return(
  self : Self,
  reference : InstalledLocalRunRef,
) -> InstalledModelAnswerReturn? {
  for slot in self.submissions {
    if slot.work.model.answer_return is Some(returned) &&
      returned.matches(reference) {
      return Some(returned)
    }
  }
  None
}

///|
/// Consult the matching Work's return only after a successful original
/// Run observation. The next poll must read the Run again.
fn installed_local_wait_after_model_return(
  state : Result[String, InstalledLocalRuntimeIssue],
  reference : InstalledLocalRunRef,
  since : Int64?,
  limits : @publication.CommittedPublicationLimits,
  pending : (InstalledLocalRunRef) -> InstalledModelAnswerReturn?,
) -> Result[String?, InstalledLocalRuntimeIssue] {
  state.bind(wire => {
    if @publication.run_wait_ready_until(
        wire,
        since,
        @publication.Final,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
      is Ok(true) &&
      pending(reference) is Some(returned) {
      if returned.unconfirmed {
        return Err(Adoption(OriginalResourceScopePending))
      }
      return Ok(None)
    }
    Ok(Some(wire))
  })
}

///|
fn observed_installed_local_wait_issue(
  original : InstalledLocalRuntime,
  stage : String,
  issue : @installed_host.NativeLocalStatusWatchIssue[
    InstalledLocalRuntimeIssue,
  ],
  return_issue : InstalledLocalRuntimeIssue?,
) -> String {
  let code = installed_local_wait_issue(issue)
  if (
      code == "RunStateObservationUnavailable" ||
      return_issue is Some(_) ||
      issue is Callback(OperationAndReturnFailed(_, _))
    ) &&
    original.run_observer is Some(observer) &&
    observer.wait_unavailable() is Some(emit) {
    emit(stage, installed_local_wait_diagnostic_reason(issue, return_issue?))
  }
  code
}

///|
fn installed_local_wait_diagnostic_reason(
  issue : @installed_host.NativeLocalStatusWatchIssue[
    InstalledLocalRuntimeIssue,
  ],
  return_issue? : InstalledLocalRuntimeIssue,
) -> String {
  let reason = match issue {
    Callback(OperationAndReturnFailed(primary, returned)) =>
      installed_local_wait_diagnostic_reason(Callback(primary)) +
      ":return_failed:" +
      installed_local_wait_diagnostic_reason(Callback(returned))
    Callback(Adoption(OriginalResourceScopePending)) => "original_read_pending"
    Callback(Adoption(Closed)) => "original_closed"
    Callback(Adoption(_)) => "adoption"
    Callback(SavedState(Journal(_))) => "saved_state_journal"
    Callback(SavedState(_)) => "saved_state"
    Callback(SavedRead(_)) => "saved_read"
    Callback(Submission(EffectProposal(HostExecution(original)))) =>
      @installed_host.native_local_effect_execution_diagnostic(original).1
    Callback(Submission(_)) => "submission"
    Callback(
      EffectCheckpointAnswer(
        SavedEffectAnswerResume(HostAttestationUnavailable),
      ),
    ) => "effect_resume_unavailable"
    Callback(
      EffectCheckpointAnswer(
        SavedEffectAnswerResume(HostAttestationOriginal(_)),
      ),
    ) => "effect_resume_original"
    Callback(
      EffectCheckpointAnswer(SavedEffectAnswerResume(HostAttestationJournal(_))),
    ) => "effect_resume_journal"
    Callback(EffectCheckpointAnswer(SavedEffectAnswerResume(_))) =>
      "effect_resume"
    Callback(EffectCheckpointAnswer(SavedEffectAnswerApplication(_))) =>
      "effect_application"
    Callback(_) => "callback"
    ClockUnavailable => "clock"
    ProgressFailed => "progress"
    WaitUnavailable => "delay"
    TimedOut => "timed_out"
    Interrupted => "interrupted"
    _ => "watch"
  }
  match return_issue {
    Some(returned) =>
      reason +
      ":return_failed:" +
      installed_local_wait_diagnostic_reason(Callback(returned))
    None => reason
  }
}

///|
#export_name("clientInstalledLocalWait")
pub fn client_installed_local_wait(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : () -> Double,
  stopped : () -> String,
  delay : (Int32) -> @js_async.Promise[Bool],
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    wait_original_installed_run(
      lease.original,
      lease.connection,
      LocalStatus(lease, None),
      wire,
      now,
      stopped,
      delay,
      decide,
    )
  })
}

///|
#export_name("clientInstalledConfiguredHttpsWait")
pub fn client_installed_configured_https_wait(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  realization : String,
  current_account : () -> Bytes?,
  wire : String,
  now : () -> Double,
  stopped : () -> String,
  delay : (Int32) -> @js_async.Promise[Bool],
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) &&
      original.connections.connect() is Some(connection) else {
      return Err("RunStateObservationUnavailable")
    }
    defer {
      connection.seal()
      connection.release()
    }
    wait_original_installed_run(
      original,
      connection,
      ConfiguredHttpsStatus(
        original,
        authenticated_principal,
        current_account,
        None,
      ),
      wire,
      now,
      stopped,
      delay,
      decide,
      realization=Some(realization),
    ).map_err(code => {
      if code == "RunStateAccessDenied" {
        "ClientConnectionDenied"
      } else {
        code
      }
    })
  })
}

///|
async fn wait_original_installed_run(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease,
  owner : InstalledPublicationStatusOwner,
  wire : String,
  now : () -> Double,
  stopped : () -> String,
  delay : (Int32) -> @js_async.Promise[Bool],
  decide : NodeConfiguredSourceDecision,
  realization~ : String? = None,
) -> Result[String, String] {
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidRunWaitState")
  }
  guard parsed is Object(fields) &&
    installed_local_run_ref(parsed) is Some(reference) else {
    return Err("InvalidRunWaitState")
  }
  guard fields.get("until") is Some(Null | String("terminal")) else {
    return Err("InvalidWaitCondition")
  }
  let since = match fields.get("since") {
    Some(Null) => None
    Some(Number(value, ..)) if value >= 0.0 &&
      value <= 9007199254740991.0 &&
      value.to_int64().to_double() == value => Some(value.to_int64())
    _ => return Err("InvalidWaitRevision")
  }
  let interrupted = fn() -> @installed_host.NativeLocalStatusWatchIssue[
    InstalledLocalRuntimeIssue,
  ]? {
    if !connection.is_open() {
      return Some(Interrupted)
    }
    match stopped() {
      "" => None
      "TimeoutError" => Some(TimedOut)
      _ => Some(Interrupted)
    }
  }
  if interrupted() is Some(reason) {
    return Err(installed_local_wait_issue(reason))
  }
  let limits = installed_run_observation_limits
  let contended = Ref(None)
  let authorization : InstalledStatusAuthorization[InstalledLocalReadLoan] = {
    loan: None,
  }
  defer ignore(authorization.release(InstalledLocalReadLoan::release))
  let stage = Ref("watch")
  let result = @installed_host.watch_original_local_run_status(
    {
      interrupted,
      current: () => connection.is_open(),
      pause_ms: milliseconds => {
        if delay(milliseconds).wait() {
          Ok(())
        } else {
          Err(interrupted().unwrap_or(WaitUnavailable))
        }
      },
      read_original: () => {
        let step = read_installed_status_step(
          original,
          Some(connection),
          owner,
          reference,
          now,
          decide,
          authorization,
          contended,
          realization~,
        )
        match step {
          Err((at, issue)) => {
            stage.val = at
            Err(issue)
          }
          Ok(None) => Ok(None)
          Ok(Some(_)) if interrupted() is Some(_) => Ok(None)
          Ok(Some(wire)) => {
            let at = now().to_int64()
            original.returned_run_failures = live_returned_run_failures(
              original.returned_run_failures,
              at,
            )
            let observed = observe_returned_run_failure(
              Ok(wire),
              reference,
              limits,
              at,
              original.returned_run_failures,
            )
            installed_local_wait_after_model_return(
              observed,
              reference,
              since,
              limits,
              reference => original.pending_model_answer_return(reference),
            ).map(wire => {
              wire.map(wire => {
                wire,
                original_checkpoint: false,
                cancellation_requested: false,
                journal_only: false,
              })
            })
          }
        }
      },
      progress: _ => Ok(true),
    },
    @publication.Stable,
    since~,
    limits~,
  )
  let returned = installed_read_return_result(
    authorization.release(InstalledLocalReadLoan::release),
  )
  let (result, secondary) = match (result, returned) {
    (_, Ok(_)) => (result, None)
    (Ok(_), Err(issue)) => (Err(@installed_host.Callback(issue)), None)
    (Err(_), Err(issue)) => (result, Some(issue))
  }
  result
  .map(sample => sample.wire)
  .map_err(issue => {
    observed_installed_local_wait_issue(
      original,
      stage.val,
      interrupted().unwrap_or(issue),
      secondary,
    )
  })
}
