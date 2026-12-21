///|
extern "js" fn github_site_error(code : String) -> String =
  #| code => { throw Object.assign(new Error(code), {code}); }

///|
extern "js" fn github_site_https_origin(origin : String) -> Bool =
  #| origin => {
  #|   try { const url = new URL(origin); return url.protocol === 'https:' && url.origin === origin; }
  #|   catch { return false; }
  #| }

///|
/// Return the Account connection of the checked original. The connector's
/// file reader retains the document and still owns any subsequent CA read.
#export_name("githubDecodeInstalledSite")
pub fn github_decode_installed_site(
  wire : String,
  absolute : (String) -> Bool,
) -> String {
  let limit = 1024 * 1024
  let max_nodes = 8192
  let max_depth = 32
  guard @source.parse_json(wire, {
      max_input_bytes: limit,
      max_nodes,
      max_depth,
    })
    is Ok(node) &&
    @decode.admit(node, {
      max_nodes,
      max_depth,
      max_string_bytes: limit,
      max_total_string_bytes: limit,
    })
    is Ok(cursor) else {
    return github_site_error("InvalidInstalledGitHubSite")
  }
  match
    @catalog.read_installed_site(cursor, github_site_https_origin, absolute) {
    Ok(identity) => identity.connection
    Err(issue) =>
      github_site_error(
        match issue {
          InvalidSite => "InvalidInstalledGitHubSite"
          InvalidRepository => "InvalidGitHubRepository"
          InvalidCredentialSite => "InvalidRowSourceCredentialSite"
        },
      )
  }
}
