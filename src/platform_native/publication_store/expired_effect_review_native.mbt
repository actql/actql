///|
/// The caller retains the original unanswered Checkpoint and commits its
/// waiting exit in the same Journal Write as the private Preview retirement.
pub fn Store::retire_expired_effect_preview_in_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  checkpoint : @run_host.ClientCheckpointJournalRecord,
  authoring_cid : String,
  now : String,
  crypto : @signature.Library,
  key : Bytes,
  inline_review~ : Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_borrowed_journal_write(write, write => {
    self.retire_expired_effect_preview(
      write, checkpoint, authoring_cid, now, crypto, key, inline_review,
    )
  })
}

///|
fn Store::retire_expired_effect_preview(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  checkpoint : @run_host.ClientCheckpointJournalRecord,
  authoring_cid : String,
  now : String,
  crypto : @signature.Library,
  key : Bytes,
  inline_review : Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  let artifact = checkpoint.artifact
  let original = artifact.checkpoint
  guard checkpoint.state.status == @publication.WaitingCheckpoint &&
    checkpoint.resolution_cid is None &&
    original.kind == @checkpoint.EffectSet &&
    @checkpoint.checkpoint_expired_at(artifact, now) == Ok(true) &&
    original.run_definition_cid() is Some(run) &&
    @publication.effect_preview_private_holding_cid_from_original(
      authoring_cid,
      original.required_artifact_cid,
      run,
      self.authority_cid,
    )
    is Some(holding) else {
    return Err(StateCollision)
  }
  let read = write.read_access()
  let preview_namespace = "effect_preview_custody"
  let row = match
    read_publication_bounded_row(
      read,
      preview_namespace,
      holding,
      self.max_record_bytes.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  if row.revision != 0L {
    return Err(StateCollision)
  }
  let projection = match
    crypto.open_private_evidence(
      key,
      "effect_preview",
      original.required_artifact_cid,
      row.body,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PrivateEvidence(issue))
  }
  if "sha256:" + @sha.hex(projection) != original.review_projection_cid {
    return Err(StateCollision)
  }
  match
    remove_expired_review_ciphertext(
      write,
      preview_namespace,
      holding,
      "effect-preview:" + holding,
      row,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if inline_review {
    // The original continuation was already authenticated by this Write's
    // owner. Remove its duplicate Review without reopening it on a read path.
    let continuation_namespace = "effect_continuation_custody"
    let cid = artifact.checkpoint_cid
    let continuation = match
      read_publication_bounded_row(
        read,
        continuation_namespace,
        cid,
        self.max_record_bytes.to_int64(),
      ) {
      Ok(value) if value.revision == 0L => value
      Ok(_) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
    match
      remove_expired_review_ciphertext(
        write,
        continuation_namespace,
        cid,
        "effect-continuation:" + cid,
        continuation,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  write
  .insert(
    @checkpoint.EXPIRED_CHECKPOINT_REVIEW_NAMESPACE,
    artifact.checkpoint_cid,
    @checkpoint.expired_checkpoint_review_marker(artifact),
  )
  .map(_ => ())
  .map_err(issue => Database(issue))
}

///|
fn remove_expired_review_ciphertext(
  write : @sqlite.NativeStoreWrite,
  evidence_namespace : String,
  key : String,
  reservation_key : String,
  row : @sqlite.NativeJournalValue,
) -> Result[Unit, NativePublicationStoreIssue] {
  let reserved_bytes = row.body.length().to_int64()
  let capacity_namespace = "publication_payload"
  match write.read_access().read_capacity(capacity_namespace, reservation_key) {
    Ok(value) if value.reserved_bytes == reserved_bytes &&
      value.reserved_objects == 1L => ()
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  match write.remove_exact(evidence_namespace, key, row.revision, row.body) {
    Ok(_) => ()
    Err(issue) => return Err(Database(issue))
  }
  match
    write.release_capacity_in_transaction(
      capacity_namespace, reservation_key, reserved_bytes, 1L,
    ) {
    Ok(true) => Ok(())
    Ok(false) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}
