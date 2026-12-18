///|
/// Connector admission supplies a checked destination and a bounded projection.
/// The Host owns Target permission, original claim, issuer and durable use.
priv struct NativeOperatorEffectHttpTarget {
  authority : String
  registration : String
  revision : String
  resource : String
  origin : String
  invocation_cid : String
  request_cid : String
  project : () -> Result[
    NativeOperatorEffectHttpRequest,
    NativeClientRunJournalIssue,
  ]
}

///|
priv struct NativeOperatorEffectHttpRequest {
  operation : String
  verb : String
  path : String
  body : String
}

///|
type NativeOperatorEffectHttpBinding = (
  NativeLocalOperatorHttpEffectOriginal,
  @publication.EffectPreviewIdentity,
  (Int64, Int64) -> Bool,
) -> Result[NativeOperatorEffectHttpTarget, NativeClientRunJournalIssue]

///|
/// Reserve the authorized grant in the same Write as this original dispatch.
fn NativeLocalEffectResumeOriginal::retain_operator_effect_http_grant_in_original_write(
  self : Self,
  selected : NativeLocalOperatorHttpEffectOriginal,
  member_index : Int32,
  row_index : Int32,
  bind_target : NativeOperatorEffectHttpBinding,
  installed_operation : @credential_resource.NativeCredentialOperation,
  operations : NativeClientJournalOperationAccess,
  dispatching : @effect.EffectLedgerEntry,
) -> Result[
  (@credential.LocalCredentialGrant, Bytes),
  NativeClientRunJournalIssue,
] {
  guard self.saved_effect_application_subject() is Some(read) &&
    self.same_saved_effect_application_record(read) &&
    self.action is Some(Claimed(claim)) &&
    self.record.checkpoint is Some(checkpoint) &&
    self.request == claim.request &&
    self.request == selected.run.request &&
    self.unit_definition_cid == dispatching.unit_definition_cid &&
    dispatching.state is @effect.Dispatching &&
    dispatching.attempt_sequence == 1L &&
    dispatching.logical_request_scope_cid ==
    @host.client_request_scope_cid(self.request) &&
    dispatching.effect_preview_cid ==
    checkpoint.artifact.checkpoint.required_artifact_cid &&
    !self.settlement_only &&
    self.authority_current(resume_write=true) &&
    selected.issuer is Some(issuer_name) else {
    return Err(AuthorizationDenied)
  }
  let capture = read.owner.capture
  let preview = read.original.preview
  guard read.original.ordered_row_key(member_index, row_index) is Some(key) &&
    dispatching.dispatch_key_cid == @effect.effect_dispatch_key_cid(key) else {
    return Err(ChangedIntent)
  }
  guard operations.reads.before_metadata_construction is Some(prepare) else {
    return Err(CapacityExceeded)
  }
  let fund = (retained, execution) => {
    let peak = Int64::max(retained, execution)
    let raw = if @resources.has_managed_allocator_placement() {
      peak
    } else {
      0L
    }
    prepare(retained, peak, raw) is Ok(_)
  }
  let target = match bind_target(selected, preview, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard target.request_cid == dispatching.canonical_request_cid &&
    target.invocation_cid == self.invocation_cid else {
    return Err(ChangedIntent)
  }
  let owner = self.host
  guard owner.read_credential_issuer_selection(
      issuer_name,
      self.principal,
      self.connection,
    )
    is Ok((file, issuer)) &&
    issuer.issuer_authority == target.authority else {
    return Err(AuthorizationDenied)
  }
  guard capture.configuration_in_original_read() is Ok(account) &&
    account.configuration_cid() == self.authentication.policy_cid &&
    @host.bind_client_saved_effect_target_authorization(
      account,
      {
        principal: self.principal,
        connection: target.registration,
        resource: target.resource,
        operation: "effect",
      },
      dispatching.effect_preview_cid,
      self.authentication.authority_context_cid,
      claim.approval,
      self.registration.reviewer_id,
      checkpoint.artifact.checkpoint.requirements,
    )
    is Ok(_) else {
    return Err(AuthorizationDenied)
  }
  let request = match (target.project)() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard installed_operation.resource_origin == target.origin &&
    installed_operation.operation == request.operation &&
    installed_operation.path == request.path &&
    (
      (installed_operation.verb is @http.Post && request.verb == "POST") ||
      (installed_operation.verb is @http.Patch && request.verb == "PATCH")
    ) else {
    return Err(AuthorizationDenied)
  }
  let body = request.body
  guard @scalar.utf8_length_within(body, 65536) is Some(bytes) &&
    bytes <= installed_operation.max_request_bytes &&
    fund(bytes.to_int64(), bytes.to_int64()) else {
    return Err(CapacityExceeded)
  }
  let body = @utf8.encode(body)
  guard @credential.local_credential_request_body_cid(body) is Ok(body_cid) &&
    capture.authority_scope_cid_in_original_read(
      self.principal,
      self.connection,
    )
    is Ok(scope) &&
    @values.timestamp_epoch_milliseconds(issuer.expires_at) is Some(expires_at) else {
    return Err(AuthorizationDenied)
  }
  guard @credential.prepare_local_credential_grant(
      target.authority,
      {
        account_configuration_cid: account.configuration_cid(),
        account_id: account.account_id(),
        attempt_id: dispatching.cid,
        authority_scope_cid: scope,
        connector_registration: target.registration,
        connector_revision: target.revision,
        fence_claimant: claim.claim.claimant,
        fence_generation: claim.claim.generation,
        fence_intent_cid: claim.intent_id,
        host_adoption_cid: owner.adoption_cid,
        operation: request.operation,
        operation_occurrence_cid: dispatching.cid,
        principal: self.principal,
        request_body_cid: body_cid,
        request_cid: dispatching.canonical_request_cid,
        request_method: request.verb,
        request_path: request.path,
        resource_origin: target.origin,
        run_invocation_cid: self.invocation_cid,
        submission_scope_cid: dispatching.logical_request_scope_cid,
        unit_definition_cid: self.unit_definition_cid,
      },
      expires_at,
      issuer.max_uses,
    )
    is Ok(grant) else {
    return Err(AuthorizationDenied)
  }
  let original = match
    local_grant_original(
      self.crypto,
      dispatching.logical_item_locator_cid,
      self.request,
      file.content_cid,
      grant,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard owner.bind_selected_credential_issuer(
      self.crypto,
      file,
      issuer,
      self.principal,
      self.connection,
      scope,
      original.operation_cid,
      capture=Some(capture),
    )
    is Ok(issuer_binding) else {
    return Err(AuthorizationDenied)
  }
  issuer_binding
  .retain_grant_original_locked(
    original,
    claim,
    operations,
    capture=Some(capture),
  )
  .map(_ => (grant, body))
}

///|
/// Use the shared approved Effect progression for one already checked row.
/// The original Write owns both credential custody and the new dispatch. The
/// same driver only calls the physical port after that Write and Read return.
async fn[Cause] NativeLocalEffectResumeOriginal::drive_operator_approved_effect_http(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  profile_path : String,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  bind_target : NativeOperatorEffectHttpBinding,
  max_response_bytes : Int32,
  installed_operation : @credential_resource.NativeCredentialOperation,
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause],
  unsent : Cause,
) -> Result[
  @effect.EffectSendClaim[
    NativeClientEffectHttpObservation[
      @credential_resource.NativeLocalCredentialExchangeIssue[Cause],
    ],
    @effect.EffectLedgerEntry?,
  ],
  NativeLocalInitialHostAttestationIssue,
] {
  guard self.saved_effect_application_subject() is Some(read) else {
    return Err(HostAttestationUnavailable)
  }
  let selected = match
    self.with_approved_effect_read(() => {
      read.owner.capture
      .read_adopted_operator_http_effect_in_original_read(
        policy, run_id, profile_path,
      )
      .map_err(issue => HostAttestationOriginal(issue))
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retained : Ref[
    (
      @credential.LocalCredentialGrant,
      @credential_resource.NativeCredentialResourceService,
      Bytes,
    )?,
  ] = Ref(None)
  let retain : NativeResumeEffectGrantRetention = (operations, dispatch) => {
    self
    .retain_operator_effect_http_grant_in_original_write(
      selected, member_index, row_index, bind_target, installed_operation, operations,
      dispatch,
    )
    .bind(value => {
      let (grant, body) = value
      let scope = @credential.local_credential_grant_scope(grant)
      let cid = @credential.local_credential_grant_cid(grant)
      @credential_resource.install_native_local_credential_exchange_service(
        self.host.database,
        [installed_operation],
        authorization => {
          authorization.grant_cid == cid && authorization.scope == scope
        },
      )
      .map_err(_ => NativeClientRunJournalIssue::AuthorizationDenied)
      .map(service => retained.val = Some((grant, service, body)))
    })
  }
  let invoke : @host.ClientEffectHttpSend[
    @credential_resource.NativeLocalCredentialExchangeIssue[Cause],
  ] = dispatch => {
    let refused = @effect.DefinitelyNotSent(
      @credential_resource.CredentialExchangePhysical(unsent),
    )
    guard retained.val is Some((grant, service, body)) else {
      return Err(refused)
    }
    retained.val = None
    let scope = @credential.local_credential_grant_scope(grant)
    let current = () => {
      scope.operation_occurrence_cid == dispatch.cid &&
      scope.request_cid == dispatch.canonical_request_cid &&
      self.action is Some(Claimed(claim)) &&
      scope.fence_intent_cid == claim.intent_id &&
      scope.fence_claimant == claim.claim.claimant &&
      scope.fence_generation == claim.claim.generation &&
      self.with_approved_effect_read(() => self.fence()) is Ok(Current)
    }
    if !current() {
      return Err(refused)
    }
    @credential_resource.observe_native_local_credential_exchange(
      service,
      grant,
      scope.attempt_id,
      scope,
      body,
      current,
      exchange,
    ).map(response => response.http_receipt())
  }
  self.drive_approved_effect_row_http_with_resume_grant(
    read.original.preview,
    member_index,
    row_index,
    locator,
    key,
    basis,
    invoke,
    max_response_bytes,
    retain_resume_grant=retain,
  )
}
