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
      profile_parameters=registration.project_profile_parameters,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ connection, registration, reader, })
}

///|
fn NativeLocalProjectHttpConfiguration::prepare_profile(
  self : Self,
  connector_id : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  (@local.InstalledHttpSourceProfile, @decode.Cursor),
  NativeLocalProjectHttpConfigurationIssue,
] {
  let connection = self.connection
  let mut profile_text = "{\"connectorId\":\"\"}".length().to_int64() +
    6L * connector_id.length().to_int64()
  for (key, value) in connection.profile_parameters {
    profile_text += 6L +
      6L * (key.length().to_int64() + value.length().to_int64())
  }
  let count = connection.profile_parameters.length().to_int64()
  let profile_units = operator_metadata_units(
    3L + 2L * count,
    4L + 2L * count,
    1L + count,
    profile_text,
  )
  guard @execution.preparation_representation_cost(profile_units)
    is Some(profile_bytes) &&
    fund(profile_bytes, profile_bytes) else {
    return Err(ProjectHttpConstructionCapacity)
  }
  let profile : Map[String, Json] = Map([
    ("connectorId", Json::string(connector_id)),
  ])
  for (key, value) in connection.profile_parameters {
    profile[key] = Json::string(value)
  }
  let profile_cursor = native_local_operator_settings_cursor(
    Some(fund),
    Json::object(profile).stringify(),
    max_input_bytes=65536,
  ) catch {
    NativeLocalOperatorSettingsIssue("LocalCommandPreparationLayoutUnavailable") =>
      return Err(ProjectHttpConstructionCapacity)
    _ => return Err(RegisteredReader(Profile))
  }
  Ok(
    (
      @local.installed_http_source_profile(
        profile_cursor,
        origin_units=connection.origin.length(),
      ),
      profile_cursor,
    ),
  )
}

///|
/// The installed reader sees the same Site and profile as other Host Sources.
fn NativeLocalProjectHttpConfiguration::admit_with_profile(
  self : Self,
  site : @local.InstalledHttpSourceSiteRead,
  profile : @local.InstalledHttpSourceProfile,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  NativeLocalProjectHttpConfigurationIssue,
] {
  (self.reader.admit)(
    {
      profile,
      origin: self.connection.origin,
      site_fields: Map([]),
      files: Map([]),
      project_store_command: None,
      fund,
    },
    site,
  ).map_err(issue => RegisteredReader(issue))
}

///|
pub fn NativeLocalProjectHttpConfiguration::admit(
  self : Self,
  site : @local.InstalledHttpSourceSiteRead,
  connector_id : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  NativeLocalProjectHttpConfigurationIssue,
] {
  self
  .prepare_profile(connector_id, fund)
  .bind(pair => self.admit_with_profile(site, pair.0, fund))
}

///|
pub fn local_project_source_connection_code(
  issue : @host.ClientProjectHttpConnectionIssue,
) -> String {
  let reason = match issue.reason {
    Required => " is required"
    Unexpected => " is unexpected"
    Invalid => " is invalid"
    Capacity => " exceeds the configuration capacity"
  }
  issue.path + reason
}

///|
// File connections keep their existing local acquisition. Other entries use
// the same HTTP registry at adoption and when restoring the selection.
fn native_local_project_http_connection_indices(
  connections : @host.ClientProjectConnections,
) -> Iter[(Int32, String)] {
  let mut next = 0
  Iter(
    () => {
      guard connections.at(next) is Some((name, connector, _)) else {
        return None
      }
      let index = next
      next += 1
      Some((index, name, connector))
    },
    size_hint=connections.count(),
  ).filter_map(entry => {
    if entry.2 == "local" {
      None
    } else {
      Some((entry.0, entry.1))
    }
  })
}
