///|
/// The physical Effect ledger prefix selects its original owner before the
/// reader opens any companions. A direct anchor never identifies a Checkpoint.
priv enum ClientEffectLedgerOwner {
  CheckpointLedgerOwner(String)
  DirectEffectLedgerOwner(String)
}

///|
fn ClientEffectLedgerOwner::witness_header(self : Self) -> String {
  match self {
    CheckpointLedgerOwner(cid) => cid
    DirectEffectLedgerOwner(digest) => "direct:" + digest
  }
}

///|
fn ClientEffectLedgerOwner::companion_cid(self : Self) -> String {
  match self {
    CheckpointLedgerOwner(cid) => cid
    DirectEffectLedgerOwner(digest) => "sha256:" + digest
  }
}

///|
/// Decode the fixed first field without copying the rest of the witness.
fn read_client_effect_ledger_owner(witness : Bytes) -> ClientEffectLedgerOwner? {
  guard witness.length() >= 72 && witness[71] == b'\n' else { return None }
  let header = @utf8.decode(witness[:71]) catch { _ => return None }
  if valid_client_request_cid(header) {
    Some(CheckpointLedgerOwner(header))
  } else if header.has_prefix("direct:") && valid_sha256_hex_from(header, 7) {
    Some(DirectEffectLedgerOwner(header[7:].to_owned()))
  } else {
    None
  }
}

///|
/// All four values are validated CIDs. Their canonical array therefore
/// needs no quoting other than the fixed JSON delimiters.
fn client_direct_effect_owner(
  definition_cid : String,
  scope_cid : String,
  preview_cid : String,
  continuation_cid : String,
) -> ClientEffectLedgerOwner? {
  guard valid_client_request_cid(definition_cid) &&
    valid_client_request_cid(scope_cid) &&
    valid_client_request_cid(preview_cid) &&
    valid_client_request_cid(continuation_cid) else {
    return None
  }
  let original = "[\"actql-direct-effect-owner/0.1\",\"" +
    definition_cid +
    "\",\"" +
    scope_cid +
    "\",\"" +
    preview_cid +
    "\",\"" +
    continuation_cid +
    "\"]"
  Some(DirectEffectLedgerOwner(@sha.hex(@utf8.encode(original))))
}

///|
/// A direct row has its own authenticated material locator. Checkpoint
/// observations never use that locator to resume an approval.
pub fn client_direct_effect_witness_anchor(witness : Bytes) -> String? {
  match read_client_effect_ledger_owner(witness) {
    Some(DirectEffectLedgerOwner(digest)) => Some("sha256:" + digest)
    _ => None
  }
}
