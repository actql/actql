///|
/// A working prefix of one authenticated Checkpoint or direct Run. The transaction
/// owner borrows this once, returns it only after a confirmed COMMIT and
/// drops it on rollback, uncertainty, a changed database or a new open.
/// It describes originals, never current authorization or a dispatch grant.
pub struct ClientEffectLedgerProgress {
  priv owner : String
  priv scope : String
  priv definition : String
  priv preview : String
  priv heads : Map[String, Int32]
  priv prior : Array[Int32]
  priv mut entries : Array[@effect.EffectLedgerEntry]
  priv mut borrowed : Bool
  priv responses : Map[String, (@effect.EffectLedgerEntry, String)]
  priv mut bundle : ClientEffectLedgerBundle?
  priv mut last_evidence : Int32
  priv mut suffix : String
  priv mut revision : Int64
}

///|
fn client_effect_ledger_progress(
  owner : String,
  preview : String,
  entries : Array[@effect.EffectLedgerEntry],
  scope : String,
  definition : String,
  bundle : ClientEffectLedgerBundle?,
  suffix : String,
  revision : Int64,
  responses : Map[String, (@effect.EffectLedgerEntry, String)],
) -> ClientEffectLedgerProgress {
  let heads : Map[String, Int32] = Map([])
  let prior = Array(capacity=entries.length())
  let mut last_evidence = -1
  for index, entry in entries {
    if entry.has_definite_receipt() ||
      (entry.state is @effect.Dispatching && responses.contains(entry.cid)) {
      last_evidence = index
    }
    let locator = entry.logical_item_locator_cid
    prior.push(heads.get(locator).unwrap_or(-1))
    heads[locator] = index
  }
  {
    owner,
    scope,
    definition,
    preview,
    heads,
    prior,
    entries,
    borrowed: true,
    responses,
    bundle,
    last_evidence,
    suffix,
    revision,
  }
}

///|
/// The exact two immutable slots to reobserve after taking the Write.
/// A new item has no previous logical head. An item at the global head
/// requires only one observation.
fn ClientEffectLedgerProgress::head_indices(
  self : Self,
  locator : String,
) -> FixedArray[Int32] {
  let last = self.entries.length() - 1
  if last < 0 {
    return []
  }
  match self.heads.get(locator) {
    Some(index) if index != last => [last, index]
    _ => [last]
  }
}

///|
/// Recheck both immutable slots on the admitted transaction.
pub fn[E] ClientEffectLedgerProgress::confirm_heads(
  self : Self,
  locator : String,
  read : (String) -> Result[@effect.EffectLedgerEntry, E],
  changed : E,
) -> Result[Unit, E] {
  for index in self.head_indices(locator) {
    let slot = client_effect_ledger_slot(self.owner, self.entries, index)
    match read(slot) {
      Ok(original) if original.wire == self.entries[index].wire => ()
      Ok(_) => return Err(changed)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
fn ClientEffectLedgerProgress::matches(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
) -> Bool {
  self.matches_prefix(
    checkpoint.artifact.checkpoint_cid,
    checkpoint.artifact.checkpoint.required_artifact_cid,
    checkpoint.effect_ledger,
  )
}

///|
fn ClientEffectLedgerProgress::matches_prefix(
  self : Self,
  owner : String,
  preview : String,
  entries : Array[@effect.EffectLedgerEntry],
) -> Bool {
  guard self.owner == owner &&
    self.preview == preview &&
    physical_equal(entries, self.entries) &&
    entries.length() == self.prior.length() else {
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
pub fn ClientEffectLedgerProgress::head(
  self : Self,
  locator : String,
) -> @effect.EffectLedgerEntry? {
  self.heads.get(locator).map(index => self.entries[index])
}

///|
// The initial read-only array also supports a response with unchanged
// ledger entries. Detach exactly once, before the first actual append.
fn ClientEffectLedgerProgress::append(
  self : Self,
  delta : Array[@effect.EffectLedgerEntry],
) -> Array[@effect.EffectLedgerEntry]? {
  guard client_effect_ledger_bundle(self.owner, delta, prior=self.bundle)
    is Some(next) else {
    return None
  }
  self.append_framed(delta, next)
}

///|
// The direct writer has already measured the next bundle in its funded
// witness. Both owners extend the same private history and row index.
fn ClientEffectLedgerProgress::append_framed(
  self : Self,
  delta : Array[@effect.EffectLedgerEntry],
  next : ClientEffectLedgerBundle,
) -> Array[@effect.EffectLedgerEntry]? {
  if self.borrowed {
    self.entries = self.entries.copy()
    self.borrowed = false
  }
  for entry in delta {
    let locator = entry.logical_item_locator_cid
    if entry.logical_request_scope_cid != self.scope ||
      entry.effect_preview_cid != self.preview ||
      !@effect.effect_ledger_entry_follows(self.head(locator), entry) {
      return None
    }
    self.prior.push(self.heads.get(locator).unwrap_or(-1))
    self.heads[locator] = self.entries.length()
    self.entries.push(entry)
    if entry.state != @effect.Prepared {
      self.revision += 1L
    }
  }
  self.bundle = Some(next)
  Some(self.entries)
}

///|
fn ClientEffectLedgerProgress::dispatch_index(
  self : Self,
  dispatch : @effect.EffectLedgerEntry,
) -> Int32? {
  guard dispatch.state is @effect.Dispatching else { return None }
  let mut index = self.heads
    .get(dispatch.logical_item_locator_cid)
    .unwrap_or(-1)
  while index >= 0 {
    let entry = self.entries[index]
    if entry.cid == dispatch.cid && entry.wire == dispatch.wire {
      return Some(index)
    }
    index = self.prior[index]
  }
  None
}

///|
/// The handle identifies an original dispatch, including one which has
/// since advanced through Unknown. It never grants permission to retry.
pub fn ClientEffectLedgerProgress::contains_dispatch(
  self : Self,
  dispatch : @effect.EffectLedgerEntry,
) -> Bool {
  self.dispatch_index(dispatch) is Some(_)
}

///|
/// Return only this item's history in the original Ledger order. The
/// ordinary receipt validator still checks every transition and attempt.
pub fn ClientEffectLedgerProgress::history(
  self : Self,
  locator : String,
) -> Array[@effect.EffectLedgerEntry] {
  let history = []
  let mut index = self.heads.get(locator).unwrap_or(-1)
  while index >= 0 {
    history.push(self.entries[index])
    index = self.prior[index]
  }
  history.rev()
}

///|
// The normal serial reply extends the committed evidence CID. A late
// original can arrive after another response or receipt. Rebuild only the
// ordered digest from admitted identities in that case, without rereading
// an unrelated response body or changing the original dispatch order.
fn ClientEffectLedgerProgress::response_suffix(
  self : Self,
  index : Int32,
  digest : String,
) -> String? {
  let dispatch = self.entries[index]
  let response = client_effect_response_witness_fragment(dispatch.cid, digest)
  if index > self.last_evidence {
    return Some(extend_client_effect_evidence(self.suffix, response))
  }
  let mut suffix = ""
  for ordinal, entry in self.entries {
    let fragment = match entry.state {
      @effect.Dispatching if ordinal == index => response
      @effect.Dispatching => {
        guard self.responses.get(entry.cid) is Some((_, previous)) else {
          continue
        }
        client_effect_response_witness_fragment(entry.cid, previous)
      }
      @effect.Applied | @effect.Accepted | @effect.Failed => {
        guard entry.outcome_receipt_cid is Some(receipt) else { return None }
        client_effect_receipt_witness_fragment(entry.cid, receipt)
      }
      @effect.Prepared | @effect.Unknown => continue
    }
    suffix = extend_client_effect_evidence(suffix, fragment)
  }
  Some(suffix)
}

///|
fn ClientEffectLedgerProgress::advance_response_evidence(
  self : Self,
  dispatch : @effect.EffectLedgerEntry,
  digest : String,
  suffix : String,
  ordinal : Int32,
) -> Unit {
  self.responses[dispatch.cid] = (dispatch, digest)
  self.last_evidence = Int32::max(ordinal, self.last_evidence)
  self.suffix = suffix
  self.revision += 1L
}

///|
/// Extend the exclusively borrowed prefix after the same transaction has read
/// back and validated the original saved response pair.
pub fn ClientEffectLedgerProgress::append_saved_response(
  self : Self,
  dispatch : @effect.EffectLedgerEntry,
  metadata : Bytes,
) -> Bool {
  guard self.dispatch_index(dispatch) is Some(ordinal) &&
    !self.responses.contains(dispatch.cid) else {
    return false
  }
  let digest = @sha.hex(metadata)
  guard self.response_suffix(ordinal, digest) is Some(suffix) else {
    return false
  }
  self.advance_response_evidence(dispatch, digest, suffix, ordinal)
  true
}

///|
/// No saved pair existed for this exact dispatch at prefix admission.
pub fn ClientEffectLedgerProgress::response_pending(
  self : Self,
  dispatch : @effect.EffectLedgerEntry,
) -> Bool {
  self.contains_dispatch(dispatch) && !self.responses.contains(dispatch.cid)
}

///|
/// Validate the metadata identity admitted with the original response body.
pub fn ClientEffectLedgerProgress::confirms_response(
  self : Self,
  dispatch : @effect.EffectLedgerEntry,
  metadata : Bytes,
) -> Bool {
  self.responses.get(dispatch.cid) is Some((original, digest)) &&
  original.wire == dispatch.wire &&
  digest == @sha.hex(metadata)
}

///|
/// Append a typed outcome only for this item's saved response. Previous
/// evidence, the receipt and the new head are committed in the same Write.
pub fn ClientEffectLedgerProgress::append_receipt(
  self : Self,
  dispatch : @effect.EffectLedgerEntry,
  terminal : @effect.EffectLedgerEntry,
  receipt : @publication.PublicationContract,
  metadata : Bytes,
) -> Array[@effect.EffectLedgerEntry]? {
  let cid = @publication.publication_contract_identity(receipt)
  guard self.confirms_response(dispatch, metadata) &&
    dispatch.logical_item_locator_cid == terminal.logical_item_locator_cid &&
    dispatch.attempt_sequence == terminal.attempt_sequence &&
    @publication.effect_row_outcome_receipt_dispatch_identity(receipt) ==
    Some(dispatch.cid) &&
    terminal.has_definite_receipt() &&
    terminal.outcome_receipt_cid == Some(cid) &&
    self.append([terminal]) is Some(entries) else {
    return None
  }
  self.last_evidence = entries.length() - 1
  self.suffix = extend_client_effect_evidence(
    self.suffix,
    client_effect_receipt_witness_fragment(terminal.cid, cid),
  )
  Some(entries)
}

///|
/// Only an original, possibly sent attempt can advance to Unknown.
/// A repeated observation leaves both the row and its witness unchanged.
pub fn ClientEffectLedgerProgress::append_unknown(
  self : Self,
  dispatch : @effect.EffectLedgerEntry,
  unknown : @effect.EffectLedgerEntry,
) -> Array[@effect.EffectLedgerEntry]? {
  guard unknown.state is @effect.Unknown &&
    self.contains_dispatch(dispatch) &&
    unknown.logical_item_locator_cid == dispatch.logical_item_locator_cid &&
    unknown.attempt_sequence == dispatch.attempt_sequence else {
    return None
  }
  self.append([unknown])
}
