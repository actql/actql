///|
pub type InstalledRestPageDecoder = (String, (String) -> Unit) -> Unit

///|
/// Choose the Local project and REST opening from already admitted options.
/// An explicit decoder-only registration does not adopt the working directory.
#export_name("clientInstalledLocalProjectRestSelection")
pub fn client_installed_local_project_rest_selection(
  options : InstalledLocalOptionsSelection,
  resolve_directory : (String) -> String,
  current_directory : () -> String,
) -> (String, Bool, String) {
  let explicit = match options.rest_project_directory {
    Some(directory) if !directory.is_empty() => resolve_directory(directory)
    _ => ""
  }
  let has_project = options.project is Some(_)
  let project_directory = if !explicit.is_empty() {
    explicit
  } else if has_project || options.profile is AdoptedMockInstallation {
    current_directory()
  } else {
    ""
  }
  (
    project_directory,
    has_project || options.rest_project_directory is Some(_),
    if has_project {
      project_directory
    } else {
      explicit
    },
  )
}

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
    if directory.is_empty() ||
      (original.project is Some(_) && !original.project_files_enabled) {
      Ok(true)
    } else {
      guard original.retained is Some(retained) else {
        return Err("InstalledSourceInitializationUnavailable")
      }
      retained
      .adopt_sdk_project_rest(
        journal,
        directory,
        decode_page,
        project=original.project,
      )
      .map(_ => true)
      .map_err(issue => {
        match issue {
          ProjectSourceConnection(issue) =>
            @installed_host.local_project_source_connection_code(issue)
          HttpSourceConfiguration(issue) =>
            @installed_host.local_http_source_configuration_code(issue)
          SourceChanged => "LocalAccountJournalOriginalChanged"
          ConfigurationLimit => "ConfigurationLimit"
          _ => "InstalledSourceInitializationUnavailable"
        }
      })
    }
  })
}
