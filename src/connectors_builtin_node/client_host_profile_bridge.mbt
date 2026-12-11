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

///|
#export_name("clientNodeHostConnectionMatches")
pub fn client_node_host_connection_matches(
  principal : String,
  mode : String,
  namespace_id : String,
  authority_scope : String,
  actor : String,
  connection_mode : String,
  connection_owner : String,
  has_reference : Bool,
  requested_namespace : String,
  requested_scope : String,
) -> Bool {
  @publication_host.client_host_connection_matches(
    principal,
    mode,
    (namespace_id, authority_scope),
    actor,
    connection_mode,
    connection_owner,
    if has_reference {
      Some((requested_namespace, requested_scope))
    } else {
      None
    },
  )
}
