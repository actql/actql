///|
/// Bind only the process-local row decoders. Selecting an authored Project
/// also adopts its definition texts through the same retained Local Host.
#export_name("clientConfigureInstalledProjectRest")
pub fn client_configure_installed_project_rest(
  original : InstalledLocalRuntime,
  directory : String?,
  decode_page : (String) -> @rest_list.RestPageTransform?,
) -> @js_async.Promise[Result[Bool, String]] {
  @js_async.Promise::from_async(() => {
    guard original.journal is Some(journal) &&
      original.site_close is None &&
      original.project_rest_decoders is None else {
      return Err("InstalledSourceInitializationUnavailable")
    }
    original.project_rest_decoders = Some(decode_page)
    match directory {
      None => Ok(true)
      Some(path) => {
        guard original.retained is Some(retained) else {
          return Err("InstalledSourceInitializationUnavailable")
        }
        retained
        .adopt_sdk_project_rest(journal, path, decode_page)
        .map(_ => true)
        .map_err(issue => {
          match issue {
            ProjectSourceConnection(issue) =>
              @installed_host.local_project_source_connection_code(issue)
            HttpSourceConfiguration(issue) =>
              @installed_host.local_http_source_configuration_code(issue)
            ConfigurationLimit => "ConfigurationLimit"
            _ => "InstalledSourceInitializationUnavailable"
          }
        })
      }
    }
  })
}
