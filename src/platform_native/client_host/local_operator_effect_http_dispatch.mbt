///|
/// Connector admission supplies a checked destination and a bounded projection.
/// The Host owns Target permission, original claim, issuer and durable prepared.
priv struct NativeOperatorEffectHttpTarget {
  authority : String
  registration : String
  connection : String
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
pub(all) struct NativeOperatorEffectHttpRequest {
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
priv enum NativeOperatorEffectHttpPurpose {
  Mutation
  ConfirmResponse(String)
}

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
  purpose : NativeOperatorEffectHttpPurpose,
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
  guard operations.reads.http_effect_original_funding() is Some(fund) else {
    return Err(CapacityExceeded)
  }
  let target = match bind_target(selected, preview, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard target.invocation_cid == self.invocation_cid &&
    (!(purpose is Mutation) || target.request_cid == dispatching.canonical_request_cid) else {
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
    account.configuration_cid() == self.authentication.policy_cid else {
    return Err(AuthorizationDenied)
  }
  let tuple : @authorization.AccessTuple = {
    principal: self.principal,
    connection: target.connection,
    resource: target.resource,
    operation: if purpose is Mutation { "effect" } else { "read" },
  }
  let authorized = match purpose {
    Mutation => @host.bind_client_saved_effect_target_authorization(
      account,
      tuple,
      dispatching.effect_preview_cid,
      self.authentication.authority_context_cid,
      claim.approval,
      self.registration.reviewer_id,
      checkpoint.artifact.checkpoint.requirements,
    ) is Ok(_)
    ConfirmResponse(_) => @authorization.evaluate_account(account, tuple) is @authorization.Allow(_)
  }
  if !authorized { return Err(AuthorizationDenied) }
  let request = match (target.project)() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard installed_operation.resource_origin == target.origin &&
    installed_operation.operation == request.operation &&
    installed_operation.path == request.path &&
    (
      (installed_operation.verb is @http.Post && request.verb == "POST") ||
      (installed_operation.verb is @http.Patch && request.verb == "PATCH") ||
      (purpose is ConfirmResponse(_) && installed_operation.verb is @http.Get && request.verb == "GET")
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
  let (occurrence, request_cid, original_key) = match purpose {
    Mutation => (
      dispatching.cid,
      dispatching.canonical_request_cid,
      dispatching.logical_item_locator_cid,
    )
    ConfirmResponse(use_cid) => {
      guard @sha.text_hex(
        "actql-effect-confirmation-request/0.1\u{0}" + use_cid + "\u{0}" +
        target.origin + "\u{0}" + request.operation + "\u{0}" + request.verb +
        "\u{0}" + request.path + "\u{0}" + body_cid,
      ) is Ok(digest) else { return Err(Encoding) }
      (use_cid, "sha256:" + digest, use_cid)
    }
  }
  guard @credential.prepare_local_credential_grant(
      target.authority,
      {
        account_configuration_cid: account.configuration_cid(),
        account_id: account.account_id(),
        attempt_id: occurrence,
        authority_scope_cid: scope,
        connector_registration: target.registration,
        connector_revision: target.revision,
        fence_claimant: claim.claim.claimant,
        fence_generation: claim.claim.generation,
        fence_intent_cid: claim.intent_id,
        host_adoption_cid: owner.adoption_cid,
        operation: request.operation,
        operation_occurrence_cid: occurrence,
        principal: self.principal,
        request_body_cid: body_cid,
        request_cid,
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
      original_key,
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
priv struct NativeOperatorEffectHttpUse {
  grant : @credential.LocalCredentialGrant
  service : @credential_resource.NativeCredentialResourceService
  body : Bytes
}

///|
fn NativeLocalEffectResumeOriginal::prepare_operator_effect_http_use(
  self : Self,
  original : (@credential.LocalCredentialGrant, Bytes),
  operation : @credential_resource.NativeCredentialOperation,
) -> Result[NativeOperatorEffectHttpUse, NativeClientRunJournalIssue] {
  let (grant, body) = original
  let scope = @credential.local_credential_grant_scope(grant)
  let cid = @credential.local_credential_grant_cid(grant)
  @credential_resource.install_native_local_credential_exchange_service(
    self.host.database,
    [operation],
    authorization => authorization.grant_cid == cid && authorization.scope == scope,
  )
  .map_err(_ => NativeClientRunJournalIssue::AuthorizationDenied)
  .map(service => { grant, service, body })
}

///|
async fn[Cause] NativeLocalEffectResumeOriginal::observe_operator_effect_http_use(
  self : Self,
  prepared : NativeOperatorEffectHttpUse,
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause],
  unsent : Cause,
  controlled? : NativeLocalStoreOperation,
) -> Result[
  @credential_resource.NativeCredentialResponse,
  @effect.EffectSendFailure[@credential_resource.NativeLocalCredentialExchangeIssue[Cause]],
] noraise {
  let scope = @credential.local_credential_grant_scope(prepared.grant)
  let current = () => {
    self.action is Some(Claimed(claim)) &&
    scope.fence_intent_cid == claim.intent_id &&
    scope.fence_claimant == claim.claim.claimant &&
    scope.fence_generation == claim.claim.generation &&
    self.with_approved_effect_read(() => self.fence(), controlled?) is Ok(Current)
  }
  if !current() {
    return Err(@effect.DefinitelyNotSent(@credential_resource.CredentialExchangePhysical(unsent)))
  }
  @credential_resource.observe_native_local_credential_exchange(
    prepared.service, prepared.grant, scope.attempt_id, scope, prepared.body, current, exchange,
  )
}

///|
fn NativeLocalEffectResumeOriginal::select_operator_effect_http_installation(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  profile_path? : String,
  controlled? : NativeLocalStoreOperation,
) -> Result[NativeLocalOperatorHttpEffectOriginal, NativeLocalInitialHostAttestationIssue] {
  guard self.saved_effect_application_subject() is Some(read) else {
    return Err(HostAttestationUnavailable)
  }
  self.with_approved_effect_read(
    () => {
      read.owner.capture
      .read_adopted_operator_http_effect_in_original_read(policy, run_id, profile_path?)
      .map_err(issue => HostAttestationOriginal(issue))
    },
    controlled?,
  )
}

///|
/// Use the shared approved Effect progression for one already checked row.
/// The original Write owns both credential custody and the new dispatch. The
/// same driver only calls the physical port after that Write and Read return.
async fn[Cause] NativeLocalEffectResumeOriginal::drive_operator_approved_effect_http(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  member_index : Int32,
  row_index : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  bind_target : NativeOperatorEffectHttpBinding,
  max_response_bytes : Int32,
  installed_operation : @credential_resource.NativeCredentialOperation,
  exchange : (@effect.EffectLedgerEntry) -> @credential_resource.NativeLocalCredentialExchange[Cause],
  unsent : Cause,
  profile_path? : String,
  controlled? : NativeLocalStoreOperation,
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
    self.select_operator_effect_http_installation(policy, run_id, profile_path?, controlled?) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retained : Ref[NativeOperatorEffectHttpUse?] = Ref(None)
  let retain : NativeResumeEffectGrantRetention = (operations, dispatch) => {
    self
    .retain_operator_effect_http_grant_in_original_write(
      selected, member_index, row_index, bind_target, installed_operation, operations,
      dispatch, Mutation,
    )
    .bind(value => self.prepare_operator_effect_http_use(value, installed_operation))
    .map(prepared => retained.val = Some(prepared))
  }
  let invoke : @host.ClientEffectHttpSend[
    @credential_resource.NativeLocalCredentialExchangeIssue[Cause],
  ] = dispatch => {
    let refused = @effect.DefinitelyNotSent(
      @credential_resource.CredentialExchangePhysical(unsent),
    )
    guard retained.val is Some(prepared) else {
      return Err(refused)
    }
    retained.val = None
    self.observe_operator_effect_http_use(prepared, exchange(dispatch), unsent, controlled?)
      .map(response => response.http_receipt())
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
    controlled?,
  )
}

///|
/// One checked request lent by the installed connector's saved-row owner.
/// Credential prepared and delivery state stay with the original Host.
pub(all) struct NativeRegisteredEffectHttpRow {
  authority : String
  registration : String
  connection : String
  revision : String
  resource : String
  request_cid : String
  request : NativeOperatorEffectHttpRequest
  operation : @credential_resource.NativeCredentialOperation
  response_bytes : Int32
}

///|
pub(all) struct NativeRegisteredEffectSavedResponse {
  dispatch_key_cid : String
  request_cid : String
  use_cid : String
  status_code : Int32
  body : Bytes
}

///|
pub(all) struct NativeRegisteredEffectConfirmation[Cause] {
  resource : String
  request : NativeOperatorEffectHttpRequest
  operation : @credential_resource.NativeCredentialOperation
  extent : @local.ClientInstalledEffectOperationExtent
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause]
  project : (@credential_resource.NativeCredentialResponse) -> String?
}

///|
pub(all) enum NativeRegisteredEffectProjection[Cause] {
  RegisteredTerminal(String)
  RegisteredConfirmation(NativeRegisteredEffectConfirmation[Cause])
}

///|
fn[T] NativeLocalEffectResumeOriginal::with_saved_http_receipt_read(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
  controlled : NativeLocalStoreOperation,
  perform : (NativeClientJournalOperationAccess, () -> Bool) -> Result[
    T,
    NativeClientRunJournalIssue,
  ],
) -> Result[T, NativeLocalInitialHostAttestationIssue] {
  let capture = controlled.receiver.capture
  let current = () => self.authority_current(dispatch=Some(dispatch))
  self.with_approved_effect_read(
    () => {
      capture
      .with_original_journal_queries((host, queries) => {
        if !physical_equal(host.journal, dispatch.journal) {
          return Err(Journal(CustodyLost))
        }
        perform(queries.operation_access(), current).map_err(issue => Journal(issue))
      })
      .map_err(issue => {
        match issue {
          Journal(cause) => HostAttestationJournal(cause)
          _ => HostAttestationOriginal(issue)
        }
      })
    },
    controlled~,
  )
}

///|
/// Confirm the specific provider object selected by the stored mutation
/// response. Its read grant has separate scope and one physical use.
async fn[Cause] NativeLocalEffectResumeOriginal::confirm_saved_registered_http_row(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  controlled : NativeLocalStoreOperation,
  run_id : String,
  member_index : Int32,
  ordinal : Int32,
  dispatch : NativeClientEffectDispatchClaim,
  row : NativeRegisteredEffectHttpRow,
  response : NativeRegisteredEffectSavedResponse,
  confirmation : NativeRegisteredEffectConfirmation[Cause],
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause],
  unsent : Cause,
) -> Result[String, NativeLocalInitialHostAttestationIssue] noraise {
  if confirmation.operation.resource_origin != row.operation.resource_origin {
    return Err(HostAttestationJournal(AuthorizationDenied))
  }
  let selected = match self.select_operator_effect_http_installation(policy, run_id, controlled~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let borrowed = self.with_saved_http_receipt_read(
    dispatch,
    controlled,
    (operations, current) => {
      let reads = Some(operations.reads)
      dispatch.journal.transaction_with_reads(
        () => {
          if !current() { return Err(AuthorizationDenied) }
          dispatch.journal.require_effect_dispatch_locked(dispatch, reads~).bind(_ => {
            self.retain_operator_effect_http_grant_in_original_write(
              selected,
              member_index,
              ordinal,
              (_, _, _) => Ok({
                authority: row.authority,
                registration: row.registration,
                connection: row.connection,
                revision: row.revision,
                resource: confirmation.resource,
                origin: confirmation.operation.resource_origin,
                invocation_cid: self.invocation_cid,
                request_cid: response.request_cid,
                project: () => Ok(confirmation.request),
              }),
              confirmation.operation,
              operations,
              dispatch.dispatching,
              ConfirmResponse(response.use_cid),
            ).bind(value => self.prepare_operator_effect_http_use(value, confirmation.operation))
          })
        },
        reads~,
      )
    },
  )
  let prepared = match borrowed {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.observe_operator_effect_http_use(prepared, exchange, unsent, controlled~) {
    Ok(observed) =>
      match (confirmation.project)(observed) {
        Some(outcome) => Ok(outcome)
        None => Err(HostAttestationUnavailable)
      }
    Err(_) => Err(HostAttestationUnavailable)
  }
}

///|
async fn[Cause] NativeLocalEffectResumeOriginal::drive_saved_registered_http_row(
  self : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  policy : NativeLocalRunPolicyBinding,
  controlled : NativeLocalStoreOperation,
  run_id : String,
  member_index : Int32,
  ordinal : Int32,
  row : NativeRegisteredEffectHttpRow,
  exchange : (@effect.EffectLedgerEntry) -> @credential_resource.NativeLocalCredentialExchange[Cause],
  unsent : Cause,
  project : async (
    NativeClientEffectDispatchClaim, NativeRegisteredEffectSavedResponse,
  ) -> Result[
    String, NativeLocalInitialHostAttestationIssue,
  ] noraise,
) -> Result[NativeFileEffectRowTerminal, NativeLocalInitialHostAttestationIssue] {
  let (locator, key, basis) = match self.with_approved_effect_read(
    () => {
      self.prepare_application_file_row_in_original_read(
        member_index, ordinal, row.request_cid,
      )
    },
    controlled~,
  ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let dispatch = match self.drive_operator_approved_effect_http(
    policy,
    run_id,
    member_index,
    ordinal,
    locator,
    key,
    basis,
    (_, _, _) => Ok({
      authority: row.authority,
      registration: row.registration,
      connection: row.connection,
      revision: row.revision,
      resource: row.resource,
      origin: row.operation.resource_origin,
      invocation_cid: self.invocation_cid,
      request_cid: row.request_cid,
      project: () => Ok(row.request),
    }),
    row.response_bytes,
    row.operation,
    exchange,
    unsent,
    controlled~,
  ) {
    Ok(@effect.Acquired(EffectHttpResponseSaved(dispatch))) => dispatch
    Ok(_) => return Err(HostAttestationUnavailable)
    Err(issue) => return Err(issue)
  }
  let response = match self.with_saved_http_receipt_read(
    dispatch,
    controlled,
    (operations, current) => {
      dispatch.journal.read_effect_row_response(
        dispatch,
        current,
        row.response_bytes,
        reads=Some(operations.reads),
      ).bind(response => {
        guard response is Some(response) else { return Err(CustodyLost) }
        Ok({
          dispatch_key_cid: dispatch.dispatching.dispatch_key_cid,
          request_cid: dispatch.dispatching.canonical_request_cid,
          use_cid: response.credential_use_cid,
          status_code: response.status_code,
          body: response.body,
        })
      })
    },
  ) {
    Ok(response) => response
    Err(issue) => return Err(issue)
  }
  let outcome = match project(dispatch, response) {
    Ok(outcome) => outcome
    Err(issue) => return Err(issue)
  }
  self.with_saved_http_receipt_read(
    dispatch,
    controlled,
    (operations, current) => {
      dispatch.journal.record_effect_row_receipt_with_operations(
        dispatch,
        original.preview,
        member_index,
        ordinal,
        locator,
        key,
        row.request_cid,
        outcome,
        current,
        row.response_bytes,
        operations,
      )
    },
  ).map(pair => {
    let (receipt, head) = pair
    { member_index, ordinal, locator, key, basis, head, receipt, }
  })
}
