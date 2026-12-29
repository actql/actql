///|
/// The retained connection outlives an individual resume reply. It returns
/// only when the original Work and its cleanup have finished.
priv struct InstalledLocalDebugWork {
  session : @installed_host.NativeLocalDebugSession
  principal : String?
  mut outcome : Result[Unit, InstalledLocalRuntimeIssue]
}

///|
#export_name("clientInstalledLocalResume")
pub fn client_installed_local_resume(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    resume_installed_debug_entry(
      LocalStatus(lease, None),
      lease,
      None,
      wire,
      now,
      yield_turn,
      ports,
    )
  })
}

///|
#export_name("clientInstalledConfiguredHttpsResume")
pub fn client_installed_configured_https_resume(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
  realization : String,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) &&
      original.connections.connect() is Some(connection) else {
      return Err("ClientConnectionDenied")
    }
    defer original.return_checkpoint_work_connection(connection)
    let lease : InstalledLocalSdkLease = {
      original,
      connection,
      owns_runtime: false,
    }
    resume_installed_debug_entry(
      ConfiguredHttpsStatus(original, principal, current_account, None),
      lease,
      Some(realization),
      wire,
      now,
      yield_turn,
      ports,
    )
  })
}

///|
async fn resume_installed_debug_entry(
  owner : InstalledPublicationStatusOwner,
  lease : InstalledLocalSdkLease,
  realization : String?,
  wire : String,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
) -> Result[String, String] {
  let invalid = "InvalidRunControlCommand"
  let request = @json.parse(wire) catch { _ => return Err(invalid) }
  let (bytes, nodes, depth) = @publication.local_debug_control_evidence_limits()
  guard request is Object(fields) &&
    installed_local_run_ref(request) is Some(run_ref) &&
    installed_local_observation_limits(
      request, @host.client_static_plan_limits_valid,
    )
    is Some(limits) &&
    fields.get("command") is Some(Object(body) as value) &&
    @publication.admit_run_evidence_value(
      "control_command",
      value.stringify(),
      bytes,
      nodes,
      depth,
    )
    is Ok(command) &&
    body.get("operation") is Some(String("resume")) &&
    body.get("run_ref") is Some(reference) &&
    fields.get("ref") == Some(reference) &&
    body.get("operation_id") is Some(id) &&
    body.get("expected_control_revision") is Some(revision) else {
    return Err(invalid)
  }
  let operation : Json = {
    "run_ref": reference,
    "operation_id": id,
    "accepted_from_revision": revision,
    "command_cid": @publication.run_evidence_value_identity(command),
  }
  let selected = owner.with_authorized_run(
    run_ref,
    ports.decide,
    installed_local_inspect_failure,
    authorized => {
      authorized
      .with_saved_run(run_ref, (_, _, selected, _) => Ok(selected))
      .map_err(installed_local_inspect_failure)
    },
  )
  let original = match selected {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let https = match owner {
    LocalStatus(_, _) => None
    ConfiguredHttpsStatus(_, principal, account, _) =>
      Some((principal, account))
  }
  let runtime = lease.original
  let principal = https.map(pair => pair.0)
  let work = match runtime.debug_work {
    Some(active) => {
      guard active.principal == principal &&
        active.session.offer(original, command) else {
        return Err("ClientRunDebugEntryRevisionConflict")
      }
      active
    }
    None => {
      guard runtime.connections.connect() is Some(connection) else {
        return Err("ClientConnectionDenied")
      }
      let active : InstalledLocalDebugWork = {
        session: @installed_host.NativeLocalDebugSession::new(),
        principal,
        outcome: Ok(()),
      }
      let retained : InstalledLocalSdkLease = {
        original: runtime,
        connection,
        owns_runtime: false,
      }
      runtime.debug_work = Some(active)
      @js_async.Promise::from_async(() => {
        defer {
          runtime.debug_work = None
          runtime.return_checkpoint_work_connection(connection)
          active.session.finish()
        }
        active.outcome = retained.drive_resumed_submission(
          ReopenDebugEntry(original, command, active.session, https),
          now,
          yield_turn,
          ports,
          realization,
          _ => (),
        )
      })
      |> ignore
      active
    }
  }
  work.session.wait_for_boundary() |> ignore
  let driven = work.outcome
  let observed = read_installed_control_operation(
    owner,
    run_ref,
    operation,
    limits,
    ports.decide,
  )
  match (driven, observed) {
    (Err(issue), Ok(reply)) => {
      let view = @json.parse(reply) catch { _ => return Err(invalid) }
      guard view is Object(answer) &&
        answer.get("state") is Some(String("found")) else {
        return Err(
          match issue {
            Submission(DebugControl(CombinedDebugResumeChanged)) =>
              "ClientRunDebugEntryRevisionConflict"
            Submission(DebugControl(CombinedDebugResumeExpired)) =>
              "ClientRunDebugEntryExpired"
            Submission(
              Journal(Journal(AuthorizationDenied))
              | DebugControl(CombinedDebugResumeDenied),
            ) => "RunObservationAccessDenied"
            _ => installed_local_inspect_failure(issue)
          },
        )
      }
      Ok(reply)
    }
    _ => observed
  }
}
