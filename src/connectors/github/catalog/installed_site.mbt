///|
pub let installed_site_version : String = "actql-installed-github-site/0.1"

///|
pub(all) enum InstalledSiteIssue {
  InvalidSite
  InvalidRepository
  InvalidCredentialSite
}

///|
pub struct InstalledSiteIdentity {
  origin : String
  owner : String
  repo : String
  authority : String
  credential : @credential.InstalledCredentialSite
  connection : String
  token_environment : String
  ca_path : String?
}

///|
/// Decode the installed Site's document before any credential or publication
/// read. The platform supplies its URL and absolute-path predicates.
pub fn read_installed_site(
  cursor : @decode.Cursor,
  valid_origin : (String) -> Bool,
  absolute : (String) -> Bool,
) -> Result[InstalledSiteIdentity, InstalledSiteIssue] {
  guard @decode.closed_object(cursor, [
      "version", "apiOrigin", "owner", "repo", "namespaceId", "environment", "siteKey",
      "siteGeneration", "credentialAuthorityId", "credentialKeyId", "credentialPrivateKeyPath",
      "journalRoot", "tokenEnvironment", "caPath",
    ])
    is Ok(site) else {
    return Err(InvalidSite)
  }
  let text = name => installed_repository_text(site, name)
  guard text("version") == Some(installed_site_version) &&
    text("apiOrigin") is Some(origin) &&
    origin.has_prefix("https://") &&
    valid_origin(origin) &&
    @credential.InstalledCredentialSite::admit(site, absolute)
    is Some(credential) &&
    text("tokenEnvironment") is Some(token_environment) &&
    @credential.installed_credential_environment_name(token_environment) else {
    return Err(InvalidSite)
  }
  let ca_path = match @decode.lookup(site, "caPath") {
    None => None
    Some(ca_path) => {
      guard @decode.text(ca_path) is Ok(path) && absolute(path) else {
        return Err(InvalidSite)
      }
      Some(path)
    }
  }
  guard text("owner") is Some(owner) &&
    text("repo") is Some(repo) &&
    repository_access_valid(owner, repo) else {
    return Err(InvalidRepository)
  }
  Ok({
    origin,
    owner,
    repo,
    authority: credential.issuer,
    credential,
    connection: github_repository_connection(origin, owner, repo),
    token_environment,
    ca_path,
  })
}

///|
fn github_repository_connection(
  origin : String,
  owner : String,
  repo : String,
) -> String {
  "github:" + origin.clamped_view(start=8).to_owned() + "/" + owner + "/" + repo
}
