///|
#export_name("clientInstalledConfiguredHttpsObserveOwners")
pub fn client_installed_configured_https_observe_owners(
  original : InstalledLocalRuntime,
  principal : String,
  current_account : () -> Bytes?,
  wire : String,
  now : Double,
) -> Result[String, String] {
  let invalid = "InvalidClientOwnerObservationRequest"
  let request = @json.parse(wire) catch { _ => return Err(invalid) }
  guard installed_local_run_ref(request) is Some(run_ref) else {
    return Err(invalid)
  }
  ConfiguredHttpsStatus(original, principal, current_account)
  .with_saved_run(run_ref, (journal, authority, selected, _) => {
    journal
    .observe_saved_owners_in_original_read(authority, selected, request, now)
    .map_err(issue => Adoption(issue))
  })
  .map_err(installed_local_inspect_failure)
  .bind(value => value)
}
