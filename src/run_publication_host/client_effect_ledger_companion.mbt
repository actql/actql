///|
pub const CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE : String = "client_effect_ledger_entries"

///|
pub const CLIENT_EFFECT_DISPATCH_RUN_ROWS : Int32 = 200

///|
/// Per row: prepared, dispatching, possible Unknown, terminal.
pub const CLIENT_EFFECT_LEDGER_COMPANION_RECORDS : Int32 = 4 *
  CLIENT_EFFECT_DISPATCH_RUN_ROWS

///|
/// Ledger references, the two bounded text lists, and the Checkpoint fields.
pub const CLIENT_EFFECT_LEDGER_COMPANION_NODES : Int32 = CLIENT_EFFECT_LEDGER_COMPANION_RECORDS +
  2 * 128 +
  64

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
fn client_effect_ledger_entry_mutation(
  scope : String,
  checkpoint : String,
  entry : @effect.EffectLedgerEntry,
) -> ClientJournalPhysicalMutation {
  {
    target: {
      namespace_name: CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE,
      key: client_effect_ledger_entry_key(scope, checkpoint, entry.cid),
    },
    expected_revision: None,
    body: @utf8.encode(entry.wire),
  }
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
