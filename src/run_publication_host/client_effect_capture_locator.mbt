///|
/// Coordinates of the existing private Capture holding. No receipt or authority.
pub(all) struct ClientEffectCaptureLocator {
  holding_cid : String
  ciphertext_cid : String
  byte_count : Int64
}

///|
pub const CLIENT_EFFECT_CAPTURE_CUSTODY : String = "effect_capture_custody"

///|
pub const CLIENT_EFFECT_CAPTURE_LOCATOR_BYTES : Int32 = 72

///|
pub fn client_effect_checkpoint_capture_point(
  run_id : String,
  checkpoint_cid : String,
) -> ClientJournalPhysicalKey {
  {
    namespace_name: CLIENT_EFFECT_CAPTURE_CUSTODY,
    key: run_id + ":" + checkpoint_cid,
  }
}

///|
fn effect_capture_cid_bytes(cid : String) -> Bytes? {
  guard @publication.valid_contract_cid(cid) else { return None }
  let hex = @utf8.encode(cid)
  fn nibble(byte : Byte) {
    let code = byte.to_int()
    if code <= 57 {
      code - 48
    } else {
      code - 87
    }
  }
  Some(
    Bytes::makei(32, index => {
      ((nibble(hex[7 + 2 * index]) << 4) | nibble(hex[8 + 2 * index])).to_byte()
    }),
  )
}

///|
pub fn ClientEffectCaptureLocator::encode(self : Self) -> Bytes? {
  guard effect_capture_cid_bytes(self.holding_cid) is Some(holding) &&
    effect_capture_cid_bytes(self.ciphertext_cid) is Some(ciphertext) &&
    self.byte_count > 0L else {
    return None
  }
  let bytes = Bytes::makei(8, index => {
    (self.byte_count >> (8 * index)).to_byte()
  })
  Some(holding + ciphertext + bytes)
}

///|
pub fn ClientEffectCaptureLocator::decode(body : Bytes) -> Self? {
  guard body.length() == CLIENT_EFFECT_CAPTURE_LOCATOR_BYTES else {
    return None
  }
  let mut byte_count = 0L
  for index in 0..<8 {
    byte_count = byte_count | (body[64 + index].to_int64() << (8 * index))
  }
  guard byte_count > 0L else { return None }
  Some({
    holding_cid: "sha256:" + @sha.hex_bytes(body[0:32].to_owned()),
    ciphertext_cid: "sha256:" + @sha.hex_bytes(body[32:64].to_owned()),
    byte_count,
  })
}

///|
/// A reservation or a locator from another checkpoint is not confirmed.
pub fn read_client_confirmed_effect_capture_locator(
  key : ClientJournalPhysicalKey,
  row : ClientJournalPhysicalRow,
) -> ClientEffectCaptureLocator? {
  guard key.namespace_name == CLIENT_EFFECT_CAPTURE_CUSTODY &&
    key.key == row.key &&
    row.revision == 1L else {
    return None
  }
  ClientEffectCaptureLocator::decode(row.body)
}
