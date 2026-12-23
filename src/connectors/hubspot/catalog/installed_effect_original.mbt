///|
/// References in the checked installed UPDATE profile. The installing Host
/// may resolve these only against its current signed configuration inventory.
pub struct InstalledUpdateSourceReference {
  registration : String
  connector_id : String
  source_path : String
}

///|
pub(all) enum InstalledUpdateConfigurationIssue {
  InvalidProfile
  InvalidSource
  ForeignAccount
  InvalidSite
  InvalidPublication
}

///|
fn installed_update_text(fields : @decode.ObjectView, name : String) -> String? {
  @decode.lookup(fields, name).bind(value => {
    @decode.text(value).to_option().filter(text => !text.is_empty())
  })
}

///|
fn installed_update_source_reference(
  profile : @decode.Cursor,
) -> Result[InstalledUpdateSourceReference, InstalledUpdateConfigurationIssue] {
  guard @decode.closed_object(profile, [
      "version", "connectorId", "sourceProfilePath", "writes",
    ])
    is Ok(fields) &&
    installed_update_text(fields, "version") ==
    Some("actql-installed-hubspot-effect/0.1") &&
    installed_update_text(fields, "connectorId") is Some(connector_id) &&
    installed_update_text(fields, "sourceProfilePath") is Some(source_path) &&
    @decode.required(fields, "writes").to_option().bind(@decode.array_length)
    is Some(write_count) &&
    write_count > 0 else {
    return Err(InvalidProfile)
  }
  Ok({ registration: "hubspot", connector_id, source_path, })
}

///|
pub fn select_registered_update_source(
  registration : String?,
  profile : @decode.Cursor,
) -> Result[InstalledUpdateSourceReference?, InstalledUpdateConfigurationIssue] {
  if !registered_update_has_linked_source(registration) {
    return Ok(None)
  }
  installed_update_source_reference(profile).map(value => Some(value))
}

///|
pub fn registered_update_has_linked_source(registration : String?) -> Bool {
  registration == Some("hubspot")
}

///|
/// Identity and locators borrowed from the same protected Source document as
/// the Mapping compiler. These fields do not authorize any of the operations.
pub struct InstalledUpdateSiteReference {
  portal_id : String
  site_path : String
  metadata_path : String
  account_resource : String
  properties_resource : String
}

///|
pub fn InstalledUpdateSourceReference::read_site_reference(
  self : Self,
  source : @decode.Cursor,
  source_account : Bytes,
) -> Result[InstalledUpdateSiteReference, InstalledUpdateConfigurationIssue] {
  guard @decode.closed_object(source, [
      "version", "connectorId", "portalId", "resources", "metadataPath", "siteProfilePath",
      "metadataResources", "accountConfigurationWire", "limits", "queryAliases",
    ])
    is Ok(fields) &&
    installed_update_text(fields, "version") ==
    Some("actql-installed-hubspot-source/0.1") &&
    installed_update_text(fields, "connectorId") == Some(self.connector_id) &&
    installed_update_text(fields, "accountConfigurationWire") is Some(account) &&
    installed_update_text(fields, "portalId") is Some(portal_id) &&
    portal_id.length() <= 11 &&
    portal_id[0] != '0' &&
    portal_id.iter().all(unit => unit >= '0' && unit <= '9') &&
    installed_update_text(fields, "siteProfilePath") is Some(site_path) &&
    installed_update_text(fields, "metadataPath") is Some(metadata_path) &&
    site_path != metadata_path &&
    site_path != self.source_path &&
    metadata_path != self.source_path &&
    @decode.required(fields, "metadataResources").bind(value => {
      @decode.closed_object(value, ["account", "properties"])
    })
    is Ok(resources) &&
    installed_update_text(resources, "account") is Some(account_resource) &&
    installed_update_text(resources, "properties") is Some(properties_resource) &&
    account_resource != properties_resource else {
    return Err(InvalidSource)
  }
  if @utf8.encode(account) != source_account {
    return Err(ForeignAccount)
  }
  Ok({
    portal_id,
    site_path,
    metadata_path,
    account_resource,
    properties_resource,
  })
}

///|
pub struct InstalledUpdateSiteOriginal {
  origin : String
  authority : String
  secret_path : String
}

///|
/// Bind the retained publication to this exact connector, portal and Site.
/// The already checked Mapping/credential constructors still own the complete
/// property inventory and the admitted HTTPS origin.
pub fn InstalledUpdateSourceReference::read_site_original(
  self : Self,
  reference : InstalledUpdateSiteReference,
  site : @decode.Cursor,
  publication : @decode.Cursor,
) -> Result[InstalledUpdateSiteOriginal, InstalledUpdateConfigurationIssue] {
  guard @decode.closed_object(site, [
      "version", "apiOrigin", "caPath", "credentialAuthorityId", "credentialKeyId",
      "credentialPrivateKeyPath", "environment", "journalRoot", "namespaceId", "siteGeneration",
      "siteKey", "tokenEnvironment",
    ])
    is Ok(fields) &&
    installed_update_text(fields, "version") ==
    Some("actql-installed-hubspot-site/0.1") &&
    installed_update_text(fields, "apiOrigin") is Some(origin) &&
    @credential.InstalledCredentialSite::admit(fields, path => {
      path.has_prefix("/")
    })
    is Some(credential) &&
    installed_update_text(fields, "tokenEnvironment") is Some(secret_path) else {
    return Err(InvalidSite)
  }
  guard @decode.closed_object(publication, [
      "version", "connectorId", "portalId", "apiOrigin", "accountBody", "objects",
    ])
    is Ok(metadata) &&
    installed_update_text(metadata, "version") ==
    Some("actql-hubspot-read-metadata/0.1") &&
    installed_update_text(metadata, "connectorId") == Some(self.connector_id) &&
    installed_update_text(metadata, "portalId") == Some(reference.portal_id) &&
    installed_update_text(metadata, "apiOrigin") == Some(origin) else {
    return Err(InvalidPublication)
  }
  Ok({ origin, authority: credential.issuer, secret_path, })
}
