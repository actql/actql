///|
pub struct NativeLocalProjectHttpConfiguration {
  connection : @host.ClientProjectHttpConnection
  registration : @http_sources.InstalledHttpSourceRegistration
  reader : @http_sources.PreparedHttpSourceReader
}

///|
pub(all) enum NativeLocalProjectHttpConfigurationIssue {
  ProjectHttpConnection(@host.ClientProjectHttpConnectionIssue)
  RegisteredReader(@local.InstalledHttpSourceInstallationIssue)
  ProjectHttpConstructionCapacity
}

///|
/// Borrow the registered reader and its origin policy for an authored
/// connection. The credential remains a reference until a Source obtains a grant.
pub fn prepare_native_local_project_http_configuration(
  connections : @host.ClientProjectConnections,
  index : Int32,
  directory : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  NativeLocalProjectHttpConfiguration,
  NativeLocalProjectHttpConfigurationIssue,
] {
  guard connections.at(index) is Some((connection_alias, connector, _)) else {
    return Err(
      ProjectHttpConnection({ path: "connections", reason: Required, }),
    )
  }
  let path = "connections." + connection_alias + ".connector"
  guard @http_sources.installed_http_source_registration(
      @http_sources.installed_http_source_profile_version(connector),
    )
    is Some(registration) else {
    return Err(ProjectHttpConnection({ path, reason: Invalid, }))
  }
  let reader = match registration.reader.prepare() {
    Ok(value) => value
    Err(issue) => return Err(RegisteredReader(issue))
  }
  let connection = match
    connections.funded_http_connection(
      index,
      reader.origin,
      directory,
      units => {
        guard @execution.preparation_representation_cost(units) is Some(bytes) &&
          fund(bytes, bytes) else {
          return Err(ProjectHttpConstructionCapacity)
        }
        Ok(())
      },
      issue => ProjectHttpConnection(issue),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ connection, registration, reader, })
}

///|
/// The installed reader sees the same Site and profile as other Host Sources.
pub fn NativeLocalProjectHttpConfiguration::admit(
  self : Self,
  site : @local.InstalledHttpSourceSiteRead,
  connector_id : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  NativeLocalProjectHttpConfigurationIssue,
] {
  let connection = self.connection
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
    return Err(ProjectHttpConstructionCapacity)
  }
  let profile : Json = { "connectorId": Json::string(connector_id) }
  let profile_cursor = native_local_operator_settings_cursor(
    Some(fund),
    profile.stringify(),
    max_input_bytes=65536,
  ) catch {
    NativeLocalOperatorSettingsIssue("LocalCommandPreparationLayoutUnavailable") =>
      return Err(ProjectHttpConstructionCapacity)
    _ => return Err(RegisteredReader(Profile))
  }
  (self.reader.admit)(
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
    site,
  ).map_err(issue => RegisteredReader(issue))
}
