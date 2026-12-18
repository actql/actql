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
/// Store the Model Checkpoint's original Review and continuation in the same
/// borrowed Write as its Run and locator. The caller commits or rolls back and
/// retains these exact successors for observation if the reply is lost.
pub fn Store::stage_model_waiting_holdings_in_journal_write(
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
  guard artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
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
    let envelope = match
      seal_original_private_evidence(
        crypto,
        key,
        aad,
        body,
        @publication.EvidenceLeaf,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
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
      Ok(0L) => ()
      Ok(_) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
    mutations.push({ target, expected_revision: None, body: envelope, })
  }
  Ok(mutations)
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
  let header = match
    rows.observe_body_extent(target.namespace_name, target.key) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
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
    open_original_private_evidence(
      crypto,
      key,
      aad,
      row.body,
      @publication.EvidenceLeaf,
    ).map(plain => (row, plain))
  })
}

///|
fn Store::model_waiting_holding_extent(self : Self) -> Int64 {
  @publication.private_evidence_record_bytes(@publication.EvidenceLeaf.limit())
  .unwrap()
  .min(self.max_record_bytes)
  .to_int64()
}

///|
/// Open the exact review envelope from the borrowed Store snapshot. Its
/// Checkpoint locator and bytes must still be checked by the original Host.
pub fn NativePublicationRead::read_checkpoint_review_holding(
  self : Self,
  checkpoint_cid : String,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard self.live &&
    @publication.private_evidence_aad("review_projection", checkpoint_cid)
    is Some(_) else {
    return Err(InvalidConfiguration)
  }
  read_model_waiting_holding(
    self.rows,
    checkpoint_review_holding_original(checkpoint_cid),
    crypto,
    key,
    self.store.model_waiting_holding_extent(),
    fund,
  ).map(value => value.1)
}

///|
pub fn NativePublicationRead::read_model_checkpoint_continuation(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard self.live && artifact.checkpoint.kind == @checkpoint.ModelInvocation else {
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
fn Store::read_model_waiting_originals(
  self : Self,
  rows : @sqlite.NativeStoreRead,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[
  (@sqlite.NativeJournalValue, Bytes, Bytes),
  NativePublicationStoreIssue,
] {
  guard artifact.checkpoint.kind == @checkpoint.ModelInvocation else {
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
    let (_, continuation) = value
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
      Ok((original, continuation, review[prefix.length():].to_owned()))
    })
  })
}

///|
/// Read the exact encrypted holdings from the selected Store Read. The caller
/// binds the returned Review and continuation to its admitted Model scope.
pub fn NativePublicationRead::read_model_waiting_holdings(
  self : NativePublicationRead,
  artifact : @checkpoint.SealedCheckpoint,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[(Bytes, Bytes), NativePublicationStoreIssue] {
  guard self.live else { return Err(InvalidConfiguration) }
  self.store
  .read_model_waiting_originals(self.rows, artifact, crypto, key, fund)
  .map(originals => (originals.1, originals.2))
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
  confirm : (Bytes, Bytes) -> Bool,
) -> Result[
  @run_host.ClientJournalPhysicalMutation,
  NativePublicationStoreIssue,
] {
  match self.require_borrowed_journal_write(write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self
  .read_model_waiting_originals(
    write.read_access(),
    artifact,
    crypto,
    key,
    fund,
  )
  .bind(originals => {
    let (row, continuation, review) = originals
    if !confirm(continuation, review) {
      return Err(StateCollision)
    }
    let (target, reservation, _, _) = WaitingReview.original(artifact)
    remove_expired_review_original(
      write,
      target.namespace_name,
      target.key,
      reservation,
      row,
    ).map(_ => expired_review_marker_mutation(artifact))
  })
}
