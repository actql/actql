///|
fn installed_local_wait_interruption(
  stopped : () -> String,
) -> @host.ClientWaitIssue[InstalledLocalRuntimeIssue]? {
  match stopped() {
    "" => None
    reason => Some(@host.client_wait_interruption(reason))
  }
}

///|
fn installed_local_wait_issue(
  issue : @host.ClientWaitIssue[InstalledLocalRuntimeIssue],
) -> String {
  match issue {
    InvalidWaitCondition => "InvalidWaitCondition"
    InvalidWaitRevision => "InvalidWaitRevision"
    InvalidRunWaitState => "InvalidRunWaitState"
    WaitAborted => "WaitAborted"
    WaitTimeout => "WaitTimeout"
    RunStateAccessDenied => "RunStateAccessDenied"
    RunStateObservationUnavailable | WaitHostFailure(_) =>
      "RunStateObservationUnavailable"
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
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    let parsed = @json.parse(wire) catch {
      _ => return Err("InvalidRunWaitState")
    }
    guard parsed is Object(fields) &&
      installed_local_run_ref(parsed) is Some(reference) else {
      return Err("InvalidRunWaitState")
    }
    let until = match fields.get("until") {
      Some(Null) => Ok(None)
      Some(String(name)) => Ok(Some(name))
      _ => Err(())
    }
    let since = () => {
      match fields.get("since") {
        Some(Null) => Ok(None)
        Some(Number(value, ..)) if value >= 0.0 &&
          value <= 9007199254740991.0 &&
          value.to_int64().to_double() == value => Ok(Some(value.to_int64()))
        _ => Err(())
      }
    }
    let interrupted = () => {
      if lease.connection.is_open() {
        installed_local_wait_interruption(stopped)
      } else {
        Some(@host.WaitAborted)
      }
    }
    let await_change = async fn() {
      if delay(@host.CLIENT_WAIT_OBSERVATION_INTERVAL_MS).wait() {
        Ok(())
      } else {
        Err(interrupted().unwrap_or(@host.RunStateObservationUnavailable))
      }
    }
    let observe = async fn() {
      // The same Run's scheduled Model owns the original Read until the
      // driver returns. Wait for that return before admitting observation.
      while lease.original.submission is Some(submission) &&
            physical_equal(submission.connection, lease.connection) &&
            submission.model.resume_reference is Some(active) &&
            active.namespace_id == reference.namespace_id &&
            active.scope == reference.scope &&
            active.definition_cid == reference.definition_cid {
        if interrupted() is Some(issue) {
          return Err(issue)
        }
        if await_change() is Err(issue) {
          return Err(issue)
        }
      }
      if interrupted() is Some(issue) {
        return Err(issue)
      }
      let state = match
        installed_local_saved_status_original(lease, reference, now()) {
        Ok(state) if state.has_published_manifest() &&
          !state.cancellation_requested() =>
          installed_local_refresh_publication_status(lease, reference, now)
        other => other.bind(installed_local_project_saved_status)
      }
      state.map_err(issue => {
        match issue {
          Adoption(
            Journal(AuthorizationDenied | ForeignRun | ChangedIntent)
            | CustodyLost,
          ) => @host.RunStateAccessDenied
          _ => @host.WaitHostFailure(issue)
        }
      })
    }
    let first : Ref[String?] = Ref(None)
    let ports : @host.ClientWaitPorts[String, InstalledLocalRuntimeIssue] = {
      interrupted,
      authorize: () => {
        observe().map(state => {
          first.val = Some(state)
          true
        })
      },
      // The saved Run's Journal observation provides progress after reopen.
      await_publication: () => Ok(()),
      await_change,
      observe_status: () => {
        match first.val {
          Some(state) => {
            first.val = None
            Ok(state)
          }
          None => observe()
        }
      },
      state_wire: state => Ok(state),
    }
    @host.client_wait_run(until, since, ports).map_err(
      installed_local_wait_issue,
    )
  })
}
