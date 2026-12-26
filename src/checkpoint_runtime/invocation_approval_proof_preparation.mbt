///|
/// The exact unsigned Reviewer proof for its preflight Checkpoint and
/// prepared invocation. It conveys neither signing authority nor execution.
struct PreparedInvocationApprovalProof {
  checkpoint : SealedCheckpoint
  prepared_invocation_cid : String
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
) -> Result[PreparedInvocationApprovalProof, ResolutionIssue] {
  prepare_invocation_approval_proof(
    binding.checkpoint,
    @publication.model_invocation_scope_prepared_cid(binding.scope),
    unsigned_wire,
    limits,
  )
}

///|
fn SealedCheckpoint::preflight_approval_scope(self : Self) -> String? {
  let request = self.checkpoint
  guard request.phase == Preflight &&
    request.kind is (RunScope | ReadAccess) &&
    request.requirements == [InvocationScopeApproved] else {
    return None
  }
  Some(request.required_artifact_cid)
}

///|
/// The read artifact names a read scope. The owner supplies the separate
/// PreparedInvocation from the restored admission. Run Scope names it directly.
/// Model reviews always require their bound invocation scope above.
pub fn prepare_preflight_approval_proof(
  checkpoint : SealedCheckpoint,
  prepared_invocation_cid : String,
  unsigned_wire : String,
  limits : WireLimits,
) -> Result[PreparedInvocationApprovalProof, ResolutionIssue] {
  let request = checkpoint.checkpoint
  guard checkpoint.preflight_approval_scope() is Some(_) else {
    return Err(EvidenceMismatch("checkpoint_kind"))
  }
  guard valid_cid(prepared_invocation_cid) &&
    (
      request.kind != RunScope ||
      request.required_artifact_cid == prepared_invocation_cid
    ) else {
    return Err(EvidenceMismatch("prepared_invocation_cid"))
  }
  prepare_invocation_approval_proof(
    checkpoint, prepared_invocation_cid, unsigned_wire, limits,
  )
}

///|
fn prepare_invocation_approval_proof(
  checkpoint : SealedCheckpoint,
  prepared_invocation_cid : String,
  unsigned_wire : String,
  limits : WireLimits,
) -> Result[PreparedInvocationApprovalProof, ResolutionIssue] {
  if !valid_limits(limits) {
    return Err(ResolutionInvalidLimits)
  }
  guard parse_wire(unsigned_wire, limits) is Some(body) else {
    return Err(ResolutionInvalidWire)
  }
  try {
    check_run_scope_approval_subject(
      body,
      checkpoint.checkpoint,
      // acquired_read signs the read scope in the compatibility approval.
      // Keep the admitted invocation separately on the local signing grant.
      Some(
        if checkpoint.checkpoint.kind == ReadAccess {
          checkpoint.checkpoint.required_artifact_cid
        } else {
          prepared_invocation_cid
        },
      ),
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
    Ok({ checkpoint, prepared_invocation_cid, body, actor, preimage, limits, })
  } catch {
    ResolutionFailed(issue) => Err(issue)
  }
}

///|
pub fn PreparedInvocationApprovalProof::checkpoint(
  self : Self,
) -> SealedCheckpoint {
  self.checkpoint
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
pub fn PreparedInvocationApprovalProof::signing_target(
  self : Self,
) -> (String, String) {
  (
    self.prepared_invocation_cid,
    self.checkpoint.checkpoint.required_artifact_cid,
  )
}

///|
pub fn PreparedInvocationApprovalProof::actor(self : Self) -> String {
  self.actor
}

///|
pub fn PreparedInvocationApprovalProof::preimage(self : Self) -> String {
  self.preimage
}

///|
/// Emit the existing invocation Approval evidence with the Reviewer's signature.
pub fn seal_prepared_invocation_approval_proof(
  prepared : PreparedInvocationApprovalProof,
  key_id : String,
  signature : String,
) -> Result[(String, String), ResolutionIssue] {
  seal_prepared_approval_evidence(
    prepared.checkpoint,
    prepared.body,
    key_id,
    signature,
    "run_scope_approval_cid",
    prepared.limits,
  )
}

///|
/// Match the Client Host profile's signed artifact. The local issuer also
/// authenticates the earlier invocation and its checked inventory before use.
pub fn AdmittedResolution::matches_preflight_scope(
  self : Self,
  artifact : SealedCheckpoint,
  scope_cid : String,
) -> Bool {
  guard self.checkpoint_cid == artifact.checkpoint_cid &&
    artifact.preflight_approval_scope() == Some(scope_cid) else {
    return false
  }
  if self.decision == Rejected {
    return true
  }
  @json.object_field(self.body, "approval_evidence") is Some(evidence) &&
  @json.object_field(evidence, "compatibility_approval") is Some(approval) &&
  string_field(approval, "prepared_invocation_cid") == Some(scope_cid)
}
