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
  connection : String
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
    [
      "owner", "repo", "namespaceId", "environment", "siteKey", "credentialAuthorityId",
      "credentialKeyId",
    ].all(name => @decode.lookup(site, name) is Some(_)) &&
    @decode.required(site, "siteGeneration").bind(@decode.safe_integer) is Ok(_) &&
    ["credentialPrivateKeyPath", "journalRoot"].all(name => {
      text(name) is Some(value) && absolute(value)
    }) &&
    text("tokenEnvironment") is Some(token_environment) &&
    !token_environment.is_empty() &&
    token_environment.length() <= 64 &&
    token_environment
    .iter()
    .all(character => {
      character == '_' ||
      (character >= 'A' && character <= 'Z') ||
      (character >= '0' && character <= '9')
    }) &&
    !(token_environment[0] >= '0' && token_environment[0] <= '9') else {
    return Err(InvalidSite)
  }
  if @decode.lookup(site, "caPath") is Some(ca_path) &&
    !(@decode.text(ca_path) is Ok(path) && absolute(path)) {
    return Err(InvalidSite)
  }
  guard text("owner") is Some(owner) &&
    text("repo") is Some(repo) &&
    repository_access_valid(owner, repo) else {
    return Err(InvalidRepository)
  }
  guard text("credentialAuthorityId") is Some(authority) &&
    !authority.is_empty() &&
    ["namespaceId", "environment", "siteKey", "credentialKeyId"].all(name => {
      text(name) is Some(value) && !value.is_empty()
    }) else {
    return Err(InvalidCredentialSite)
  }
  let host = origin.clamped_view(start=8).to_owned()
  Ok({
    origin,
    owner,
    repo,
    authority,
    connection: "github:" + host + "/" + owner + "/" + repo,
  })
}
