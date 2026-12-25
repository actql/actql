///|
pub(all) enum InstalledHttpSiteConnection {
  ConnectorId
  PrefixedConnectorId(String)
  SiteField(String)
  ProfilePair(String, String)
  HttpsAuthorityAndSiteFields(Array[String])
}

///|
pub struct InstalledHttpSourceSite {
  origin : String
  credential : @credential.InstalledCredentialSite
  ca_path : String?
  public_key_path : String?
  secret : InstalledHttpSourceSecret
}

///|
pub fn installed_http_source_absolute_path(
  fields : @decode.ObjectView,
  name : String,
) -> String? {
  @credential.installed_credential_site_text(fields, name).filter(path => {
    path.has_prefix("/")
  })
}

///|
fn installed_http_source_optional_path(
  fields : @decode.ObjectView,
  name : String,
) -> Result[String?, InstalledHttpSourceInstallationIssue] {
  match @decode.field(fields, name) {
    Missing => Ok(None)
    _ =>
      match installed_http_source_absolute_path(fields, name) {
        Some(path) => Ok(Some(path))
        None => Err(Site)
      }
  }
}

///|
pub fn admit_installed_http_source_site(
  site : @decode.Cursor,
  version : String,
) -> Result[InstalledHttpSourceSite, InstalledHttpSourceInstallationIssue] {
  admit_installed_http_source_site_with_fields(site, version, [])
}

///|
pub fn admit_installed_http_source_site_with_fields(
  site : @decode.Cursor,
  version : String,
  connector_fields : Array[String],
  fixed_origin? : String,
) -> Result[InstalledHttpSourceSite, InstalledHttpSourceInstallationIssue] {
  let text = @credential.installed_credential_site_text
  let fields = [
    "version", "apiOrigin", "credentialAuthorityId", "credentialKeyId", "credentialPrivateKeyPath",
    "environment", "journalRoot", "namespaceId", "siteGeneration", "siteKey", "caPath",
    "credentialPublicKeyPath", "credentialSecretPath", "tokenEnvironment",
  ]
  fields.append(connector_fields)
  guard @decode.closed_object(site, fields) is Ok(fields) &&
    text(fields, "version") == Some(version) &&
    installed_source_site_origin(fields, fixed_origin) is Some(origin) &&
    canonical_installed_http_source_origin(origin) &&
    @credential.InstalledCredentialSite::admit(fields, path => {
      path.has_prefix("/")
    })
    is Some(credential) &&
    installed_http_source_optional_path(fields, "caPath") is Ok(ca_path) &&
    installed_http_source_optional_path(fields, "credentialPublicKeyPath")
    is Ok(public_key_path) &&
    installed_http_source_optional_path(fields, "credentialSecretPath")
    is Ok(secret_path) &&
    installed_http_source_environment_secret(fields) is Ok(environment) else {
    return Err(Site)
  }
  let secret : InstalledHttpSourceSecret = match (secret_path, environment) {
    (Some(_), Some(_)) => return Err(Site)
    (Some(path), None) => InstalledHttpSourceSecret::File(path)
    (None, Some(name)) => Environment(name)
    (None, None) => Resolver
  }
  Ok({ origin, credential, ca_path, public_key_path, secret, })
}

///|
fn installed_http_source_environment_secret(
  fields : @decode.ObjectView,
) -> Result[String?, InstalledHttpSourceInstallationIssue] {
  match @decode.field(fields, "tokenEnvironment") {
    Missing => Ok(None)
    ExplicitNull => Err(Site)
    Present(value) => {
      guard @decode.text(value) is Ok(name) &&
        @credential.installed_credential_environment_name(name) else {
        return Err(Site)
      }
      Ok(Some(name))
    }
  }
}

///|
fn installed_source_site_origin(
  fields : @decode.ObjectView,
  fixed : String?,
) -> String? {
  match @decode.field(fields, "apiOrigin") {
    Missing => fixed
    _ =>
      @credential.installed_credential_site_text(fields, "apiOrigin").filter(actual => {
        fixed.map_or(true, expected => actual == expected)
      })
  }
}
