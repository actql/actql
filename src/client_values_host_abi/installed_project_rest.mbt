///|
pub type InstalledRestPageDecoder = (String, (String) -> Unit) -> Unit

///|
fn select_installed_rest_decoder(
  select : (String, (InstalledRestPageDecoder) -> Unit) -> Unit,
  connection : String,
) -> @rest_list.RestPageTransform? {
  let original : Ref[InstalledRestPageDecoder?] = Ref(None)
  select(connection, decode => original.val = Some(decode))
  original.val.map(decode => {
    rows => {
      let projected : Ref[String?] = Ref(None)
      decode(rows, value => projected.val = Some(value))
      projected.val
    }
  })
}

///|
/// Bind only the process-local row decoders. Selecting an authored Project
/// also adopts its definition texts through the same retained Local Host.
#export_name("clientConfigureInstalledProjectRest")
pub fn client_configure_installed_project_rest(
  original : InstalledLocalRuntime,
  directory : String,
  select : (String, (InstalledRestPageDecoder) -> Unit) -> Unit,
) -> @js_async.Promise[Result[Bool, String]] {
  @js_async.Promise::from_async(() => {
    guard original.journal is Some(journal) &&
      original.site_close is None &&
      original.project_rest_decoders is None else {
      return Err("InstalledSourceInitializationUnavailable")
    }
    let decode_page = connection => {
      select_installed_rest_decoder(select, connection)
    }
    original.project_rest_decoders = Some(decode_page)
    if directory.is_empty() {
      Ok(true)
    } else {
      guard original.retained is Some(retained) else {
        return Err("InstalledSourceInitializationUnavailable")
      }
      retained
      .adopt_sdk_project_rest(journal, directory, decode_page)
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
  })
}

///|
#export_name("clientPublishInstalledProjectSource")
pub fn client_publish_installed_project_source(
  original : InstalledLocalRuntime,
) -> Result[String, String] {
  guard original.journal is Some(journal) &&
    original.project_http is Some(project) else {
    return Err("InstalledSourcePublicationUnsupported")
  }
  journal
  .with_original_read(_ => project.publication_in_original_read(journal))
  .map_err(_ => "InstalledSourcePublicationUnavailable")
  .bind(result => {
    result.map_err(issue => {
      match issue {
        CustodyLost => "LocalAccountJournalOriginalChanged"
        ConfigurationLimit => "ConfigurationLimit"
        _ => "InstalledSourcePublicationUnavailable"
      }
    })
  })
}
