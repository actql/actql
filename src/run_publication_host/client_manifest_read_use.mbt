///|
pub(all) enum ClientManifestReadIssue {
  InvalidManifestReadGrant
  InvalidManifestReadAttempt
  ManifestReadUnfunded
  ManifestReadAttemptConflict
  InvalidManifestReadStore
  ManifestReadGrantUseLimit
}

///|
struct ClientManifestReadUse {
  prefix : String
  maximum_uses : Int64
  exact : FixedArray[ClientJournalPhysicalExactRow]
}

///|
// The existing wire escapes isolated UTF-16 units, while its attempt key
// hashes the UTF-8 replacement scalar. A valid pair is copied intact.
fn manifest_unpaired_attempt(value : String) -> (String, String) {
  let quoted = StringBuilder()
  let digest_input = StringBuilder()
  quoted.write_char('"')
  fn append_piece(piece : StringView) {
    if !piece.is_empty() {
      let escaped = Json::string(piece.to_owned()).stringify()
      quoted.write_view(escaped.exact_view(start=1, end=escaped.length() - 1))
      digest_input.write_view(piece)
    }
  }
  let mut start = 0
  for index = 0; index < value.length(); {
    let unit = value.code_unit_at(index)
    if unit.is_leading_surrogate() &&
      index + 1 < value.length() &&
      value.code_unit_at(index + 1).is_trailing_surrogate() {
      continue index + 2
    }
    if unit.is_leading_surrogate() || unit.is_trailing_surrogate() {
      append_piece(value.clamped_view(start~, end=index))
      let code = unit.to_int()
      quoted.write_string(
        "\\u" + (code >> 8).to_byte().to_hex() + code.to_byte().to_hex(),
      )
      digest_input.write_char('\u{fffd}')
      start = index + 1
    }
    continue index + 1
  }
  append_piece(value.clamped_view(start~))
  quoted.write_char('"')
  (quoted.to_string(), @sha.hex(@utf8.encode(digest_input.to_string())))
}

///|
pub fn client_manifest_attempt_json(attempt_id : String) -> String {
  if @scalar.admit_utf8_length64(
      attempt_id,
      3L * attempt_id.length().to_int64(),
    )
    is Ok(_) {
    Json::string(attempt_id).stringify()
  } else {
    manifest_unpaired_attempt(attempt_id).0
  }
}

///|
/// Select the existing use record and fund both bodies before encoding them.
pub fn prepare_client_manifest_read_use(
  name : String,
  cid : String,
  grant_wire : String,
  attempt_id : String,
  maximum_uses : Int64,
  fund : (Int64) -> Bool,
) -> Result[ClientManifestReadUse, ClientManifestReadIssue] {
  guard name == "manifest_read_grant" &&
    @publication.valid_contract_cid(cid) &&
    maximum_uses >= 1L else {
    return Err(InvalidManifestReadGrant)
  }
  guard !attempt_id.is_empty() && attempt_id.length() <= 256 else {
    return Err(InvalidManifestReadAttempt)
  }
  let prefix = cid + "/"
  let (quoted, digest) = match @sha.text_hex(attempt_id) {
    Ok(digest) => (Json::string(attempt_id).stringify(), digest)
    Err(_) => manifest_unpaired_attempt(attempt_id)
  }
  let wire = "{\"manifestReadGrantCid\":\"" +
    cid +
    "\",\"attemptId\":" +
    quoted +
    "}"
  guard @scalar.admit_utf8_length64(wire, 3L * wire.length().to_int64())
    is Ok(wire_bytes) else {
    return Err(InvalidManifestReadAttempt)
  }
  guard @scalar.admit_utf8_length64(
      grant_wire,
      3L * grant_wire.length().to_int64(),
    )
    is Ok(grant_bytes) else {
    return Err(InvalidManifestReadGrant)
  }
  guard fund(wire_bytes + grant_bytes) else { return Err(ManifestReadUnfunded) }
  let exact : FixedArray[ClientJournalPhysicalExactRow] = [
    {
      namespace_name: "publication_contract",
      row: { key: cid, revision: 0L, body: @utf8.encode(grant_wire), },
    },
    {
      namespace_name: "manifest_read_grant_use",
      row: { key: prefix + digest, revision: 0L, body: @utf8.encode(wire), },
    },
  ]
  Ok({ prefix, maximum_uses, exact, })
}

///|
pub fn ClientManifestReadUse::observed(
  self : Self,
  matches : (FixedArray[ClientJournalPhysicalExactRow]) -> Bool,
) -> Bool {
  matches(self.exact)
}

///|
pub fn ClientManifestReadUse::stage(
  self : Self,
  observe : (ClientJournalPhysicalReadTarget) -> ClientJournalPhysicalHeader?,
  matches : (FixedArray[ClientJournalPhysicalExactRow]) -> Bool,
  insert : (ClientJournalPhysicalMutation) -> Unit,
) -> Result[Unit, ClientManifestReadIssue] {
  let grant = self.exact[0]
  let usage = self.exact[1]
  let grant_key = { namespace_name: grant.namespace_name, key: grant.row.key, }
  let use_key = { namespace_name: usage.namespace_name, key: usage.row.key, }
  if observe(ReadKey(use_key)) is Some(_) {
    return if self.observed(matches) {
      Ok(())
    } else {
      Err(ManifestReadAttemptConflict)
    }
  }
  let original = observe(ReadKey(grant_key))
  if original is Some(_) && !matches([grant]) {
    return Err(ManifestReadAttemptConflict)
  }
  let mut after = self.prefix
  for used = 0L; ; used = used + 1L {
    guard observe(
        ReadAfter({ namespace_name: use_key.namespace_name, key: after, }),
      )
      is Some(next) &&
      next.key.has_prefix(self.prefix) else {
      break
    }
    guard next.revision == 0L &&
      @publication.valid_digest(next.key[self.prefix.length():].to_owned()) else {
      return Err(InvalidManifestReadStore)
    }
    guard used < self.maximum_uses - 1L else {
      return Err(ManifestReadGrantUseLimit)
    }
    after = next.key
  }
  if original is None {
    insert({ target: grant_key, expected_revision: None, body: grant.row.body, })
  }
  insert({ target: use_key, expected_revision: None, body: usage.row.body, })
  Ok(())
}
