///|
priv enum NativeRegisteredEffectExchangeIssue {
  RegisteredExchangePhysical
  RegisteredExchangeFenced
  RegisteredExchangeResource
}

///|
/// The transport's own gate distinguishes an authority refusal from an
/// exchange that returned without sending or receiving the mutation.
fn[Cause] observe_registered_effect_exchange(
  send : @credential_resource.NativeLocalCredentialExchange[Cause],
) -> @credential_resource.NativeLocalCredentialExchange[
  NativeRegisteredEffectExchangeIssue,
] {
  async fn(request, current) noraise {
    let mut fenced = false
    let observed = send(request, () => {
      let permitted = current()
      if !permitted {
        fenced = true
      }
      permitted
    })
    match observed {
      Ok(response) => Ok(response)
      Err(@effect.DefinitelyNotSent(_)) =>
        Err(
          @effect.DefinitelyNotSent(
            if fenced {
              RegisteredExchangeFenced
            } else {
              RegisteredExchangePhysical
            },
          ),
        )
      Err(@effect.PossiblySent(_)) =>
        Err(
          @effect.PossiblySent(
            if fenced {
              RegisteredExchangeFenced
            } else {
              RegisteredExchangePhysical
            },
          ),
        )
    }
  }
}

///|
fn registered_effect_transport_unresolved(
  issue : @effect.EffectSendFailure[
    @credential_resource.NativeLocalCredentialExchangeIssue[
      NativeRegisteredEffectExchangeIssue,
    ],
  ],
) -> Bool {
  match issue {
    @effect.DefinitelyNotSent(
      CredentialExchangePhysical(RegisteredExchangePhysical),
    )
    | @effect.PossiblySent(
      CredentialExchangePhysical(RegisteredExchangePhysical),
    ) => true
    _ => false
  }
}

///|
fn NativeDirectEffectTransportIssue::application_issue(
  self : Self,
) -> NativeLocalSavedEffectAnswerIssue {
  match self {
    DirectEffectAuthority(issue) => SavedEffectAnswerResume(issue)
    DirectEffectIssuer(Adoption(issue)) => SavedEffectAnswerAdoption(issue)
    DirectEffectIssuer(Authorization(issue)) =>
      SavedEffectAnswerResume(HostAttestationAuthorization(issue))
    DirectEffectIssuer(_) =>
      SavedEffectAnswerResume(HostAttestationJournal(AuthorizationDenied))
    DirectEffectResource(CredentialExchangeOwner(issue)) =>
      SavedEffectAnswerResume(HostAttestationCredential(issue))
    DirectEffectResource(
      CredentialExchangePhysical(
        RegisteredExchangePhysical
        | RegisteredExchangeFenced
        | RegisteredExchangeResource,
      ),
    ) => SavedEffectAnswerResume(HostAttestationUnavailable)
    DirectEffectPhysicalScope(issue) => SavedEffectAnswerStoreOperation(issue)
  }
}

///|
priv enum NativeDirectEffectTransportIssue {
  DirectEffectAuthority(NativeLocalInitialHostAttestationIssue)
  DirectEffectIssuer(NativeLocalCredentialIssuerIssue)
  DirectEffectResource(
    @credential_resource.NativeLocalCredentialExchangeIssue[
      NativeRegisteredEffectExchangeIssue,
    ],
  )
  DirectEffectPhysicalScope(NativeLocalStoreOperationIssue)
}

///|
/// The checked registration owns the target. Read the adopted Account inside
/// the original Host scope for every physical gate that can race revocation.
fn NativeLocalRunPolicyBinding::allow_direct_effect_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  preview_cid : String,
  account_cid : String,
  connection : String,
  resource : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let context_cid = @host.client_request_authority_scope_cid(request)
  guard self.effect_commit_account_in_original_read(capture, request)
    is Some(account) &&
    account.configuration_cid() == account_cid else {
    return Err(AuthorizationDenied)
  }
  let tuple : @authorization.AccessTuple = {
    principal: self.principal,
    connection,
    resource,
    operation: "effect",
  }
  @authorization.bind_dispatch_authorization(
    account,
    tuple,
    EffectCommit,
    preview_cid,
    context_cid,
    delegated_action=operator_effect_answer(
      self.operator_effect_policy(),
      account,
      tuple,
      preview_cid,
      context_cid,
    ),
  )
  .map(_ => ())
  .map_err(_ => AuthorizationDenied)
}

///|
priv struct NativeDirectRegisteredDelivery {
  installation : NativeLocalAdoptedHttpsEffectDocuments
  site : NativeRegisteredCreateSite
  resource : String
  revision : String
  runtime : NativeLocalPackagedRuntime
  close_key : NativeLocalHttpSourceCleanup
  diagnostic_ceiling : Int32
  transport : NativeRegisteredCreateTransport[Unit]
  credential : @credential_resource.NativeCredentialMaterial
  mutation_slot : Int32
  mutation_operation : String?
  first_row_check_slot : Int32
  confirmation_slot : Int32?
  return_observation : async () -> Bool noraise
}

///|
fn NativeRegisteredCreateSubmission::direct_delivery(
  self : Self,
) -> NativeDirectRegisteredDelivery {
  {
    installation: self.plan.installation,
    site: self.plan.site,
    resource: self.plan.codec.resource,
    revision: self.plan.codec.revision,
    runtime: self.runtime,
    close_key: self.close_key,
    diagnostic_ceiling: self.diagnostic_ceiling,
    transport: self.transport,
    credential: HostResolver,
    mutation_slot: NativeRegisteredCreateRowRole::Mutation.slot(),
    mutation_operation: None,
    first_row_check_slot: NativeRegisteredCreateRowRole::BeforeMutationRead.slot(),
    confirmation_slot: Some(
      NativeRegisteredCreateRowRole::ConfirmationRead.slot(),
    ),
    return_observation: () => self.return_observation(),
  }
}

///|
fn NativeRegisteredMutationSubmission::direct_delivery(
  self : Self,
) -> NativeDirectRegisteredDelivery {
  let original = self.plan.original
  {
    installation: original.installation,
    site: original.site,
    resource: original.selection.resource,
    revision: original.codec.revision,
    runtime: self.runtime,
    close_key: self.close_key,
    diagnostic_ceiling: self.diagnostic_ceiling,
    transport: self.transport,
    credential: original.site.mutation_credential(),
    mutation_slot: 2,
    mutation_operation: Some(original.codec.recipe.operation),
    first_row_check_slot: 3 + original.codec.target_read_recipes.length(),
    confirmation_slot: None,
    return_observation: () => self.return_observation(),
  }
}

///|
fn NativeDirectRegisteredDelivery::prepare_direct_effect_grant(
  self : Self,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  scope : @credential_resource.NativeCredentialScope,
  authorize : (NativeLocalJournalCapture) -> Bool,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[
  (@credential_resource.NativeInitialEffectGrant, () -> Bool),
  NativeDirectEffectTransportIssue,
] {
  let denied = DirectEffectAuthority(
    HostAttestationJournal(AuthorizationDenied),
  )
  guard self.installation.issuer is Some((name, retained)) else {
    return Err(denied)
  }
  let host = policy.host
  match
    operation.with_original_source_control_read(capture => {
      guard authorize(capture) else { return Err(denied) }
      let (file, selection) = match
        host.read_credential_issuer_selection(
          name,
          policy.principal,
          policy.connection,
        ) {
        Ok(value) => value
        Err(issue) => return Err(DirectEffectIssuer(issue))
      }
      let site = self.site.credential
      guard file.body == retained &&
        selection.issuer_authority == site.issuer &&
        @values.timestamp_epoch_milliseconds(selection.expires_at)
        is Some(expires) else {
        return Err(denied)
      }
      let binding = match
        host.bind_selected_credential_issuer(
          policy.crypto,
          file,
          selection,
          policy.principal,
          policy.connection,
          policy.scope,
          scope.dispatch_request_cid,
          capture=Some(capture),
        ) {
        Ok(value) => value
        Err(issue) => return Err(DirectEffectIssuer(issue))
      }
      self.close_key
      .bind_read_key(
        capture,
        site,
        Installed(None),
        policy.crypto,
        self.diagnostic_ceiling,
        primitives?,
      )
      .map_err(issue => DirectEffectAuthority(HostAttestationOriginal(issue)))
      .bind(issuer => {
        issuer
        .prepare_initial_effect_grant(scope, expires)
        .map_err(issue => DirectEffectResource(CredentialExchangeOwner(issue)))
      })
      .map(grant => {
        // Issuer/key lending calls the Host. Account revocation or new ledger
        // ownership can occur before the credential claim or HTTP request.
        let current = () => {
          operation.with_original_source_control_read(original => {
            authorize(original) &&
            binding.require_current(
              host,
              scope.dispatch_request_cid,
              capture=Some(original),
            )
            is Ok(_)
          })
          is Ok(true)
        }
        (grant, current)
      })
    }) {
    Ok(value) => value
    Err(issue) => Err(DirectEffectAuthority(HostAttestationOriginal(issue)))
  }
}

///|
async fn NativeDirectRegisteredDelivery::observe_direct_effect_mutation(
  self : Self,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  first : NativeClientWorkFirstStart,
  invocation_cid : String,
  row : NativeRegisteredEffectHttpRow,
  dispatch : @effect.EffectLedgerEntry,
  dispatch_current : (NativeLocalJournalCapture) -> Bool,
  exchange : @credential_resource.NativeLocalCredentialExchange[
    NativeRegisteredEffectExchangeIssue,
  ],
  stop : () -> Unit,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[
  @connector_io.Receipt,
  @effect.EffectSendFailure[NativeDirectEffectTransportIssue],
] noraise {
  let site = self.site.credential
  let refused = @effect.DefinitelyNotSent(
    DirectEffectAuthority(HostAttestationJournal(AuthorizationDenied)),
  )
  guard dispatch.state is @effect.Dispatching &&
    dispatch.attempt_sequence == 1L &&
    dispatch.canonical_request_cid == row.request_cid &&
    dispatch.dispatch_key_cid == row.dispatch_key_cid &&
    dispatch.logical_request_scope_cid ==
    @host.client_request_scope_cid(first.request) &&
    policy.principal == self.installation.principal &&
    row.registration == self.installation.registration &&
    row.connection == self.site.connection &&
    row.authority == site.issuer &&
    row.resource == self.resource &&
    row.revision == self.revision &&
    row.operation.credential == self.credential &&
    row.operation.resource_origin == self.site.origin &&
    row.operation.operation == row.request.operation &&
    row.operation.path == row.request.path &&
    row.request.matches_operation_method(row.operation.verb, true) &&
    @scalar.utf8_length_within(
      row.request.body,
      row.operation.max_request_bytes,
    )
    is Some(_) &&
    self.runtime.runtime_bundle_cid() is Ok(runtime_cid) else {
    return Err(refused)
  }
  let scope : @credential_resource.NativeCredentialScope = {
    principal: policy.principal,
    namespace_id: site.namespace_id,
    environment: site.environment,
    site_key: site.site_key,
    site_generation: site.site_generation,
    runtime_bundle_cid: runtime_cid,
    connector_registration: row.registration,
    connector_revision: row.revision,
    resource_origin: row.operation.resource_origin,
    operation: row.operation.operation,
    run_invocation_cid: invocation_cid,
    task_attempt: 1,
    dispatch_request_cid: dispatch.cid,
  }
  let mut observed = None
  operation.with_original_controlled_work(
    site.namespace_id,
    @host.client_request_authority_scope_cid(first.request),
    first.definition_cid,
    async fn() noraise {
      let (grant, current) = match
        self.prepare_direct_effect_grant(
          operation, policy, scope, dispatch_current, primitives,
        ) {
        Ok(value) => value
        Err(issue) => return Err(@effect.DefinitelyNotSent(issue))
      }
      let result = grant
        .observe_initial_effect_exchange(
          row.operation,
          @utf8.encode(row.request.body),
          current,
          exchange,
        )
        .map(value => value.http_receipt())
        .map_err(issue => {
          match issue {
            @effect.DefinitelyNotSent(cause) =>
              @effect.DefinitelyNotSent(DirectEffectResource(cause))
            @effect.PossiblySent(cause) =>
              @effect.PossiblySent(DirectEffectResource(cause))
          }
        })
      observed = Some(result)
      result
    },
    issue => {
      let cause = DirectEffectPhysicalScope(issue)
      match observed {
        Some(Ok(_) | Err(@effect.PossiblySent(_))) =>
          @effect.PossiblySent(cause)
        _ => @effect.DefinitelyNotSent(cause)
      }
    },
    stop=Some(stop),
  )
}

///|
/// The decoder selects this confirmation only from the durable mutation
/// response. The credential service still uses the existing declared read.
async fn NativeDirectRegisteredDelivery::confirm_direct_effect_response(
  self : Self,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  first : NativeClientWorkFirstStart,
  invocation_cid : String,
  original : NativeRegisteredEffectHttpRow,
  response : NativeRegisteredEffectSavedResponse,
  confirmation : NativeRegisteredEffectRead[
    NativeRegisteredEffectObservation[String],
    Unit,
  ],
  require_original : (NativeLocalJournalCapture) -> Bool,
  exchange : @credential_resource.NativeLocalCredentialExchange[
    NativeRegisteredEffectExchangeIssue,
  ],
  stop : () -> Unit,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[String?, NativeLocalInitialHostAttestationIssue] noraise {
  let read = confirmation.operation
  let request = confirmation.request
  let origin = self.site.origin
  let body = @utf8.encode(request.body)
  guard response.request_cid == original.request_cid &&
    response.dispatch_key_cid == original.dispatch_key_cid &&
    @credential.local_credential_request_body_cid(body) is Ok(body_cid) &&
    registered_effect_confirmation_request_cid(
      response.use_cid,
      origin,
      request,
      body_cid,
    )
    is Some(confirmation_cid) &&
    read.resource_origin == origin else {
    return Err(HostAttestationJournal(AuthorizationDenied))
  }
  self
  .observe_direct_effect_read(
    operation, policy, first, invocation_cid, confirmation_cid, confirmation, require_original,
    exchange, stop, primitives,
  )
  .bind(projected => {
    match projected {
      Some(value) => observe_registered_effect_projection(Ok(value))
      None => Ok(None)
    }
  })
}

///|
async fn[Reply] NativeDirectRegisteredDelivery::observe_direct_effect_read(
  self : Self,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  first : NativeClientWorkFirstStart,
  invocation_cid : String,
  observation_cid : String,
  observation : NativeRegisteredEffectRead[Reply, Unit],
  require_original : (NativeLocalJournalCapture) -> Bool,
  exchange : @credential_resource.NativeLocalCredentialExchange[
    NativeRegisteredEffectExchangeIssue,
  ],
  stop : () -> Unit,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[Reply?, NativeLocalInitialHostAttestationIssue] noraise {
  let read = observation.operation
  let request = observation.request
  let origin = self.site.origin
  guard read.resource_origin == origin &&
    read.operation == request.operation &&
    read.path == request.path &&
    read.credential == self.credential &&
    request.matches_operation_method(read.verb, false) &&
    @connector_io.credential_request_target(request.path) is Some(target) &&
    self.runtime.runtime_bundle_cid() is Ok(runtime_cid) else {
    return Err(HostAttestationJournal(AuthorizationDenied))
  }
  let site = self.site.credential
  let scope : @credential_resource.NativeCredentialScope = {
    principal: policy.principal,
    namespace_id: site.namespace_id,
    environment: site.environment,
    site_key: site.site_key,
    site_generation: site.site_generation,
    runtime_bundle_cid: runtime_cid,
    connector_registration: self.installation.registration,
    connector_revision: self.revision,
    resource_origin: origin,
    operation: read.operation,
    run_invocation_cid: invocation_cid,
    task_attempt: 1,
    dispatch_request_cid: observation_cid,
  }
  let read_current = capture => {
    require_original(capture) &&
    policy.effect_target_read_current(
      capture,
      first.request,
      self.site.connection,
      observation.resource,
      first.target_reads,
    )
  }
  operation.with_original_controlled_work(
    site.namespace_id,
    @host.client_request_authority_scope_cid(first.request),
    first.definition_cid,
    async fn() noraise {
      let (grant, current) = match
        self.prepare_direct_effect_grant(
          operation, policy, scope, read_current, primitives,
        ) {
        Ok(value) => value
        Err(DirectEffectAuthority(issue)) => return Err(issue)
        Err(DirectEffectResource(CredentialExchangeOwner(issue))) =>
          return Err(HostAttestationCredential(issue))
        Err(_) => return Err(HostAttestationUnavailable)
      }
      match
        grant.observe_initial_effect_confirmation(
          read,
          { route: ExactPath, target, },
          @utf8.encode(request.body),
          current,
          exchange,
        ) {
        Ok(value) =>
          operation
          .with_original_source_control_read(capture => {
            if !read_current(capture) {
              return Err(HostAttestationJournal(AuthorizationDenied))
            }
            (observation.project)(value).map(projected => Some(projected))
          })
          .map_err(registered_effect_read_issue)
          .bind(result => result)
        Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(issue))) =>
          Err(HostAttestationCredential(issue))
        Err(issue) if registered_effect_transport_unresolved(issue) => Ok(None)
        Err(_) => Err(HostAttestationUnavailable)
      }
    },
    _ => HostAttestationUnavailable,
    stop=Some(stop),
  )
}
