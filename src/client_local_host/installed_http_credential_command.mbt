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
  managed_root : String?
}

///|
pub(all) struct InstalledHttpSourceReference {
  resource : String
  column : String
  kind : String
  identity : String
  wire : String
}

///|
pub using @source_publication {
  type AdoptedStoreCommandProjection,
  type AdoptedPublishedStoreCommand,
}

///|
pub type InstalledHttpSourceStoreCommandProjector = (
  String,
  String,
  (@environment.Catalog) -> Result[
    AdoptedStoreCommandProjection,
    @source_publication.PublicationIssue,
  ],
) -> Result[AdoptedPublishedStoreCommand, @source_publication.PublicationIssue]

///|
pub(all) struct InstalledHttpSourceKeyPair {
  private_key_environment : String
  passphrase_environment : String?
  lifetime_seconds : Int64
  unsigned : (Bytes, Int64, Int64, Int32) -> Bytes?
}

///|
pub(all) enum InstalledKeyPairIssue {
  KeyPairDeadline
  KeyPairUnavailable
}

///|
/// The registered issuer owns both timestamps and the exact signed bytes.
/// Private material stays in the original physical signing closure.
pub fn InstalledHttpSourceKeyPair::issue(
  self : Self,
  now : Int64,
  maximum : Int32,
  fingerprint : () -> Bytes?,
  sign : (Bytes) -> Bytes?,
  deadline~ : Int64? = None,
) -> Result[(Bytes, Int64), InstalledKeyPairIssue] {
  let issued = now / 1000L
  guard now >= 0L &&
    self.lifetime_seconds > 0L &&
    self.lifetime_seconds <= 9223372036854775L - issued &&
    !(deadline is Some(limit) && now >= limit) else {
    return Err(KeyPairDeadline)
  }
  let expires = issued + self.lifetime_seconds
  guard maximum > 0 &&
    fingerprint() is Some(digest) &&
    (self.unsigned)(digest, issued, expires, maximum) is Some(unsigned) &&
    unsigned.length() < maximum &&
    sign(unsigned) is Some(signature) else {
    return Err(KeyPairUnavailable)
  }
  let encoded = @base64.encode(
    signature.exact_view(),
    url_safe=true,
    padding=false,
  )
  guard encoded.length() <= maximum - unsigned.length() - 1 else {
    return Err(KeyPairUnavailable)
  }
  let expiry = expires * 1000L
  Ok(
    (
      unsigned + @utf8.encode("." + encoded),
      match deadline {
        None => expiry
        Some(limit) => Int64::min(limit, expiry)
      },
    ),
  )
}

///|
pub(all) struct InstalledHttpSourceAdmission {
  definition : InstalledHttpSourceDefinition
  command : InstalledHttpSourceCommandCredential?
  key_pair : InstalledHttpSourceKeyPair?
  published_catalog_cid : String
  resource_operations : Map[String, FixedArray[InstalledHttpSourceOperation]]
  reference : InstalledHttpSourceReference?
  keyed_content : InstalledHttpKeyedContent?
  collection : AdoptedPublishedStoreCommand?
  listing : (String, @execution.ExecutionCapacity)?
  discovery : InstalledDiscoveryQueryDefinition?
  keyless_resource : String?
}

///|
pub fn installed_http_source_admission(
  definition : InstalledHttpSourceDefinition,
) -> InstalledHttpSourceAdmission {
  {
    definition,
    command: None,
    key_pair: None,
    published_catalog_cid: definition.declaration.catalog_cid,
    resource_operations: Map([]),
    reference: None,
    keyed_content: None,
    collection: None,
    listing: None,
    discovery: None,
    keyless_resource: None,
  }
}
