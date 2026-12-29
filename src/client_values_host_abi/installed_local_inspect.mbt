///|
fn installed_local_observation_limits(
  request : Json,
  valid : (Double, Double, Double) -> Bool,
) -> (Int32, Int32, Int32)? {
  guard request is Object(fields) &&
    fields.get("maxWireBytes") is Some(Number(bytes, ..)) &&
    fields.get("maxNodes") is Some(Number(nodes, ..)) &&
    fields.get("maxDepth") is Some(Number(depth, ..)) &&
    valid(bytes, nodes, depth) else {
    return None
  }
  Some((bytes.to_int(), nodes.to_int(), depth.to_int()))
}

///|
fn installed_local_inspect_failure(
  issue : InstalledLocalRuntimeIssue,
) -> String {
  match issue.primary_operation_issue() {
    Adoption(
      Journal(AuthorizationDenied | ForeignRun | ChangedIntent)
      | CustodyLost,
    )
    | SavedState(Journal(AuthorizationDenied | ForeignRun | ChangedIntent)) =>
      "RunObservationAccessDenied"
    Adoption(Journal(CapacityExceeded | Encoding))
    | SavedState(Journal(CapacityExceeded | Encoding)) =>
      "InvalidClientHostRunView"
    _ => "ClientOperationUnavailable"
  }
}

///|
#export_name("clientInstalledLocalInspect")
pub fn client_installed_local_inspect(
  lease : InstalledLocalSdkLease,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    inspect_installed_run(LocalStatus(lease, None), wire, decide)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsInspect")
pub fn client_installed_configured_https_inspect(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    inspect_installed_run(
      ConfiguredHttpsStatus(original, principal, current_account, None),
      wire,
      decide,
    )
  })
}

///|
async fn inspect_installed_run(
  owner : InstalledPublicationStatusOwner,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> Result[String, String] {
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidRunInspectRequest")
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) &&
    installed_local_observation_limits(
      parsed, @host.client_inspect_limits_valid,
    )
    is Some(limits) else {
    return Err("InvalidRunInspectRequest")
  }
  owner.with_authorized_run(run_ref, decide, installed_local_inspect_failure, owner => {
    let (original, connection) = match owner {
      LocalStatus(lease, _) => (lease.original, Some(lease.connection))
      ConfiguredHttpsStatus(runtime, _, _, _) => (runtime, None)
    }
    let (runtime, read, store, _) = match
      begin_saved_run_observation(original, connection, owner) {
      Ok(value) => value
      Err(issue) => return Err(installed_local_inspect_failure(issue))
    }
    let reply = owner.with_saved_run(run_ref, (
      journal,
      authority,
      selected,
      install,
    ) => {
      let inspect = model_store => {
        journal
        .inspect_saved_run_in_original_read(
          authority,
          selected,
          limits,
          debug_session=owner.debug_session(),
          model_store~,
        )
        .map_err(issue => Adoption(issue))
        .bind(view => view.map_err(issue => SavedState(issue)))
      }
      match inspect(None) {
        Err(SavedState(ModelProofRequired)) =>
          store
          .open_saved_run_observation(
            runtime,
            journal,
            install,
            original.root_primitives,
          )
          .bind(opened => {
            inspect(Some((opened.0, run_ref.namespace_id, opened.1)))
          })
        other => other
      }
    })
    original
    .return_saved_read(read, reply)
    .map_err(installed_local_inspect_failure)
  })
}

///|
fn InstalledPublicationStatusOwner::debug_session(
  self : Self,
) -> @installed_host.NativeLocalDebugSession? {
  let (original, principal) = match self {
    LocalStatus(lease, _) => (lease.original, None)
    ConfiguredHttpsStatus(runtime, principal, _, _) =>
      (runtime, Some(principal))
  }
  guard original.debug_work is Some(work) && work.principal == principal else {
    return None
  }
  Some(work.session)
}
