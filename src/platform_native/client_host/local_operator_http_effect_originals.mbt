///|
fn github_effect_site_text(
  object : @decode.ObjectView,
  name : String,
) -> String? {
  @decode.required(object, name).bind(@decode.text).to_option()
}

///|
// Select the same Site identity used by the installed GitHub provider.
// Paths in this record name configuration only. Admission opens none of them.
fn github_effect_site_identity(
  cursor : @decode.Cursor,
) -> (String, String, String, String)? {
  guard @decode.closed_object(cursor, [
      "version", "apiOrigin", "owner", "repo", "namespaceId", "environment", "siteKey",
      "siteGeneration", "credentialAuthorityId", "credentialKeyId", "credentialPrivateKeyPath",
      "journalRoot", "tokenEnvironment", "caPath",
    ])
    is Ok(site) else {
    return None
  }
  let text = name => github_effect_site_text(site, name)
  guard text("version") == Some("actql-installed-github-site/0.1") &&
    text("apiOrigin") is Some(origin) &&
    @credential.valid_origin(origin) &&
    !origin.contains("\\") &&
    text("owner") is Some(owner) &&
    text("repo") is Some(repo) &&
    @github.repository_access_valid(owner, repo) &&
    text("credentialAuthorityId") is Some(authority) &&
    !authority.is_empty() &&
    @decode.required(site, "siteGeneration").bind(@decode.safe_integer) is Ok(_) &&
    ["namespaceId", "environment", "siteKey", "credentialKeyId"].all(name => {
      text(name) is Some(value) && !value.is_empty()
    }) &&
    ["credentialPrivateKeyPath", "journalRoot"].all(name => {
      text(name) is Some(value) && value.has_prefix("/")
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
    return None
  }
  if @decode.lookup(site, "caPath") is Some(ca_path) &&
    !(@decode.text(ca_path) is Ok(path) && path.has_prefix("/")) {
    return None
  }
  Some((origin, owner, repo, authority))
}

///|
fn check_local_github_effect_originals(
  connector : String,
  site : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  issuer : NativeLocalSelectedFile?,
  fund : (Int64, Int64) -> Bool,
  issuer_subject : (String, String)?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let site_cursor = match local_operator_http_effect_cursor(site.body, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard github_effect_site_identity(site_cursor)
    is Some((origin, owner, repo, authority)) else {
    return Err(CustodyLost)
  }
  let published = match
    local_operator_http_effect_cursor(publication.body, fund, max_nodes=1024) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @github.read_installed_repository_publication(
      published, origin, owner, repo, connector,
    )
    is Ok(_) else {
    return Err(CustodyLost)
  }
  if issuer is Some(file) {
    let cursor = match
      local_operator_http_effect_cursor(
        file.body,
        fund,
        max_input_bytes=8192,
        max_nodes=32,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard decode_native_local_credential_issuer_selection(cursor)
      is Ok(selection) &&
      selection.issuer_authority == authority else {
      return Err(CustodyLost)
    }
    if issuer_subject is Some((principal, connection)) &&
      (selection.principal != principal || selection.connection != connection) {
      return Err(CustodyLost)
    }
  }
  Ok(())
}

///|
fn select_local_operator_http_effect_originals(
  effect : NativeLocalHttpEffectFiles,
  settings : NativeLocalConfigurationSelection,
  source_path : String,
  account : Bytes,
  fund : (Int64, Int64) -> Bool,
  issuer_subject~ : (String, String)? = None,
) -> Result[
  (NativeLocalSelectedFile, NativeLocalSelectedFile, NativeLocalSelectedFile),
  NativeLocalAdoptionIssue,
] {
  let selected = name => {
    settings.files.iter().find_first(file => file.name == name)
  }
  guard selected(effect.profile) is Some(profile) &&
    selected(effect.site) is Some(site) &&
    selected(effect.publication) is Some(publication) else {
    return Err(CustodyLost)
  }
  let cursor = match local_operator_http_effect_cursor(profile.body, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let version = @decode.open_object(cursor)
    .to_option()
    .bind(object => github_effect_site_text(object, "version"))
  let github = if version == Some(@github.installed_comment_profile_version) {
    guard @github.read_installed_comment_profile(cursor, account)
      is Some(github) else {
      return Err(CustodyLost)
    }
    Some(github)
  } else {
    None
  }
  let paths = match github {
    Some(github) => Some((github.site_path, github.publication_path))
    None =>
      @salesforce_host.salesforce_effect_profile_references(cursor, account)
  }
  guard paths is Some((site_path, publication_path)) &&
    site_path == source_path + "/" + effect.site &&
    publication_path == source_path + "/" + effect.publication else {
    return Err(CustodyLost)
  }
  if github is Some(github) {
    let issuer = match effect.issuer {
      None => None
      Some(name) => {
        guard selected(name) is Some(file) else { return Err(CustodyLost) }
        Some(file)
      }
    }
    match
      check_local_github_effect_originals(
        github.connector_id,
        site,
        publication,
        issuer,
        fund,
        issuer_subject,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok((profile, site, publication))
}
