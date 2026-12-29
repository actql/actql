///|
// An acknowledged Work return can precede or follow the first wait poll.
priv struct InstalledLocalReturnedEffectFailure {
  reference : InstalledLocalRunRef
  revision : Int64
  expires_ms : Int64
  issue : InstalledLocalRuntimeIssue
}

///|
fn live_returned_effect_wait_failures(
  failures : Array[InstalledLocalReturnedEffectFailure],
  now : Int64,
) -> Array[InstalledLocalReturnedEffectFailure] {
  if failures.iter().any(failure => now >= failure.expires_ms) {
    failures.filter(failure => now < failure.expires_ms)
  } else {
    failures
  }
}

///|
fn InstalledLocalRuntime::retain_returned_effect_wait_failure(
  self : Self,
  failure : InstalledLocalReturnedEffectFailure,
  now : Int64,
) -> Unit {
  self.returned_effect_wait_failures = live_returned_effect_wait_failures(
    self.returned_effect_wait_failures,
    now,
  )
  if now < 0L ||
    now >= failure.expires_ms ||
    self.returned_effect_wait_failures
    .iter()
    .any(old => {
      old.reference == failure.reference && old.revision == failure.revision
    }) {
    return
  }
  self.returned_effect_wait_failures.push(failure)
}

///|
// A successful, current, authorized Read of this Run is required on each poll.
fn installed_local_wait_after_effect_return(
  state : Result[String, InstalledLocalRuntimeIssue],
  reference : InstalledLocalRunRef,
  limits : @publication.CommittedPublicationLimits,
  now : Int64,
  failures : Array[InstalledLocalReturnedEffectFailure],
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
    for failure in failures {
      if failure.reference == reference &&
        state.order().revision == @publication.RunRevision(failure.revision) &&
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
  match issue {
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
    ClockUnavailable | ProgressFailed | WaitUnavailable | Callback(_) =>
      "RunStateObservationUnavailable"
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
) -> String {
  let code = installed_local_wait_issue(issue)
  if code == "RunStateObservationUnavailable" &&
    original.run_observer is Some(observer) &&
    observer.wait_unavailable() is Some(emit) {
    let reason = match issue {
      Callback(Adoption(OriginalResourceScopePending)) =>
        "original_read_pending"
      Callback(Adoption(Closed)) => "original_closed"
      Callback(Adoption(_)) => "adoption"
      Callback(SavedState(Journal(_))) => "saved_state_journal"
      Callback(SavedState(_)) => "saved_state"
      Callback(SavedRead(_)) => "saved_read"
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
        EffectCheckpointAnswer(
          SavedEffectAnswerResume(HostAttestationJournal(_)),
        ),
      ) => "effect_resume_journal"
      Callback(EffectCheckpointAnswer(SavedEffectAnswerResume(_))) =>
        "effect_resume"
      Callback(EffectCheckpointAnswer(SavedEffectAnswerApplication(_))) =>
        "effect_application"
      Callback(_) => "callback"
      ClockUnavailable => "clock"
      ProgressFailed => "progress"
      WaitUnavailable => "delay"
      _ => "watch"
    }
    emit(stage, reason)
  }
  code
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
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 100000,
    nodes: 10000,
    depth: 64,
  }
  owner.with_authorized_run(
    reference,
    decide,
    issue => {
      observed_installed_local_wait_issue(
        original,
        "authorization",
        interrupted().unwrap_or(Callback(issue)),
      )
    },
    owner => {
      @installed_host.watch_original_local_run_status(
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
            // A scheduled Model on this connection can still own the original Read.
            if original.foreground_submission() is Some(submission) &&
              physical_equal(submission.connection, connection) &&
              submission.model.resume_reference == Some(reference) {
              return Ok(None)
            }
            let observed = observe_installed_original_status(
              original,
              Some(connection),
              owner,
              reference,
              now,
              realization~,
            )
            if observed is Ok(_) && interrupted() is Some(_) {
              return Ok(None)
            }
            let state = installed_local_wait_after_effect_return(
              observed,
              reference,
              limits,
              now().to_int64(),
              original.returned_effect_wait_failures,
            )
            installed_local_wait_after_model_return(
              state,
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
          },
          progress: _ => Ok(true),
        },
        @publication.Stable,
        since~,
        limits~,
      )
      .map(sample => sample.wire)
      .map_err(issue => {
        observed_installed_local_wait_issue(original, "watch", issue)
      })
    },
  )
}
