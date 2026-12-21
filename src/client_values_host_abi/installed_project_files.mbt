///|
pub(all) struct InstalledProjectDirectory {
  list : (() -> Bool, (String, String, Int64, Int64, Int32, String) -> Bool) -> @js_async.Promise[
    Bool,
  ]
  close : () -> @js_async.Promise[Bool]
}

///|
#export_name("clientInstallLocalProjectFiles")
pub fn client_install_local_project_files(
  original : InstalledLocalRuntime,
  directory : String,
  open : (
    String,
    Bool,
    () -> Bool,
    @installed_host.NativeLocalProjectDirectoryLimits,
  ) -> InstalledProjectDirectory,
) -> Bool {
  if !original.project_files_enabled {
    return true
  }
  guard original.journal is Some(_) &&
    original.project_files is None &&
    @installed_host.native_local_project_files(
      directory,
      original.root_primitives,
      (path, version, current, limits) => {
        let physical = open(path, version, current, limits)
        {
          list: async fn(check_project, accept) noraise {
            (physical.list)(check_project, accept).wait() catch {
              _ => false
            }
          },
          close: async fn() noraise {
            (physical.close)().wait() catch {
              _ => false
            }
          },
          retry_close: retry_site_physical_close(physical.close),
        }
      },
    )
    is Some(project) else {
    return false
  }
  original.project_files = Some(project)
  true
}
