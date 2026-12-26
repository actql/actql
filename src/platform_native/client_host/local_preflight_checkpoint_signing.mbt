///|
/// The compatibility approval names the read scope for acquired_read and
/// the invocation for preparation_run. Both are checked against the seal.
fn preflight_approval_scope(
  subject : @credential.LocalSigningCredentialSubject,
) -> String? {
  match subject {
    @credential.ReadAccessSigningSubject(read_scope_cid~, ..) =>
      Some(read_scope_cid)
    @credential.RunScopeSigningSubject(prepared_invocation_cid~, ..) =>
      Some(prepared_invocation_cid)
    _ => None
  }
}

///|
/// The initialized installation may only attest an original of the
/// corresponding purpose. Model grants still use their registered issuer.
fn initial_checkpoint_subject(
  scope : @credential.LocalSigningCredentialScope,
) -> Bool {
  match (scope.checkpoint_kind, scope.run_definition_cid, scope.subject) {
    (@checkpoint.EffectSet, Some(_), @credential.RunInvocationSigningSubject(..)
    )
    | (@checkpoint.ReadAccess, Some(_), @credential.ReadAccessSigningSubject(..)
    )
    | (@checkpoint.RunScope, None, @credential.RunScopeSigningSubject(..)) =>
      true
    _ => false
  }
}

///|
fn invocation_proof_matches_original(
  scope : @credential.LocalSigningCredentialScope,
  proof : @checkpoint.PreparedInvocationApprovalProof,
) -> Bool {
  let artifact = proof.checkpoint()
  let request = artifact.checkpoint
  let (prepared, required) = proof.signing_target()
  guard scope.purpose == @credential.ReviewerProof &&
    scope.preimage == proof.preimage() &&
    scope.checkpoint_cid == artifact.checkpoint_cid &&
    scope.checkpoint_id == request.checkpoint_id &&
    scope.checkpoint_kind == request.kind &&
    scope.run_definition_cid == request.run_definition_cid() else {
    return false
  }
  match (request.kind, request.subject, scope.subject) {
    (
      @checkpoint.ModelInvocation,
      @checkpoint.RunUnit(..),
      @credential.ModelApprovalSigningSubject(
        prepared_invocation_cid~,
        model_invocation_scope_cid~,
      ),
    ) =>
      prepared_invocation_cid == prepared &&
      model_invocation_scope_cid == required
    (
      @checkpoint.ReadAccess,
      @checkpoint.RunUnit(..),
      @credential.ReadAccessSigningSubject(
        prepared_invocation_cid~,
        read_scope_cid~,
        ..
      ),
    ) => prepared_invocation_cid == prepared && read_scope_cid == required
    (
      @checkpoint.RunScope,
      @checkpoint.PrepareAttempt(prepare_attempt_id~),
      @credential.RunScopeSigningSubject(
        prepare_attempt_id=attempt,
        prepared_invocation_cid~,
      ),
    ) =>
      attempt == prepare_attempt_id &&
      prepared_invocation_cid == prepared &&
      prepared == required
    _ => false
  }
}

///|
/// All invocation approvals use the same canonical proof. Only the checked
/// subject provides the PreparedInvocation and the applicable deadline.
fn emit_invocation_scope_approval(
  writer : @encode.Writer,
  artifact : @checkpoint.SealedCheckpoint,
  prepared_invocation_cid : String,
  actor : String,
  at : String,
  expiry : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for
    (name, value) in [
      ("version", "actql-run-scope-approval/0.1"),
      (
        "prepared_invocation_cid",
        if artifact.checkpoint.kind == @checkpoint.ReadAccess {
          artifact.checkpoint.required_artifact_cid
        } else {
          prepared_invocation_cid
        },
      ),
      ("review_projection_cid", artifact.checkpoint.review_projection_cid),
      ("claim", "invocation_scope_approved"),
      ("approver", actor),
      ("approved_at", at),
      ("expires_at", expiry),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, value)
  }
  @encode.end_object(writer)
}
