///|
fn open_salesforce_effect_profile(
  profile : @decode.Cursor,
) -> Result[@decode.ObjectView, @decode.Issue] {
  @decode.closed_object(profile, [
    "accountConfigurationWire", "connectorId", "publicationPath", "siteProfilePath",
    "version", "writes",
  ])
}

///|
/// Read the two existing locator fields of the installed Salesforce profile.
/// Connector declaration, mappings and credential admission belong to the
/// checked connector and Effect owners that consume these originals.
pub fn salesforce_effect_profile_references(
  profile : @decode.Cursor,
  source_account : Bytes,
) -> (String, String)? {
  guard open_salesforce_effect_profile(profile) is Ok(fields) &&
    @decode.lookup(fields, "version").bind(value => {
      @decode.text(value).to_option()
    }) ==
    Some("actql-installed-salesforce-effect/0.1") &&
    @decode.lookup(fields, "accountConfigurationWire").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(account) &&
    @utf8.encode(account) == source_account &&
    @decode.lookup(fields, "siteProfilePath").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(site) &&
    @decode.lookup(fields, "publicationPath").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(publication) else {
    return None
  }
  Some((site, publication))
}

///|
pub fn decode_salesforce_effect_site(
  cursor : @decode.Cursor,
  principal : String,
) -> (InstalledSalesforceSite, String, String)? {
  guard @decode.closed_object(cursor, [
      "apiVersion", "caPath", "cliAlias", "cliUsername", "connectionRevision", "credentialAuthorityId",
      "credentialKeyId", "credentialPrivateKeyPath", "environment", "instanceOrigin",
      "journalRoot", "namespaceId", "orgId", "siteGeneration", "siteKey", "version",
    ])
    is Ok(fields) else {
    return None
  }
  let text = name => {
    @decode.lookup(fields, name).bind(value => @decode.text(value).to_option())
  }
  guard text("version") == Some("actql-installed-salesforce-site/0.1") &&
    @credential.InstalledCredentialSite::admit(fields, path => {
      path.has_prefix("/")
    })
    is Some(credential) &&
    text("apiVersion") is Some(api_version) &&
    text("connectionRevision") is Some(revision) &&
    text("orgId") is Some(org) &&
    text("instanceOrigin") is Some(origin) &&
    @credential.valid_origin(origin) &&
    credential.site_generation <= 2147483647L else {
    return None
  }
  installed_salesforce_site(
    credential.namespace_id,
    principal,
    credential.environment,
    revision,
    org,
    credential.site_key,
    credential.site_generation.to_int(),
    origin,
  )
  .to_option()
  .map(site => (site, credential.issuer, api_version))
}
