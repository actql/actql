///|
/// Separate authenticated Review and admitted Preview for the selected
/// Checkpoint. The lender owns current Read and private Capture custody.
pub struct ClientEffectSavedAnswerProjection {
  preview : @publication.EffectPreviewIdentity
  review : @publication.RunEvidenceValue
  priv original : ClientEffectCheckpointOriginal
}

///|
/// Join the already decoded Capture Preview to the exact persisted Checkpoint
/// and its separately authenticated projected Review.
pub fn ClientEffectCheckpointOriginal::project_saved_answer(
  self : Self,
  persisted : @checkpoint.PersistedCheckpoint,
  preview : @publication.EffectPreviewIdentity,
  review_wire : String,
  review_limits : @checkpoint.WireLimits,
) -> Result[ClientEffectSavedAnswerProjection, ClientCheckpointJournalIssue] {
  guard self.review_subject() is Some((artifact, request)) &&
    artifact.checkpoint.kind == @checkpoint.EffectSet &&
    artifact.checkpoint_cid == persisted.artifact.checkpoint_cid &&
    artifact.checkpoint.run_definition_cid() ==
    Some(@publication.effect_preview_run_identity(preview)) &&
    artifact.checkpoint.required_artifact_cid ==
    @publication.effect_preview_semantic_identity(preview) else {
    return Err(InvalidMaterial)
  }
  admit_effect_checkpoint_review(artifact, request, review_wire, review_limits).bind(review => {
      guard @publication.effect_review_projection_binding_facts(review)
        is Some((_, authoring, _, _)) &&
        authoring == @publication.effect_preview_authoring_context_cid(preview) else {
        return Err(InvalidMaterial)
      }
      Ok({ preview, review, original: self, })
    },
  )
}

///|
/// Reuse the existing receipt collector on the answered original. The caller
/// supplies the registered connector's ordered claims and the same Read.
pub fn[E] ClientEffectSavedAnswerProjection::read_receipt_set(
  self : Self,
  members : FixedArray[FixedArray[ClientEffectDispatchClaim]],
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientEffectDispatchReceiptSet, ClientEffectDispatchWriteIssue[E]] {
  guard self.original is ClosedEffect(original) else {
    return Err(DispatchOriginalChanged)
  }
  original.read_dispatch_receipt_set(self.preview, members, read, fund)
}
