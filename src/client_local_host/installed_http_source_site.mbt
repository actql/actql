///|
pub struct InstalledHttpSourceSite {
  origin : String
  credential : @credential.InstalledCredentialSite
  connection_id : String?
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
  origin_field~ : String = "apiOrigin",
  connection_id_field~ : String? = None,
) -> Result[InstalledHttpSourceSite, InstalledHttpSourceInstallationIssue] {
  let text = @credential.installed_credential_site_text
  let fields = [
    "version", origin_field, "credentialAuthorityId", "credentialKeyId", "credentialPrivateKeyPath",
    "environment", "journalRoot", "namespaceId", "siteGeneration", "siteKey", "caPath",
    "credentialPublicKeyPath", "credentialSecretPath", "tokenEnvironment",
  ]
  fields.append(connector_fields)
  guard @decode.closed_object(site, fields) is Ok(fields) &&
    text(fields, "version") == Some(version) &&
    text(fields, origin_field) is Some(origin) &&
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
  let connection_id = match connection_id_field {
    None => None
    Some(field) => {
      guard text(fields, field) is Some(identity) else { return Err(Site) }
      Some(identity)
    }
  }
  Ok({ origin, credential, connection_id, ca_path, public_key_path, secret, })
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
