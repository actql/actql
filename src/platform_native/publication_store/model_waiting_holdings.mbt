///|
priv enum ModelWaitingHolding {
  WaitingContinuation
  WaitingReview
}

///|
// These are the existing combined Journal targets, reservations and AADs.
fn ModelWaitingHolding::original(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
) -> (@run_host.ClientJournalPhysicalKey, String, String, String) {
  let id = artifact.checkpoint_cid
  match self {
    WaitingContinuation =>
      (
        { namespace_name: "model_evidence_custody", key: id + "/continuation", },
        "model-checkpoint:continuation:" + id,
        "continuation_record",
        artifact.checkpoint.continuation_state_cid,
      )
    WaitingReview => checkpoint_review_holding_original(id)
  }
}

///|
fn checkpoint_review_holding_original(
  checkpoint_cid : String,
) -> (@run_host.ClientJournalPhysicalKey, String, String, String) {
  (
    { namespace_name: "effect_review_custody", key: checkpoint_cid, },
    "effect-review:" + checkpoint_cid,
    "review_projection",
    checkpoint_cid,
  )
}

///|
fn Store::model_source_capture_extent(
  self : Self,
  source : NativeModelWaitingSourceCapture,
) -> Int64? {
  guard source.extent <= self.max_record_bytes else { return None }
  Some(
    4L * source.body.length().to_int64() + 3L * source.extent.to_int64() + 512L,
  )
}

///|
fn invocation_holding_kind(artifact : @checkpoint.SealedCheckpoint) -> Bool {
  artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
  (
    artifact.checkpoint.kind == @checkpoint.RunScope &&
    artifact.checkpoint.prepare_attempt_id() is Some(_)
  )
}

///|
/// Store the original Review and continuation in the same
/// borrowed Write as its owner and locator. The caller commits or rolls back and
/// retains these exact successors for observation if the reply is lost.
pub fn Store::stage_invocation_waiting_holdings_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  artifact : @checkpoint.SealedCheckpoint,
  review : @publication.RunEvidenceValue,
  continuation : Bytes,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[
  Array[@run_host.ClientJournalPhysicalMutation],
  NativePublicationStoreIssue,
] {
  match self.require_borrowed_journal_write(write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let maximum = @publication.private_evidence_plaintext_limit(
    self.max_record_bytes,
  )
  guard invocation_holding_kind(artifact) &&
    @publication.run_evidence_value_identity(review) ==
    artifact.checkpoint.review_projection_cid &&
    continuation.length() <= maximum &&
    @publication.private_evidence_record_bytes(continuation.length())
    is Some(continuation_extent) &&
    @run_host.client_checkpoint_review_body(artifact, review, maximum, bytes => {
      guard @publication.private_evidence_record_bytes(bytes)
        is Some(review_extent) else {
        return false
      }
      fund(
        4L * (continuation.length().to_int64() + bytes.to_int64()) +
        3L * (continuation_extent.to_int64() + review_extent.to_int64()) +
        512L,
      )
    })
    is Ok(review_body) else {
    return Err(InvalidConfiguration)
  }
  if "sha256:" + @sha.hex(continuation) !=
    artifact.checkpoint.continuation_state_cid {
    return Err(DigestMismatch)
  }
  let mutations : Array[@run_host.ClientJournalPhysicalMutation] = []
  for
    (holding, body) in [
      (WaitingContinuation, continuation),
      (WaitingReview, review_body),
    ] {
    let (target, reservation, role, cid) = holding.original(artifact)
    guard @publication.private_evidence_aad(role, cid) is Some(aad) else {
      return Err(InvalidConfiguration)
    }
    match
      self.stage_model_waiting_envelope(
        write,
        target,
        reservation,
        crypto,
        key,
        aad,
        body,
        @publication.EvidenceLeaf,
      ) {
      Ok(mutation) => mutations.push(mutation)
      Err(issue) => return Err(issue)
    }
  }
  Ok(mutations)
}

///|
/// Stage the already sealed public Review in the Effect waiting transaction.
pub fn Store::stage_effect_checkpoint_review_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  artifact : @checkpoint.SealedCheckpoint,
  review : @run_host.ClientEffectWaitingReview,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  match self.require_borrowed_journal_write(write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if review is ReadAccess(waiting) &&
    waiting.review.source_reference() is Some(_) &&
    checked_effect_waiting_source_continuation(artifact, waiting.review) is None {
    return Err(InvalidConfiguration)
  }
  let (target, reservation, role, cid) = checkpoint_review_holding_original(
    artifact.checkpoint_cid,
  )
  let maximum = @publication.private_evidence_plaintext_limit(
    self.max_record_bytes,
  )
  guard @publication.private_evidence_aad(role, cid) is Some(aad) else {
    return Err(InvalidConfiguration)
  }
  let reserve = bytes => {
    @publication.private_evidence_record_bytes(bytes) is Some(extent) &&
    fund(4L * bytes.to_int64() + 3L * extent.to_int64() + 512L)
  }
  let staged = match review {
    Preview(value) if artifact.checkpoint.kind == @checkpoint.EffectSet &&
      @publication.run_evidence_value_name(value) == "review_projection" &&
      @publication.run_evidence_value_identity(value) ==
      artifact.checkpoint.review_projection_cid =>
      @run_host.client_checkpoint_review_body(artifact, value, maximum, reserve)
    ReadAccess(waiting) if waiting.artifact == artifact =>
      @run_host.client_effect_read_checkpoint_review_body(
        artifact,
        waiting.review.wire,
        maximum,
        reserve,
      )
    _ => return Err(InvalidConfiguration)
  }
  let body = match staged {
    Ok(value) => value
    Err(_) => return Err(InvalidConfiguration)
  }
  self
  .stage_model_waiting_envelope(
    write,
    target,
    reservation,
    crypto,
    key,
    aad,
    body,
    @publication.EvidenceLeaf,
  )
  .map(_ => ())
}

///|
fn Store::stage_model_waiting_envelope(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  target : @run_host.ClientJournalPhysicalKey,
  reservation : String,
  crypto : @signature.Library,
  key : Bytes,
  aad : Bytes,
  body : Bytes,
  extent : @publication.PrivateEvidenceExtent,
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  let envelope = match
    seal_original_private_evidence(crypto, key, aad, body, extent) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.stage_checkpoint_holding_envelope(write, target, reservation, envelope)
}

///|
fn Store::stage_checkpoint_holding_envelope(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  target : @run_host.ClientJournalPhysicalKey,
  reservation : String,
  envelope : Bytes,
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  let amount = envelope.length().to_int64()
  match
    write.reserve_capacity_in_transaction(
      "publication_payload",
      reservation,
      amount,
      1L,
      self.capacity_bytes,
      self.max_objects,
    ) {
    Ok(true) => ()
    Ok(false) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  match
    write.insert_with_body_extent(
      target.namespace_name,
      target.key,
      envelope,
      amount,
    ) {
    Ok(0L) => Ok({ target, expected_revision: None, body: envelope, })
    Ok(_) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn Store::captured_model_source_target(
  self : Self,
  definition : @publication.PublicationContract,
  occurrence : Int32,
) -> (@run_host.ClientJournalPhysicalKey, String, Bytes)? {
  guard @publication.model_private_holding_cid(
      definition,
      self.authority_cid,
      "source_evidence",
      occurrence,
    )
    is Some(address) &&
    @publication.source_capture_evidence_aad(address) is Some(aad) else {
    return None
  }
  Some(
    (
      { namespace_name: "model_evidence_custody", key: address, },
      "model-source:" + address,
      aad,
    ),
  )
}

///|
/// Stage the authenticated body at the original occurrence in the enclosing
/// Run's Write. The returned receipt is usable only after that Write commits.
pub fn Store::stage_captured_model_source_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  definition : @publication.PublicationContract,
  occurrence : Int32,
  source : NativeModelWaitingSourceCapture,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[String, NativePublicationStoreIssue] {
  self
  .require_borrowed_journal_write(write)
  .bind(_ => {
    guard self.model_source_capture_extent(source) is Some(work) else {
      return Err(InvalidConfiguration)
    }
    guard fund(work) else { return Err(Database(@sqlite.CapacityExceeded)) }
    self
    .stage_captured_model_source(
      write, definition, occurrence, source, crypto, key,
    )
    .map(_ => source.cid)
  })
}

///|
fn Store::stage_captured_model_source(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  definition : @publication.PublicationContract,
  occurrence : Int32,
  source : NativeModelWaitingSourceCapture,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.captured_model_source_target(definition, occurrence)
    is Some((target, reservation, aad)) else {
    return Err(InvalidConfiguration)
  }
  self
  .stage_model_waiting_envelope(
    write,
    target,
    reservation,
    crypto,
    key,
    aad,
    source.body,
    @publication.SourceCapture,
  )
  .map(_ => ())
}

///|
/// An unopened occurrence owns neither an encrypted body nor a reservation.
pub fn NativePublicationRead::require_unopened_source_slot(
  self : Self,
  definition : @publication.PublicationContract,
  occurrence : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.live &&
    self.store.captured_model_source_target(definition, occurrence)
    is Some((target, reservation, _)) else {
    return Err(InvalidConfiguration)
  }
  require_empty_run_source_slot(self.rows, target, reservation)
}

///|
/// A received occurrence without a saved body must not acquire a Store slot.
pub fn Store::require_empty_run_source_slot_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  definition : @publication.PublicationContract,
  occurrence : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  self
  .require_borrowed_journal_write(write)
  .bind(_ => {
    guard self.captured_model_source_target(definition, occurrence)
      is Some((target, reservation, _)) else {
      return Err(InvalidConfiguration)
    }
    require_empty_run_source_slot(write.read_access(), target, reservation)
  })
}

///|
fn require_empty_run_source_slot(
  rows : @sqlite.NativeStoreRead,
  target : @run_host.ClientJournalPhysicalKey,
  reservation : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  match rows.observe_body_extent(target.namespace_name, target.key) {
    Ok(_) => return Err(StateCollision)
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Database(issue))
  }
  match rows.read_capacity("publication_payload", reservation) {
    Err(@sqlite.NotFound) => Ok(())
    Ok(_) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
const RUN_SOURCE_RETIREMENT_NAMESPACE : String = "model_run_source_retirement"

///|
fn run_source_retirement_marker(wire : String) -> Bytes {
  @utf8.encode(@sha.hex(@utf8.encode(wire)))
}

///|
fn observe_run_source_retirement(
  rows : @sqlite.NativeStoreRead,
  run : String,
  wire : String,
  fund : (Int64) -> Bool,
) -> Result[Bool, NativePublicationStoreIssue] {
  match rows.read_with_body_limit(RUN_SOURCE_RETIREMENT_NAMESPACE, run, 64L) {
    Err(@sqlite.NotFound) => Ok(false)
    Err(issue) => Err(Database(issue))
    Ok(original) => {
      guard original.revision == 0L else { return Err(StateCollision) }
      guard fund(wire.length().to_int64() * 3L + 256L) else {
        return Err(InvalidConfiguration)
      }
      if original.body == run_source_retirement_marker(wire) {
        Ok(true)
      } else {
        Err(StateCollision)
      }
    }
  }
}

///|
/// The marker is written in the same transaction as the receipt removals.
/// A later observation needs only this bounded read of the original Store.
pub fn NativePublicationRead::run_source_retirement_confirmed(
  self : Self,
  definition : @publication.PublicationContract,
  wire : String,
  fund : (Int64) -> Bool,
) -> Result[Bool, NativePublicationStoreIssue] {
  guard self.live else { return Err(InvalidConfiguration) }
  observe_run_source_retirement(
    self.rows,
    @publication.publication_contract_identity(definition),
    wire,
    fund,
  )
}

///|
/// Retire the bodies and their reservations in the Write that proves this
/// Run terminal. The Run's receipt inventory is kept as a witness. Only the
/// same committed marker can acknowledge a second observation of removal.
pub fn Store::retire_run_source_receipts_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  definition : @publication.PublicationContract,
  wire : String,
  crypto : @signature.Library,
  read_key : () -> Bytes?,
  fund : (Int64) -> Bool,
  fund_inventory : (Int32, Int32, Int32) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  // A confirmed Store return leaves the pinned Journal and its Write with
  // the Host. The Store here identifies its original custody records.
  let admitted = if self.operation_original is Some(original) &&
    self.canonical_publication &&
    self.borrowed_journal_root is Some(_) &&
    write.read_access().belongs_to(self.database) &&
    !self.database.matches_original_store_operation(original) &&
    original.pending_scope() is Ok(false) &&
    !self.borrowed_publication_read {
    self
    .require_operation_ready(false, false)
    .bind(_ => {
      match write.pinned_write_current() {
        Ok(true) => Ok(())
        Ok(false) => Err(InvalidConfiguration)
        Err(issue) => Err(Database(issue))
      }
    })
  } else {
    self.require_borrowed_journal_write(write)
  }
  if admitted is Err(issue) {
    return Err(issue)
  }
  guard @run_host.decode_authenticated_run_source_progress(
      wire,
      @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      fund_inventory,
    )
    is Ok(progress) &&
    fund(wire.length().to_int64() * 3L + 256L) else {
    return Err(InvalidConfiguration)
  }
  let run = @publication.publication_contract_identity(definition)
  let rows = write.read_access()
  let retired = match
    observe_run_source_retirement(rows, run, wire, _ => true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key = if !retired &&
    progress.occurrences().any(entry => entry.1 is @run_host.Received(_)) {
    guard read_key() is Some(key) else { return Err(InvalidConfiguration) }
    Some(key)
  } else {
    None
  }
  for ordinal, (_, state) in progress.occurrences() {
    guard self.captured_model_source_target(definition, ordinal)
      is Some((target, reservation, aad)) else {
      return Err(InvalidConfiguration)
    }
    let result = match (state, key) {
      (@run_host.Received(cid), Some(key)) =>
        self
        .read_model_source_capture_envelope(
          rows, target, reservation, crypto, key, aad, fund,
        )
        .bind(pair => {
          let (row, plaintext) = pair
          guard "sha256:" + @sha.hex(plaintext) == cid else {
            return Err(StateCollision)
          }
          remove_expired_review_original(
            write,
            target.namespace_name,
            target.key,
            reservation,
            row,
          )
        })
      _ => require_empty_run_source_slot(rows, target, reservation)
    }
    match result {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  if retired {
    return Ok(())
  }
  match
    write.insert(
      RUN_SOURCE_RETIREMENT_NAMESPACE,
      run,
      run_source_retirement_marker(wire),
    ) {
    Ok(0L) => Ok(())
    Ok(_) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
/// Read the Source selected by the same Run, Store and checked occurrence.
pub fn NativePublicationRead::read_captured_model_source(
  self : Self,
  definition : @publication.PublicationContract,
  occurrence : Int32,
  receipt_cid : String,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard self.live &&
    self.store.captured_model_source_target(definition, occurrence)
    is Some((target, reservation, aad)) else {
    return Err(InvalidConfiguration)
  }
  self.store
  .read_model_source_capture_envelope(
    self.rows,
    target,
    reservation,
    crypto,
    key,
    aad,
    fund,
  )
  .bind(value => {
    if "sha256:" + @sha.hex(value.1) == receipt_cid {
      Ok(value.1)
    } else {
      Err(StateCollision)
    }
  })
}

///|
fn read_model_waiting_holding(
  rows : @sqlite.NativeStoreRead,
  original : (@run_host.ClientJournalPhysicalKey, String, String, String),
  crypto : @signature.Library,
  key : Bytes,
  maximum : Int64,
  fund : (Int64) -> Bool,
) -> Result[(@sqlite.NativeJournalValue, Bytes), NativePublicationStoreIssue] {
  let (target, reservation, role, cid) = original
  guard @publication.private_evidence_aad(role, cid) is Some(aad) else {
    return Err(InvalidConfiguration)
  }
  read_model_waiting_envelope(
    rows,
    target,
    reservation,
    crypto,
    key,
    aad,
    @publication.EvidenceLeaf,
    maximum,
    fund,
  )
}

///|
fn read_model_waiting_envelope(
  rows : @sqlite.NativeStoreRead,
  target : @run_host.ClientJournalPhysicalKey,
  reservation : String,
  crypto : @signature.Library,
  key : Bytes,
  aad : Bytes,
  extent : @publication.PrivateEvidenceExtent,
  maximum : Int64,
  fund : (Int64) -> Bool,
) -> Result[(@sqlite.NativeJournalValue, Bytes), NativePublicationStoreIssue] {
  let header = match
    rows.observe_body_extent(target.namespace_name, target.key) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  read_model_waiting_envelope_at_extent(
    rows, target, reservation, crypto, key, aad, extent, maximum, fund, header,
  )
}

///|
fn read_model_waiting_envelope_at_extent(
  rows : @sqlite.NativeStoreRead,
  target : @run_host.ClientJournalPhysicalKey,
  reservation : String,
  crypto : @signature.Library,
  key : Bytes,
  aad : Bytes,
  extent : @publication.PrivateEvidenceExtent,
  maximum : Int64,
  fund : (Int64) -> Bool,
  header : @sqlite.NativeJournalHeader,
) -> Result[(@sqlite.NativeJournalValue, Bytes), NativePublicationStoreIssue] {
  guard header.revision == 0L &&
    header.body_bytes > 0L &&
    header.body_bytes <= maximum &&
    fund(7L * header.body_bytes + 512L) else {
    return Err(InvalidConfiguration)
  }
  let usage = match rows.read_capacity("publication_payload", reservation) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  if usage.reserved_bytes != header.body_bytes || usage.reserved_objects != 1L {
    return Err(StateCollision)
  }
  rows
  .read_exact_body_extent(target.namespace_name, target.key, header)
  .map_err(issue => Database(issue))
  .bind(row => {
    open_original_private_evidence(crypto, key, aad, row.body, extent).map(plain => {
      (row, plain)
    })
  })
}

///|
fn checked_effect_waiting_source_continuation(
  artifact : @checkpoint.SealedCheckpoint,
  review : @run_host.ClientEffectReadReview,
) -> @run_host.ClientEffectSourceReadContinuation? {
  guard @run_host.client_effect_source_read_checkpoint(artifact) &&
    artifact.checkpoint.required_artifact_cid == review.scope_cid &&
    review.source_continuation() is Some(prefix) &&
    @sha.text_hex(prefix.wire) is Ok(digest) &&
    "sha256:" + digest == artifact.checkpoint.continuation_state_cid else {
    return None
  }
  Some(prefix)
}

///|
fn Store::read_model_source_capture_envelope(
  self : Self,
  rows : @sqlite.NativeStoreRead,
  target : @run_host.ClientJournalPhysicalKey,
  reservation : String,
  crypto : @signature.Library,
  key : Bytes,
  aad : Bytes,
  fund : (Int64) -> Bool,
) -> Result[(@sqlite.NativeJournalValue, Bytes), NativePublicationStoreIssue] {
  let extent = @publication.SourceCapture
  let maximum = @publication.private_evidence_record_bytes(
      extent.limit(),
      extent~,
    )
    .unwrap()
    .min(self.max_record_bytes)
    .to_int64()
  read_model_waiting_envelope(
    rows, target, reservation, crypto, key, aad, extent, maximum, fund,
  )
}

///|
fn Store::model_waiting_holding_extent(self : Self) -> Int64 {
  @publication.private_evidence_record_bytes(@publication.EvidenceLeaf.limit())
  .unwrap()
  .min(self.max_record_bytes)
  .to_int64()
}

///|
/// Locate the Review envelope. Only an absent primary row yields None.
pub fn NativePublicationRead::read_checkpoint_review_holding(
  self : Self,
  checkpoint_cid : String,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes?, NativePublicationStoreIssue] {
  let (target, reservation, role, cid) = checkpoint_review_holding_original(
    checkpoint_cid,
  )
  guard self.live && @publication.private_evidence_aad(role, cid) is Some(aad) else {
    return Err(InvalidConfiguration)
  }
  let header = match
    self.rows.observe_body_extent(target.namespace_name, target.key) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok(None)
    Err(issue) => return Err(Database(issue))
  }
  read_model_waiting_envelope_at_extent(
    self.rows,
    target,
    reservation,
    crypto,
    key,
    aad,
    @publication.EvidenceLeaf,
    self.store.model_waiting_holding_extent(),
    fund,
    header,
  ).map(value => Some(value.1))
}

///|
pub fn NativePublicationRead::read_invocation_checkpoint_continuation(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard self.live && invocation_holding_kind(artifact) else {
    return Err(InvalidConfiguration)
  }
  read_model_waiting_holding(
    self.rows,
    WaitingContinuation.original(artifact),
    crypto,
    key,
    self.store.model_waiting_holding_extent(),
    fund,
  ).map(value => value.1)
}

///|
fn Store::read_invocation_waiting_originals(
  self : Self,
  rows : @sqlite.NativeStoreRead,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[
  (@sqlite.NativeJournalValue, Bytes, @sqlite.NativeJournalValue, Bytes),
  NativePublicationStoreIssue,
] {
  guard invocation_holding_kind(artifact) else {
    return Err(InvalidConfiguration)
  }
  let maximum = self.model_waiting_holding_extent()
  read_model_waiting_holding(
    rows,
    WaitingContinuation.original(artifact),
    crypto,
    key,
    maximum,
    fund,
  ).bind(value => {
    let (continuation_row, continuation) = value
    read_model_waiting_holding(
      rows,
      WaitingReview.original(artifact),
      crypto,
      key,
      maximum,
      fund,
    ).bind(value => {
      let (original, review) = value
      let prefix = @utf8.encode(artifact.checkpoint.checkpoint_id + "\n")
      guard prefix.length() < review.length() &&
        review[:prefix.length()] == prefix[:] else {
        return Err(StateCollision)
      }
      Ok(
        (
          continuation_row,
          continuation,
          original,
          review[prefix.length():].to_owned(),
        ),
      )
    })
  })
}

///|
/// Read the exact encrypted holdings from the selected Store Read. The caller
/// binds the returned Review and continuation to its admitted Model or Preparation scope.
pub fn NativePublicationRead::read_invocation_waiting_holdings(
  self : NativePublicationRead,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[(Bytes, Bytes), NativePublicationStoreIssue] {
  guard self.live else { return Err(InvalidConfiguration) }
  self.store
  .read_invocation_waiting_originals(self.rows, artifact, crypto, key, fund)
  .map(originals => (originals.1, originals.3))
}

///|
/// Retire only the Review confirmed by the caller's original Checkpoint in
/// this Write. Stage the returned marker with the original Run successor.
pub fn Store::retire_expired_model_review_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
  confirm : (Bytes, Bytes) -> @run_host.ClientModelSavedReviewReference?,
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  match self.require_borrowed_journal_write(write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard artifact.checkpoint.kind == @checkpoint.ModelInvocation else {
    return Err(InvalidConfiguration)
  }
  self
  .read_invocation_waiting_originals(
    write.read_access(),
    artifact,
    crypto,
    key,
    fund,
  )
  .bind(originals => {
    let (continuation_row, continuation, review_row, review) = originals
    guard confirm(continuation, review) is Some(_) else {
      return Err(StateCollision)
    }
    let (target, reservation, _, _) = WaitingContinuation.original(artifact)
    remove_expired_review_original(
      write,
      target.namespace_name,
      target.key,
      reservation,
      continuation_row,
    ).bind(_ => {
      let (target, reservation, _, _) = WaitingReview.original(artifact)
      remove_expired_review_original(
        write,
        target.namespace_name,
        target.key,
        reservation,
        review_row,
      ).map(_ => expired_review_marker_mutation(artifact))
    })
  })
}

///|
/// Release the original answered Review after the Host has established the
/// saved Run and its retention deadline in this Journal Write.
pub fn Store::retire_answered_model_review_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard artifact.checkpoint.kind == @checkpoint.ModelInvocation else {
    return Err(InvalidConfiguration)
  }
  self
  .require_borrowed_journal_write(write)
  .bind(_ => {
    self.retire_checkpoint_review_holding(write, artifact, crypto, key, fund)
  })
}

///|
fn Store::retire_checkpoint_review_holding(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  let original = WaitingReview.original(artifact)
  let (target, reservation, _, _) = original
  match
    read_model_waiting_holding(
      write.read_access(),
      original,
      crypto,
      key,
      self.model_waiting_holding_extent(),
      fund,
    ) {
    Ok((row, review)) => {
      let prefix = @utf8.encode(artifact.checkpoint.checkpoint_id + "\n")
      guard prefix.length() < review.length() &&
        review[:prefix.length()] == prefix[:] else {
        return Err(StateCollision)
      }
      remove_expired_review_original(
        write,
        target.namespace_name,
        target.key,
        reservation,
        row,
      )
    }
    Err(issue) => Err(issue)
  }
}
