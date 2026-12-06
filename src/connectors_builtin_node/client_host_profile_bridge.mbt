///|
#export_name("clientNodeInstalledHostProfile")
pub fn client_node_installed_host_profile(
  remote : Bool,
  scope_ref : String,
  workspace : String,
  debug_operations : Bool,
) -> String {
  @client_local_host.installed_client_profile(
    remote, scope_ref, workspace, debug_operations,
  ).stringify()
}
