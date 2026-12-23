///|
pub struct InstalledHttpSourceSite {
  origin : String
  credential : @credential.InstalledCredentialSite
  ca_path : String?
  public_key_path : String?
  secret_path : String?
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
) -> Result[InstalledHttpSourceSite, InstalledHttpSourceInstallationIssue] {
  let text = @credential.installed_credential_site_text
  let fields = [
    "version", "apiOrigin", "credentialAuthorityId", "credentialKeyId", "credentialPrivateKeyPath",
    "environment", "journalRoot", "namespaceId", "siteGeneration", "siteKey", "caPath",
    "credentialPublicKeyPath", "credentialSecretPath",
  ]
  fields.append(connector_fields)
  guard @decode.closed_object(site, fields) is Ok(fields) &&
    text(fields, "version") == Some(version) &&
    text(fields, "apiOrigin") is Some(origin) &&
    canonical_installed_http_source_origin(origin) &&
    @credential.InstalledCredentialSite::admit(fields, path => {
      path.has_prefix("/")
    })
    is Some(credential) &&
    installed_http_source_optional_path(fields, "caPath") is Ok(ca_path) &&
    installed_http_source_optional_path(fields, "credentialPublicKeyPath")
    is Ok(public_key_path) &&
    installed_http_source_optional_path(fields, "credentialSecretPath")
    is Ok(secret_path) else {
    return Err(Site)
  }
  Ok({ origin, credential, ca_path, public_key_path, secret_path, })
}

///|
pub fn InstalledHttpSourceSite::secret(
  self : Self,
) -> InstalledHttpSourceSecret {
  match self.secret_path {
    Some(path) => File(path)
    None => Resolver
  }
}

///|
pub fn installed_http_source_environment_secret(
  fields : @decode.ObjectView,
  name : String,
) -> Result[InstalledHttpSourceSecret?, InstalledHttpSourceInstallationIssue] {
  match @decode.field(fields, name) {
    Missing => Ok(None)
    ExplicitNull => Err(Site)
    Present(value) => {
      guard @decode.text(value) is Ok(environment) &&
        !environment.is_empty() &&
        environment.length() <= 64 &&
        environment[0].to_int().to_char() is Some(first) &&
        (first == '_' || (first >= 'A' && first <= 'Z')) &&
        environment
        .iter()
        .all(character => {
          character == '_' ||
          (character >= 'A' && character <= 'Z') ||
          (character >= '0' && character <= '9')
        }) else {
        return Err(Site)
      }
      Ok(Some(Environment(environment)))
    }
  }
}
