///|
/// Actual physical observations supplied by the trusted installation port.
/// These fields and the resulting body do not prove adoption or permission.
pub(all) struct ClientLocalInitializationPhysical {
  nonce : String
  parent : (UInt64, UInt64)
  root : (UInt64, UInt64)
  source_root : (UInt64, UInt64)
  source_file : String
  source_path : String
  source_generation : (UInt64, UInt64, Int64)
  state_name : String
}

///|
fn client_local_initialization_record_keys() -> Array[String] {
  [
    "account_id", "configuration_cid", "content_cid", "nonce", "parent_device", "parent_inode",
    "root_device", "root_inode", "settings_cid", "source_device", "source_file",
    "source_inode", "source_path", "source_root_device", "source_root_inode", "source_size",
    "state_name", "version",
  ]
}

///|
fn client_local_initialization_nonce_valid(nonce : String) -> Bool {
  if nonce.length() != 64 {
    return false
  }
  for index in 0..<nonce.length() {
    let char = nonce[index]
    if !((char >= '0' && char <= '9') || (char >= 'a' && char <= 'f')) {
      return false
    }
  }
  true
}

///|
/// Borrow the nonce from the closed marker. The caller still reconstructs
/// and compares the complete marker against its current physical originals.
pub fn client_local_initialization_record_nonce(
  body : Bytes,
) -> Result[String, ClientLocalOriginalCodecIssue] {
  client_local_original_record_fields(
    body,
    client_local_initialization_record_keys(),
  ).bind(fields => {
    let nonce = fields[3]
    if client_local_initialization_nonce_valid(nonce) {
      Ok(nonce)
    } else {
      Err(InvalidOriginal)
    }
  })
}

///|
// The closed marker owns the manifest identity before any role is selected.
fn client_local_initialization_record_settings_cid(
  body : Bytes,
) -> Result[String, ClientLocalOriginalCodecIssue] {
  client_local_original_record_fields(
    body,
    client_local_initialization_record_keys(),
  ).map(fields => fields[8])
}

///|
/// Encode the common preimage using the original owner's content digests.
pub fn client_local_initialization_record_body(
  account : @authorization.AdmittedAccountConfiguration,
  physical : ClientLocalInitializationPhysical,
  content_cid~ : String,
  settings_cid~ : String,
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  guard client_local_initialization_nonce_valid(physical.nonce) &&
    physical.source_generation.2 >= 0L else {
    return Err(InvalidOriginal)
  }
  let fields = [
    account.account_id(),
    account.configuration_cid(),
    content_cid,
    physical.nonce,
    physical.parent.0.to_string(),
    physical.parent.1.to_string(),
    physical.root.0.to_string(),
    physical.root.1.to_string(),
    settings_cid,
    physical.source_generation.0.to_string(),
    physical.source_file,
    physical.source_generation.1.to_string(),
    physical.source_path,
    physical.source_root.0.to_string(),
    physical.source_root.1.to_string(),
    physical.source_generation.2.to_string(),
    physical.state_name,
    "actql-native-local-host-initialization/0.1",
  ]
  client_local_original_record_body(
    client_local_initialization_record_keys().mapi((index, key) => {
      (key, fields[index])
    }),
  )
}

///|
pub fn client_local_configuration_custody_record(
  intent_cid : String,
  generation : (UInt64, UInt64, Int64),
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  client_local_original_record_body([
    ("device", generation.0.to_string()),
    ("inode", generation.1.to_string()),
    ("intent_cid", intent_cid),
    ("size", generation.2.to_string()),
    ("version", "actql-native-local-configuration-custody/0.1"),
  ])
}

///|
pub fn client_local_journal_custody_record(
  intent_cid : String,
  configuration_custody_cid : String,
  generation : (UInt64, UInt64),
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  client_local_original_record_body([
    ("configuration_custody_cid", configuration_custody_cid),
    ("device", generation.0.to_string()),
    ("inode", generation.1.to_string()),
    ("intent_cid", intent_cid),
    ("version", CLIENT_LOCAL_JOURNAL_CUSTODY_VERSION),
  ])
}

///|
/// The exact existing Native initialization preimage. Account identities and
/// original content hashes are emitted by their existing Core Owners/codecs.
/// The Host retains original file/selection/creation and nonce custody.
pub fn client_local_initialization_body(
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  settings_original : Bytes,
  physical : ClientLocalInitializationPhysical,
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  client_local_initialization_body_for_installation(
    account,
    account_original,
    settings_original,
    physical,
    allow_prepared_wire=false,
  )
}

///|
fn client_local_initialization_body_for_installation(
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  settings_original : Bytes,
  physical : ClientLocalInitializationPhysical,
  allow_prepared_wire~ : Bool,
  settings_manifest~ : ClientLocalSettingsManifest? = None,
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  let account_size = account_original.length()
  if physical.source_generation.2 != account_size.to_int64() ||
    (
      settings_original.length() > CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES &&
      !(settings_manifest is Some(original) &&
      original.body == settings_original)
    ) ||
    !client_local_account_original_matches(
      account, account_original, allow_prepared_wire,
    ) {
    return Err(InvalidOriginal)
  }
  client_local_initialization_record_body(
    account,
    physical,
    content_cid="sha256:" + @sha.hex(account_original),
    settings_cid="sha256:" + @sha.hex(settings_original),
  )
}

///|
// A larger wire must already have been funded by the original Read. For
// ordinary sized inputs, the existing semantic proof also admits typed Accounts.
fn client_local_account_original_matches(
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  allow_prepared_wire : Bool,
) -> Bool {
  if account_original.length() > @authorization.MAX_CONFIG_INPUT_BYTES {
    return allow_prepared_wire &&
      account.original_wire_was_prepared() &&
      account.retains_original_bytes(account_original)
  }
  if account.retains_original_bytes(account_original) {
    return true
  }
  let wire = @utf8.decode(account_original) catch { _ => return false }
  @authorization.admit_account_configuration_json(wire) is Ok(original) &&
  original.configuration_cid() == account.configuration_cid()
}

///|
pub fn client_local_configuration_custody_body(
  intent_original : Bytes,
  generation : (UInt64, UInt64, Int64),
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  if intent_original.length() > 8192 || generation.2 < 0L {
    return Err(InvalidOriginal)
  }
  client_local_configuration_custody_record(
    "sha256:" + @sha.hex(intent_original),
    generation,
  )
}

///|
pub fn client_local_journal_custody_body(
  intent_original : Bytes,
  configuration_custody_original : Bytes,
  generation : (UInt64, UInt64),
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  if intent_original.length() > 8192 ||
    configuration_custody_original.length() > 8192 {
    return Err(InvalidOriginal)
  }
  client_local_journal_custody_record(
    "sha256:" + @sha.hex(intent_original),
    "sha256:" + @sha.hex(configuration_custody_original),
    generation,
  )
}
