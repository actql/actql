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
  let mut extent = store.length().to_int64() +
    path.length().to_int64() +
    self.registration.name.length().to_int64() +
    self.registration.site_version.length().to_int64() +
    connection.connection_alias.length().to_int64() +
    connection.origin.length().to_int64() +
    connection.ca_path.map(ca => ca.length().to_int64()).unwrap_or(0L) +
    credential_reference.length().to_int64() +
    self.definition_cid.map(cid => cid.length().to_int64()).unwrap_or(0L)
  for (name, value) in connection.profile_parameters {
    extent += name.length().to_int64() + value.length().to_int64()
  }
  let parameter_count = connection.profile_parameters.length().to_int64()
  guard @execution.preparation_representation_cost(
      operator_metadata_units(24L, 48L + 2L * parameter_count, 16L, 6L * extent),
    )
    is Some(bytes) &&
    fund(bytes, bytes) else {
    return Err(ConfigurationLimit)
  }
  let site_key_parts = [
    "actql-project-http-site/0.1",
    store,
    self.registration.name,
    connection.connection_alias,
    connection.origin,
    connection.ca_path.unwrap_or(""),
    credential_name,
    credential_reference,
  ]
  for (name, value) in connection.profile_parameters {
    site_key_parts.push(name)
    site_key_parts.push(value)
  }
  if self.definition_cid is Some(cid) {
    site_key_parts.push(cid)
  }
  let site_key = http_source_binding_cid(site_key_parts)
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
  transform : @list.RestPageTransform?,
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
      definition=selection.connections
        .at(index)
        .bind(entry => selection.definitions.get(entry.0)),
      transform~,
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
  let original = match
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
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard selection.standard_account is Some(original_cid) &&
    original_cid == account.configuration_cid() else {
    return Ok(original)
  }
  self
  .prepare_standard_project_source_account(original.describe)
  .map(read => {
    let describe = {
      ..original.describe,
      account: Some(read),
      standard_account: Some({ original_cid, }),
    }
    { ..original, describe, }
  })
}

///|
// The automatic Account covers the selected Site's declared reads. Its
// control records are never used to authorize Run or Effect operations.
fn NativeLocalJournalCapture::prepare_standard_project_source_account(
  self : Self,
  source : NativeLocalSiteProfile,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalAdoptionIssue,
] {
  let views = source.declaration.views
  guard @execution.preparation_array_representation(
      2L,
      views.length().to_int64(),
      false,
    ).bind(@execution.preparation_representation_cost)
    is Some(bytes) &&
    self.fund_saved_result_read_metadata(bytes, bytes) else {
    return Err(ConfigurationLimit)
  }
  let targets : Array[(String, String)] = Array(capacity=views.length())
  for view in views {
    targets.push((source.connection, view.resource))
  }
  let prepare = (request : @authorization.AccountConfigurationConstruction) => {
    local_account_construction_cost(request.retained) is Some(retained) &&
    local_account_construction_cost(request.execution) is Some(execution) &&
    self.fund_saved_result_read_metadata(retained, execution)
  }
  guard @authorization.local_standard_file_account_configuration_prepared(
      targets, prepare,
    )
    is Some(Ok((_, wire))) else {
    return Err(ConfigurationLimit)
  }
  guard @authorization.admit_account_configuration_json_prepared(wire, prepare)
    is Some(Ok(account)) else {
    return Err(ConfigurationLimit)
  }
  Ok(account)
}

///|
pub struct NativeLocalProjectHttpSources {
  originals : Array[NativeLocalHttpSourceOriginal]
  check : @host.ClientProjectReadCheck
  selection_cid : String
  priv aliases : Array[(String, NativeLocalHttpSourceOriginal)]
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
  decode_page~ : (String) -> @list.RestPageTransform? = _ => None,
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
        host,
        selection,
        index,
        principal,
        account,
        decode_page(query_name),
      ) {
      Ok(original) => inputs.push((query_name, original))
      Err(issue) => return Err(issue)
    }
  }
  if inputs.is_empty() {
    return Ok(None)
  }
  self
  .prepare_project_http_check(inputs, environment, account, principal)
  .map(check => {
    let originals = inputs.map(entry => entry.1)
    Some({
      originals,
      check,
      selection_cid: selection.selection_cid,
      aliases: inputs,
    })
  })
}

///|
/// SDK and HTTPS reuse the selected Site originals from their opening Read.
/// An explicit adoption cannot give that connection different physical ports.
pub fn NativeLocalProjectHttpSources::prepare_request_check_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  environment : @checked.CheckEnvironment,
  policy : NativeLocalRunPolicyBinding,
  https_subject : NativeLocalConfiguredHttpsCheckSubject?,
) -> Result[@host.ClientProjectReadCheck, NativeLocalAdoptionIssue] {
  let current = match (https_subject, policy.https_write) {
    (Some(subject), _) => Ok(subject.account)
    (None, Some(write)) => Ok(write.authority.configured_https_write_account())
    (None, None) =>
      capture.configuration_in_original_read().map(account => Some(account))
  }
  current.bind(account => {
    match account {
      Some(account) =>
        capture.prepare_project_http_check(
          self.aliases,
          environment,
          account,
          policy.principal,
        )
      None =>
        capture
        .configuration_in_original_read()
        .bind(account => {
          capture.prepare_project_http_check(
            [],
            environment,
            account,
            policy.principal,
          )
        })
    }
  })
}

///|
/// Publish the current checked declarations selected by the same adopted
/// Project and Account used for a normal Source request.
pub fn NativeLocalProjectHttpSources::publication_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
) -> Result[String, NativeLocalAdoptionIssue] {
  journal.with_current_adoption_material_in_original_read((host, _, operations) => {
    guard host.project_source_selection_is_current(
      self.selection_cid,
      operations.reads,
    ) else {
      return Err(CustodyLost)
    }
    journal
    .bind_adopted_sdk_run_policy_in_original_read()
    .bind(policy => {
      journal
      .adopted_sdk_request_environment_in_original_read(policy)
      .bind(base => {
        self
        .prepare_request_check_in_original_read(
          journal,
          base.environment,
          policy,
          None,
        )
        .map(check => check.publication)
      })
    })
  })
}

///|
fn NativeLocalJournalCapture::prepare_project_http_check(
  self : Self,
  inputs : Array[(String, NativeLocalHttpSourceOriginal)],
  environment : @checked.CheckEnvironment,
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
) -> Result[@host.ClientProjectReadCheck, NativeLocalAdoptionIssue] {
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
    entry => {
      let profile = entry.1.describe
      if profile.standard_account is Some(standard) &&
        standard.original_cid == account.configuration_cid() {
        profile.account.unwrap_or(account)
      } else {
        account
      }
    },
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
  )
}
