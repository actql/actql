///|
#export_name("clientInstalledLocalStatus")
pub fn client_installed_local_status(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  guard installed_local_run_ref(parsed) is Some(reference) else {
    return Err(Adoption(InvalidInput))
  }
  installed_local_saved_status(lease, reference, now)
}

///|
fn installed_local_saved_status(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  installed_local_with_saved_run(lease, reference, (
    journal,
    authority,
    selected,
  ) => {
    journal
    .restore_status_original_in_original_read(authority, selected, now)
    .map_err(issue => Adoption(issue))
    .bind(observed => observed.map_err(issue => SavedState(issue)))
    .bind(observed => {
      if !observed.has_published_manifest() {
        return Ok(observed.wire())
      }
      match @host.client_status_journal_only_wire(observed.wire()) {
        Some(projected) => Ok(projected)
        None => Err(Adoption(Encoding))
      }
    })
  })
}

///|
fn[T] installed_local_with_saved_run(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  observe : (
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPolicyAuthority,
    @installed_host.NativeClientOriginalRunSelection,
  ) -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  let original = lease.original
  guard lease.connection.is_open() &&
    original.journal is Some(journal) &&
    original.submission is None else {
    return Err(Adoption(Closed))
  }
  journal
  .with_original_read(_ => {
    installed_local_adopted_run(journal, reference).bind(result => {
      let (policy, _, selected, _) = result
      let (principal, connection) = policy.subjects()
      let authority = match
        journal.admit_run_read_in_original_read(principal, connection) {
        Ok(value) => value
        Err(RunReadUnavailable) => return Err(Adoption(CustodyLost))
        Err(RunReadDenied) => return Err(Adoption(Journal(AuthorizationDenied)))
        Err(RunReadScope(issue)) => return Err(Adoption(issue))
      }
      observe(journal, authority, selected)
    })
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value)
}
