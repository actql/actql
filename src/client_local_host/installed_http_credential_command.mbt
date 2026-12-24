///|
pub(all) struct InstalledHttpSourceCommandCredential {
  executable : String
  environment : Map[String, String]
  inspect_arguments : Array[String]
  token_arguments : Array[String]
  matches_connection : (@decode.Cursor) -> Bool
  read_token : (@decode.Cursor) -> String?
}

///|
fn source_command_reply(output : Bytes) -> @decode.Cursor? {
  let extent = output.length()
  let depth = 64
  guard @source.parse_json_bytes_preserving(output, {
      max_input_bytes: extent,
      max_nodes: extent,
      max_depth: depth,
    })
    is Ok(parsed) else {
    return None
  }
  @decode.admit(parsed, {
    max_nodes: extent,
    max_depth: depth,
    max_string_bytes: extent,
    max_total_string_bytes: extent,
  }).to_option()
}

///|
/// The command owner verifies its captured connection before and after
/// reading the token. Physical output is returned on every exit.
pub async fn InstalledHttpSourceCommandCredential::refresh(
  self : Self,
  run : async (String, ArrayView[String], Map[String, String]) -> Bytes? noraise,
  clear : (Bytes) -> Unit,
) -> String? noraise {
  let inspect = async fn() noraise {
    match run(self.executable, self.inspect_arguments[:], self.environment) {
      None => false
      Some(output) => {
        defer clear(output)
        source_command_reply(output)
        .map(self.matches_connection)
        .unwrap_or(false)
      }
    }
  }
  guard inspect() else { return None }
  let token = match
    run(self.executable, self.token_arguments[:], self.environment) {
    None => return None
    Some(output) => {
      defer clear(output)
      source_command_reply(output).bind(self.read_token)
    }
  }
  guard token is Some(_) && inspect() else { return None }
  token
}

///|
pub(all) struct InstalledHttpSourceSiteRead {
  principal : String
  site : InstalledHttpSourceSite
}

///|
/// The existing Node role contributes this published Catalog and serves the
/// remaining views. The shared reader owns only the specified resources.
pub(all) struct InstalledHttpSourceCompanion {
  catalog_cid : String
  shared_resources : Array[String]
}

///|
pub(all) struct InstalledHttpSourceAdmission {
  definition : InstalledHttpSourceDefinition
  command : InstalledHttpSourceCommandCredential?
  connection_subject : String?
  companion : InstalledHttpSourceCompanion?
}

///|
pub fn installed_http_source_admission(
  definition : InstalledHttpSourceDefinition,
) -> InstalledHttpSourceAdmission {
  { definition, command: None, connection_subject: None, companion: None, }
}
