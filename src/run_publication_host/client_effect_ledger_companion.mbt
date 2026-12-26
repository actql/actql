///|
pub const CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE : String = "client_effect_ledger_entries"

///|
/// The two bounded name lists, a single ledger commitment and the other
/// Checkpoint fields. No entry list is parsed from this record.
pub const CLIENT_EFFECT_LEDGER_COMPANION_NODES : Int32 = 2 * 128 + 64

///|
/// First and current global heads are distinct from the prior_entry_cid
/// chain of an individual target. The bundle covers the ordered interleaving
/// of all targets, including the same row key in different members.
priv struct ClientEffectLedgerBundle {
  count : Int32
  first : String
  head : String
  cid : String
}

///|
// Use the same four checked ASCII fields in the Run and independent witness.
fn ClientEffectLedgerBundle::wire(self : Self) -> String {
  self.count.to_string() + " " + self.first + " " + self.head + " " + self.cid
}

///|
fn read_client_effect_ledger_bundle(wire : String) -> ClientEffectLedgerBundle? {
  if wire.length() > 10 + 3 * 72 {
    return None
  }
  let parts = wire.split(" ")
  guard parts.next() is Some(number) &&
    parts.next().map(StringView::to_owned) is Some(first) &&
    parts.next().map(StringView::to_owned) is Some(head) &&
    parts.next().map(StringView::to_owned) is Some(cid) &&
    parts.next() is None &&
    valid_client_request_cid(first) &&
    valid_client_request_cid(head) &&
    valid_client_request_cid(cid) else {
    return None
  }
  let count = @string.parse_int64(number) catch { _ => return None }
  guard count > 0L &&
    client_effect_history_work_fits(count) &&
    (count == 1L) == (first == head) &&
    count.to_string()[:] == number else {
    return None
  }
  Some({ count: count.to_int(), first, head, cid, })
}

///|
// The owner seeds the first link. Later links consume only the previous
// commitment and the new entry CID. Cold replay uses the same fold.
fn client_effect_ledger_bundle(
  owner : String,
  entries : Array[@effect.EffectLedgerEntry],
  prior~ : ClientEffectLedgerBundle? = None,
) -> ClientEffectLedgerBundle? {
  let count = prior.map(frame => frame.count).unwrap_or(0).to_int64() +
    entries.length().to_int64()
  guard !entries.is_empty() && client_effect_history_work_fits(count) else {
    return None
  }
  let first = prior.map(frame => frame.first).unwrap_or(entries[0].cid)
  let head = entries[entries.length() - 1].cid
  if count > 1L && first == head {
    return None
  }
  let mut digest = prior.map(frame => frame.cid).unwrap_or(owner)
  try {
    for entry in entries {
      let hash = @sha.hasher()
      @sha.update(hash, b"actql-effect-ledger-bundle/0.1\n")
      @sha.update_ascii_range(hash, digest, 0, digest.length())
      @sha.update_byte(hash, b'\n')
      @sha.update_ascii_range(hash, entry.cid, 0, entry.cid.length())
      digest = "sha256:" + @sha.finish_hex(hash)
    }
    Some({ count: count.to_int(), first, head, cid: digest, })
  } catch {
    _ => None
  }
}

///|
/// The first immutable slot belongs to the owner. Every later slot belongs
/// to its previous global head. An insert at an occupied slot must fail.
/// No sibling can replace a successor or supply the missing middle of a Run.
pub fn client_effect_ledger_slot(
  owner : String,
  entries : Array[@effect.EffectLedgerEntry],
  index : Int32,
) -> String {
  if index == 0 {
    owner
  } else {
    entries[index - 1].cid
  }
}

///|
pub fn client_effect_ledger_entry_key(
  scope : String,
  checkpoint : String,
  previous : String,
) -> String {
  scope + "/" + checkpoint + "/" + previous
}

///|
fn client_effect_ledger_entry_mutation(
  scope : String,
  checkpoint : String,
  entries : Array[@effect.EffectLedgerEntry],
  index : Int32,
) -> ClientJournalPhysicalMutation {
  let previous = client_effect_ledger_slot(checkpoint, entries, index)
  {
    target: {
      namespace_name: CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE,
      key: client_effect_ledger_entry_key(scope, checkpoint, previous),
    },
    expected_revision: None,
    body: @utf8.encode(entries[index].wire),
  }
}

///|
/// Recompute the exact self CID and verify scope. The owner checks the
/// first and last identities and the ordered bundle before exposing a row.
pub fn admit_client_effect_ledger_entry_original(
  body : Bytes,
  scope : String,
) -> @effect.EffectLedgerEntry? {
  let limits = client_effect_ledger_wire_limits()
  if body.is_empty() || body.length() > limits.max_wire_bytes {
    return None
  }
  let wire = @utf8.decode(body) catch { _ => return None }
  match
    @effect.admit_effect_ledger_entry(
      wire,
      body.length(),
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(original) if original.logical_request_scope_cid == scope =>
      Some(original)
    _ => None
  }
}

///|
// One admission path for the direct owner and the retained Checkpoint.
// The caller must still compare the canonical re-emission with the exact
// Run or custody row to check the ordered bundle before returning a result.
fn[E] read_client_effect_ledger_history(
  owner : String,
  bundle : ClientEffectLedgerBundle?,
  count : Int32,
  preview : String?,
  load : (Int32, String) -> Result[@effect.EffectLedgerEntry, E],
  invalid : E,
) -> Result[
  (Array[@effect.EffectLedgerEntry], Map[String, @effect.EffectLedgerEntry]),
  E,
] {
  // Never allocate from the untrusted count. Only the original reader may
  // supply and fund the next entry, after this exact global predecessor.
  let entries : Array[@effect.EffectLedgerEntry] = []
  let heads : Map[String, @effect.EffectLedgerEntry] = Map([])
  let mut expected = preview
  for index in 0..<count {
    let previous = client_effect_ledger_slot(owner, entries, index)
    let entry = match load(index, previous) {
      Ok(entry) => entry
      Err(issue) => return Err(issue)
    }
    if bundle is Some(frame) &&
      (
        (index == 0 && entry.cid != frame.first) ||
        (index + 1 == count && entry.cid != frame.head)
      ) {
      return Err(invalid)
    }
    match expected {
      None => expected = Some(entry.effect_preview_cid)
      Some(cid) if cid != entry.effect_preview_cid => return Err(invalid)
      Some(_) => ()
    }
    let prior = heads.get(entry.logical_item_locator_cid)
    if !@effect.effect_ledger_entry_follows(prior, entry) {
      return Err(invalid)
    }
    entries.push(entry)
    heads[entry.logical_item_locator_cid] = entry
  }
  Ok((entries, heads))
}
