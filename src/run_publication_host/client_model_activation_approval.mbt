///|
pub fn prepare_model_activation_decision(
  scope : @publication.BoundModelInvocationScope,
  account : @authorization.AdmittedAccountConfiguration,
  authorities : Array[@checkpoint.ReviewerAuthority],
) -> Result[
  (@authorization.DecisionRequest, ClientEffectCheckpointAuthorization),
  ClientEffectResolutionOriginalIssue,
] {
  let boundary = @publication.model_invocation_scope_boundary(scope)
  let tuple : @authorization.AccessTuple = {
    principal: boundary.principal,
    connection: boundary.connection,
    resource: boundary.resource,
    operation: "infer",
  }
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  guard account.account_id() == boundary.account_id &&
    account.configuration_cid() == boundary.configuration_cid &&
    @authorization.evaluate_account(account, tuple)
    is @authorization.Delegate(delegated) &&
    delegated.entry_id == boundary.entry_id &&
    @authorization.prepare_decision_request(
      delegated,
      configuration_cid=boundary.configuration_cid,
      boundary=@authorization.Activation,
      subject_cid=scope_cid,
      context_cid=boundary.context_cid,
      answering_authorities=authorities.map(authority => authority.reviewer_id),
      required_claims=["invocation_scope_approved"],
    )
    is Ok(decision) else {
    return Err(InvalidOriginal)
  }
  let subject = decision.subject()
  let subject_cid = try {
    let writer = @encode.hashing_writer(16384, 32, 4)
    @encode.begin_object(writer)
    for
      (field, value) in [
        ("account_id", subject.account_id),
        ("boundary", "activation"),
        ("configuration_cid", subject.configuration_cid),
        ("connection", subject.tuple.connection),
        ("context_cid", subject.context_cid),
        ("entry_id", subject.entry_id),
        ("operation", subject.tuple.operation),
        ("principal", subject.tuple.principal),
        ("resource", subject.tuple.resource),
        ("subject_cid", subject.subject_cid),
      ] {
      @encode.key(writer, field)
      @encode.string_value(writer, value)
    }
    @encode.end_object(writer)
    "sha256:" + @encode.finish_hash(writer)
  } catch {
    _ => return Err(InvalidOriginal)
  }
  Ok(
    (
      decision,
      {
        authorities,
        decision_subject_cid: subject_cid,
        requested_claims: [@checkpoint.InvocationScopeApproved],
        configuration_cid: Some(subject.configuration_cid),
      },
    ),
  )
}

///|
/// Retain the exact Account's delegated activation subject with the waiting
/// Checkpoint. An Allow or Deny cannot be converted into a deferred approval.
pub fn prepare_model_waiting_authorization(
  scope : @publication.BoundModelInvocationScope,
  account : @authorization.AdmittedAccountConfiguration,
  authorities : Array[@checkpoint.ReviewerAuthority],
) -> Result[
  ClientEffectCheckpointAuthorization,
  ClientEffectResolutionOriginalIssue,
] {
  prepare_model_activation_decision(scope, account, authorities).map(pair => {
    pair.1
  })
}

///|
/// Re-admit only the committed approval for this Scope and live claim. This
/// returns a scoped Host decision; Entry persistence and the physical gate
/// must still independently confirm their own originals.
pub fn ClientClosedModelCheckpointOriginal::authorize_model_resume(
  self : Self,
  grant : @checkpoint.ModelInvocationGrant,
  lease : ClientModelResumeLease,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Result[@authorization.RuntimeAction, ClientEffectResolutionOriginalIssue] {
  let scope = @checkpoint.model_invocation_grant_scope(grant)
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  guard @values.timestamp_epoch_milliseconds(at) is Some(now) &&
    !self.checkpoint.settlement_only &&
    @checkpoint.model_invocation_grant_current(grant, at) &&
    @checkpoint.model_invocation_grant_checkpoint_cid(grant) ==
    lease.checkpoint_cid &&
    @checkpoint.model_invocation_grant_resolution_cid(grant) ==
    lease.resolution_cid &&
    @checkpoint.model_invocation_grant_verified_resolution_cid(grant) ==
    lease.verified_resolution_cid &&
    self.observe_resume_authorization(lease, scope_cid, now)
    is Some((stored, approval)) else {
    return Err(InvalidOriginal)
  }
  authorize_model_activation(scope, stored, approval, account)
}

///|
/// Revalidate an owned approval and lease against a freshly admitted Run's
/// Checkpoint. The caller independently checks cancellation on that Run.
pub fn ClientModelResumeLease::authorize_observed_model_resume(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
  grant : @checkpoint.ModelInvocationGrant,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Result[@authorization.RuntimeAction, ClientEffectResolutionOriginalIssue] {
  let scope = @checkpoint.model_invocation_grant_scope(grant)
  guard !checkpoint.settlement_only &&
    @checkpoint.model_invocation_grant_current(grant, at) &&
    self.observed_saved_model_approval(checkpoint, grant, at)
    is Some((approval, now)) &&
    now < self.grant_expires_ms &&
    checkpoint.effect_authorization is Some(stored) else {
    return Err(InvalidOriginal)
  }
  authorize_model_activation(scope, stored, approval, account)
}

///|
/// The same claim may observe a recorded response. This fence check carries
/// no Account decision and supplies no permission to enter a new attempt.
pub fn ClientModelResumeLease::observes_saved_model_response(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
  grant : @checkpoint.ModelInvocationGrant,
  at : String,
) -> Bool {
  self.observed_saved_model_approval(checkpoint, grant, at) is Some(_)
}

///|
fn ClientModelResumeLease::observed_saved_model_approval(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
  grant : @checkpoint.ModelInvocationGrant,
  at : String,
) -> (@checkpoint.ResumedApproval, Int64)? {
  let scope = @checkpoint.model_invocation_grant_scope(grant)
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  guard @values.timestamp_epoch_milliseconds(at) is Some(now) &&
    now >= 0L &&
    checkpoint.verified_wire is Some(wire) &&
    @checkpoint.resumed_approval(
      wire,
      @checkpoint.installed_checkpoint_wire_limits(),
    )
    is Ok(approval) &&
    model_grant_matches_observed_checkpoint(grant, checkpoint, approval) &&
    self.matches_resume_fence(checkpoint, approval, now) &&
    scope_cid == self.scope_cid else {
    return None
  }
  Some((approval, now))
}

///|
fn authorize_model_activation(
  scope : @publication.BoundModelInvocationScope,
  stored : ClientEffectCheckpointAuthorization,
  approval : @checkpoint.ResumedApproval,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[@authorization.RuntimeAction, ClientEffectResolutionOriginalIssue] {
  guard prepare_model_activation_decision(scope, account, stored.authorities)
    is Ok((decision, expected)) &&
    expected == stored else {
    return Err(InvalidOriginal)
  }
  @authorization.admit_host_answer(
    decision,
    @authorization.Permit(
      { subject: decision.subject(), authority: approval.reviewer_id, },
      approval.claims,
    ),
  ).map_err(_ => InvalidOriginal)
}

///|
fn model_grant_matches_observed_checkpoint(
  grant : @checkpoint.ModelInvocationGrant,
  checkpoint : ClientCheckpointJournalRecord,
  approval : @checkpoint.ResumedApproval,
) -> Bool {
  let scope = @checkpoint.model_invocation_grant_scope(grant)
  checkpoint.state.status == @publication.Resuming &&
  checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
  checkpoint.artifact.checkpoint.required_artifact_cid ==
  @publication.model_invocation_scope_cid(scope) &&
  checkpoint.artifact.checkpoint_cid ==
  @checkpoint.model_invocation_grant_checkpoint_cid(grant) &&
  approval.checkpoint_cid == checkpoint.artifact.checkpoint_cid &&
  approval.resolution_cid ==
  @checkpoint.model_invocation_grant_resolution_cid(grant) &&
  approval.verified_resolution_cid ==
  @checkpoint.model_invocation_grant_verified_resolution_cid(grant)
}

///|
/// Project only the immutable authority identity used by a historical
/// attempt. Reading Entry before claiming does not issue a RuntimeAction,
/// dispatch admission, or permission to send.
pub fn ClientClosedModelCheckpointOriginal::model_recovery_authority_cid(
  self : Self,
  grant : @checkpoint.ModelInvocationGrant,
  compiled : ClientCompiledRun,
) -> Result[String, ClientEffectResolutionOriginalIssue] {
  let scope = @checkpoint.model_invocation_grant_scope(grant)
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let (_, run_cid, _) = @publication.model_invocation_scope_run(scope)
  let boundary = @publication.model_invocation_scope_boundary(scope)
  guard self.current is Some((_, (run, _, _))) &&
    self.approval is Some(approval) &&
    self.checkpoint.effect_authorization is Some(stored) &&
    model_grant_matches_observed_checkpoint(grant, self.checkpoint, approval) &&
    approval.claims == ["invocation_scope_approved"] &&
    stored.configuration_cid == Some(boundary.configuration_cid) &&
    @publication.publication_contract_identity(run.definition) == run_cid &&
    check_client_compiled_run_definition(compiled, run.definition) is Ok(_) &&
    @publication.model_invocation_scope_prepared_cid(scope) ==
    @publication.run_evidence_value_identity(
      @publication.run_publication_prepared(compiled.admission),
    ) &&
    select_client_infer_dispatch_plan(compiled, Some(scope)) is Some(plan) else {
    return Err(InvalidOriginal)
  }
  let tuple : @authorization.AccessTuple = {
    principal: boundary.principal,
    connection: boundary.connection,
    resource: boundary.resource,
    operation: "infer",
  }
  seal_client_infer_dispatch_authority(
    compiled,
    run.definition,
    plan,
    boundary.configuration_cid,
    tuple,
    boundary.entry_id,
    "host_permit",
    Some(approval.reviewer_id),
    approval.claims,
    scope_cid,
    16384,
    256,
    8,
  )
  .map(@publication.run_evidence_value_identity)
  .map_err(_ => InvalidOriginal)
}
