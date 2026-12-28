///|
fn salesforce_query_profile(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[
  (@decode.ObjectView, String),
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard profile.fields([
      "connectorId", "publicationPath", "resources", "queryAliases",
    ])
    is Ok(fields) &&
    @local.installed_http_source_absolute_path(fields, "publicationPath")
    is Some(path) else {
    return Err(Profile)
  }
  Ok((fields, path))
}

///|
pub fn salesforce_source_selected_files(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  salesforce_query_profile(profile).map(binding => [binding.1])
}

///|
/// Supply the common reader with the original Catalog and the provider's
/// accepted Describe projection. The caller lends the selected Site binding.
fn admit_salesforce_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
  site : InstalledSalesforceSite,
  api_version : String,
) -> Result[
  (
    @local.InstalledHttpSourceDefinition,
    @local.InstalledDiscoveryCatalog,
    @catalog.DescribeLimits,
    Int32,
  ),
  @local.InstalledHttpSourceInstallationIssue,
] {
  let (fields, path) = match salesforce_query_profile(adoption.profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.lookup(fields, "resources") is Some(resources) &&
    adoption.files.get(path) is Some(publication) &&
    adoption.profile.dimensions is Some(size) else {
    return Err(Profile)
  }
  let resources = effect_publication_texts(resources) catch {
    _ => return Err(Profile)
  }
  let (original, catalog, describe_limits) = restore_selected_salesforce_source_publication(
    site,
    publication.cursor,
    connector_id,
    resources,
    {
      max_bytes: size.declaration_bytes,
      max_nodes: size.declaration_nodes,
      max_depth: 64,
    },
    capacity => {
      (adoption.fund)(
        @execution.execution_capacity_retained_bytes(capacity),
        @execution.execution_capacity_execution_bytes(capacity),
      )
    },
  ) catch {
    SalesforceEffectPublicationCapacity => return Err(Limits)
    _ => return Err(Profile)
  }
  guard installed_salesforce_row_declaration(original) is Ok(declaration) &&
    installed_salesforce_query_routes(original, api_version) is Ok(routes) else {
    return Err(Profile)
  }
  @local.admit_installed_prepared_http_list(
    adoption,
    {
      catalog: AdoptedDeclaration(declaration),
      authentication: @http.rest_bearer_auth(),
      operations: routes.operations,
      quota_refusal: None,
      max_page_size: Some(2000),
    },
    selection => {
      installed_salesforce_query_preparation(
        original, routes, selection, api_version, describe_limits, 4096,
      )
    },
  ).map(definition => {
    (definition, catalog, describe_limits, size.declaration_bytes)
  })
}

///|
pub fn admit_installed_salesforce_http_source(
  adoption : @local.InstalledHttpSourceAdoption,
  original : @local.InstalledHttpSourceSiteRead,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let field = name => {
    adoption.site_fields
    .get(name)
    .bind(value => {
      @decode.text(value).to_option().filter(text => !text.is_empty())
    })
  }
  let site = original.site
  let credential = site.credential
  guard field("apiVersion") is Some(api_version) &&
    field("orgId") is Some(org_id) &&
    field("connectionRevision") is Some(revision) &&
    installed_salesforce_site(
      credential.namespace_id,
      original.principal,
      credential.environment,
      revision,
      org_id,
      credential.site_key,
      credential.site_generation,
      site.origin,
      classify=resource => site.resource_classification(resource),
    )
    is Ok(binding) else {
    return Err(Site)
  }
  let command = match (field("cliAlias"), field("cliUsername")) {
    (None, None) => None
    (Some(org_alias), Some(username)) => {
      guard salesforce_query_command_credential(binding, org_alias, username)
        is Some(command) else {
        return Err(Site)
      }
      Some(command)
    }
    _ => return Err(Site)
  }
  admit_salesforce_source_definition(adoption, binding, api_version).map(original => {
    let (definition, catalog, describe_limits, observation_bytes) = original
    let discovery : @local.InstalledDiscoveryQueryDefinition = {
      catalog,
      describe_bytes: describe_limits.max_bytes,
      display_bytes: salesforce_peek_max_display_bytes,
      prepare: (input, subject) => {
        installed_salesforce_peek_codec(
          binding, api_version, describe_limits, observation_bytes, input, subject,
        )
      },
    }
    {
      ..@local.installed_http_source_admission(definition),
      command,
      discovery: Some(discovery),
    }
  })
}
