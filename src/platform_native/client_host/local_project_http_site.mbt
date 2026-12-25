///|
priv struct NativeLocalProjectHttpSite {
  original : @local.InstalledHttpSourceSite
  connector_id : String
}

///|
fn NativeLocalProjectHttpConfiguration::site_for_adoption(
  self : Self,
  host : NativeLocalHostConnection,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeLocalProjectHttpSite, NativeLocalAdoptionIssue] {
  let connection = self.connection
  let (credential_name, credential_reference) = match connection.token {
    Environment(name) => ("tokenEnvironment", name)
    File(path) => ("credentialSecretPath", path)
  }
  let store = host.adoption_cid
  let path = host.session.state_path
  let extent = store.length().to_int64() +
    path.length().to_int64() +
    self.registration.name.length().to_int64() +
    self.registration.site_version.length().to_int64() +
    connection.connection_alias.length().to_int64() +
    connection.origin.length().to_int64() +
    connection.ca_path.map(ca => ca.length().to_int64()).unwrap_or(0L) +
    credential_reference.length().to_int64()
  guard @execution.preparation_representation_cost(
      operator_metadata_units(24L, 48L, 16L, 6L * extent),
    )
    is Some(bytes) &&
    fund(bytes, bytes) else {
    return Err(ConfigurationLimit)
  }
  let site_key = http_source_binding_cid([
    "actql-project-http-site/0.1",
    store,
    self.registration.name,
    connection.connection_alias,
    connection.origin,
    connection.ca_path.unwrap_or(""),
    credential_name,
    credential_reference,
  ])
  let key_id = http_source_binding_cid([
    "actql-project-source-grant-key/0.1", store,
  ])
  let payload : Map[String, Json] = Map([
    ("version", Json::string(self.registration.site_version)),
    ("apiOrigin", Json::string(connection.origin)),
    ("credentialAuthorityId", Json::string(store)),
    ("credentialKeyId", Json::string(key_id)),
    (
      "credentialPrivateKeyPath",
      Json::string(path + "/" + local_project_source_signing_file),
    ),
    ("environment", Json::string("local")),
    ("journalRoot", Json::string(path)),
    ("namespaceId", Json::string(store)),
    ("siteGeneration", Json::number(0)),
    ("siteKey", Json::string(site_key)),
    (credential_name, Json::string(credential_reference)),
  ])
  if connection.ca_path is Some(ca) {
    payload["caPath"] = Json::string(ca)
  }
  let cursor = native_local_operator_settings_cursor(
    Some(fund),
    Json::object(payload).stringify(),
    max_input_bytes=65536,
  ) catch {
    NativeLocalOperatorSettingsIssue("LocalCommandPreparationLayoutUnavailable") =>
      return Err(ConfigurationLimit)
    _ => return Err(HttpSourceConfiguration(Site))
  }
  @local.admit_installed_http_source_site_with_fields(
    cursor,
    self.registration.site_version,
    self.registration.site_fields,
    origin=self.reader.origin,
  )
  .map_err(issue => NativeLocalAdoptionIssue::HttpSourceConfiguration(issue))
  .map(original => { original, connector_id: site_key[7:].to_owned(), })
}

///|
fn NativeLocalProjectHttpConfigurationIssue::adoption_issue(
  self : Self,
) -> NativeLocalAdoptionIssue {
  match self {
    ProjectHttpConnection(issue) => ProjectSourceConnection(issue)
    RegisteredReader(issue) => HttpSourceConfiguration(issue)
    ProjectHttpConstructionCapacity => ConfigurationLimit
  }
}

///|
/// Turn a selected authored connection into the same physical Source original
/// produced by adopted Site documents. The token still names its original
/// credential location. The adopted Account belongs to the Host.
fn NativeLocalJournalCapture::prepare_project_http_source(
  self : Self,
  host : NativeLocalHostConnection,
  selection : NativeLocalProjectSourceSelection,
  index : Int32,
  principal : String,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[NativeLocalHttpSourceOriginal, NativeLocalAdoptionIssue] {
  let fund = (retained, execution) => {
    self.fund_saved_result_read_metadata(retained, execution)
  }
  let configured = match
    prepare_native_local_project_http_configuration(
      selection.connections,
      index,
      selection.directory,
      fund,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue.adoption_issue())
  }
  let site = match configured.site_for_adoption(host, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (profile, profile_cursor) = match
    configured.prepare_profile(site.connector_id, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue.adoption_issue())
  }
  let admitted = match
    configured.admit_with_profile(
      {
        principal,
        site: site.original,
        managed_root: host.session.managed_root_path(),
      },
      profile,
      fund,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue.adoption_issue())
  }
  let registration = configured.registration
  let version = registration.site_version
  guard version.rev_find("/") is Some(separator) else {
    return Err(HttpSourceConfiguration(Profile))
  }
  finish_native_local_http_source_preparation(admitted, {
    registration,
    site: site.original,
    profile,
    profile_cursor,
    project_signer: Some(selection.signer),
    principal,
    revision: registration.name + version[separator:].to_owned(),
    max_ca_bytes: None,
    site_fields: Map([]),
    discovery_files: [],
    account: () => Ok(account),
  })
}

///|
pub struct NativeLocalProjectHttpSources {
  originals : Array[NativeLocalHttpSourceOriginal]
  check : @host.ClientProjectReadCheck
  selection_cid : String
}

///|
/// Prepare the selected HTTP Site and the existing Catalog read publication
/// together. Both refer to the same declaration and Account connection.
pub fn NativeLocalJournalCapture::prepare_project_http_sources_in_original_read(
  self : Self,
  environment : @checked.CheckEnvironment,
  principal : String,
) -> Result[NativeLocalProjectHttpSources?, NativeLocalAdoptionIssue] {
  let selection = match self.project_source_selection_in_original_read() {
    Ok(None) => return Ok(None)
    Ok(Some(value)) => value
    Err(issue) => return Err(issue)
  }
  self.prepare_selected_project_http_sources_in_original_read(
    selection, environment, principal,
  )
}

///|
/// Restore one already selected Project under the same adopted Store.
pub fn NativeLocalJournalCapture::prepare_selected_project_http_sources_in_original_read(
  self : Self,
  selection : NativeLocalProjectSourceSelection,
  environment : @checked.CheckEnvironment,
  principal : String,
) -> Result[NativeLocalProjectHttpSources?, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) &&
    selection.adoption_cid == host.adoption_cid else {
    return Err(CustodyLost)
  }
  let account = host.session.configuration
  let count = selection.connections.count()
  if count == 0 {
    return Ok(None)
  }
  guard @execution.preparation_array_representation(2L, count.to_int64(), false).bind(
      @execution.preparation_representation_cost,
    )
    is Some(bytes) &&
    self.fund_saved_result_read_metadata(bytes, bytes) else {
    return Err(ConfigurationLimit)
  }
  let inputs : Array[(String, NativeLocalHttpSourceOriginal)] = Array(
    capacity=count,
  )
  for
    (index, query_name) in native_local_project_http_connection_indices(
      selection.connections,
    ) {
    match
      self.prepare_project_http_source(
        host, selection, index, principal, account,
      ) {
      Ok(original) => inputs.push((query_name, original))
      Err(issue) => return Err(issue)
    }
  }
  if inputs.is_empty() {
    return Ok(None)
  }
  @host.prepare_funded_client_project_read_check(
    environment,
    inputs,
    entry => {
      let (query_name, original) = entry
      {
        query_alias: query_name,
        connection: original.describe.connection,
        declaration: original.definition.declaration,
        short_listing_alias: false,
      }
    },
    _ => account,
    principal,
    units => {
      if @execution.preparation_representation_cost(units) is Some(bytes) &&
        self.fund_saved_result_read_metadata(bytes, bytes) {
        Ok(())
      } else {
        Err(ConfigurationLimit)
      }
    },
    _ => HttpSourceConfiguration(Profile),
  ).map(check => {
    let originals = inputs.map(entry => entry.1)
    Some({ originals, check, selection_cid: selection.selection_cid, })
  })
}
