///|
/// Only the authenticated Preparing receipt supplies attempt_id. The
/// submitted document and its checked request are distinct originals.
pub(all) struct ClientPreparationContext {
  namespace_id : String
  request : ClientRequestIdentity
  reference : ClientSubmissionReferenceRecord
  intent : ClientSubmittedIntent
  attempt_id : String
  principal : String
  connection : String
  account : @authorization.AdmittedAccountConfiguration
  reviewer : @checkpoint.ReviewerAuthority
}

///|
pub fn ClientPreparationContext::decision(
  self : Self,
) -> @authorization.DecisionRequest? {
  let scope = client_request_authority_scope_cid(self.request)
  guard client_preparing_attempt_point(self.reference) is Some(point) &&
    point.key == client_request_scope_cid(self.request) &&
    valid_client_preparing_attempt_id(self.attempt_id) &&
    valid_client_preparing_attempt_id(self.namespace_id) &&
    !self.reviewer.key_id.is_empty() &&
    @authorization.evaluate_account(self.account, {
      principal: self.principal,
      connection: self.connection,
      resource: "source-free-values",
      operation: "write",
    })
    is Delegate(matched) else {
    return None
  }
  @authorization.prepare_decision_request(
    matched,
    configuration_cid=self.account.configuration_cid(),
    boundary=Preparation,
    subject_cid=client_request_intent_cid(self.request),
    context_cid=scope,
    answering_authorities=[self.reviewer.reviewer_id],
    required_claims=["invocation_scope_approved"],
  ).to_option()
}

///|
/// The scope is stable for the original caller and authority. A missing
/// locator for an already held Submission is lost custody, never a new gate.
pub fn client_preparation_checkpoint_id(
  reference : ClientSubmissionReferenceRecord,
) -> String? {
  client_request_preparation_id(
    client_submission_epoch_token_authority_scope_cid(
      client_submission_reference_record_epoch(reference),
    ),
    client_submission_reference_record_request_id(reference),
  )
}

///|
pub struct ClientPreparationMaterial {
  priv request : ClientRequestIdentity
  priv namespace_id : String
  priv reviewer : @checkpoint.ReviewerAuthority
  binding : @checkpoint.ResumeBinding
  artifact : @checkpoint.SealedCheckpoint
  review : @publication.RunEvidenceValue
  continuation : Bytes
  prepared : @publication.RunEvidenceValue
  retention_cid : String
  result_policy_cid : String
  authoring_cid : String
}

///|
pub fn ClientPreparationContext::prepare(
  self : Self,
  compiled : ClientCompiledRun,
  retention : @publication.PublicationContract,
  authoring : @publication.RunEvidenceValue,
  issued_at : String,
  maximum : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> ClientPreparationMaterial? {
  let identity = prepared_client_identity(compiled.owner)
  guard identity.program_definition_cid ==
    client_request_program_cid(self.request) &&
    identity.parameter_values_cid == client_request_parameters_cid(self.request) &&
    compiled.compilation is (Values(_) | Tasks(_)) &&
    !client_compiled_run_has_infers(compiled) &&
    !prepared_client_has_checked_sources(compiled.owner) &&
    compiled.source_free_result_policy is Some(policy) &&
    @publication.run_evidence_value_name(authoring) == "authoring_context" &&
    @publication.result_retention_interval_state(retention, issued_at)
    is Ok("available") else {
    return None
  }
  self.bind_preparation(
    compiled.prepared,
    @publication.publication_contract_identity(retention),
    @publication.captured_effect_dependency_body_cid(policy),
    @publication.run_evidence_value_identity(authoring),
    issued_at,
    maximum,
    fund,
  )
}

///|
/// Build the same private capture on first admission and reopening. The
/// evidence includes the exact prepared bytes as well as the original
/// submitted input. Only its digest and the sealed review enter the gate.
fn ClientPreparationContext::bind_preparation(
  self : Self,
  prepared : @publication.RunEvidenceValue,
  retention_cid : String,
  result_policy_cid : String,
  authoring_cid : String,
  issued_at : String,
  maximum : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> ClientPreparationMaterial? {
  let limits = client_checkpoint_journal_limits()
  let request = self.request
  guard self.decision() is Some(decision) &&
    valid_client_request_cid(retention_cid) &&
    valid_client_request_cid(result_policy_cid) &&
    valid_client_request_cid(authoring_cid) &&
    client_preparation_checkpoint_id(self.reference) is Some(id) &&
    client_local_run_definition_until(issued_at) is Some(until) else {
    return None
  }
  let subject = decision.subject()
  guard @publication.project_preparation_review(
      prepared,
      authoring_cid,
      subject.context_cid,
      subject.configuration_cid,
      until,
      client_request_caller_id(request),
      self.attempt_id,
      client_request_program_cid(request),
      client_request_parameters_cid(request),
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      fund,
    )
    is Ok(review) else {
    return None
  }
  let fields = [
    "actql-local-preparation-continuation/0.1",
    @publication.run_evidence_value_json(prepared),
    retention_cid,
    result_policy_cid,
    authoring_cid,
    self.namespace_id,
    self.attempt_id,
    issued_at,
    client_submission_reference_record_wire(self.reference),
    client_submitted_intent_wire(self.intent),
    subject.account_id,
    subject.configuration_cid,
    subject.entry_id,
    subject.tuple.principal,
    subject.tuple.connection,
    subject.tuple.resource,
    subject.tuple.operation,
    subject.subject_cid,
    subject.context_cid,
    self.reviewer.reviewer_id,
    self.reviewer.key_id,
  ]
  let emit = (writer : @encode.Writer) => {
    @encode.begin_array(writer)
    for field in fields {
      @encode.string_value(writer, field)
    }
    @encode.end_array(writer)
  }
  let continuation = try {
    let measure = @encode.measuring_writer(maximum, limits.max_nodes, 2)
    emit(measure)
    let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
    if !fund(bytes, nodes, depth) {
      return None
    }
    let writer = @encode.writer(bytes, nodes, depth)
    emit(writer)
    @utf8.encode(@encode.finish(writer))
  } catch {
    _ => return None
  }
  guard @checkpoint.seal_checkpoint(
      {
        checkpoint_id: id,
        subject: @checkpoint.PrepareAttempt(prepare_attempt_id=self.attempt_id),
        continuation_state_cid: "sha256:" + @sha.hex(continuation),
        phase: @checkpoint.Preflight,
        kind: @checkpoint.RunScope,
        required_artifact_cid: @publication.run_evidence_value_identity(
          prepared,
        ),
        review_projection_cid: @publication.run_evidence_value_identity(review),
        requirements: [@checkpoint.InvocationScopeApproved],
        reason_code: "run_scope_required",
        human_summary: "Start the prepared request " +
        client_request_caller_id(request),
        created_at: issued_at,
        expires_at: until,
      },
      limits,
    )
    is Ok(artifact) else {
    return None
  }
  Some({
    request,
    namespace_id: self.namespace_id,
    reviewer: self.reviewer,
    binding: {
      authorization_context_cid: subject.context_cid,
      environment_binding_cid: subject.configuration_cid,
    },
    artifact,
    review,
    continuation,
    prepared,
    retention_cid,
    result_policy_cid,
    authoring_cid,
  })
}

///|
/// The Store returns the two authenticated holdings. Reissue the review
/// from the admitted PreparedInvocation and compare both originals byte for
/// byte before lending a subject to any of the signing roles.
pub fn ClientPreparationContext::reopen(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  continuation : Bytes,
  review_body : Bytes,
  maximum : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> ClientPreparationMaterial? {
  let limits = client_checkpoint_journal_limits()
  guard continuation.length() <= maximum &&
    review_body.length() <= maximum &&
    artifact.checkpoint.kind == @checkpoint.RunScope &&
    artifact.checkpoint.prepare_attempt_id() == Some(self.attempt_id) &&
    artifact.checkpoint.continuation_state_cid ==
    "sha256:" + @sha.hex(continuation) &&
    fund(continuation.length(), 32, 2) &&
    @source.parse_json_bytes_preserving(continuation, {
      max_input_bytes: maximum,
      max_nodes: 32,
      max_depth: 2,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 32,
      max_depth: 2,
      max_string_bytes: maximum,
      max_total_string_bytes: maximum,
    })
    is Ok(cursor) &&
    @decode.elements(cursor) is Ok([_, wire, retained, policy, authored, ..]) &&
    @decode.text(wire) is Ok(wire) &&
    @decode.text(retained) is Ok(retained) &&
    @decode.text(policy) is Ok(policy) &&
    @decode.text(authored) is Ok(authored) &&
    @scalar.admit_utf8_length(wire, limits.max_wire_bytes) is Ok(extent) &&
    fund(extent, extent.min(limits.max_nodes), limits.max_depth) &&
    @publication.admit_run_evidence_value(
      "prepared_invocation",
      wire,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(prepared) &&
    self.bind_preparation(
      prepared,
      retained,
      policy,
      authored,
      artifact.checkpoint.created_at,
      maximum,
      fund,
    )
    is Some(original) &&
    original.artifact == artifact &&
    original.continuation == continuation &&
    client_checkpoint_review_body(artifact, original.review, maximum, bytes => {
      fund(bytes, 1, 1)
    })
    is Ok(envelope) &&
    client_checkpoint_review_parts(envelope) is Some((id, wire)) &&
    id == artifact.checkpoint.checkpoint_id &&
    wire == review_body[:] else {
    return None
  }
  Some(original)
}

///|
pub fn ClientPreparationMaterial::signing_subject(
  self : Self,
) -> @credential.LocalSigningCredentialSubject {
  @credential.RunScopeSigningSubject(
    prepare_attempt_id=self.artifact.checkpoint.prepare_attempt_id().unwrap(),
    prepared_invocation_cid=@publication.run_evidence_value_identity(
      self.prepared,
    ),
  )
}

///|
/// Recompilation may use only the retention, output policy and prepared
/// invocation bound into the original private continuation.
pub fn ClientPreparationMaterial::matches_compilation(
  self : Self,
  compiled : ClientCompiledRun,
  retention : @publication.PublicationContract,
  issued_at : String,
) -> Bool {
  self.artifact.checkpoint.created_at == issued_at &&
  @publication.publication_contract_identity(retention) == self.retention_cid &&
  compiled.compilation is (Values(_) | Tasks(_)) &&
  !client_compiled_run_has_infers(compiled) &&
  !prepared_client_has_checked_sources(compiled.owner) &&
  compiled.source_free_result_policy is Some(policy) &&
  @publication.captured_effect_dependency_body_cid(policy) ==
  self.result_policy_cid &&
  @publication.run_evidence_value_json(compiled.prepared) ==
  @publication.run_evidence_value_json(self.prepared)
}
