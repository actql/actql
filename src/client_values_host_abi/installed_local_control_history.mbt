///|
#export_name("clientInstalledLocalLookupControlOperation")
pub fn client_installed_local_lookup_control_operation(
  lease : InstalledLocalSdkLease,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    lookup_installed_control_operation(LocalStatus(lease, None), wire, decide)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsLookupControlOperation")
pub fn client_installed_configured_https_lookup_control_operation(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    lookup_installed_control_operation(
      ConfiguredHttpsStatus(original, principal, current_account, None),
      wire,
      decide,
    )
  })
}

///|
async fn lookup_installed_control_operation(
  owner : InstalledPublicationStatusOwner,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> Result[String, String] {
  let invalid = "InvalidClientHostControlOperationLookup"
  let request = @json.parse(wire) catch { _ => return Err(invalid) }
  guard request is Object(fields) &&
    fields.get("operationRef") is Some(operation) &&
    installed_local_run_ref(request) is Some(run_ref) &&
    installed_local_observation_limits(
      request, @host.client_static_plan_limits_valid,
    )
    is Some(limits) else {
    return Err(invalid)
  }
  read_installed_control_operation(owner, run_ref, operation, limits, decide)
}

///|
async fn read_installed_control_operation(
  owner : InstalledPublicationStatusOwner,
  run_ref : InstalledLocalRunRef,
  operation : Json,
  limits : (Int32, Int32, Int32),
  decide : NodeConfiguredSourceDecision,
) -> Result[String, String] {
  owner.with_authorized_run(run_ref, decide, installed_local_inspect_failure, owner => {
    owner
    .with_saved_run(run_ref, (journal, authority, selected, _) => {
      journal
      .lookup_saved_control_operation_in_original_read(
        authority, selected, operation, limits,
      )
      .map_err(issue => Adoption(issue))
    })
    .map_err(issue => {
      match (owner, issue) {
        (ConfiguredHttpsStatus(_, _, _, _), Adoption(Journal(ForeignRun))) =>
          "ClientConnectionDenied"
        _ => installed_local_inspect_failure(issue)
      }
    })
    .bind(result => result)
  })
}
