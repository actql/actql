///|
#external
pub type InstalledResourceDiscoveryAuthority

///|
extern "js" fn installed_resource_discovery_authority(
  principal : String,
  visible : (String, String) -> Result[Bool, String],
  select : (String, FixedArray[String?]) -> Int32,
) -> InstalledResourceDiscoveryAuthority =
  #|(principal, visible, select) => ({principal, visible, select})

///|
priv enum InstalledResourceDiscoveryCaller {
  Local(@host.ClientLocalConnectionLease)
  Https(String, () -> Bytes?)
}

///|
fn InstalledLocalRuntime::resource_discovery_authority(
  self : Self,
  caller : InstalledResourceDiscoveryCaller,
) -> Result[InstalledResourceDiscoveryAuthority, String] {
  guard self.journal is Some(journal) else {
    return Err("ClientConnectionDenied")
  }
  let principal = match caller {
    Local(connection) => {
      guard connection.is_open() &&
        journal.with_original_read(_ => {
          journal.local_resource_principal_in_original_read()
        })
        is Ok(Some(principal)) else {
        return Err("ClientConnectionDenied")
      }
      principal
    }
    Https(principal, _) => {
      guard self.configured_https_scope is Some(_) &&
        journal.accepts_configured_https_peer("remote", principal) else {
        return Err("ClientConnectionDenied")
      }
      principal
    }
  }
  Ok(
    installed_resource_discovery_authority(
      principal,
      (connection, resource) => {
        journal
        .with_original_read(_ => {
          match caller {
            Local(lease) => {
              guard lease.is_open() else {
                return Err("ClientConnectionDenied")
              }
              journal
              .authorize_in_original_read({
                principal,
                connection,
                resource,
                operation: "read",
              })
              .map(outcome => outcome is @authorization.Allow(_))
              .map_err(_ => "ResourceDiscoveryDenied")
            }
            Https(_, account) =>
              journal
              .configured_https_check_subject_in_original_read(
                principal,
                account(),
              )
              .map(subject => (subject.3)(connection, resource))
              .map_err(_ => "ResourceDiscoveryDenied")
          }
        })
        .map_err(_ => "ResourceDiscoveryDenied")
        .bind(value => value)
      },
      @installed_host.native_local_discovery_source_index,
    ),
  )
}

///|
#export_name("clientInstalledLocalResourceDiscovery")
pub fn client_installed_local_resource_discovery(
  lease : InstalledLocalSdkLease,
) -> Result[InstalledResourceDiscoveryAuthority, String] {
  lease.original.resource_discovery_authority(Local(lease.connection))
}

///|
#export_name("clientInstalledConfiguredHttpsResourceDiscovery")
pub fn client_installed_configured_https_resource_discovery(
  original : InstalledLocalRuntime,
  principal : String,
  account : () -> Bytes?,
) -> Result[InstalledResourceDiscoveryAuthority, String] {
  original.resource_discovery_authority(Https(principal, account))
}
