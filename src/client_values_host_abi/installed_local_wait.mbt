///|
// A live observer keeps only the outcome of its own already answered Work.
// Observing a refusal never changes the signed answer, Run or dispatch state.
priv struct InstalledLocalEffectWait {
  reference : InstalledLocalRunRef
  mut failure : (Int64, Int64, InstalledLocalRuntimeIssue)?
}

///|
// A Work may already have returned when the caller receives its signed reply.
// This observation is retained only for its original answering connection.
priv struct InstalledLocalReturnedEffectFailure {
  connection : @host.ClientLocalConnectionLease
  reference : InstalledLocalRunRef
  revision : Int64
  expires_ms : Int64
  issue : InstalledLocalRuntimeIssue
}

///|
fn InstalledLocalReturnedEffectFailure::lend(
  self : Self,
  observer : InstalledLocalEffectWait,
  connection : @host.ClientLocalConnectionLease,
) -> Unit {
  if connection.is_open() && physical_equal(connection, self.connection) {
    observer.observe_returned_failure(
      self.reference,
      self.revision,
      self.expires_ms,
      self.issue,
    )
  }
}

///|
fn InstalledLocalRuntime::retain_returned_effect_wait_failure(
  self : Self,
  failure : InstalledLocalReturnedEffectFailure,
  now : Int64,
) -> Unit {
  self.returned_effect_wait_failures = self.returned_effect_wait_failures.filter(old => {
      old.connection.is_open() &&
      now < old.expires_ms &&
      !(physical_equal(old.connection, failure.connection) &&
      old.reference == failure.reference &&
      old.revision <= failure.revision)
    },
  )
  if failure.connection.is_open() && now < failure.expires_ms {
    self.returned_effect_wait_failures.push(failure)
  }
}

///|
fn InstalledLocalEffectWait::observe_returned_failure(
  self : Self,
  reference : InstalledLocalRunRef,
  revision : Int64,
  expires_ms : Int64,
  issue : InstalledLocalRuntimeIssue,
) -> Unit {
  if self.reference == reference &&
    self.failure.map_or(true, prior => prior.0 < revision) {
    self.failure = Some((revision, expires_ms, issue))
  }
}

///|
fn InstalledLocalEffectWait::after_original_status(
  self : Self,
  wire : String,
  limits : @publication.CommittedPublicationLimits,
  now : Int64,
) -> Result[String, InstalledLocalRuntimeIssue] {
  if self.failure is Some((revision, expires_ms, issue)) &&
    now >= 0L &&
    now < expires_ms &&
    @publication.decode_run_wait_state(
      wire,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(state) &&
    state.status is @publication.Resuming &&
    state.order().revision == @publication.RunRevision(revision) {
    return Err(issue)
  }
  Ok(wire)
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
      let observer : InstalledLocalEffectWait = { reference, failure: None, }
      original.effect_waits.push(observer)
      defer (for index, current in original.effect_waits {
        if physical_equal(observer, current) {
          ignore(original.effect_waits.remove(index))
          break
        }
      })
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
            let state = observe_installed_original_status(
              original,
              Some(connection),
              owner,
              reference,
              now,
              realization~,
            ).bind(wire => {
              if owner is LocalStatus(lease, _) {
                for failure in original.returned_effect_wait_failures {
                  failure.lend(observer, lease.connection)
                }
              }
              observer.after_original_status(wire, limits, now().to_int64())
            })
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
