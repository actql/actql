///|
fn installed_local_plan_failure(issue : InstalledLocalRuntimeIssue) -> String {
  match issue {
    Adoption(
      Journal(AuthorizationDenied | ForeignRun | ChangedIntent)
      | CustodyLost,
    )
    | SavedState(Journal(AuthorizationDenied | ForeignRun | ChangedIntent)) =>
      "RunObservationAccessDenied"
    Adoption(Journal(CapacityExceeded))
    | SavedState(Journal(CapacityExceeded)) => "InvalidClientHostRunPlanView"
    _ => "ClientOperationUnavailable"
  }
}

///|
#export_name("clientInstalledLocalRunPlan")
pub fn client_installed_local_run_plan(
  lease : InstalledLocalSdkLease,
  wire : String,
) -> Result[String, String] {
  let parsed = @json.parse(wire) catch {
    _ => return Err("InvalidRunPlanRequest")
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) &&
    installed_local_observation_limits(parsed) is Some(limits) else {
    return Err("InvalidRunPlanRequest")
  }
  installed_local_with_saved_run(lease, run_ref, (
    journal,
    authority,
    selected,
    _,
  ) => {
    journal
    .lookup_submitted_run_plan_for_original_in_original_read(
      authority, selected, limits,
    )
    .map_err(issue => Adoption(issue))
    .bind(plan => plan.map_err(issue => SavedState(issue)))
    .bind(plan => {
      journal
      .saved_run_plan_reply_in_original_read(
        plan,
        authority.run_read_scope(),
        max_wire_bytes=limits.0.to_int64(),
      )
      .map_err(issue => Adoption(issue))
    })
  }).map_err(installed_local_plan_failure)
}
