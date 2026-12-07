///|
pub const CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE : String = "client_effect_ledger_entries"

///|
/// The Checkpoint orders the entry CIDs; the physical originals live under
/// the same Run and Checkpoint. The caller funds the bounded key construction.
pub fn client_effect_ledger_entry_key(
  scope : String,
  checkpoint : String,
  entry : String,
) -> String {
  scope + "/" + checkpoint + "/" + entry
}

///|
/// Admit the borrowed body's exact original identity after the Store read.
pub fn admit_client_effect_ledger_entry_original(
  body : Bytes,
  scope : String,
  entry : String,
) -> @effect.EffectLedgerEntry? {
  let limits = client_effect_ledger_wire_limits()
  let wire = @utf8.decode(body) catch { _ => return None }
  match
    @effect.admit_effect_ledger_entry(
      wire,
      body.length(),
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(original) if original.cid == entry &&
      original.logical_request_scope_cid == scope => Some(original)
    _ => None
  }
}
