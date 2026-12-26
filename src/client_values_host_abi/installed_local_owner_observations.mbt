///|
#export_name("clientInstalledConfiguredHttpsObserveOwners")
pub fn client_installed_configured_https_observe_owners(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  now : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  InstalledPublicationStatusOwner::ConfiguredHttpsStatus(
    original,
    principal,
    current_account,
    None,
  ).observe_owners(wire, now, decide)
}

///|
#export_name("clientInstalledLocalObserveOwners")
pub fn client_installed_local_observe_owners(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  InstalledPublicationStatusOwner::LocalStatus(lease, None).observe_owners(
    wire, now, decide,
  )
}

///|
fn InstalledPublicationStatusOwner::observe_owners(
  self : Self,
  wire : String,
  now : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    let invalid = "InvalidClientOwnerObservationRequest"
    let request = @json.parse(wire) catch { _ => return Err(invalid) }
    guard installed_local_run_ref(request) is Some(run_ref) else {
      return Err(invalid)
    }
    self.with_authorized_run(run_ref, decide, installed_local_inspect_failure, owner => {
      owner
      .with_saved_run(run_ref, (journal, authority, selected, _) => {
        journal
        .observe_saved_owners_in_original_read(
          authority,
          selected,
          request,
          now(),
        )
        .map_err(issue => Adoption(issue))
      })
      .map_err(installed_local_inspect_failure)
      .bind(value => value)
    })
  })
}
