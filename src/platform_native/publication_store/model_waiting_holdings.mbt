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
fn Store::model_source_capture_work(
  self : Self,
  sources : ArrayView[NativeModelWaitingSourceCapture],
) -> Int64? {
  let mut work = 0L
  for source in sources {
    guard source.extent <= self.max_record_bytes else { return None }
    work += 4L * source.body.length().to_int64() +
      3L * source.extent.to_int64() +
      512L
  }
  Some(work)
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
  sources~ : ArrayView[NativeModelWaitingSourceCapture] = [],
  previous~ : (@checkpoint.SealedCheckpoint, ArrayView[String])?,
) -> Result[
  Array[@run_host.ClientJournalPhysicalMutation],
  NativePublicationStoreIssue,
] {
  match self.require_borrowed_journal_write(write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard self.model_source_capture_work(sources) is Some(source_work) else {
    return Err(InvalidConfiguration)
  }
  if previous is Some((prior, captures)) {
    guard prior.checkpoint.kind == @checkpoint.ModelInvocation &&
      artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
      prior.checkpoint.run_id() is Some(run_id) &&
      artifact.checkpoint.run_id() == Some(run_id) &&
      prior.checkpoint.run_definition_cid() is Some(definition) &&
      artifact.checkpoint.run_definition_cid() == Some(definition) &&
      prior.checkpoint_cid != artifact.checkpoint_cid &&
      captures.length() == sources.length() else {
      return Err(StateCollision)
    }
    for index, source in sources {
      if captures[index] != source.cid {
        return Err(DigestMismatch)
      }
    }
  }
  let maximum = @publication.private_evidence_plaintext_limit(
    self.max_record_bytes,
  )
  guard invocation_holding_kind(artifact) &&
    (
      sources.is_empty() ||
      artifact.checkpoint.kind == @checkpoint.ModelInvocation
    ) &&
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
        512L +
        source_work,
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
  let staged = match previous {
    Some((prior, captures)) => {
      let mut live = continuation.length().to_int64() +
        review_body.length().to_int64()
      for mutation in mutations {
        live += mutation.body.length().to_int64()
      }
      self.remove_checkpoint_source_captures(
        write,
        prior,
        captures,
        crypto,
        key,
        bytes => fund(live + bytes),
        false,
        Some(artifact),
      )
    }
    None =>
      self.stage_checkpoint_source_captures(
        write, artifact, 0, sources, crypto, key,
      )
  }
  staged.map(captures => {
    for capture in captures {
      mutations.push(capture)
    }
    mutations
  })
}

///|
fn Store::stage_checkpoint_source_captures(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  artifact : @checkpoint.SealedCheckpoint,
  start : Int32,
  sources : ArrayView[NativeModelWaitingSourceCapture],
  crypto : @signature.Library,
  key : Bytes,
) -> Result[
  Array[@run_host.ClientJournalPhysicalMutation],
  NativePublicationStoreIssue,
] {
  let mutations = Array(capacity=sources.length())
  for index, source in sources {
    let (target, reservation) = model_waiting_source_target(
      artifact.checkpoint_cid,
      start + index,
    )
    match
      self.stage_model_waiting_envelope(
        write,
        target,
        reservation,
        crypto,
        key,
        source.aad,
        source.body,
        @publication.SourceCapture,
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
  sources : ArrayView[NativeModelWaitingSourceCapture],
  previous : (@checkpoint.SealedCheckpoint, @run_host.ClientEffectReadReview)?,
) -> Result[
  Array[@run_host.ClientJournalPhysicalMutation],
  NativePublicationStoreIssue,
] {
  match self.require_borrowed_journal_write(write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let source_prefix = match review {
    ReadAccess(waiting) if waiting.review.source_reference() is Some(_) => {
      guard checked_effect_waiting_source_prefix(artifact, waiting.review)
        is Some(prefix) else {
        return Err(InvalidConfiguration)
      }
      Some(prefix)
    }
    _ => None
  }
  let inherited = match previous {
    Some((original, last_review)) => {
      guard checked_effect_waiting_source_prefix(original, last_review)
        is Some(prefix) else {
        return Err(StateCollision)
      }
      prefix.captures()
    }
    None => []
  }
  let captures : ArrayView[String] = match source_prefix {
    Some(prefix) => prefix.captures()
    None => []
  }
  let reused = if source_prefix is Some(_) { inherited.length() } else { 0 }
  guard captures.length() == reused + sources.length() &&
    captures[:reused] == inherited[:reused] &&
    self.model_source_capture_work(sources) is Some(source_work) else {
    return Err(InvalidConfiguration)
  }
  for index, capture in sources {
    if capture.cid != captures[reused + index] {
      return Err(DigestMismatch)
    }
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
    fund(4L * bytes.to_int64() + 3L * extent.to_int64() + 512L + source_work)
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
  let review = match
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
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let live = body.length().to_int64() + review.body.length().to_int64()
  let transferred = match previous {
    Some((original, _)) =>
      match
        self.remove_checkpoint_source_captures(
          write,
          original,
          inherited,
          crypto,
          key,
          added => fund(live + added),
          false,
          source_prefix.map(_ => artifact),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    None => []
  }
  let mut retained = review.body.length().to_int64()
  let mutations = [review]
  for capture in transferred {
    retained += capture.body.length().to_int64()
    mutations.push(capture)
  }
  if !fund(retained + source_work) {
    return Err(InvalidConfiguration)
  }
  self
  .stage_checkpoint_source_captures(
    write, artifact, reused, sources, crypto, key,
  )
  .map(fresh => {
    for capture in fresh {
      mutations.push(capture)
    }
    mutations
  })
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
/// Check the exact checkpoint's Source extent before restoring its Run or
/// opening encrypted holdings. A reservation without its row is a mismatch.
pub fn model_waiting_source_holdings_present(
  rows : @sqlite.NativeStoreRead,
  checkpoint_cid : String,
) -> Result[Bool, NativePublicationStoreIssue] {
  let prefix = checkpoint_cid + "/source/"
  let (target, _) = model_waiting_source_target(checkpoint_cid, 0)
  match rows.observe_scan_body_extent(target.namespace_name, prefix) {
    Ok((key, _)) if key.has_prefix(prefix) => return Ok(true)
    Ok(_) | Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Database(issue))
  }
  rows
  .has_reservation_in_range(
    "publication_payload",
    "model-checkpoint:" + prefix,
    "model-checkpoint:" + checkpoint_cid + "/source0",
  )
  .map_err(issue => Database(issue))
  .bind(found => if found { Err(StateCollision) } else { Ok(false) })
}

///|
fn model_waiting_source_target(
  checkpoint_cid : String,
  occurrence : Int32,
) -> (@run_host.ClientJournalPhysicalKey, String) {
  let address = checkpoint_cid + "/source/" + occurrence.to_string()
  (
    { namespace_name: "model_evidence_custody", key: address, },
    "model-checkpoint:" + address,
  )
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
/// Stage the same authenticated Whole Source snapshot envelope on the
/// direct Model's original Store and settled Run Write.
pub fn Store::stage_captured_model_sources_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  definition : @publication.PublicationContract,
  sources : ArrayView[NativeModelWaitingSourceCapture],
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  match self.require_borrowed_journal_write(write) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard self.model_source_capture_work(sources) is Some(work) else {
    return Err(InvalidConfiguration)
  }
  guard fund(work) else { return Err(Database(@sqlite.CapacityExceeded)) }
  for index, source in sources {
    guard self.captured_model_source_target(definition, index)
      is Some((target, reservation, aad)) else {
      return Err(InvalidConfiguration)
    }
    if self.stage_model_waiting_envelope(
        write,
        target,
        reservation,
        crypto,
        key,
        aad,
        source.body,
        @publication.SourceCapture,
      )
      is Err(issue) {
      return Err(issue)
    }
  }
  Ok(())
}

///|
/// Read the Source selected by the same Run, Store and checked occurrence.
pub fn NativePublicationRead::read_captured_model_source(
  self : Self,
  definition : @publication.PublicationContract,
  occurrence : Int32,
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
  .map(value => value.1)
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
/// Borrow one capture selected by the authenticated Model continuation.
pub fn NativePublicationRead::read_model_waiting_source_capture(
  self : Self,
  original : @run_host.ClientModelSavedReviewReference,
  occurrence : Int32,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard self.live else { return Err(InvalidConfiguration) }
  self.store
  .read_model_waiting_source_original(
    self.rows,
    original,
    occurrence,
    crypto,
    key,
    fund,
  )
  .map(value => value.1)
}

///|
fn Store::read_model_waiting_source_original(
  self : Self,
  rows : @sqlite.NativeStoreRead,
  original : @run_host.ClientModelSavedReviewReference,
  occurrence : Int32,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[(@sqlite.NativeJournalValue, Bytes), NativePublicationStoreIssue] {
  let captures = original.source_captures()
  guard occurrence >= 0 && occurrence < captures.length() else {
    return Err(InvalidConfiguration)
  }
  self.read_checkpoint_source_capture(
    rows,
    original.artifact,
    occurrence,
    captures[occurrence],
    crypto,
    key,
    fund,
  )
}

///|
fn checked_effect_waiting_source_prefix(
  artifact : @checkpoint.SealedCheckpoint,
  review : @run_host.ClientEffectReadReview,
) -> @run_host.ClientEffectSourceReadContinuation? {
  guard @run_host.client_effect_source_read_checkpoint(artifact) &&
    artifact.checkpoint.required_artifact_cid == review.scope_cid &&
    review.source_prefix() is Some(prefix) &&
    @sha.text_hex(prefix.wire) is Ok(digest) &&
    "sha256:" + digest == artifact.checkpoint.continuation_state_cid else {
    return None
  }
  Some(prefix)
}

///|
pub fn NativePublicationRead::read_effect_waiting_source_capture(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  review : @run_host.ClientEffectReadReview,
  occurrence : Int32,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes, NativePublicationStoreIssue] {
  guard self.live &&
    occurrence >= 0 &&
    checked_effect_waiting_source_prefix(artifact, review) is Some(prefix) &&
    occurrence < prefix.captures().length() else {
    return Err(InvalidConfiguration)
  }
  self.store
  .read_checkpoint_source_capture(
    self.rows,
    artifact,
    occurrence,
    prefix.captures()[occurrence],
    crypto,
    key,
    fund,
  )
  .map(value => value.1)
}

///|
fn Store::read_checkpoint_source_capture(
  self : Self,
  rows : @sqlite.NativeStoreRead,
  artifact : @checkpoint.SealedCheckpoint,
  occurrence : Int32,
  cid : String,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[(@sqlite.NativeJournalValue, Bytes), NativePublicationStoreIssue] {
  guard @publication.source_capture_evidence_aad(cid) is Some(aad) else {
    return Err(InvalidConfiguration)
  }
  let (target, reservation) = model_waiting_source_target(
    artifact.checkpoint_cid,
    occurrence,
  )
  self.read_model_source_capture_envelope(
    rows, target, reservation, crypto, key, aad, fund,
  )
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
  repeatable_sources~ : Bool = false,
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
    guard confirm(continuation, review) is Some(original) else {
      return Err(StateCollision)
    }
    self
    .remove_model_waiting_sources(
      write,
      original,
      crypto,
      key,
      fund,
      repeatable=repeatable_sources,
    )
    .bind(_ => {
      let (target, reservation, _, _) = WaitingContinuation.original(artifact)
      remove_expired_review_original(
        write,
        target.namespace_name,
        target.key,
        reservation,
        continuation_row,
      )
    })
    .bind(_ => {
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
fn Store::remove_model_waiting_sources(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  original : @run_host.ClientModelSavedReviewReference,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
  repeatable~ : Bool = false,
) -> Result[Unit, NativePublicationStoreIssue] {
  self
  .remove_checkpoint_source_captures(
    write,
    original.artifact,
    original.source_captures(),
    crypto,
    key,
    fund,
    repeatable,
    None,
  )
  .map(_ => ())
}

///|
fn Store::remove_checkpoint_source_captures(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  artifact : @checkpoint.SealedCheckpoint,
  captures : ArrayView[String],
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
  repeatable : Bool,
  successor : @checkpoint.SealedCheckpoint?,
) -> Result[
  Array[@run_host.ClientJournalPhysicalMutation],
  NativePublicationStoreIssue,
] {
  let rows = write.read_access()
  let mutations = []
  let mut retained = 0L
  for index in 0..<captures.length() {
    let (target, reservation) = model_waiting_source_target(
      artifact.checkpoint_cid,
      index,
    )
    let (row, _) = match
      self.read_checkpoint_source_capture(
        rows,
        artifact,
        index,
        captures[index],
        crypto,
        key,
        bytes => fund(retained + bytes),
      ) {
      Ok(value) => value
      // Reopening may observe a completed removal. Both records must be
      // absent before treating it as returned.
      Err(Database(@sqlite.NotFound)) if repeatable &&
        rows.observe_body_extent(target.namespace_name, target.key)
        is Err(@sqlite.NotFound) &&
        rows.read_capacity("publication_payload", reservation)
        is Err(@sqlite.NotFound) => continue
      Err(issue) => return Err(issue)
    }
    match
      remove_expired_review_original(
        write,
        target.namespace_name,
        target.key,
        reservation,
        row,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    if successor is Some(next) {
      let (next_target, next_reservation) = model_waiting_source_target(
        next.checkpoint_cid,
        index,
      )
      match
        self.stage_checkpoint_holding_envelope(
          write,
          next_target,
          next_reservation,
          row.body,
        ) {
        Ok(mutation) => {
          retained += mutation.body.length().to_int64()
          mutations.push(mutation)
        }
        Err(issue) => return Err(issue)
      }
    }
  }
  Ok(mutations)
}

///|
/// The original continuation identifies the exact transient occurrences after
/// the saved publication and its physical stop have been confirmed.
pub fn Store::retire_completed_model_sources_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  original : @run_host.ClientCompletedModelSourceRetirement,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
  fund_continuation : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  self
  .require_borrowed_journal_write(write)
  .bind(_ => {
    read_model_waiting_holding(
      write.read_access(),
      WaitingContinuation.original(original.artifact),
      crypto,
      key,
      self.model_waiting_holding_extent(),
      fund,
    )
  })
  .bind(pair => {
    let (_, continuation) = pair
    let retained = continuation.length().to_int64()
    let limits = @checkpoint.installed_checkpoint_wire_limits()
    original
    .read_original(
      continuation,
      limits.max_wire_bytes,
      fund_continuation,
      current,
    )
    .map_err(_ => StateCollision)
    .bind(selected => {
      self.remove_model_waiting_sources(
        write,
        selected,
        crypto,
        key,
        bytes => fund(retained + bytes),
        repeatable=true,
      )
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

///|
/// Return the transient Source bodies when the same entered ReadAccess
/// advances. The checkpoint and signature evidence remain in the archive.
pub fn Store::retire_advanced_effect_source_captures_in_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  artifact : @checkpoint.SealedCheckpoint,
  review : @run_host.ClientEffectReadReview,
  crypto : @signature.Library,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard checked_effect_waiting_source_prefix(artifact, review) is Some(prefix) else {
    return Err(StateCollision)
  }
  self.with_borrowed_journal_write(write, write => {
    self
    .remove_checkpoint_source_captures(
      write,
      artifact,
      prefix.captures(),
      crypto,
      key,
      fund,
      false,
      None,
    )
    .map(_ => ())
  })
}
