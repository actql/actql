///|
pub struct InstalledCredentialSite {
  issuer : String
  signing_key : String
  signing_key_path : String
  environment : String
  journal_root : String
  namespace_id : String
  site_generation : Int64
  site_key : String
}

///|
pub fn installed_credential_site_text(
  object : @decode.ObjectView,
  key : String,
) -> String? {
  @decode.required(object, key)
  .bind(@decode.text)
  .to_option()
  .filter(value => {
    !value.is_empty() &&
    value.iter().all(character => character >= ' ' && character != '\u{7F}')
  })
}

///|
pub fn InstalledCredentialSite::admit(
  fields : @decode.ObjectView,
  absolute : (String) -> Bool,
) -> InstalledCredentialSite? {
  let text = name => installed_credential_site_text(fields, name)
  guard text("credentialAuthorityId") is Some(issuer) &&
    text("credentialKeyId") is Some(signing_key) &&
    text("credentialPrivateKeyPath") is Some(signing_key_path) &&
    absolute(signing_key_path) &&
    text("environment") is Some(environment) &&
    text("journalRoot") is Some(journal_root) &&
    absolute(journal_root) &&
    text("namespaceId") is Some(namespace_id) &&
    @decode.required(fields, "siteGeneration").bind(@decode.safe_integer)
    is Ok(site_generation) &&
    site_generation >= 0L &&
    text("siteKey") is Some(site_key) else {
    return None
  }
  Some({
    issuer,
    signing_key,
    signing_key_path,
    environment,
    journal_root,
    namespace_id,
    site_generation,
    site_key,
  })
}

///|
pub fn installed_credential_environment_name(name : String) -> Bool {
  !name.is_empty() &&
  name.length() <= 64 &&
  (name[0] == '_' || (name[0] >= 'A' && name[0] <= 'Z')) &&
  name
  .iter()
  .all(character => {
    character == '_' ||
    (character >= 'A' && character <= 'Z') ||
    (character >= '0' && character <= '9')
  })
}
