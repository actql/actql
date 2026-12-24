///|
#export_name("clientProgramInstalledManagedDuckDBCapture")
pub fn client_program_installed_managed_duckdb_capture(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  occurrence : Int32,
) -> Result[
  (
    @planning.QueryRequirement,
    @client_local_host.ClientInstalledCaptureCapacity,
  ),
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.installed_managed_pending_catalog_query(
    owner, prepared, request, occurrence,
  )
}
