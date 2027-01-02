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
/// Project the installed method through the existing credential codec.
pub fn NativeOperatorEffectHttpRequest::physical_method(
  self : Self,
) -> @http.NativeHttpMethod? {
  match @connector_io.credential_method(self.verb) {
    Some(Get) => Some(Get)
    Some(Post) => Some(Post)
    Some(Put) => Some(Put)
    Some(Patch) => Some(Patch)
    Some(Delete) if self.body.is_empty() => Some(Delete)
    Some(Delete) | None => None
  }
}

///|
fn NativeOperatorEffectHttpRequest::matches_operation_method(
  self : Self,
  verb : @http.NativeHttpMethod,
  mutation : Bool,
) -> Bool {
  let permitted = match verb {
    Get => !mutation
    Put | Delete => mutation
    Post | Patch => true
  }
  permitted && self.physical_method() == Some(verb)
}

///|
type NativeOperatorEffectHttpBinding = (
  NativeLocalOperatorHttpEffectOriginal,
  @publication.EffectPreviewIdentity,
  (Int64, Int64) -> Bool,
) -> Result[NativeOperatorEffectHttpTarget, NativeClientRunJournalIssue]

///|
/// The saved Host assigns these ordinals while borrowing the ordered checks.
/// They never come from a connector's HTTP projector.
priv enum NativeRegisteredEffectCheckOccurrence {
  MemberCheck(Int32)
  RowCheck(Int32, checks_target~ : Bool)
}

///|
priv enum NativeOperatorEffectHttpPurpose {
  Mutation(NativeResumeEffectGrantDispatch)
  ConfirmResponse(@effect.EffectLedgerEntry, String)
  CheckTarget(NativeRegisteredEffectCheckOccurrence)
}

///|
fn registered_effect_check_resource_matches(
  occurrence : NativeRegisteredEffectCheckOccurrence,
  mapping_resource : String,
  read_resource : String,
  linked_resources : (String, String)?,
) -> Bool {
  match (occurrence, linked_resources) {
    (RowCheck(_, checks_target=true), _) | (MemberCheck(_), None) =>
      read_resource == mapping_resource
    (_, Some((account, properties))) =>
      read_resource == account || read_resource == properties
    (RowCheck(_, checks_target=false), None) => false
  }
}

///|
fn registered_declared_target_read_matches(
  occurrence : NativeRegisteredEffectCheckOccurrence,
  read_resource : String,
  read_request : NativeOperatorEffectHttpRequest,
  read_resources : (String, @connector_io.Request)?,
) -> Bool {
  guard occurrence is RowCheck(_, checks_target=true) &&
    read_resources is Some((resource, request)) else {
    return false
  }
  resource == read_resource &&
  request.operation == read_request.operation &&
  request.path == read_request.path &&
  request.verb.name() == read_request.verb
}

///|
fn registered_effect_check_request_cid(
  intent_id : String,
  claimant : String,
  generation : Int64,
  key_cid : String,
  origin : String,
  request : NativeOperatorEffectHttpRequest,
  body_cid : String,
  occurrence : NativeRegisteredEffectCheckOccurrence,
) -> String? {
  let domain = "actql-effect-target-check-request/0.1\u{0}"
  let preimage = domain +
    intent_id +
    "\u{0}" +
    claimant +
    "\u{0}" +
    generation.to_string() +
    "\u{0}" +
    key_cid +
    "\u{0}" +
    origin +
    "\u{0}" +
    request.operation +
    "\u{0}" +
    request.verb +
    "\u{0}" +
    request.path +
    "\u{0}" +
    body_cid
  let suffix = match occurrence {
    MemberCheck(index) => "\u{0}member\u{0}" + index.to_string()
    RowCheck(index, ..) => "\u{0}row\u{0}" + index.to_string()
  }
  @sha.text_hex(preimage + suffix).to_option().map(digest => "sha256:" + digest)
}

///|
/// The wire limit applies to the UTF-8 payload. Encoding also constructs one
/// managed byte buffer, including its header even for an empty GET or DELETE.
fn registered_effect_http_body(
  body : String,
  maximum : Int32,
  prepare : ((Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue])?,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  guard @scalar.utf8_length_within(body, 65536) is Some(bytes) &&
    bytes <= maximum &&
    prepare is Some(fund) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: bytes.to_int64(),
    })
    is Some(cost) else {
    return Err(CapacityExceeded)
  }
  fund(cost, cost, @resources.managed_byte_buffer_placement(bytes.to_int64())).map(_ => {
      @utf8.encode(body)
    },
  )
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
  purpose : NativeOperatorEffectHttpPurpose,
) -> Result[
  (
    @credential.LocalCredentialGrant,
    Bytes,
    @authorization.AccessTuple,
    @connector_io.CredentialRequestTarget?,
  ),
  NativeClientRunJournalIssue,
] {
  guard self.saved_effect_application_subject() is Some(read) &&
    self.same_saved_effect_application_record(read) &&
    self.action is Some(Claimed(claim)) &&
    self.record.checkpoint is Some(checkpoint) &&
    self.request == claim.request &&
    self.request == selected.run.request &&
    !self.settlement_only() &&
    self.authority_current(resume_write=true) &&
    selected.issuer is Some(issuer_name) else {
    return Err(AuthorizationDenied)
  }
  let capture = read.owner.capture
  let preview = read.original.preview
  guard read.original.ordered_row_key(member_index, row_index) is Some(key) else {
    return Err(ChangedIntent)
  }
  let key_cid = @effect.effect_dispatch_key_cid(key)
  let request_scope = @host.client_request_scope_cid(self.request)
  let preview_cid = checkpoint.artifact.checkpoint.required_artifact_cid
  // A mutation comes from the locked dispatch transition. The installed
  // unit and selected row key are independent inputs. Confirmation instead
  // borrows a previously stored dispatch and must recheck its whole origin.
  match purpose {
    Mutation(staged) => {
      guard staged.entry.unit_definition_cid == self.unit_definition_cid &&
        staged.entry.dispatch_key_cid == key_cid else {
        return Err(ChangedIntent)
      }
    }
    ConfirmResponse(dispatch, _) => {
      guard dispatch.unit_definition_cid == self.unit_definition_cid &&
        dispatch.state is @effect.Dispatching &&
        dispatch.attempt_sequence == 1L &&
        dispatch.logical_request_scope_cid == request_scope &&
        dispatch.effect_preview_cid == preview_cid &&
        dispatch.dispatch_key_cid == key_cid else {
        return Err(ChangedIntent)
      }
    }
    CheckTarget(_) => ()
  }
  guard operations.reads.http_effect_original_funding() is Some(fund) else {
    return Err(CapacityExceeded)
  }
  let target = match bind_target(selected, preview, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard target.invocation_cid == self.invocation_cid else {
    return Err(ChangedIntent)
  }
  if purpose is Mutation(staged) &&
    target.request_cid != staged.entry.canonical_request_cid {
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
    operation: if purpose is Mutation(_) {
      "effect"
    } else {
      "read"
    },
  }
  let authorized = match purpose {
    Mutation(_) =>
      @host.bind_client_saved_effect_target_authorization(
        account,
        tuple,
        preview_cid,
        self.authentication.authority_context_cid,
        claim.approval,
        self.registration.reviewer_id,
        checkpoint.artifact.checkpoint.requirements,
      )
      is Ok(_)
    CheckTarget(_) | ConfirmResponse(_, _) =>
      self.target_read_current(account, tuple)
  }
  if !authorized {
    return Err(AuthorizationDenied)
  }
  match self.configured_effect_target_current(tuple) {
    Ok(true) => ()
    // Only a decision on the same subject can definitively refuse this
    // unissued write. A lost original or a read failure remains unavailable.
    Ok(false) if purpose is Mutation(_) =>
      return Err(Checkpoint(CurrentEffectWriteDenied))
    _ => return Err(AuthorizationDenied)
  }
  let request = match (target.project)() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard installed_operation.resource_origin == target.origin &&
    installed_operation.operation == request.operation &&
    installed_operation.path == request.path &&
    (
      installed_operation.verb != @http.Delete ||
      installed_operation.max_request_bytes == 0
    ) &&
    request.matches_operation_method(
      installed_operation.verb,
      purpose is Mutation(_),
    ) else {
    return Err(AuthorizationDenied)
  }
  let body = match
    registered_effect_http_body(
      request.body,
      installed_operation.max_request_bytes,
      operations.reads.before_metadata_construction,
    ) {
    Ok(bytes) => bytes
    Err(issue) => return Err(issue)
  }
  guard @credential.local_credential_request_body_cid(body) is Ok(body_cid) &&
    capture.authority_scope_cid_in_original_read(
      self.principal,
      self.connection,
    )
    is Ok(scope) else {
    return Err(AuthorizationDenied)
  }
  let (occurrence, request_cid) = match purpose {
    Mutation(staged) => (staged.entry.cid, staged.entry.canonical_request_cid)
    ConfirmResponse(_, use_cid) => {
      guard registered_effect_confirmation_request_cid(
          use_cid,
          target.origin,
          request,
          body_cid,
        )
        is Some(cid) else {
        return Err(Encoding)
      }
      (use_cid, cid)
    }
    CheckTarget(selected) => {
      // Scope each repeatable read to this claim, row and ordered occurrence.
      // A replacement claimant cannot reuse the preceding claim's grant.
      guard registered_effect_check_request_cid(
          claim.intent_id,
          claim.claim.claimant,
          claim.claim.generation,
          key_cid,
          target.origin,
          request,
          body_cid,
          selected,
        )
        is Some(cid) else {
        return Err(Encoding)
      }
      (cid, cid)
    }
  }
  // The request CID above commits to the complete selected GET, including
  // its encoded query. Only the path belongs in the Local credential scope.
  let exact_read = if tuple.operation == "read" &&
    request.verb == "GET" &&
    request.path.contains("?") {
    guard @connector_io.credential_request_target(request.path)
      is Some(original) else {
      return Err(AuthorizationDenied)
    }
    Some(original)
  } else {
    None
  }
  owner
  .issue_resume_grant_locked(
    self.crypto,
    file,
    issuer,
    self.connection,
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
      request_path: exact_read.map_or(request.path, original => original.path()),
      resource_origin: target.origin,
      run_invocation_cid: self.invocation_cid,
      submission_scope_cid: request_scope,
      unit_definition_cid: self.unit_definition_cid,
    },
    claim,
    operations,
    purpose,
    capture=Some(capture),
    scoped_resume=self.registered_grant_accounting_open,
  )
  .map(grant => (grant, body, tuple, exact_read))
}

///|
priv struct NativeOperatorEffectHttpUse {
  grant : @credential.LocalCredentialGrant
  service : @credential_resource.NativeCredentialResourceService
  body : Bytes
  tuple : @authorization.AccessTuple
  exact_read : @connector_io.CredentialRequestTarget?
}

///|
fn NativeLocalEffectResumeOriginal::prepare_operator_effect_http_use(
  self : Self,
  original : (
    @credential.LocalCredentialGrant,
    Bytes,
    @authorization.AccessTuple,
    @connector_io.CredentialRequestTarget?,
  ),
  operation : @credential_resource.NativeCredentialOperation,
) -> Result[NativeOperatorEffectHttpUse, NativeClientRunJournalIssue] {
  let (grant, body, tuple, exact_read) = original
  let scope = @credential.local_credential_grant_scope(grant)
  let cid = @credential.local_credential_grant_cid(grant)
  @credential_resource.install_native_local_credential_exchange_service(
    self.host.database,
    [operation],
    // The credential owner admits the exact target and body before claim.
    // Its repeated authority checks need only bind this immutable grant.
    authorization => {
      authorization.grant_cid == cid && authorization.scope == scope
    },
    signed_patch=true,
  )
  .map_err(_ => NativeClientRunJournalIssue::AuthorizationDenied)
  .map(service => { grant, service, body, tuple, exact_read, })
}

///|
async fn[Cause] NativeLocalEffectResumeOriginal::observe_operator_effect_http_use(
  self : Self,
  prepared : NativeOperatorEffectHttpUse,
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause],
  unsent : Cause,
  controlled? : NativeLocalStoreOperation,
  note_stale_claim~ : () -> Unit = () => (),
  allow_missing_target~ : Bool = false,
) -> Result[
  @credential_resource.NativeCredentialResponse,
  @effect.EffectSendFailure[
    @credential_resource.NativeLocalCredentialExchangeIssue[Cause],
  ],
] noraise {
  let scope = @credential.local_credential_grant_scope(prepared.grant)
  let current = () => {
    guard self.action is Some(Claimed(claim)) &&
      scope.fence_intent_cid == claim.intent_id &&
      scope.fence_claimant == claim.claim.claimant &&
      scope.fence_generation == claim.claim.generation else {
      return false
    }
    match
      self.with_approved_effect_read(
        () => {
          if prepared.tuple.operation == "read" {
            guard self.saved_effect_application_subject() is Some(read) &&
              read.owner.capture.configuration_in_original_read() is Ok(account) &&
              account.configuration_cid() == self.authentication.policy_cid &&
              self.target_read_current(account, prepared.tuple) else {
              return Err(HostAttestationJournal(AuthorizationDenied))
            }
          }
          self.fence()
        },
        controlled?,
      ) {
      Ok(Current) => true
      Ok(Stale) => {
        note_stale_claim()
        false
      }
      _ => false
    }
  }
  if !current() {
    return Err(
      @effect.DefinitelyNotSent(
        @credential_resource.CredentialExchangePhysical(unsent),
      ),
    )
  }
  let send : @credential_resource.NativeLocalCredentialExchange[Cause] = if self.answer_origin
    is ConfiguredHttpsCheckpointAnswer(_, _, _) ||
    prepared.tuple.operation == "read" {
    async fn(request, live) noraise {
      // The credential owner projects the admitted operation and frozen body
      // directly into this request. Only the live authority may have changed.
      exchange(request, () => {
        live() &&
        (prepared.tuple.operation != "read" || current()) &&
        self.with_approved_effect_read(
          () => self.configured_effect_target_current(prepared.tuple),
          controlled?,
        )
        is Ok(true)
      })
    }
  } else {
    exchange
  }
  @credential_resource.observe_native_local_credential_exchange(
    prepared.service,
    prepared.grant,
    scope.attempt_id,
    scope,
    prepared.body,
    current,
    send,
    exact_read?=prepared.exact_read,
    allow_missing_target~,
  )
}

///|
priv struct NativeEffectHttpInstallation {
  row : NativeRegisteredEffectHttpRow
  member_index : Int32
  ordinal : Int32
}

///|
fn NativeLocalEffectResumeOriginal::select_operator_effect_http_installation_in_approved_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  installation : NativeEffectHttpInstallation,
) -> Result[
  NativeLocalOperatorHttpEffectOriginal,
  NativeLocalInitialHostAttestationIssue,
] {
  guard self.saved_effect_application_subject() is Some(read) else {
    return Err(HostAttestationUnavailable)
  }
  let { row, member_index, ordinal, } = installation
  let profile = match row.profile_selection {
    None => OperatorProfilePath(None)
    Some(selected) => {
      guard self.same_saved_effect_application_record(read) &&
        selected.matches_saved_member(read.original, member_index) else {
        return Err(HostAttestationOriginal(CustodyLost))
      }
      AdoptedRegisteredProfile(selected, read.original, row, ordinal)
    }
  }
  read.owner.capture
  .read_selected_operator_http_effect_in_original_read(policy, run_id, profile)
  .map_err(issue => HostAttestationOriginal(issue))
}

///|
/// Use the shared approved Effect progression for one already checked row.
/// The original Write owns both credential custody and the new dispatch. The
/// same driver only calls the physical port after that Write and Read return.
async fn NativeLocalEffectResumeOriginal::drive_operator_approved_effect_http(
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
  exchange : (@effect.EffectLedgerEntry) -> @credential_resource.NativeLocalCredentialExchange[
    NativeRegisteredEffectExchangeIssue,
  ],
  installation~ : NativeEffectHttpInstallation,
  controlled? : NativeLocalStoreOperation,
) -> Result[
  @effect.EffectSendClaim[
    (
      NativeClientEffectDispatchClaim,
      NativeClientEffectHttpObservation[
        @credential_resource.NativeLocalCredentialExchangeIssue[
          NativeRegisteredEffectExchangeIssue,
        ],
      ],
    ),
    @effect.EffectLedgerEntry?,
  ],
  NativeLocalInitialHostAttestationIssue,
] {
  guard self.saved_effect_application_subject() is Some(read) else {
    return Err(HostAttestationUnavailable)
  }
  let selected = match
    self.with_approved_effect_read(
      () => {
        self.select_operator_effect_http_installation_in_approved_read(
          policy, run_id, installation,
        )
      },
      controlled?,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retained : Ref[NativeOperatorEffectHttpUse?] = Ref(None)
  let retain : NativeResumeEffectGrantRetention = (operations, dispatch) => {
    self
    .retain_operator_effect_http_grant_in_original_write(
      selected,
      member_index,
      row_index,
      bind_target,
      installed_operation,
      operations,
      Mutation(dispatch),
    )
    .bind(value => {
      self.prepare_operator_effect_http_use(value, installed_operation)
    })
    .map(prepared => retained.val = Some(prepared))
  }
  let invoke : @host.ClientEffectHttpSend[
    @credential_resource.NativeLocalCredentialExchangeIssue[
      NativeRegisteredEffectExchangeIssue,
    ],
  ] = dispatch => {
    let refused = @effect.DefinitelyNotSent(
      @credential_resource.CredentialExchangePhysical(RegisteredExchangeFenced),
    )
    guard retained.val is Some(prepared) else { return Err(refused) }
    retained.val = None
    self
    .observe_operator_effect_http_use(
      prepared,
      exchange(dispatch),
      RegisteredExchangeFenced,
      controlled?,
    )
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
    complete_only_if_cancelled=true,
  )
}

///|
/// The exact adopted profile loan paired with the saved member it will serve.
/// This selector carries no authority until the current original rechecks it.
struct NativeRegisteredEffectProfileSelection {
  documents : NativeLocalAdoptedHttpsEffectDocuments
  saved_member : NativeRegisteredEffectRecoveryMember
  saved_mutation_row : ((Int32) -> NativeRegisteredEffectHttpRow?)?
  member_read_matches : ((
    Int32,
    String,
    NativeOperatorEffectHttpRequest,
    @credential_resource.NativeCredentialOperation,
  ) -> Bool)?
}

///|
fn NativeRegisteredEffectProfileSelection::matches_saved_member(
  self : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  index : Int32,
) -> Bool {
  self.saved_member.matches_preview(
    original.invocation,
    original.preview,
    original.preview_original,
    index,
  )
}

///|
fn NativeRegisteredEffectHttpRow::matches_prepared_mutation(
  self : Self,
  prepared : Self,
) -> Bool {
  self.authority == prepared.authority &&
  self.registration == prepared.registration &&
  self.connection == prepared.connection &&
  self.revision == prepared.revision &&
  self.resource == prepared.resource &&
  self.original_membership_cid == prepared.original_membership_cid &&
  self.dispatch_key_cid == prepared.dispatch_key_cid &&
  self.request_cid == prepared.request_cid &&
  self.response_bytes == prepared.response_bytes &&
  physical_equal(self.request, prepared.request) &&
  physical_equal(self.operation, prepared.operation)
}

///|
fn NativeRegisteredEffectRecoveryMember::matches_preview(
  self : Self,
  invocation : @publication.PublicationContract,
  preview : @publication.EffectPreviewIdentity,
  original : @canonical.CanonicalValue,
  index : Int32,
) -> Bool {
  @publication.publication_contract_identity(invocation) == self.invocation_cid &&
  self.matches_preview_member(preview, index) &&
  @canonical.object_field(original, "effects")
  is Some(@canonical.Array(effects)) &&
  @canonical.array_at(effects, index) is Some(effect) &&
  @canonical.object_field(effect, "target") is Some(@canonical.String(target)) &&
  target == self.target
}

///|
fn NativeRegisteredEffectRecoveryMember::matches_preview_member(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  index : Int32,
) -> Bool {
  self.member_index == index &&
  @publication.effect_preview_member_identity(preview, index) ==
  Some(self.member_cid) &&
  preview.invocation_cid == self.invocation_cid &&
  @publication.effect_preview_member_effect_id(preview, index) ==
  Some(self.effect_id) &&
  @publication.effect_preview_member_kind(preview, index) == Some(self.kind) &&
  @publication.effect_preview_member_source_binding_cid(preview, index) ==
  Some(self.binding_cid) &&
  @publication.effect_preview_member_capability_evidence_cid(preview, index) ==
  Some(self.capability_cid) &&
  (match @publication.effect_preview_member_resolved_contract(preview, index) {
    Some(Command(reference, cid)) if self.kind == "command" =>
      reference == self.mapping && cid == self.mapping_cid
    Some(Mapping(reference, cid)) if self.kind != "command" =>
      reference == self.mapping && cid == self.mapping_cid
    _ => false
  })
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
  dispatch_key_cid : String
  original_membership_cid : String
  profile_selection : NativeRegisteredEffectProfileSelection?
  request : NativeOperatorEffectHttpRequest
  operation : @credential_resource.NativeCredentialOperation
  response_bytes : Int32
}

///|
fn NativeRegisteredEffectHttpRow::ledger_item(
  self : Self,
) -> @host.ClientRegisteredEffectLedgerRow {
  {
    original_membership_cid: self.original_membership_cid,
    dispatch_key_cid: self.dispatch_key_cid,
    canonical_request_cid: self.request_cid,
  }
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
pub(all) struct NativeRegisteredEffectRead[Reply, Cause] {
  resource : String
  request : NativeOperatorEffectHttpRequest
  operation : @credential_resource.NativeCredentialOperation
  extent : @local.ClientInstalledEffectOperationExtent
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause]
  project : (@credential_resource.NativeCredentialResponse) -> Result[
    Reply,
    NativeLocalInitialHostAttestationIssue,
  ]
}

///|
pub(all) enum NativeRegisteredEffectProjection[Cause] {
  RegisteredTerminal(String)
  RegisteredConfirmation(
    NativeRegisteredEffectRead[NativeRegisteredEffectObservation[String], Cause],
  )
}

///|
/// A returned response either establishes the connector's projected result or
/// leaves it unresolved. Admission and owner errors are outside this outcome.
pub(all) enum NativeRegisteredEffectObservation[Reply] {
  RegisteredObserved(Reply)
  RegisteredOutcomeUnresolved
}

///|
/// Only a connector projection of a returned response can report that its
/// outcome is unresolved. The surrounding owner still reports its failures.
fn[T] observe_registered_effect_projection(
  projected : Result[
    NativeRegisteredEffectObservation[T],
    NativeLocalInitialHostAttestationIssue,
  ],
) -> Result[T?, NativeLocalInitialHostAttestationIssue] {
  match projected {
    Ok(RegisteredObserved(value)) => Ok(Some(value))
    Ok(RegisteredOutcomeUnresolved) => Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
fn registered_effect_confirmation_request_cid(
  use_cid : String,
  origin : String,
  request : NativeOperatorEffectHttpRequest,
  body_cid : String,
) -> String? {
  @sha.text_hex(
    "actql-effect-confirmation-request/0.1\u{0}" +
    use_cid +
    "\u{0}" +
    origin +
    "\u{0}" +
    request.operation +
    "\u{0}" +
    request.verb +
    "\u{0}" +
    request.path +
    "\u{0}" +
    body_cid,
  )
  .to_option()
  .map(digest => "sha256:" + digest)
}

///|
fn registered_effect_read_issue(
  issue : NativeLocalAdoptionIssue,
) -> NativeLocalInitialHostAttestationIssue {
  match issue {
    Journal(cause) => HostAttestationJournal(cause)
    _ => HostAttestationOriginal(issue)
  }
}

///|
fn[T] NativeLocalEffectResumeOriginal::with_saved_effect_receipt_read(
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
        perform(queries.operation_access(), current).map_err(issue => {
          Journal(issue)
        })
      })
      .map_err(registered_effect_read_issue)
    },
    controlled~,
  )
}

///|
priv struct NativePreparedRegisteredEffectRead {
  use_original : NativeOperatorEffectHttpUse
  status_policy : NativeRegisteredEffectReadStatusPolicy
}

///|
priv enum NativeRegisteredEffectReadStatusPolicy {
  SuccessfulStatus
  MissingTargetStatus
}

///|
fn[Reply, Cause] NativeLocalEffectResumeOriginal::prepare_saved_registered_http_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  controlled : NativeLocalStoreOperation,
  run_id : String,
  member_index : Int32,
  ordinal : Int32,
  row : NativeRegisteredEffectHttpRow,
  read : NativeRegisteredEffectRead[Reply, Cause],
  purpose : NativeOperatorEffectHttpPurpose,
  require_original : (NativeClientRunJournal, NativeClientJournalReadAccess?) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ],
) -> Result[
  NativePreparedRegisteredEffectRead,
  NativeLocalInitialHostAttestationIssue,
] {
  if read.operation.resource_origin != row.operation.resource_origin {
    return Err(HostAttestationJournal(AuthorizationDenied))
  }
  self.with_approved_effect_read(
    () => {
      let selected = match
        self.select_operator_effect_http_installation_in_approved_read(
          policy,
          run_id,
          { row, member_index, ordinal, },
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if selected.custody is LinkedSourceEffect(source) &&
        read.operation.credential !=
        SecretFile(source.original_site.credential_environment) {
        return Err(HostAttestationJournal(AuthorizationDenied))
      }
      // A cold delegated read must authenticate the archived approvals in
      // their own snapshot before the grant Write. The Write and physical
      // dispatch still check the live Account, tuple, permit and claim.
      guard self.saved_effect_application_subject() is Some(subject) &&
        self.same_saved_effect_application_record(subject) else {
        return Err(HostAttestationJournal(AuthorizationDenied))
      }
      if subject.owner.target_reads is None {
        guard subject.owner.capture.configuration_in_original_read()
          is Ok(account) &&
          account.configuration_cid() == self.authentication.policy_cid else {
          return Err(HostAttestationJournal(AuthorizationDenied))
        }
        if @authorization.evaluate_account(account, {
            principal: self.principal,
            connection: row.connection,
            resource: read.resource,
            operation: "read",
          })
          is Delegate(_) &&
          subject.owner.target_read_authorizations(account) is Err(issue) {
          return Err(registered_effect_read_issue(issue))
        }
      }
      controlled.receiver.capture
      .with_original_journal_queries((host, queries) => {
        let operations = queries.operation_access()
        let reads = Some(operations.reads)
        let journal = host.journal
        journal
        .transaction_with_reads(
          () => {
            require_original(journal, reads).bind(_ => {
              if purpose is CheckTarget(occurrence) {
                let resources = selected.custody
                  .linked_source()
                  .map(source => source.read_resources)
                let declared_member = match occurrence {
                  MemberCheck(index) =>
                    row.profile_selection
                    .bind(profile => profile.member_read_matches)
                    .map_or(false, check => {
                      check(index, read.resource, read.request, read.operation)
                    })
                  RowCheck(_, ..) => false
                }
                guard registered_effect_check_resource_matches(
                    occurrence,
                    row.resource,
                    read.resource,
                    resources,
                  ) ||
                  declared_member ||
                  registered_declared_target_read_matches(
                    occurrence,
                    read.resource,
                    read.request,
                    selected.read_resources,
                  ) else {
                  return Err(AuthorizationDenied)
                }
              }
              self
              .retain_operator_effect_http_grant_in_original_write(
                selected,
                member_index,
                ordinal,
                (_, _, _) => {
                  Ok({
                    authority: row.authority,
                    registration: row.registration,
                    connection: row.connection,
                    revision: row.revision,
                    resource: read.resource,
                    origin: read.operation.resource_origin,
                    invocation_cid: self.invocation_cid,
                    request_cid: row.request_cid,
                    project: () => Ok(read.request),
                  })
                },
                read.operation,
                operations,
                purpose,
              )
              .bind(value => {
                self
                .prepare_operator_effect_http_use(value, read.operation)
                .map(prepared => {
                  let status_policy = if purpose
                    is CheckTarget(RowCheck(_, checks_target=true)) &&
                    selected.missing_target_read is Some(target) &&
                    target.operation == read.operation.operation &&
                    target.path == read.operation.path {
                    MissingTargetStatus
                  } else {
                    SuccessfulStatus
                  }
                  { use_original: prepared, status_policy, }
                })
              })
            })
          },
          reads~,
        )
        .map_err(issue => Journal(issue))
      })
      .map_err(registered_effect_read_issue)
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
  confirmation : NativeRegisteredEffectRead[
    NativeRegisteredEffectObservation[String],
    Cause,
  ],
  exchange : @credential_resource.NativeLocalCredentialExchange[
    NativeRegisteredEffectExchangeIssue,
  ],
) -> Result[String?, NativeLocalInitialHostAttestationIssue] noraise {
  let prepared = match
    self.prepare_saved_registered_http_read(
      policy,
      controlled,
      run_id,
      member_index,
      ordinal,
      row,
      confirmation,
      ConfirmResponse(dispatch.dispatching, response.use_cid),
      (journal, reads) => {
        if !self.authority_current(dispatch=Some(dispatch)) {
          return Err(AuthorizationDenied)
        }
        journal.require_effect_dispatch_locked(dispatch, reads~).map(_ => ())
      },
    ) {
    Ok(prepared) => prepared.use_original
    Err(issue) => return Err(issue)
  }
  match
    self.observe_operator_effect_http_use(
      prepared,
      exchange,
      RegisteredExchangeFenced,
      controlled~,
    ) {
    Ok(observed) =>
      observe_registered_effect_projection((confirmation.project)(observed))
    Err(issue) if registered_effect_transport_unresolved(issue) => Ok(None)
    Err(_) => Err(HostAttestationUnavailable)
  }
}

///|
async fn[Cause] NativeLocalEffectResumeOriginal::check_saved_registered_http_target(
  self : Self,
  member_index : Int32,
  policy : NativeLocalRunPolicyBinding,
  controlled : NativeLocalStoreOperation,
  run_id : String,
  ordinal : Int32,
  row : NativeRegisteredEffectHttpRow,
  check : NativeRegisteredEffectRead[Bool, Cause],
  exchange : @credential_resource.NativeLocalCredentialExchange[Cause],
  unsent : Cause,
  occurrence : NativeRegisteredEffectCheckOccurrence,
) -> Result[Bool, NativeLocalInitialHostAttestationIssue] noraise {
  guard self.action is Some(Claimed(claim)) else {
    return Err(HostAttestationUnavailable)
  }
  let prepared = match
    self.prepare_saved_registered_http_read(
      policy,
      controlled,
      run_id,
      member_index,
      ordinal,
      row,
      check,
      CheckTarget(occurrence),
      (journal, reads) => {
        let now = @env.now().reinterpret_as_int64()
        journal.require_current_effect_resume_fence_locked(claim, now, reads~)
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Response authorization can refuse before the checked projection below.
  // Preserve its observation of this same claim without another Journal read.
  let stale = Ref(false)
  let stale_issue = HostAttestationJournal(Checkpoint(StaleRevision))
  self
  .observe_operator_effect_http_use(
    prepared.use_original,
    exchange,
    unsent,
    controlled~,
    note_stale_claim=() => stale.val = true,
    allow_missing_target=prepared.status_policy is MissingTargetStatus,
  )
  .map_err(_ => if stale.val { stale_issue } else { HostAttestationUnavailable })
  .bind(response => {
    // The received bytes are already on the registered transfer. A staged
    // projection can grow its construction only inside the captured Read.
    self.with_approved_effect_read(
      () => {
        match self.fence() {
          Ok(Current) => ()
          Ok(Stale) => return Err(stale_issue)
          _ => return Err(HostAttestationJournal(AuthorizationDenied))
        }
        (check.project)(response)
      },
      controlled~,
    )
  })
}

///|
/// Finish the original Run after definitive preflight refusal. A partial
/// targeted mutation lends its checked requests and re-admitted receipts.
fn NativeLocalEffectResumeOriginal::retain_registered_target_refusal(
  self : Self,
  controlled : NativeLocalStoreOperation,
  rows : Array[NativeRegisteredEffectRow],
  receipts : Array[NativeFileEffectRowTerminal],
) -> Result[NativeClientSavedRunState, NativeLocalInitialHostAttestationIssue] {
  self.retain_registered_effect_terminal(controlled, (checkpoint, claim, now) => {
    if registered_effect_has_unknown_row(
        checkpoint,
        rows.iter().map(row => row.ledger_item()),
      ) {
      guard self.saved_effect_application_subject() is Some(read) &&
        self.same_saved_effect_application_record(read) else {
        return Err(CustodyLost)
      }
      return registered_effect_unknown_successor(
        checkpoint,
        now,
        read.original.preview,
        rows,
      )
    }
    if !receipts.is_empty() {
      guard receipts.length() < rows.length() &&
        receipts.all(terminal => terminal.head.has_definite_receipt()) &&
        self.saved_effect_application_subject() is Some(read) &&
        self.same_saved_effect_application_record(read) else {
        return Err(CustodyLost)
      }
      return self.registered_effect_failure_successor_in_original_read(
        checkpoint,
        now,
        read.original,
        rows,
        receipts,
        TargetRevalidationRefused(controlled.receiver.capture),
      )
    }
    saved_effect_unsent_refusal_successor(checkpoint, claim, now)
  })
}

///|
fn saved_effect_unsent_refusal_successor(
  checkpoint : NativeClientCheckpointRecord,
  claim : NativeClientEffectResumeClaim,
  now : Int64,
) -> Result[NativeClientCheckpointRecord, NativeClientRunJournalIssue] {
  guard @host.client_effect_unsent_checkpoint_successor(
      checkpoint,
      claim.intent_id,
      claim.claim,
      now,
      false,
      true,
    )
    is Ok((ClosedUnsentEffect(_), Some(next))) else {
    return Err(CustodyLost)
  }
  Ok(next)
}

///|
/// Issue the Common frontier's failed member partition under the approved
/// journal fence, with exact receipts for its attempted rows.
fn NativeLocalEffectResumeOriginal::registered_failed_member_receipt(
  self : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  member_index : Int32,
  rows : ArrayView[NativeRegisteredEffectRow],
  receipts : Array[NativeFileEffectRowTerminal],
  entries : Array[@effect.EffectLedgerEntry],
  retain_unsent : NativeLocalJournalCapture?,
) -> Result[
  (@publication.PublicationContract, @effect.EffectLedgerEntry?),
  NativeClientRunJournalIssue,
] {
  let preview = original.preview
  let count = rows.length()
  let attempted = receipts.length()
  guard @publication.effect_preview_row_count(preview, member_index) ==
    Some(count) &&
    attempted <= count else {
    return Err(CustodyLost)
  }
  let locators = Array(capacity=count)
  let keys = Array(capacity=count)
  let bases = Array(capacity=count)
  let heads = Array(capacity=count)
  let outcomes = Array(capacity=count)
  for ordinal, row in rows {
    let item = row.ledger_item()
    if receipts.get(ordinal) is Some(terminal) {
      guard terminal.member_index == member_index &&
        terminal.ordinal == ordinal &&
        terminal.head.canonical_request_cid == item.canonical_request_cid &&
        item.same_item(terminal.head) &&
        effect_ledger_head(entries, terminal.locator.cid) is Some(head) &&
        head.cid == terminal.head.cid else {
        return Err(CustodyLost)
      }
      locators.push(terminal.locator)
      keys.push(terminal.key)
      bases.push(terminal.basis)
      heads.push(Some(head))
      outcomes.push(Some(terminal.receipt))
    } else {
      // The exact current ledger is fully covered by the attempted prefix.
      // The remaining Preview rows supply only their immutable receipt inputs.
      match
        self.prepare_application_file_row_in_original_read(
          member_index,
          ordinal,
          item.canonical_request_cid,
        ) {
        Ok((locator, key, basis)) => {
          locators.push(locator)
          keys.push(key)
          bases.push(basis)
          heads.push(None)
          outcomes.push(None)
        }
        Err(HostAttestationJournal(issue)) => return Err(issue)
        Err(HostAttestationOriginal(ConfigurationLimit | OriginalResources(_))) =>
          return Err(CapacityExceeded)
        Err(_) => return Err(CustodyLost)
      }
    }
  }
  let limits = original.wire_limits
  let receipt = match
    @effect.issue_effect_member_receipt_from_row_partition(
      preview,
      member_index,
      Array::make(count, original.request_scope()),
      locators,
      keys,
      bases,
      heads,
      Array::make(count, false),
      outcomes,
      count,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(Checkpoint(InvalidMaterial))
  }
  guard attempted < count && retain_unsent is Some(capture) else {
    return Ok((receipt, None))
  }
  // The receipt binds the whole unattempted suffix. Its first Prepared head
  // establishes the partial revalidation witness without reserving entries
  // for every remaining row.
  guard @host.client_effect_history_work_fits(entries.length().to_int64() + 1L) &&
    bases.get(attempted) is Some(first_unsent) else {
    return Err(CapacityExceeded)
  }
  let limits = native_client_effect_ledger_limits()
  guard @effect.measure_prepared_effect_ledger_entry(
      first_unsent,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok((bytes, nodes, depth)) &&
    capture.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      retain_output=true,
    )
    is Ok(_) else {
    return Err(CapacityExceeded)
  }
  @effect.issue_prepared_effect_ledger_entry(
    first_unsent,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  .map(entry => (receipt, Some(entry)))
  .map_err(_ => Checkpoint(InvalidMaterial))
}

///|
/// The admitted Effect Set is the evidence for the common failed Run writer.
fn NativeLocalEffectResumeOriginal::retain_registered_effect_failure(
  self : Self,
  controlled : NativeLocalStoreOperation,
  original : NativeLocalSavedEffectApprovalOriginal,
  rows : Array[NativeRegisteredEffectRow],
  receipts : Array[NativeFileEffectRowTerminal],
) -> Result[NativeClientSavedRunState, NativeLocalInitialHostAttestationIssue] {
  self.retain_registered_effect_terminal(controlled, (checkpoint, _, now) => {
    self.registered_effect_failure_successor_in_original_read(
      checkpoint,
      now,
      original,
      rows,
      receipts,
      DefinitiveRowFailure,
    )
  })
}

///|
priv enum NativeRegisteredEffectFailureCause {
  DefinitiveRowFailure
  TargetRevalidationRefused(NativeLocalJournalCapture)
}

///|
/// A checked unsuccessful partition closes the original claim after the
/// current ledger accounts for exactly its durable receipts.
fn NativeLocalEffectResumeOriginal::registered_effect_failure_successor_in_original_read(
  self : Self,
  checkpoint : NativeClientCheckpointRecord,
  now : Int64,
  original : NativeLocalSavedEffectApprovalOriginal,
  rows : Array[NativeRegisteredEffectRow],
  receipts : Array[NativeFileEffectRowTerminal],
  cause : NativeRegisteredEffectFailureCause,
) -> Result[NativeClientCheckpointRecord, NativeClientRunJournalIssue] {
  guard checkpoint.unknown_effects.is_empty() &&
    checkpoint.resume_intent is Some(intent) &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) else {
    return Err(CustodyLost)
  }
  let retain_unsent = match cause {
    DefinitiveRowFailure => None
    TargetRevalidationRefused(capture) => Some(capture)
  }
  let size = @publication.effect_preview_member_count(original.preview)
  guard !receipts.is_empty() &&
    receipts.length() <= rows.length() &&
    receipts.all(terminal => {
      terminal.member_index >= 0 && terminal.member_index < size
    }) &&
    checkpoint.effect_ledger.all(entry => {
      receipts.any(terminal => {
        terminal.head.logical_item_locator_cid == entry.logical_item_locator_cid
      })
    }) else {
    return Err(CustodyLost)
  }
  let members = Array(capacity=size)
  let mut prepared = None
  let mut offset = 0
  for index in 0..<size {
    guard @publication.effect_preview_row_count(original.preview, index)
      is Some(count) &&
      count <= rows.length() - offset else {
      return Err(CustodyLost)
    }
    let partition = receipts.filter(terminal => terminal.member_index == index)
    let (receipt, unsent) = match
      self.registered_failed_member_receipt(
        original,
        index,
        rows[offset:offset + count],
        partition,
        checkpoint.effect_ledger,
        if prepared is None {
          retain_unsent
        } else {
          None
        },
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    members.push(receipt)
    if prepared is None {
      prepared = unsent
    }
    offset += count
  }
  guard offset == rows.length() else { return Err(CustodyLost) }
  let limits = original.wire_limits
  guard @publication.issue_effect_set_apply_receipt_evidence(
      original.preview,
      members,
      Array::make(size, false)[:],
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(outcomes) &&
    @publication.effect_set_apply_receipt_publication_disposition(outcomes)
    is @publication.Failed else {
    return Err(Checkpoint(InvalidMaterial))
  }
  let completed = {
    ..checkpoint,
    resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
  }
  match cause {
    DefinitiveRowFailure =>
      @host.complete_unpublished_effect_checkpoint(completed, at, []).map_err(_ => {
        Checkpoint(InvalidMaterial)
      })
    TargetRevalidationRefused(_) => {
      guard prepared is Some(first_unsent) else { return Err(CustodyLost) }
      let limits = native_checkpoint_limits()
      @checkpoint.issue_revalidation_failed_run_state(
        checkpoint.state.run_id,
        at,
        checkpoint.declared_results,
        [],
        limits,
      )
      .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
      .map(state => {
        ..completed,
        state,
        updated_at: at,
        effect_ledger: checkpoint.effect_ledger + [first_unsent],
      })
      .map_err(_ => Checkpoint(InvalidMaterial))
    }
  }
}

///|
/// Write the terminal state against the same approved claim and Run revision.
fn NativeLocalEffectResumeOriginal::retain_registered_effect_terminal(
  self : Self,
  controlled : NativeLocalStoreOperation,
  successor : (
    NativeClientCheckpointRecord,
    NativeClientEffectResumeClaim,
    Int64,
  ) -> Result[NativeClientCheckpointRecord, NativeClientRunJournalIssue],
) -> Result[NativeClientSavedRunState, NativeLocalInitialHostAttestationIssue] {
  self.with_approved_effect_read(
    () => self.retain_saved_effect_terminal_in_original_read(successor),
    controlled~,
  )
}

///|
fn NativeLocalEffectResumeOriginal::retain_saved_effect_terminal_in_original_read(
  self : Self,
  successor : (
    NativeClientCheckpointRecord,
    NativeClientEffectResumeClaim,
    Int64,
  ) -> Result[NativeClientCheckpointRecord, NativeClientRunJournalIssue],
) -> Result[NativeClientSavedRunState, NativeLocalInitialHostAttestationIssue] {
  guard self.action is Some(Claimed(claim)) &&
    self.saved_effect_application_subject() is Some(read) else {
    return Err(HostAttestationUnavailable)
  }
  read.owner.capture
  .with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    let reads = Some(operations.reads)
    let journal = claim.journal
    guard physical_equal(host.journal, journal) else {
      return Err(Journal(CustodyLost))
    }
    journal
    .transaction_with_reads(
      () => {
        if !self.authority_current(resume_write=true) {
          return Err(AuthorizationDenied)
        }
        let (submitted, run) = match
          journal.saved_run_state_locked(self.reference, self.request, reads~) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard !run.cancellation_requested() &&
          run.checkpoint is Some(checkpoint) &&
          checkpoint.artifact.checkpoint_cid == claim.checkpoint_cid &&
          checkpoint.resolution_cid == Some(claim.resolution_cid) &&
          checkpoint.resume_intent_id == Some(claim.intent_id) &&
          checkpoint.state.status == @publication.Resuming &&
          !checkpoint.settlement_only &&
          checkpoint.resume_intent is Some(intent) else {
          return Err(CustodyLost)
        }
        let now = @env.now().reinterpret_as_int64()
        if @checkpoint.decide_resume_fence(intent, claim.claim, now) !=
          @checkpoint.FenceCurrent {
          return Err(Checkpoint(StaleRevision))
        }
        successor(checkpoint, claim, now)
        .bind(next => {
          if next.effect_ledger.length() != checkpoint.effect_ledger.length() {
            journal.save_effect_ledger(run, next, operations~)
          } else {
            journal.save_observed_run(
              { ..run, checkpoint: Some(next), },
              run,
              operations,
            )
          }
        })
        .bind(saved => {
          if @checkpoint.decide_resume_fence(
              intent,
              claim.claim,
              @env.now().reinterpret_as_int64(),
            ) !=
            @checkpoint.FenceCurrent {
            return Err(Checkpoint(StaleRevision))
          }
          restore_native_saved_run_state(submitted, saved, operations.reads).bind(value => {
              guard value.0 is Some(state) else { return Err(CustodyLost) }
              Ok(state)
            },
          )
        })
      },
      reads~,
    )
    .map_err(issue => Journal(issue))
  })
  .map_err(issue => HostAttestationOriginal(issue))
}

///|
priv enum NativeSavedRegisteredEffectRow {
  RegisteredUnsent
  RegisteredUnknown
  RegisteredResponse(NativeClientEffectDispatchClaim)
  RegisteredReceipt(NativeClientEffectDispatchClaim, @effect.EffectItemProgress)
}

///|
async fn NativeLocalEffectResumeOriginal::drive_saved_registered_http_row(
  self : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  policy : NativeLocalRunPolicyBinding,
  controlled : NativeLocalStoreOperation,
  run_id : String,
  member_index : Int32,
  ordinal : Int32,
  row : NativeRegisteredEffectHttpRow,
  saved : NativeSavedRegisteredEffectRow,
  exchange : ((@effect.EffectLedgerEntry) -> @credential_resource.NativeLocalCredentialExchange[
    NativeRegisteredEffectExchangeIssue,
  ])?,
  return_mutation : async () -> Result[
    Unit,
    NativeLocalInitialHostAttestationIssue,
  ] noraise,
  project : async (
    NativeClientEffectDispatchClaim,
    NativeRegisteredEffectSavedResponse,
  ) -> Result[String?, NativeLocalInitialHostAttestationIssue] noraise,
) -> Result[
  NativeFileEffectRowTerminal?,
  NativeLocalInitialHostAttestationIssue,
] {
  self.drive_saved_registered_effect_row(
    original,
    controlled,
    member_index,
    ordinal,
    row.request_cid,
    row.response_bytes,
    saved,
    async fn(locator, key, basis) {
      guard exchange is Some(send) else {
        return Err(HostAttestationUnavailable)
      }
      match
        self.drive_operator_approved_effect_http(
          policy,
          run_id,
          member_index,
          ordinal,
          locator,
          key,
          basis,
          (_, _, _) => {
            Ok({
              authority: row.authority,
              registration: row.registration,
              connection: row.connection,
              revision: row.revision,
              resource: row.resource,
              origin: row.operation.resource_origin,
              invocation_cid: self.invocation_cid,
              request_cid: row.request_cid,
              project: () => Ok(row.request),
            })
          },
          row.response_bytes,
          row.operation,
          send,
          installation={ row, member_index, ordinal, },
          controlled~,
        ) {
        Ok(@effect.Acquired((dispatch, EffectHttpResponseSaved(_)))) =>
          Ok(Some(dispatch))
        Ok(@effect.Acquired((_, EffectHttpUncertain(issue)))) =>
          match issue {
            BodyByteLimit
            | BodyTransport(
              CredentialExchangePhysical(RegisteredExchangePhysical),
            ) => Ok(None)
            // The credential owner records the received outcome and checks
            // return authority before rejecting the response.
            BodyTransport(CredentialExchangeOwner(ResourceRejected(status))) if @connector_io.classify_credential_http_outcome(
                row.operation.verb.connector_method(),
                Received(status),
              )
              is Unknown(Some(_)) => Ok(None)
            _ => Err(HostAttestationUnavailable)
          }
        Ok(
          @effect.Acquired(
            (
              dispatch,
              EffectHttpProvenUnsent(
                CredentialExchangePhysical(RegisteredExchangePhysical),
              ),
            ),
          ),
        ) =>
          return_mutation()
          .bind(_ => {
            self.retain_returned_registered_http_unknown(
              controlled, dispatch, row,
            )
          })
          .map(_ => None)
        Ok(_) => Err(HostAttestationUnavailable)
        Err(issue) => Err(issue)
      }
    },
    async fn(dispatch, saved) noraise {
      guard saved.protocol is @host.HttpOriginal(use_cid, status_code) else {
        return Err(HostAttestationUnavailable)
      }
      project(dispatch, {
        dispatch_key_cid: dispatch.dispatching.dispatch_key_cid,
        request_cid: dispatch.dispatching.canonical_request_cid,
        use_cid,
        status_code,
        body: Bytes::from_array(saved.body.to_array()),
      })
    },
  )
}

///|
/// The acknowledged dispatch stays fenced even when its returned transport
/// proves no send. The same claim and the absence of a response must still
/// hold in the original observation Write before another row may advance.
fn NativeLocalEffectResumeOriginal::retain_returned_registered_http_unknown(
  self : Self,
  controlled : NativeLocalStoreOperation,
  dispatch : NativeClientEffectDispatchClaim,
  row : NativeRegisteredEffectHttpRow,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  guard self.action is Some(Claimed(claim)) &&
    self.effect_http_observation_writer(Some(controlled)) is Some(retain) else {
    return Err(HostAttestationUnavailable)
  }
  retain((journal, operations, _) => {
    guard self.authority_current(resume_write=true, require_uncancelled=true) &&
      self.configured_effect_target_current({
        principal: self.principal,
        connection: row.connection,
        resource: row.resource,
        operation: "effect",
      })
      is Ok(true) else {
      return Err(AuthorizationDenied)
    }
    journal
    .record_effect_row_unknown_with_operations(
      dispatch,
      operations,
      recovered=(claim, () => @env.now().reinterpret_as_int64()),
    )
    .map(_ => ())
  })
}

///|
/// Keep the same approved row, saved response and terminal receipt across
/// physical implementations. Only an original unsent row can enter dispatch.
async fn NativeLocalEffectResumeOriginal::drive_saved_registered_effect_row(
  self : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  controlled : NativeLocalStoreOperation,
  member_index : Int32,
  ordinal : Int32,
  canonical_request_cid : String,
  response_bytes : Int32,
  saved : NativeSavedRegisteredEffectRow,
  dispatch_unsent : async (
    @effect.LogicalItemLocator,
    @effect.EffectDispatchKey,
    @effect.EffectLedgerBasis,
  ) -> Result[
    NativeClientEffectDispatchClaim?,
    NativeLocalInitialHostAttestationIssue,
  ],
  project : async (
    NativeClientEffectDispatchClaim,
    @host.ClientEffectJournalResponse,
  ) -> Result[String?, NativeLocalInitialHostAttestationIssue] noraise,
) -> Result[
  NativeFileEffectRowTerminal?,
  NativeLocalInitialHostAttestationIssue,
] {
  let (locator, key, basis) = match
    self.with_approved_effect_read(
      () => {
        self.prepare_application_file_row_in_original_read(
          member_index, ordinal, canonical_request_cid,
        )
      },
      controlled~,
    ) {
    Ok(value) => value
    Err(HostAttestationUnavailable) =>
      return Err(HostAttestationRow(BasisOriginalUnavailable))
    Err(issue) => return Err(issue)
  }
  let terminal = (
    pair : (@publication.PublicationContract, @effect.EffectLedgerEntry),
  ) => {
    let (receipt, head) = pair
    Some({ member_index, ordinal, locator, key, basis, head, receipt, })
  }
  let dispatch = match saved {
    RegisteredUnknown => return Ok(None)
    RegisteredReceipt(dispatch, _) =>
      return self
        .with_saved_effect_receipt_read(dispatch, controlled, (
          operations,
          current,
        ) => {
          dispatch.journal
          .read_effect_row_receipt(
            dispatch,
            original.preview,
            member_index,
            ordinal,
            locator,
            key,
            canonical_request_cid,
            current,
            response_bytes,
            operations,
          )
          .bind(receipt => {
            match receipt {
              Some(value) => Ok(value)
              None => Err(CustodyLost)
            }
          })
        })
        .map(terminal)
    RegisteredResponse(dispatch) => dispatch
    RegisteredUnsent =>
      match dispatch_unsent(locator, key, basis) {
        Ok(Some(dispatch)) => dispatch
        Ok(None) => return Ok(None)
        Err(issue) => return Err(issue)
      }
  }
  let response = match
    self.with_saved_effect_receipt_read(dispatch, controlled, (
      operations,
      current,
    ) => {
      guard require_client_effect_receipt_binding(
          self.record,
          dispatch,
          original.preview,
          member_index,
          ordinal,
          locator,
          key,
          canonical_request_cid,
        )
        is Ok(_) else {
        return Err(Checkpoint(InvalidMaterial))
      }
      dispatch.journal
      .read_original_effect_row_response(
        dispatch, current, response_bytes, operations,
      )
      .bind(response => {
        guard response is Some(response) else { return Err(CustodyLost) }
        Ok(response)
      })
    }) {
    Ok(response) => response
    Err(issue) => return Err(issue)
  }
  let outcome = match project(dispatch, response) {
    Ok(Some(outcome)) => outcome
    Ok(None) => {
      // Keep the raw response and the exact unknown row. The Set frontier
      // decides whether any remaining row may send.
      guard self.effect_http_observation_writer(Some(controlled))
        is Some(retain) else {
        return Err(HostAttestationUnavailable)
      }
      return retain(
        write_native_effect_http_unknown(
          dispatch,
          self.effect_http_unknown_continuation(locator),
          complete_only_if_cancelled=true,
        ),
      ).map(_ => None)
    }
    Err(issue) => return Err(issue)
  }
  self
  .with_saved_effect_receipt_read(dispatch, controlled, (operations, current) => {
    dispatch.journal.record_effect_row_receipt_with_operations(
      dispatch,
      original.preview,
      member_index,
      ordinal,
      locator,
      key,
      canonical_request_cid,
      outcome,
      current,
      response_bytes,
      operations,
    )
  })
  .map(terminal)
}
