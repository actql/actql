///|
/// A private working prefix of one authenticated Checkpoint. The transaction
/// owner borrows this once, returns it only after a confirmed COMMIT and
/// drops it on rollback, uncertainty, a changed database or a new open.
/// It describes originals, never current authorization or a dispatch grant.
pub struct ClientEffectLedgerProgress {
  priv owner : String
  priv scope : String
  priv definition : String
  priv preview : String
  priv heads : Map[String, Int32]
  priv entries : Array[@effect.EffectLedgerEntry]
  priv mut bundle : ClientEffectLedgerBundle?
  priv suffix : String
  priv mut revision : Int64
}

///|
fn client_effect_ledger_progress(
  checkpoint : ClientCheckpointJournalRecord,
  scope : String,
  definition : String,
  bundle : ClientEffectLedgerBundle?,
  suffix : String,
  revision : Int64,
) -> ClientEffectLedgerProgress {
  let heads : Map[String, Int32] = Map([])
  let entries = checkpoint.effect_ledger.copy()
  for index, entry in entries {
    heads[entry.logical_item_locator_cid] = index
  }
  {
    owner: checkpoint.artifact.checkpoint_cid,
    scope,
    definition,
    preview: checkpoint.artifact.checkpoint.required_artifact_cid,
    heads,
    entries,
    bundle,
    suffix,
    revision,
  }
}

///|
/// The exact two immutable slots to reobserve after taking the Write.
/// A new item has no previous logical head. An item at the global head
/// requires only one observation.
pub fn[E] ClientEffectLedgerProgress::confirm_heads(
  self : Self,
  locator : String,
  read : (String) -> Result[@effect.EffectLedgerEntry, E],
  changed : E,
) -> Result[Unit, E] {
  fn check(index : Int32) {
    let slot = client_effect_ledger_slot(self.owner, self.entries, index)
    match read(slot) {
      Ok(original) if original.wire == self.entries[index].wire => Ok(())
      Ok(_) => Err(changed)
      Err(issue) => Err(issue)
    }
  }
  let last = self.entries.length() - 1
  if last < 0 {
    return Ok(())
  }
  match check(last) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.heads.get(locator) {
    Some(index) if index != last => check(index)
    _ => Ok(())
  }
}

///|
fn ClientEffectLedgerProgress::matches(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
) -> Bool {
  let entries = checkpoint.effect_ledger
  guard self.owner == checkpoint.artifact.checkpoint_cid &&
    self.preview == checkpoint.artifact.checkpoint.required_artifact_cid &&
    entries.length() == self.entries.length() else {
    return false
  }
  match self.bundle {
    Some(frame) =>
      !entries.is_empty() &&
      frame.count == entries.length() &&
      frame.first == entries[0].cid &&
      frame.head == entries[frame.count - 1].cid
    None => entries.is_empty()
  }
}

///|
/// The independently admitted custody row for the exact working prefix.
pub fn ClientEffectLedgerProgress::witness(
  self : Self,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  checkpoint : ClientCheckpointJournalRecord,
) -> ClientJournalPhysicalRow? {
  guard self.scope == client_request_scope_cid(request) &&
    self.definition == @publication.publication_contract_identity(definition) &&
    self.matches(checkpoint) else {
    return None
  }
  let base = client_effect_ledger_witness_header(
    CheckpointLedgerOwner(self.owner),
    request,
    definition,
    self.bundle,
  )
  if base.length().to_int64() + self.suffix.length().to_int64() >
    CLIENT_EFFECT_LEDGER_WITNESS_BYTES {
    return None
  }
  Some({
    key: self.scope,
    body: @utf8.encode(base + self.suffix),
    revision: self.revision,
  })
}

///|
fn ClientEffectLedgerProgress::head(
  self : Self,
  locator : String,
) -> @effect.EffectLedgerEntry? {
  self.heads.get(locator).map(index => self.entries[index])
}

///|
// Only the new, typed successors are appended. The working array is detached
// from the admitted record on acquisition. It never belongs to another open.
fn ClientEffectLedgerProgress::append(
  self : Self,
  delta : Array[@effect.EffectLedgerEntry],
) -> Array[@effect.EffectLedgerEntry]? {
  guard client_effect_ledger_bundle(self.owner, delta, prior=self.bundle)
    is Some(next) else {
    return None
  }
  for entry in delta {
    let locator = entry.logical_item_locator_cid
    if entry.logical_request_scope_cid != self.scope ||
      entry.effect_preview_cid != self.preview ||
      !@effect.effect_ledger_entry_follows(self.head(locator), entry) {
      return None
    }
    self.heads[locator] = self.entries.length()
    self.entries.push(entry)
    if entry.state != @effect.Prepared {
      self.revision += 1L
    }
  }
  self.bundle = Some(next)
  Some(self.entries)
}
