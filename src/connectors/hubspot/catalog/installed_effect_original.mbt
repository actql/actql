///|
fn installed_update_text(fields : @decode.ObjectView, name : String) -> String? {
  @decode.lookup(fields, name).bind(value => {
    @decode.text(value).to_option().filter(text => !text.is_empty())
  })
}

///|
pub fn installed_update_source_reference(
  profile : @decode.Cursor,
) -> Result[
  @installed_effect.InstalledLinkedEffectSourceReference,
  @installed_effect.InstalledLinkedEffectConfigurationIssue,
] {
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
    return Err(InvalidConfiguration)
  }
  Ok({ connector_id, source_path, })
}

///|
pub fn read_installed_update_site_reference(
  source_ref : @installed_effect.InstalledLinkedEffectSourceReference,
  source : @decode.Cursor,
  source_account : Bytes,
) -> Result[
  @installed_effect.InstalledLinkedEffectSiteReference,
  @installed_effect.InstalledLinkedEffectConfigurationIssue,
] {
  guard @decode.closed_object(source, [
      "version", "connectorId", "portalId", "resources", "metadataPath", "siteProfilePath",
      "metadataResources", "accountConfigurationWire", "limits", "queryAliases",
    ])
    is Ok(fields) &&
    installed_update_text(fields, "version") ==
    Some("actql-installed-hubspot-source/0.1") &&
    installed_update_text(fields, "connectorId") ==
    Some(source_ref.connector_id) &&
    installed_update_text(fields, "accountConfigurationWire") is Some(account) &&
    installed_update_text(fields, "portalId") is Some(portal_id) &&
    portal_id.length() <= 11 &&
    portal_id[0] != '0' &&
    portal_id.iter().all(unit => unit >= '0' && unit <= '9') &&
    installed_update_text(fields, "siteProfilePath") is Some(site_path) &&
    installed_update_text(fields, "metadataPath") is Some(metadata_path) &&
    site_path != metadata_path &&
    site_path != source_ref.source_path &&
    metadata_path != source_ref.source_path &&
    @decode.required(fields, "metadataResources").bind(value => {
      @decode.closed_object(value, [
        "hubspot:account:details", "hubspot:properties:read",
      ])
    })
    is Ok(resources) &&
    installed_update_text(resources, "hubspot:account:details")
    is Some(account_resource) &&
    installed_update_text(resources, "hubspot:properties:read")
    is Some(properties_resource) &&
    account_resource != properties_resource else {
    return Err(InvalidConfiguration)
  }
  if @utf8.encode(account) != source_account {
    return Err(ForeignAccount)
  }
  Ok({
    scope: portal_id,
    site_path,
    metadata_path,
    read_resources: (account_resource, properties_resource),
  })
}

///|
/// Bind the retained publication to this exact connector, portal and Site.
pub fn read_installed_update_site(
  source_ref : @installed_effect.InstalledLinkedEffectSourceReference,
  reference : @installed_effect.InstalledLinkedEffectSiteReference,
  site : @decode.Cursor,
  publication : @decode.Cursor,
) -> Result[
  @installed_effect.InstalledLinkedEffectSite,
  @installed_effect.InstalledLinkedEffectConfigurationIssue,
] {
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
    return Err(InvalidConfiguration)
  }
  guard @decode.closed_object(publication, [
      "version", "connectorId", "portalId", "apiOrigin", "accountBody", "objects",
    ])
    is Ok(metadata) &&
    installed_update_text(metadata, "version") ==
    Some("actql-hubspot-read-metadata/0.1") &&
    installed_update_text(metadata, "connectorId") ==
    Some(source_ref.connector_id) &&
    installed_update_text(metadata, "portalId") == Some(reference.scope) &&
    installed_update_text(metadata, "apiOrigin") == Some(origin) else {
    return Err(InvalidConfiguration)
  }
  Ok({ origin, authority: credential.issuer, secret_path, })
}
