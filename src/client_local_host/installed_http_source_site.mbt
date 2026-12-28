///|
pub(all) enum InstalledHttpSiteConnection {
  ConnectorId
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
  priv resource_classifications : Map[String, @environment.DataClassification]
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
  origin~ : @http.RestHttpsOriginPolicy = Configured,
) -> Result[InstalledHttpSourceSite, InstalledHttpSourceInstallationIssue] {
  let text = @credential.installed_credential_site_text
  let fields = [
    "version", "apiOrigin", "credentialAuthorityId", "credentialKeyId", "credentialPrivateKeyPath",
    "environment", "journalRoot", "namespaceId", "siteGeneration", "siteKey", "caPath",
    "credentialPublicKeyPath", "credentialSecretPath", "tokenEnvironment", "resourceClassifications",
  ]
  fields.append(connector_fields)
  guard @decode.closed_object(site, fields) is Ok(fields) &&
    text(fields, "version") == Some(version) &&
    installed_source_site_origin(fields, origin) is Some(origin) &&
    @credential.InstalledCredentialSite::admit(fields, path => {
      path.has_prefix("/")
    })
    is Some(credential) &&
    installed_http_source_optional_path(fields, "caPath") is Ok(ca_path) &&
    installed_http_source_optional_path(fields, "credentialPublicKeyPath")
    is Ok(public_key_path) &&
    installed_http_source_optional_path(fields, "credentialSecretPath")
    is Ok(secret_path) &&
    installed_http_source_environment_secret(fields) is Ok(environment) &&
    installed_http_site_resource_classifications(fields)
    is Some(resource_classifications) else {
    return Err(Site)
  }
  let secret : InstalledHttpSourceSecret = match (secret_path, environment) {
    (Some(_), Some(_)) => return Err(Site)
    (Some(path), None) => InstalledHttpSourceSecret::File(path)
    (None, Some(name)) => Environment(name)
    (None, None) => Resolver
  }
  Ok({
    origin,
    credential,
    ca_path,
    public_key_path,
    secret,
    resource_classifications,
  })
}

///|
fn installed_http_site_resource_classifications(
  fields : @decode.ObjectView,
) -> Map[String, @environment.DataClassification]? {
  let classifications = Map([])
  match @decode.field(fields, "resourceClassifications") {
    Missing => ()
    ExplicitNull => return None
    Present(value) => {
      guard @decode.object_length(value) is Some(count) else { return None }
      for index in 0..<count {
        guard @decode.field_at(value, index) is Some((resource, name)) &&
          !resource.is_empty() &&
          @decode.text(name)
          .to_option()
          .bind(@environment.data_classification_from_name)
          is Some(classification) else {
          return None
        }
        classifications[resource] = classification
      }
    }
  }
  Some(classifications)
}

///|
/// Select the policy owned by this Site for the exact resource.
pub fn InstalledHttpSourceSite::resource_classification(
  self : Self,
  resource : String,
) -> @environment.DataClassification {
  self.resource_classifications.get(resource).unwrap_or(@environment.Unknown)
}

///|
fn InstalledHttpSourceProfile::site_classification(
  self : Self,
  resource : String,
) -> @environment.DataClassification {
  self.site_classifications.get(resource).unwrap_or(@environment.Unknown)
}

///|
/// Lend Site classifications to generation. Verify the resulting policy
/// before a reader can be selected, including when it restores a publication.
pub fn InstalledHttpSourceSite::admit_classified_source(
  self : Self,
  adoption : InstalledHttpSourceAdoption,
  admit : (InstalledHttpSourceAdoption) -> Result[
    InstalledHttpSourceAdmission,
    InstalledHttpSourceInstallationIssue,
  ],
) -> Result[InstalledHttpSourceAdmission, InstalledHttpSourceInstallationIssue] {
  if self.resource_classifications.is_empty() {
    return admit(adoption)
  }
  let profile = {
    ..adoption.profile,
    site_classifications: self.resource_classifications,
  }
  admit({ ..adoption, profile, }).bind(admitted => {
    for view in admitted.definition.declaration.views {
      if self.resource_classifications.get(view.resource) is Some(minimum) {
        guard @environment.data_classification_from_name(view.classification)
          is Some(actual) &&
          (
            actual == minimum ||
            (
              actual != @environment.Unknown &&
              minimum != @environment.Unknown &&
              @environment.data_classification_rank(actual) >=
              @environment.data_classification_rank(minimum)
            )
          ) else {
          return Err(Profile)
        }
      }
    }
    Ok(admitted)
  })
}

///|
fn installed_source_site_origin(
  fields : @decode.ObjectView,
  policy : @http.RestHttpsOriginPolicy,
) -> String? {
  match @decode.field(fields, "apiOrigin") {
    Missing => policy.select(None)
    _ =>
      @credential.installed_credential_site_text(fields, "apiOrigin").bind(origin => {
        policy.select(Some(origin))
      })
  }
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
