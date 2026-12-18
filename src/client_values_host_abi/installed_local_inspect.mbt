///|
fn installed_local_observation_limits(request : Json) -> (Int32, Int32, Int32)? {
  guard request is Object(fields) &&
    fields.get("maxWireBytes") is Some(Number(bytes, ..)) &&
    fields.get("maxNodes") is Some(Number(nodes, ..)) &&
    fields.get("maxDepth") is Some(Number(depth, ..)) &&
    @host.client_inspect_limits_valid(bytes, nodes, depth) else {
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
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidRunInspectRequest")
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) &&
    installed_local_observation_limits(parsed) is Some(limits) else {
    return Err("InvalidRunInspectRequest")
  }
  installed_local_with_saved_run(lease, run_ref, (
    journal,
    authority,
    selected,
    _,
  ) => {
    journal
    .inspect_saved_run_in_original_read(authority, selected, limits)
    .map_err(issue => Adoption(issue))
    .bind(view => view.map_err(issue => SavedState(issue)))
  }).map_err(installed_local_inspect_failure)
}
