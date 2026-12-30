///|
#derive(Eq, Debug)
pub(all) enum ClientEffectReadIssue {
  InvalidMaterial
  CapacityExceeded
  AuthorizationDenied
  Expired
}

///|
/// Physical facts supplied by each selected installation, in checked member
/// order. The binding includes the Site and publication generation. Empty
/// resources means the member does not perform a physical read.
pub(all) struct ClientEffectTargetReadMember {
  connection : String
  binding_cid : String
  resources : Array[String]
}

///|
priv struct ClientEffectReadGroup {
  tuple : @authorization.AccessTuple
  bindings : Array[Json]
}

///|
/// Inventory identity covers the entire original submission, including members
/// using the same read tuple. No item grants permission to observe the target.
struct ClientEffectReadInventory {
  owner : ClientEffectReadOwner
  targets : Array[ClientEffectReadGroup]
}

///|
priv enum ClientEffectReadSubject {
  TargetReadSubject(String)
  SourceReadSubject(String, ClientEffectSourceReadContinuation?)
}

///|
priv struct ClientEffectReadOwner {
  subject : ClientEffectReadSubject
  request : ClientRequestIdentity
  allowed : ClientEffectAllowedRun
  definition : @publication.PublicationContract
  run_id : String
  definition_cid : String
  unit_id : String
  prepared_invocation_cid : String
  unit_definition_cid : String
  continuation : String
  continuation_cid : String
}

///|
/// Both the delegated question and its eventual recovery use this exact scope.
pub struct ClientEffectReadReview {
  checkpoint_id : String
  tuple : @authorization.AccessTuple
  scope_cid : String
  configuration_cid : String
  context_cid : String
  wire : String
  review_cid : String
  priv owner : ClientEffectReadOwner
}

///|
fn client_effect_read_value(value : Json) -> @canonical.CanonicalValue? {
  let limits = client_checkpoint_journal_limits()
  Some(
    @canonical.from_json(
      value,
      limits.max_nodes,
      limits.max_depth,
      limits.max_wire_bytes,
      data_keys=true,
    ),
  ) catch {
    _ => None
  }
}

///|
fn client_effect_read_cid(value : Json) -> String? {
  let limits = client_checkpoint_journal_limits()
  guard client_effect_read_value(value) is Some(body) else { return None }
  Some(
    @canonical.cid_value(
      body,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ),
  ) catch {
    _ => None
  }
}

///|
pub fn prepare_client_effect_read_inventory(
  request : ClientRequestIdentity,
  submission_cid : String,
  principal : String,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  members : Array[ClientEffectTargetReadMember],
) -> Result[ClientEffectReadInventory, ClientEffectReadIssue] {
  let prepared = allowed.compilation.owner
  let headers = @checked.effect_program_static_headers(prepared.candidate)
  guard !principal.is_empty() &&
    valid_client_request_cid(submission_cid) &&
    prepared_client_effect_request_scope(prepared, request) is Ok(_) &&
    bind_client_effect_compiled_run(prepared, allowed, definition) is Ok(_) &&
    @publication.run_definition_run_id(definition) is Ok(run_id) &&
    members.length() == @syntax.effect_header_count(headers) else {
    return Err(InvalidMaterial)
  }
  let limits = client_checkpoint_journal_limits()
  let targets : Array[ClientEffectReadGroup] = []
  let indices : Map[String, Map[String, Int32]] = Map([])
  let bindings = []
  let mut remaining = limits.max_nodes
  for index, item in members {
    guard !item.connection.is_empty() &&
      valid_client_request_cid(item.binding_cid) &&
      @syntax.effect_header_at(headers, index) is Some(header) &&
      client_effect_member_descriptor(
        prepared,
        @syntax.effect_header_stage(header),
        @syntax.effect_header_id(header),
        client_standard_effect_computation_limits().effects.max_work,
      )
      is Ok(descriptor) &&
      descriptor.0 == index else {
      return Err(InvalidMaterial)
    }
    guard item.resources.length() < remaining else {
      return Err(CapacityExceeded)
    }
    remaining -= item.resources.length() + 1
    let resources = indices.get_or_init(item.connection, () => Map([]))
    let physical : Json = {
      "member": Json(index),
      "stage": Json(@syntax.effect_header_stage(header)),
      "effect": Json(descriptor.1),
      "operation": Json(descriptor.2),
      "target": Json(descriptor.3),
      "mapping_ref": Json(descriptor.4),
      "mapping_cid": Json(descriptor.5),
      "binding_cid": Json(item.binding_cid),
    }
    bindings.push(
      Json::object({
        "binding": physical,
        "connection": Json(item.connection),
        "resources": Json::array(item.resources.map(name => Json(name))),
      }),
    )
    let seen : Map[String, Bool] = Map([])
    for resource in item.resources {
      guard !resource.is_empty() else { return Err(InvalidMaterial) }
      if seen.contains(resource) {
        continue
      }
      seen[resource] = true
      let position = resources.get_or_init(resource, () => {
        let position = targets.length()
        targets.push({
          tuple: {
            principal,
            connection: item.connection,
            resource,
            operation: "read",
          },
          bindings: [],
        })
        position
      })
      targets[position].bindings.push(physical)
    }
  }
  let definition_cid = @publication.publication_contract_identity(definition)
  let unit_id = client_effect_compilation_unit_id(allowed.compilation)
  let prepared_invocation_cid = @publication.run_evidence_value_identity(
    allowed.prepared,
  )
  guard client_effect_allowed_unit_definition_cid(allowed, unit_id)
    is Ok(unit_definition_cid) else {
    return Err(InvalidMaterial)
  }
  let submission = effect_read_submission(request, submission_cid, principal)
  let target_bindings = Json::array(bindings)
  guard client_effect_read_cid(target_bindings) is Some(bindings_cid) &&
    client_effect_read_cid({
      "submission": submission,
      "run_definition_cid": Json(definition_cid),
      "prepared_invocation_cid": Json(prepared_invocation_cid),
      "unit_definition_cid": Json(unit_definition_cid),
      "unit_id": Json(unit_id),
      "bindings_cid": Json(bindings_cid),
    })
    is Some(inventory_cid) &&
    client_effect_read_value({
      "version": Json("actql-effect-target-read-binding/0.1"),
      "inventory_cid": Json(inventory_cid),
      "submission": submission,
      "targets": target_bindings,
      "run_definition_cid": Json(definition_cid),
      "prepared_invocation_cid": Json(prepared_invocation_cid),
      "unit_definition_cid": Json(unit_definition_cid),
      "unit_id": Json(unit_id),
    })
    is Some(original) else {
    return Err(CapacityExceeded)
  }
  let continuation = @canonical.stringify_value(
    original,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return Err(CapacityExceeded)
  }
  guard @sha.text_hex(continuation) is Ok(digest) else {
    return Err(InvalidMaterial)
  }
  Ok({
    owner: {
      subject: TargetReadSubject(inventory_cid),
      request,
      allowed,
      definition,
      run_id,
      definition_cid,
      unit_id,
      prepared_invocation_cid,
      unit_definition_cid,
      continuation,
      continuation_cid: "sha256:" + digest,
    },
    targets,
  })
}

///|
fn effect_read_submission(
  request : ClientRequestIdentity,
  submission_cid : String,
  principal : String,
) -> Json {
  {
    "requestId": Json(client_request_caller_id(request)),
    "request_scope_cid": Json(client_request_scope_cid(request)),
    "request_cid": Json(client_request_intent_cid(request)),
    "submission_cid": Json(submission_cid),
    "principal_id": Json(principal),
  }
}

///|
pub fn ClientEffectReadInventory::length(self : Self) -> Int32 {
  self.targets.length()
}

///|
pub fn ClientEffectReadInventory::review(
  self : Self,
  index : Int32,
  configuration : @authorization.AdmittedAccountConfiguration,
) -> Result[ClientEffectReadReview, ClientEffectReadIssue] {
  guard self.targets.get(index) is Some({ tuple, bindings, }) else {
    return Err(InvalidMaterial)
  }
  let context_cid = client_request_authority_scope_cid(self.owner.request)
  let configuration_cid = configuration.configuration_cid()
  let owner = self.owner
  guard owner.subject is TargetReadSubject(inventory_cid) else {
    return Err(InvalidMaterial)
  }
  let scope : Json = {
    "version": Json("actql-effect-target-read-scope/0.1"),
    "run_definition_cid": Json(owner.definition_cid),
    "unit_id": Json(owner.unit_id),
    "authority_scope_cid": Json(context_cid),
    "principal_id": Json(tuple.principal),
    "inventory_cid": Json(inventory_cid),
    "target": {
      "index": Json(index),
      "readTuple": {
        "connection": Json(tuple.connection),
        "resource": Json(tuple.resource),
        "operation": Json(tuple.operation),
      },
      "physicalBindings": Json::array(bindings),
    },
  }
  let checkpoint_id = @checkpoint.effect_target_read_checkpoint_id(
    owner.run_id,
    index,
  )
  prepare_effect_read_review(
    owner,
    tuple,
    scope,
    configuration_cid,
    context_cid,
    _ => Some(checkpoint_id),
  )
}

///|
fn prepare_effect_read_review(
  owner : ClientEffectReadOwner,
  tuple : @authorization.AccessTuple,
  scope : Json,
  configuration_cid : String,
  context_cid : String,
  checkpoint_id : (String) -> String?,
) -> Result[ClientEffectReadReview, ClientEffectReadIssue] {
  guard client_effect_read_cid(scope) is Some(scope_cid) &&
    checkpoint_id(scope_cid) is Some(id) &&
    client_effect_read_value({
      "scope": scope,
      "configuration_cid": Json(configuration_cid),
      "context_cid": Json(context_cid),
    })
    is Some(review) else {
    return Err(CapacityExceeded)
  }
  let limits = client_checkpoint_journal_limits()
  let wire = @canonical.stringify_value(
    review,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return Err(CapacityExceeded)
  }
  guard @sha.text_hex(wire) is Ok(digest) else { return Err(InvalidMaterial) }
  Ok({
    owner,
    checkpoint_id: id,
    tuple,
    scope_cid,
    configuration_cid,
    context_cid,
    wire,
    review_cid: "sha256:" + digest,
  })
}

///|
pub fn ClientEffectReadReview::decision(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  reviewer : String,
) -> Result[@authorization.DecisionRequest, ClientEffectReadIssue] {
  guard self.configuration_cid == account.configuration_cid() &&
    @authorization.evaluate_account(account, self.tuple) is Delegate(matched) else {
    return Err(AuthorizationDenied)
  }
  @authorization.prepare_decision_request(
    matched,
    configuration_cid=self.configuration_cid,
    boundary=Acquisition,
    subject_cid=self.scope_cid,
    context_cid=self.context_cid,
    answering_authorities=[reviewer],
    required_claims=["invocation_scope_approved"],
  ).map_err(_ => AuthorizationDenied)
}

///|
fn ClientEffectReadReview::gate(
  self : Self,
  reviewer : @checkpoint.ReviewerAuthority,
) -> ClientEffectCheckpointAuthorization {
  {
    authorities: [reviewer],
    decision_subject_cid: self.scope_cid,
    requested_claims: [@checkpoint.InvocationScopeApproved],
    configuration_cid: Some(self.configuration_cid),
  }
}

///|
pub struct ClientEffectReadWaiting {
  review : ClientEffectReadReview
  artifact : @checkpoint.SealedCheckpoint
  gate : ClientEffectCheckpointAuthorization
}

///|
pub(all) enum ClientEffectWaitingReview {
  Preview(@publication.RunEvidenceValue)
  ReadAccess(ClientEffectReadWaiting)
}

///|
pub fn ClientEffectReadReview::seal(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  reviewer : @checkpoint.ReviewerAuthority,
  created_at : String,
  expires_at : String,
) -> Result[ClientEffectReadWaiting, ClientEffectReadIssue] {
  guard !reviewer.key_id.is_empty() &&
    self.decision(account, reviewer.reviewer_id) is Ok(_) else {
    return Err(AuthorizationDenied)
  }
  let owner = self.owner
  let artifact = match
    @checkpoint.seal_checkpoint(
      {
        checkpoint_id: self.checkpoint_id,
        continuation_state_cid: owner.continuation_cid,
        subject: @checkpoint.RunUnit(
          run_id=owner.run_id,
          unit_id=owner.unit_id,
          run_definition_cid=owner.definition_cid,
        ),
        phase: @checkpoint.Preflight,
        kind: @checkpoint.ReadAccess,
        required_artifact_cid: self.scope_cid,
        review_projection_cid: self.review_cid,
        requirements: [@checkpoint.InvocationScopeApproved],
        reason_code: "read_access_required",
        human_summary: "Read " +
        (match owner.subject {
          TargetReadSubject(_) => "Effect target " + self.tuple.resource
          SourceReadSubject(source_ref, _) => source_ref
        }) +
        " for Run " +
        owner.run_id,
        created_at,
        expires_at,
      },
      client_checkpoint_journal_limits(),
    ) {
    Ok(value) => value
    Err(_) => return Err(InvalidMaterial)
  }
  guard validate_client_effect_checkpoint_lifetime(
      owner.allowed,
      owner.definition,
      artifact,
    )
    is Ok(_) else {
    return Err(Expired)
  }
  Ok({ review: self, artifact, gate: self.gate(reviewer), })
}

///|
/// Verify a pending or archived answer against the restored checked owner.
/// The caller authenticates the physical row and its private continuation.
pub fn ClientEffectReadReview::matches_checkpoint(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  gate : ClientEffectCheckpointAuthorization,
  reviewer : @checkpoint.ReviewerAuthority,
) -> Bool {
  let owner = self.owner
  let request = artifact.checkpoint
  request.kind == @checkpoint.ReadAccess &&
  request.phase == @checkpoint.Preflight &&
  request.checkpoint_id == self.checkpoint_id &&
  request.continuation_state_cid == owner.continuation_cid &&
  request.required_artifact_cid == self.scope_cid &&
  request.review_projection_cid == self.review_cid &&
  request.requirements == [@checkpoint.InvocationScopeApproved] &&
  gate == self.gate(reviewer) &&
  request.subject ==
  @checkpoint.RunUnit(
    run_id=owner.run_id,
    unit_id=owner.unit_id,
    run_definition_cid=owner.definition_cid,
  ) &&
  (match owner.subject {
    TargetReadSubject(_) =>
      validate_client_effect_checkpoint_subject(
        owner.allowed,
        owner.definition,
        artifact,
      )
      is Ok(_)
    SourceReadSubject(_, _) => client_effect_source_read_checkpoint(artifact)
  }) &&
  validate_client_effect_checkpoint_lifetime(
    owner.allowed,
    owner.definition,
    artifact,
  )
  is Ok(_)
}

///|
/// This read can be used only at an acquisition boundary. The live claim,
/// installation and physical transport remain with the original Host.
struct ClientEffectReadPermit {
  review : ClientEffectReadReview
  authorization : @authorization.DispatchAuthorization
  approval : @checkpoint.ResumedApproval?
}

///|
pub fn ClientEffectReadReview::authorize(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  reviewer : String,
  answer : @authorization.RuntimeAction,
) -> Result[ClientEffectReadPermit, ClientEffectReadIssue] {
  guard self.owner.subject is TargetReadSubject(_) else {
    return Err(AuthorizationDenied)
  }
  self.bind_answer(account, reviewer, answer)
}

///|
fn ClientEffectReadReview::bind_answer(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  reviewer : String,
  answer : @authorization.RuntimeAction,
) -> Result[ClientEffectReadPermit, ClientEffectReadIssue] {
  guard self.configuration_cid == account.configuration_cid() &&
    @authorization.evaluate_account(account, self.tuple) is Delegate(_) &&
    answer
    is AuthorizedForDispatch(
      HostPermit(_, authority, ["invocation_scope_approved"]),
    ) &&
    reviewer == authority else {
    return Err(AuthorizationDenied)
  }
  @authorization.bind_dispatch_authorization(
    account,
    self.tuple,
    Acquisition,
    self.scope_cid,
    self.context_cid,
    delegated_action=Some(answer),
  )
  .map(authorization => { review: self, authorization, approval: None, })
  .map_err(_ => AuthorizationDenied)
}

///|
/// Derive dispatch from an already authenticated journal decision. A read
/// answer must still name the same PreparedInvocation and the current key.
fn ClientEffectReadReview::check_committed_action(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  reviewer : @checkpoint.ReviewerAuthority,
  original : ClientCheckpointJournalRecord,
  at : String,
) -> Result[
  (@checkpoint.ResumedApproval, @authorization.RuntimeAction),
  ClientEffectReadIssue,
] {
  let limits = client_checkpoint_journal_limits()
  guard original.state.status == @publication.Resuming &&
    original.resume_intent
    is Some(
      { state: @checkpoint.ResumePending | @checkpoint.ResumeClaimed, .. },
    ) &&
    !original.settlement_only &&
    original.effect_ledger.is_empty() &&
    original.unknown_effects.is_empty() &&
    original.effect_authorization is Some(gate) &&
    self.matches_checkpoint(original.artifact, gate, reviewer) &&
    original.binding == self.resume_binding() &&
    original.verified_wire is Some(wire) &&
    @checkpoint.stored_checkpoint_decision_reviewer(wire, limits) ==
    Ok(reviewer) &&
    @checkpoint.inspect_stored_checkpoint_decision(wire, limits) is Ok(verified) &&
    verified.decision == @checkpoint.Approved &&
    verified.checkpoint_cid == original.artifact.checkpoint_cid &&
    original.resolution_cid == Some(verified.resolution_cid) &&
    verified.approval is Some(approval) &&
    approval.prepared_invocation_cid == Some(self.scope_cid) &&
    approval.reviewer_id == reviewer.reviewer_id &&
    self.decision(account, reviewer.reviewer_id) is Ok(request) &&
    @authorization.admit_host_answer(
      request,
      Permit(
        { subject: request.subject(), authority: reviewer.reviewer_id, },
        approval.claims,
      ),
    )
    is Ok(answer) else {
    return Err(AuthorizationDenied)
  }
  guard @checkpoint.resumed_approval_current(approval, at) else {
    return Err(Expired)
  }
  Ok((approval, answer))
}

///|
/// A repeated request can observe its committed decision without obtaining an
/// acquisition permit. Both paths authenticate the same retained approval.
pub fn ClientEffectReadReview::check_committed_answer(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  reviewer : @checkpoint.ReviewerAuthority,
  original : ClientCheckpointJournalRecord,
  at : String,
) -> Result[Unit, ClientEffectReadIssue] {
  self.check_committed_action(account, reviewer, original, at).map(_ => ())
}

///|
pub fn ClientEffectReadReview::restore_permit(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  reviewer : @checkpoint.ReviewerAuthority,
  original : ClientCheckpointJournalRecord,
  at : String,
) -> Result[ClientEffectReadPermit, ClientEffectReadIssue] {
  guard !(self.owner.subject is SourceReadSubject(_, None)) else {
    return Err(InvalidMaterial)
  }
  self
  .check_committed_action(account, reviewer, original, at)
  .bind(pair => {
    self
    .bind_answer(account, reviewer.reviewer_id, pair.1)
    .map(value => { ..value, approval: Some(pair.0), })
  })
}

///|
pub fn ClientEffectReadPermit::current(
  self : Self,
  inventory : ClientEffectReadInventory,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  at : String,
) -> Bool {
  let review = self.review
  guard review.owner.subject is TargetReadSubject(cid) &&
    inventory.owner.subject is TargetReadSubject(expected) &&
    cid == expected else {
    return false
  }
  self.current_for_bound_read(account, tuple, at)
}

///|
fn ClientEffectReadPermit::current_for_bound_read(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  at : String,
) -> Bool {
  let review = self.review
  let owner = review.owner
  client_effect_run_start_current(owner.allowed, owner.definition, at) &&
  self.approval.map_or(true, approval => {
    @checkpoint.resumed_approval_current(approval, at)
  }) &&
  @authorization.dispatch_authorization_matches(
    self.authorization,
    account,
    tuple,
    Acquisition,
    review.scope_cid,
    review.context_cid,
  )
}

///|
/// The private continuation references the exact Submission and checked
/// Effect materials already retained in the original admission transaction.
pub fn ClientEffectReadReview::continuation(self : Self) -> String {
  self.owner.continuation
}

///|
pub fn ClientEffectReadReview::resume_binding(
  self : Self,
) -> @checkpoint.ResumeBinding {
  {
    authorization_context_cid: self.context_cid,
    environment_binding_cid: prepared_client_effect_computation_environment_cid(
      self.owner.allowed.compilation.owner,
    ),
  }
}

///|
/// Authenticate the read subject only from the same restored owner, paired
/// holdings and journal Checkpoint. Key selection and use remain separate.
pub fn ClientEffectReadReview::signing_subject(
  self : Self,
  original : ClientCheckpointJournalRecord,
  reviewer : @checkpoint.ReviewerAuthority,
  continuation : String,
  review : String,
) -> Result[@credential.LocalSigningCredentialSubject, ClientEffectReadIssue] {
  guard original.effect_authorization is Some(gate) &&
    self.matches_checkpoint(original.artifact, gate, reviewer) &&
    original.binding == self.resume_binding() &&
    continuation == self.owner.continuation &&
    review == self.wire else {
    return Err(InvalidMaterial)
  }
  Ok(
    @credential.ReadAccessSigningSubject(
      prepared_invocation_cid=self.owner.prepared_invocation_cid,
      read_scope_cid=self.scope_cid,
      unit_definition_cid=self.owner.unit_definition_cid,
    ),
  )
}

///|
pub fn ClientEffectReadInventory::select(
  self : Self,
  checkpoint_id : String,
  configuration : @authorization.AdmittedAccountConfiguration,
) -> Result[ClientEffectReadReview, ClientEffectReadIssue] {
  guard client_effect_target_index(self.owner.run_id, checkpoint_id)
    is Some(index) else {
    return Err(InvalidMaterial)
  }
  self.review(index, configuration)
}

///|
fn client_effect_target_index(run_id : String, id : String) -> Int32? {
  let prefix = run_id + "-target-"
  guard id.has_prefix(prefix) else { return None }
  let index = @string.parse_int(id[prefix.length():].to_owned()) catch {
    _ => return None
  }
  guard index >= 0 &&
    @checkpoint.effect_target_read_checkpoint_id(run_id, index) == id else {
    return None
  }
  Some(index)
}

///|
/// Select the original Effect or preflight-read checkpoint of an Effect Run.
/// Preparation has a different subject and cannot enter the Run journal.
pub fn client_effect_run_checkpoint(
  artifact : @checkpoint.SealedCheckpoint,
) -> Bool {
  let request = artifact.checkpoint
  guard request.subject is @checkpoint.RunUnit(run_id~, ..) else {
    return false
  }
  match request.kind {
    @checkpoint.EffectSet => true
    @checkpoint.ReadAccess =>
      request.phase == @checkpoint.Preflight &&
      request.requirements == [@checkpoint.InvocationScopeApproved] &&
      (
        client_effect_target_index(run_id, request.checkpoint_id) is Some(_) ||
        client_effect_source_read_checkpoint(artifact)
      )
    _ => false
  }
}

///|
pub fn ClientEffectReadWaiting::matches_run(
  self : Self,
  request : ClientRequestIdentity,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  artifact : @checkpoint.SealedCheckpoint,
  binding : @checkpoint.ResumeBinding,
) -> Bool {
  let owner = self.review.owner
  guard self.gate.authorities is [reviewer] &&
    self.review.matches_checkpoint(artifact, self.gate, reviewer) else {
    return false
  }
  self.artifact == artifact &&
  self.review.resume_binding() == binding &&
  owner.request == request &&
  owner.definition_cid == @publication.publication_contract_identity(definition) &&
  owner.prepared_invocation_cid ==
  @publication.run_evidence_value_identity(allowed.prepared) &&
  bind_client_effect_compiled_run(
    allowed.compilation.owner,
    allowed,
    definition,
  )
  is Ok(_) &&
  client_effect_compilation_unit_id(allowed.compilation) ==
  client_effect_compilation_unit_id(owner.allowed.compilation)
}

///|
/// Only disclose the original framed scope after authenticating its exact
/// wire, ordered target, authority and decision subject. This is not a grant.
fn ClientCheckpointJournalRecord::target_review_matches(
  self : Self,
  request : ClientRequestIdentity,
  wire : String,
  limits : @checkpoint.WireLimits,
) -> Bool {
  let artifact = self.artifact
  let checkpoint = artifact.checkpoint
  let context = client_request_authority_scope_cid(request)
  let { max_wire_bytes: bytes, max_nodes: nodes, max_depth: depth, } = limits
  guard client_effect_run_checkpoint(artifact) &&
    checkpoint.kind == @checkpoint.ReadAccess &&
    checkpoint.subject
    is @checkpoint.RunUnit(run_id~, unit_id~, run_definition_cid~) &&
    client_effect_target_index(run_id, checkpoint.checkpoint_id) is Some(index) &&
    self.binding.authorization_context_cid == context &&
    self.effect_authorization is Some(gate) &&
    gate.configuration_cid is Some(configuration) &&
    gate.decision_subject_cid == checkpoint.required_artifact_cid &&
    gate.requested_claims == checkpoint.requirements &&
    @scalar.admit_utf8_length(wire, bytes) is Ok(_) &&
    @sha.text_hex(wire) is Ok(digest) &&
    checkpoint.review_projection_cid == "sha256:" + digest &&
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: bytes,
      max_nodes: nodes,
      max_depth: depth,
    })
    is Ok(parsed) else {
    return false
  }
  try {
    let review = @canonical.from_source(
      parsed,
      nodes,
      depth,
      bytes,
      data_keys=true,
    )
    guard @canonical.object_field_count(review) == Some(3) &&
      @canonical.object_field(review, "configuration_cid")
      is Some(String(config)) &&
      config == configuration &&
      @canonical.object_field(review, "context_cid") is Some(String(selected)) &&
      selected == context &&
      @canonical.object_field(review, "scope") is Some(scope) &&
      @canonical.object_field_count(scope) == Some(7) &&
      @canonical.object_field(scope, "version")
      is Some(String("actql-effect-target-read-scope/0.1")) &&
      @canonical.object_field(scope, "run_definition_cid")
      is Some(String(definition)) &&
      definition == run_definition_cid &&
      @canonical.object_field(scope, "unit_id") is Some(String(unit)) &&
      unit == unit_id &&
      @canonical.object_field(scope, "authority_scope_cid")
      is Some(String(scope_cid)) &&
      scope_cid == context &&
      @canonical.object_field(scope, "target") is Some(target) &&
      @canonical.object_field(target, "index") is Some(Number(ordinal)) &&
      ordinal == index.to_double() &&
      @canonical.cid_value(scope, bytes, nodes, depth) ==
      checkpoint.required_artifact_cid else {
      return false
    }
    true
  } catch {
    _ => false
  }
}

///|
/// Check all retained permits before entering the first physical acquisition.
pub fn ClientEffectReadPermit::current_for_original(
  self : Self,
  inventory : ClientEffectReadInventory,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Bool {
  self.current(inventory, account, self.review.tuple, at)
}

///|
/// Captures of prior Source occurrences authenticated by this exact Review.
pub fn ClientEffectReadReview::source_prefix(
  self : Self,
) -> ClientEffectSourceReadContinuation? {
  match self.owner.subject {
    SourceReadSubject(_, original) => original
    TargetReadSubject(_) => None
  }
}
