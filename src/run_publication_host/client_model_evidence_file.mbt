///|
// The existing Journal reference contains a little-endian extent and SHA-256.
pub const CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES = 68

///|
pub(all) struct ClientModelEvidenceFileReference {
  bytes : Int32
  digest : String
}

///|
fn model_evidence_hash_text(value : StringView) -> Bool {
  value.length() == 64 &&
  value.iter().all(ch => ('0' <= ch && ch <= '9') || ('a' <= ch && ch <= 'f'))
}

///|
pub fn ClientModelEvidenceFileReference::encode(self : Self) -> Bytes {
  Bytes::from_array([
    self.bytes.to_byte(),
    (self.bytes >> 8).to_byte(),
    (self.bytes >> 16).to_byte(),
    (self.bytes >> 24).to_byte(),
  ]) +
  @utf8.encode(self.digest)
}

///|
pub fn ClientModelEvidenceFileReference::decode(
  body : Bytes,
  maximum : Int32,
) -> Self? {
  guard body.length() == CLIENT_MODEL_EVIDENCE_FILE_REFERENCE_BYTES else {
    return None
  }
  let bytes = body[0].to_int() |
    (body[1].to_int() << 8) |
    (body[2].to_int() << 16) |
    (body[3].to_int() << 24)
  let digest = @utf8.decode(body[4:]) catch { _ => return None }
  guard bytes > 0 && bytes <= maximum && model_evidence_hash_text(digest[:]) else {
    return None
  }
  Some({ bytes, digest, })
}

///|
pub fn client_model_evidence_file_name(key : String) -> String? {
  if key.has_prefix("sha256:") && model_evidence_hash_text(key[7:]) {
    return Some("leaf-" + key[7:].to_owned())
  }
  let prefix = "captured-input:sha256:"
  guard key.has_prefix(prefix) else { return None }
  let input = key[prefix.length():]
  guard input.length() == 136 &&
    input[64:72] == ":sha256:" &&
    model_evidence_hash_text(input[:64]) &&
    model_evidence_hash_text(input[72:]) else {
    return None
  }
  Some("input-" + input[:64].to_owned() + "-" + input[72:].to_owned())
}

///|
pub fn client_model_evidence_file_key(name : String) -> String? {
  let key = if name.has_prefix("leaf-") {
    "sha256:" + name[5:].to_owned()
  } else if name.has_prefix("input-") && name.length() == 135 && name[70] == '-' {
    "captured-input:sha256:" +
    name[6:70].to_owned() +
    ":sha256:" +
    name[71:].to_owned()
  } else {
    return None
  }
  guard client_model_evidence_file_name(key) == Some(name) else { return None }
  Some(key)
}
