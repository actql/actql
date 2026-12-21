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
  match issue {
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
) -> Result[String, String] {
  inspect_installed_run(LocalStatus(lease), wire)
}

///|
#export_name("clientInstalledConfiguredHttpsInspect")
pub fn client_installed_configured_https_inspect(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
) -> Result[String, String] {
  inspect_installed_run(
    ConfiguredHttpsStatus(original, principal, current_account),
    wire,
  )
}

///|
fn inspect_installed_run(
  owner : InstalledPublicationStatusOwner,
  wire : String,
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
  let (original, connection) = match owner {
    LocalStatus(lease) => (lease.original, Some(lease.connection))
    ConfiguredHttpsStatus(runtime, _, _) => (runtime, None)
  }
  let owned_read : Ref[InstalledLocalSavedRead?] = Ref(None)
  let reply = owner.with_saved_run(run_ref, (
    journal,
    authority,
    selected,
    install,
  ) => {
    let inspected = journal.inspect_saved_run_in_original_read(
      authority, selected, limits,
    )
    match inspected {
      Ok(Err(ModelProofRequired)) => {
        // Only a saved Model locator needs the original Store. Keep the
        // admitted Read and reopen the snapshot for proof and projection.
        let (runtime, read, store) = match
          begin_saved_run_observation(original, connection, owner) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        owned_read.val = Some(read)
        store
        .open_saved_run_observation(
          runtime,
          journal,
          install,
          original.root_primitives,
        )
        .bind(opened => {
          journal
          .inspect_saved_run_in_original_read(
            authority,
            selected,
            limits,
            model_store=Some((opened.0, run_ref.namespace_id, opened.1)),
          )
          .map_err(issue => Adoption(issue))
          .bind(view => view.map_err(issue => SavedState(issue)))
        })
      }
      Ok(view) => view.map_err(issue => SavedState(issue))
      Err(issue) => Err(Adoption(issue))
    }
  })
  let reply = match owned_read.val {
    Some(read) => original.return_saved_read(read, reply)
    None => reply
  }
  reply.map_err(installed_local_inspect_failure)
}
