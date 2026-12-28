///|
pub struct NativeLocalProjectHttpConfiguration {
  connection : @host.ClientProjectHttpConnection
  registration : @http_sources.InstalledHttpSourceRegistration
  reader : @http_sources.PreparedHttpSourceReader
  definition_cid : String?
}

///|
pub(all) enum NativeLocalProjectHttpConfigurationIssue {
  ProjectHttpConnection(@host.ClientProjectHttpConnectionIssue)
  RegisteredReader(@local.InstalledHttpSourceInstallationIssue)
  ProjectHttpConstructionCapacity
}

///|
fn project_registered_http_source(
  connector : String,
) -> @http_sources.InstalledHttpSourceRegistration? {
  @http_sources.installed_http_source_registration(
    @http_sources.installed_http_source_profile_version(connector),
  )
}

///|
/// Borrow the registered reader and its origin policy for an authored
/// connection. The credential remains a reference until a Source obtains a grant.
pub fn prepare_native_local_project_http_configuration(
  connections : @host.ClientProjectConnections,
  index : Int32,
  directory : String,
  fund : (Int64, Int64) -> Bool,
  definition~ : String? = None,
  transform~ : @list.RestPageTransform? = None,
  restoring~ : Bool = false,
) -> Result[
  NativeLocalProjectHttpConfiguration,
  NativeLocalProjectHttpConfigurationIssue,
] {
  guard connections.at(index) is Some((connection_alias, connector, _)) else {
    return Err(
      ProjectHttpConnection({ path: "connections", reason: Required, }),
    )
  }
  let path = "connections." + connection_alias
  let builtin = project_registered_http_source(connector)
  let (registration, missing_decode_page) = match (builtin, definition) {
    (Some(registration), None) if transform is None => (registration, None)
    (Some(_), _) =>
      return Err(
        ProjectHttpConnection({
          path: path + ".definition",
          reason: Unexpected,
        }),
      )
    (None, None) =>
      return Err(
        ProjectHttpConnection({ path: path + ".connector", reason: Invalid, }),
      )
    (None, Some(wire)) => {
      let field = path + ".definition"
      // The original text and the common definition reader's working
      // inventory are funded before UTF-8 encoding and parsing.
      guard @host.client_project_connections_admission_construction_inventory(
          wire,
        ).bind(@execution.preparation_representation_cost)
        is Some(bytes) &&
        fund(bytes, bytes) else {
        return Err(ProjectHttpConstructionCapacity)
      }
      match
        @http_sources.external_rest_source_registration(
          connector,
          @utf8.encode(wire),
        ) {
        Ok((registration, requires_transform)) if requires_transform ==
          (transform is Some(_)) => (registration, None)
        Ok((registration, true)) if restoring =>
          (registration, Some(connection_alias))
        Ok((_, true)) =>
          return Err(
            ProjectHttpConnection({ path: field, reason: TransformRequiresSdk, }),
          )
        Err(TransformRequiresSingleSource) =>
          return Err(
            ProjectHttpConnection({
              path: field,
              reason: TransformRequiresSingleSource,
            }),
          )
        Ok((_, false)) | Err(_) =>
          return Err(ProjectHttpConnection({ path: field, reason: Invalid, }))
      }
    }
  }
  let reader = match
    registration.reader.prepare(transform~, missing_decode_page~) {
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
      external=definition is Some(_),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let definition_cid = definition.map(wire => http_source_binding_cid([wire]))
  Ok({ connection, registration, reader, definition_cid, })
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
    TransformRequiresSdk => " requires SDK decodePage"
    TransformRequiresSingleSource => " transform requires exactly one Source"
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
