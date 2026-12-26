///|
// Typed Reviewer artifacts share the same original subject/key/use
// Owner. Neither arm accepts arbitrary bytes or substitutes another preimage.
priv enum NativeLocalReviewerOriginalProof {
  ResolutionOriginal(@checkpoint.PreparedResolutionProof)
  ApprovalOriginal(@checkpoint.PreparedEffectApprovalProof)
  InvocationApprovalOriginal(@checkpoint.PreparedInvocationApprovalProof)
}

///|
priv enum NativeLocalReviewerOriginalProofKind {
  ResolutionOriginalKind
  ApprovalOriginalKind
  ModelApprovalOriginalKind(@checkpoint.ModelCheckpointBinding)
}

///|
fn NativeLocalReviewerOriginalProof::checkpoint(
  self : NativeLocalReviewerOriginalProof,
) -> @checkpoint.SealedCheckpoint {
  match self {
    ResolutionOriginal(value) => value.checkpoint()
    ApprovalOriginal(value) => value.checkpoint()
    InvocationApprovalOriginal(value) => value.checkpoint()
  }
}

///|
fn NativeLocalReviewerOriginalProof::actor(
  self : NativeLocalReviewerOriginalProof,
) -> String {
  match self {
    ResolutionOriginal(value) => value.actor()
    ApprovalOriginal(value) => value.actor()
    InvocationApprovalOriginal(value) => value.actor()
  }
}

///|
fn NativeLocalReviewerOriginalProof::preimage(
  self : NativeLocalReviewerOriginalProof,
) -> String {
  match self {
    ResolutionOriginal(value) => value.preimage()
    ApprovalOriginal(value) => value.preimage()
    InvocationApprovalOriginal(value) => value.preimage()
  }
}

///|
fn NativeLocalReviewerOriginalProof::decision(
  self : NativeLocalReviewerOriginalProof,
) -> @checkpoint.ResolutionDecision {
  match self {
    ResolutionOriginal(value) => value.decision()
    ApprovalOriginal(_) | InvocationApprovalOriginal(_) => @checkpoint.Approved
  }
}

///|
fn NativeLocalReviewerOriginalProof::seal(
  self : NativeLocalReviewerOriginalProof,
  key_id : String,
  signature : String,
) -> Result[String, @checkpoint.ResolutionIssue] {
  match self {
    ResolutionOriginal(value) =>
      @checkpoint.seal_prepared_resolution_proof(value, key_id, signature)
    ApprovalOriginal(value) =>
      @checkpoint.seal_prepared_effect_approval_proof(value, key_id, signature).map(value => {
          value.0
        },
      )
    InvocationApprovalOriginal(value) =>
      @checkpoint.seal_prepared_invocation_approval_proof(
        value, key_id, signature,
      ).map(signed => signed.0)
  }
}

///|
/// Same original initial key and current registered Reviewer. This only
/// prepares the typed approval proof; it issues no grant or physical use.
pub fn NativeLocalInitialReviewerSigningKey::prepare_approval_proof_materials(
  self : NativeLocalInitialReviewerSigningKey,
  reviewer : NativeLocalEffectReviewerBinding,
  unsigned_wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[
  NativeLocalReviewerProofMaterials,
  NativeLocalReviewerProofMaterialsIssue,
] {
  prepare_local_reviewer_original_proof_materials(
    InitialReviewerKey(self),
    reviewer,
    unsigned_wire,
    limits,
    ApprovalOriginalKind,
  )
}

///|
fn NativeLocalSigningKeyOriginal::prepare_model_approval_proof_materials(
  self : Self,
  reviewer : NativeLocalEffectReviewerBinding,
  unsigned_wire : String,
  limits : @checkpoint.WireLimits,
) -> Result[
  NativeLocalReviewerProofMaterials,
  NativeLocalReviewerProofMaterialsIssue,
] {
  guard reviewer.approval_scope is ModelApproval(original) else {
    return Err(ProofUnavailable)
  }
  prepare_local_reviewer_original_proof_materials(
    ConfiguredReviewerKey(self),
    reviewer,
    unsigned_wire,
    limits,
    ModelApprovalOriginalKind(original.binding),
  )
}
