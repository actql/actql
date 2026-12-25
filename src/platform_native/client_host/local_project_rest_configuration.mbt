///|
pub struct NativeLocalProjectRestConfiguration {
  connection : @host.ClientProjectHttpConnection
  site_version : String
  definition : @local.InstalledHttpSourceDefinition
}

///|
pub(all) enum NativeLocalProjectRestConfigurationIssue {
  RestConnection(@host.ClientProjectHttpConnectionIssue)
  RegisteredReader(@local.InstalledHttpSourceInstallationIssue)
  RestConstructionCapacity
}

///|
/// Prepare the configured REST declaration with the installed registry and its
/// usual reader. The identifier comes from the Host's Site selection. Project
/// credentials remain references until the adopted Source obtains a grant.
pub fn prepare_native_local_project_rest_configuration(
  connections : @host.ClientProjectConnections,
  index : Int32,
  directory : String,
  connector_id : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  NativeLocalProjectRestConfiguration,
  NativeLocalProjectRestConfigurationIssue,
] {
  guard connections.at(index) is Some((connection_alias, connector, _)) else {
    return Err(RestConnection({ path: "connections", reason: Required, }))
  }
  let path = "connections." + connection_alias + ".connector"
  guard @http_sources.installed_http_source_registration(
      @http_sources.installed_http_source_profile_version(connector),
    )
    is Some(registration) &&
    registration.reader is Rest(read) else {
    return Err(RestConnection({ path, reason: Invalid, }))
  }
  let selected = match read() {
    Ok(value) => value
    Err(issue) => return Err(RegisteredReader(issue))
  }
  let connection = match
    connections.funded_http_connection(
      index,
      Default(selected.origin),
      directory,
      units => {
        guard @execution.preparation_representation_cost(units) is Some(bytes) &&
          fund(bytes, bytes) else {
          return Err(RestConstructionCapacity)
        }
        Ok(())
      },
      issue => RestConnection(issue),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let profile_units = operator_metadata_units(
    3L,
    4L,
    1L,
    "{\"connectorId\":\"\"}".length().to_int64() +
    6L * connector_id.length().to_int64(),
  )
  guard @execution.preparation_representation_cost(profile_units)
    is Some(profile_bytes) &&
    fund(profile_bytes, profile_bytes) else {
    return Err(RestConstructionCapacity)
  }
  let profile : Json = { "connectorId": Json::string(connector_id) }
  let profile_cursor = native_local_operator_settings_cursor(
    Some(fund),
    profile.stringify(),
    max_input_bytes=65536,
  ) catch {
    NativeLocalOperatorSettingsIssue("LocalCommandPreparationLayoutUnavailable") =>
      return Err(RestConstructionCapacity)
    _ => return Err(RegisteredReader(Profile))
  }
  @local.admit_installed_rest_list(
    {
      profile: @local.installed_http_source_profile(
        profile_cursor,
        origin_units=connection.origin.length(),
      ),
      origin: connection.origin,
      site_fields: Map([]),
      files: Map([]),
      project_store_command: None,
      fund,
    },
    selected,
  )
  .map_err(issue => RegisteredReader(issue))
  .map(definition => {
    connection,
    site_version: registration.site_version,
    definition,
  })
}
