///|
/// The exact unsigned Model Reviewer proof for its bound Checkpoint and
/// prepared invocation. It conveys neither signing authority nor execution.
struct PreparedModelApprovalProof {
  binding : ModelCheckpointBinding
  body : @json.CanonicalValue
  actor : String
  preimage : String
  limits : WireLimits
}

///|
/// Prepare the existing run-scope Approval for this admitted Model review.
pub fn prepare_model_approval_proof(
  binding : ModelCheckpointBinding,
  unsigned_wire : String,
  limits : WireLimits,
) -> Result[PreparedModelApprovalProof, ResolutionIssue] {
  if !valid_limits(limits) {
    return Err(ResolutionInvalidLimits)
  }
  guard parse_wire(unsigned_wire, limits) is Some(body) else {
    return Err(ResolutionInvalidWire)
  }
  let checkpoint = binding.checkpoint
  let prepared = @publication.model_invocation_scope_prepared_cid(binding.scope)
  try {
    check_run_scope_approval_subject(
      body,
      checkpoint.checkpoint,
      Some(prepared),
      limits,
      signed=false,
    )
    check_approval_review_projection(
      body,
      checkpoint.checkpoint,
      "approval_evidence.compatibility_approval.",
    )
    let actor = text_of(body, "approver", "")
    guard cid_of(body, limits) is Some(preimage) else {
      return Err(ResolutionEncoding)
    }
    Ok({ binding, body, actor, preimage, limits, })
  } catch {
    ResolutionFailed(issue) => Err(issue)
  }
}

///|
pub fn PreparedModelApprovalProof::checkpoint(self : Self) -> SealedCheckpoint {
  self.binding.checkpoint
}

///|
/// Both signing identities come from this already bound Model Checkpoint.
pub fn ModelCheckpointBinding::signing_target(self : Self) -> (String, String) {
  (
    @publication.model_invocation_scope_prepared_cid(self.scope),
    @publication.model_invocation_scope_cid(self.scope),
  )
}

///|
pub fn PreparedModelApprovalProof::signing_target(
  self : Self,
) -> (String, String) {
  self.binding.signing_target()
}

///|
pub fn PreparedModelApprovalProof::actor(self : Self) -> String {
  self.actor
}

///|
pub fn PreparedModelApprovalProof::preimage(self : Self) -> String {
  self.preimage
}

///|
/// Emit the existing Model Approval evidence with the Reviewer's signature.
pub fn seal_prepared_model_approval_proof(
  prepared : PreparedModelApprovalProof,
  key_id : String,
  signature : String,
) -> Result[(String, String), ResolutionIssue] {
  seal_prepared_approval_evidence(
    prepared.binding.checkpoint,
    prepared.body,
    key_id,
    signature,
    "run_scope_approval_cid",
    prepared.limits,
  )
}
