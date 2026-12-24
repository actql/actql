///|
pub let gmail_source_profile_version : String = "actql-installed-gmail-source/0.1"

///|
priv struct GmailSourceTarget {
  mailbox : String
  threads : Bool
}

///|
fn gmail_source_target(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[GmailSourceTarget, @local.InstalledHttpSourceInstallationIssue] {
  let text = @decode.nonempty_text_field
  guard profile.fields(["connectorId", "mailbox", "resource", "queryAliases"])
    is Ok(fields) &&
    text(fields, "mailbox") is Some(mailbox) &&
    mailbox.contains("@") &&
    !mailbox
    .iter()
    .any(character => character.is_whitespace() || character == '\u{FEFF}') else {
    return Err(Profile)
  }
  let threads = match @decode.field(fields, "resource") {
    Missing => false
    Present(value) =>
      match @decode.text(value) {
        Ok("threads") => true
        Ok("labels") => false
        _ => return Err(Profile)
      }
    ExplicitNull => return Err(Profile)
  }
  @local.installed_http_source_route_component(profile, mailbox).map(mailbox => {
    mailbox,
    threads,
  })
}
