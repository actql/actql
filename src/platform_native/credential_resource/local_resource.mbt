///|
/// The shared HTTP receipt keeps the response values. The original response
/// also carries header occurrence counts for singleton-header decisions.
pub fn NativeCredentialResponse::http_receipt(self : Self) -> @io.Receipt {
  {
    use_cid: self.use_cid,
    response: {
      accepted: @io.http_status_succeeded(self.status),
      status: self.status,
      body: self.body,
      headers: self.headers.map(header => (header.name, header.value)),
    },
  }
}

///|
/// An explicit trusted Local Host installation over the same credential
/// resource service, database, clock and use/outcome custody. It supplies no
/// Remote authorization and cannot create a secret, grant or Run permission.
pub fn install_native_local_credential_resource_service(
  database : @sqlite.Database,
  client : @http.Client,
  operations : Array[NativeCredentialOperation],
  authorize : (NativeLocalCredentialAuthorization) -> Bool,
) -> Result[NativeCredentialResourceService, NativeCredentialResourceIssue] {
  install_native_credential_resource_service_with_clock(
    database,
    Some(client),
    operations,
    _ => false,
    () => @env.now().reinterpret_as_int64(),
    authorize_local=Some(authorize),
  )
}

///|
/// Local requires a current guard at its public send boundary. Trusted Host
/// assembly must check its original opaque execution claim and cancellation
/// fence in that guard; a Bool callback is not itself such a claim. The exact
/// isolated transport body must match the original typed Local grant.
pub fn call_native_local_credential_resource_guarded_request_at_path(
  service : NativeCredentialResourceService,
  grant : @credential.LocalCredentialGrant,
  use_id : String,
  scope : @credential.LocalCredentialScope,
  verb : @http.NativeHttpMethod,
  expected_path : String,
  body : Bytes,
  current : () -> Bool,
) -> Result[NativeCredentialResponse, NativeCredentialResourceIssue] {
  call_native_credential_resource_owned_scope(
    service,
    LocalGrant(grant),
    use_id,
    LocalScope(scope),
    Some(expected_path),
    verb,
    body,
    Some(current),
  )
}

///|
/// Observe the saved original use through current query/return authorization.
/// This never claims another ordinal or invokes the Provider. A claimed or
/// unknown use is not inferred to be unsent or safe to retry.
pub fn query_native_local_credential_use(
  service : NativeCredentialResourceService,
  grant : @credential.LocalCredentialGrant,
  use_id : String,
  scope : @credential.LocalCredentialScope,
) -> Result[NativeCredentialUseStatus, NativeCredentialResourceIssue] {
  query_native_owned_credential_use(
    service,
    LocalGrant(grant),
    use_id,
    LocalScope(scope),
  )
}

///|
pub fn revoke_native_local_credential_grant(
  service : NativeCredentialResourceService,
  grant : @credential.LocalCredentialGrant,
) -> Result[Unit, NativeCredentialResourceIssue] {
  revoke_native_owned_credential_grant(
    service,
    @credential.local_credential_grant_cid(grant),
  )
}

///|
/// Open the same Local credential Owner for a supplied physical exchange.
/// This does not select a Native HTTP library, claim a use or access a secret.
pub fn install_native_local_credential_exchange_service(
  database : @sqlite.Database,
  operations : Array[NativeCredentialOperation],
  authorize : (NativeLocalCredentialAuthorization) -> Bool,
  signed_patch~ : Bool = false,
) -> Result[NativeCredentialResourceService, NativeCredentialResourceIssue] {
  install_native_credential_resource_service_with_clock(
    database,
    None,
    operations,
    _ => false,
    () => @env.now().reinterpret_as_int64(),
    host_resolver=true,
    signed_patch~,
    authorize_local=Some(authorize),
  )
}

///|
/// Only the physical values for one original credential use. The configured
/// secret remains the installed adapter's responsibility.
pub(all) struct NativeLocalCredentialExchangeRequest {
  grant_cid : String
  use_cid : String
  local_scope : @credential.LocalCredentialScope?
  verb : @http.NativeHttpMethod
  operation : String
  max_request_bytes : Int32
  url : String
  path : String
  body : Bytes
  credential : NativeCredentialMaterial
  expires_at_milliseconds : Int64
  request_headers : @io.CredentialRequestHeaders?
  response_headers : @io.CredentialResponseHeaderNames?
}

///|
/// Format the exact registered request in the common physical HTTP shape.
pub fn NativeLocalCredentialExchangeRequest::bounded_http_request(
  self : Self,
  max_response_bytes : Int32,
) -> @io.Request {
  {
    operation: self.operation,
    verb: self.verb.connector_method(),
    path: self.path,
    headers: @http.native_credential_request_headers(
      self.request_headers,
      self.verb,
    ).map(header => (header.name, header.value)),
    response_headers: self.response_headers
    .map(names => names.names())
    .unwrap_or([]),
    body: self.body,
    max_request_bytes: self.max_request_bytes,
    max_response_bytes,
  }
}

///|
pub(all) enum NativeLocalCredentialExchangeIssue[Cause] {
  CredentialExchangeOwner(NativeCredentialResourceIssue)
  CredentialExchangePhysical(Cause)
}

///|
pub type NativeLocalCredentialExchange[Cause] = async (
  NativeLocalCredentialExchangeRequest,
  () -> Bool,
) -> Result[@http.NativeHttpResponse, @effect.EffectSendFailure[Cause]] noraise

///|
/// Reuse the Native owner's original operation, durable use, authorization,
/// outcome and disclosure. The awaited callback performs only one physical
/// request and must check the supplied guard after resolving the secret.
pub async fn[Cause] observe_native_local_credential_exchange(
  service : NativeCredentialResourceService,
  grant : @credential.LocalCredentialGrant,
  use_id : String,
  scope : @credential.LocalCredentialScope,
  body : Bytes,
  current : () -> Bool,
  exchange : NativeLocalCredentialExchange[Cause],
  exact_read? : @io.CredentialRequestTarget,
  allow_missing_target~ : Bool = false,
) -> Result[
  NativeCredentialResponse,
  @effect.EffectSendFailure[NativeLocalCredentialExchangeIssue[Cause]],
] noraise {
  observe_native_owned_credential_exchange(
    service,
    LocalGrant(grant),
    use_id,
    LocalScope(scope),
    match exact_read {
      Some(original) => ExactLocalRead(original)
      None => FixedPath(scope.request_path)
    },
    body,
    current,
    exchange,
    allow_missing_target~,
    observe_body=_ => (),
  ).map(value => value.0)
}

///|
/// A connector's adopted Source uses the existing signed grant and original-use
/// journal. Only the guarded physical request is supplied by the runtime.
pub async fn[Cause, Observation] observe_native_remote_credential_exchange(
  service : NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : NativeCredentialScope,
  target : @io.CredentialReadTarget,
  body : Bytes,
  current : () -> Bool,
  exchange : NativeLocalCredentialExchange[Cause],
  observe_body : (Bytes) -> Observation,
  allow_missing_target~ : Bool = false,
) -> Result[
  (NativeCredentialResponse, Observation),
  @effect.EffectSendFailure[NativeLocalCredentialExchangeIssue[Cause]],
] noraise {
  observe_native_owned_credential_exchange(
    service,
    RemoteGrant(grant),
    use_id,
    RemoteScope(scope),
    DeclaredReadTarget(target),
    body,
    current,
    exchange,
    allow_missing_target=allow_missing_target && target.route is ExactPath,
    observe_body~,
  )
}

///|
pub struct NativeInitialEffectGrant {
  database : @sqlite.Database
  scope : NativeCredentialScope
  grant : @credential.RemoteCredentialGrant
}

///|
/// Sign and verify on the same original Read that lends the adopted key.
/// The physical use is claimed by the existing exchange after that Read returns.
pub fn NativeSourceReadCredentialIssuer::prepare_initial_effect_grant(
  self : Self,
  scope : NativeCredentialScope,
  valid_until : Int64,
) -> Result[NativeInitialEffectGrant, NativeCredentialResourceIssue] {
  self
  .sign_operation_grant(scope, 1, valid_until=Some(valid_until))
  .map(pair => { database: self.database, scope, grant: pair.0, })
}

///|
/// The fixed operation and exact body are checked by the ordinary resource
/// service. Its durable use remains the fence for repeat I/O.
pub async fn[Cause] NativeInitialEffectGrant::observe_initial_effect_exchange(
  self : Self,
  operation : NativeCredentialOperation,
  body : Bytes,
  current : () -> Bool,
  exchange : NativeLocalCredentialExchange[Cause],
) -> Result[
  NativeCredentialResponse,
  @effect.EffectSendFailure[NativeLocalCredentialExchangeIssue[Cause]],
] noraise {
  if operation.verb is @http.Get {
    return Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(AccessDenied)))
  }
  self.observe_initial_effect_operation_request(
    operation,
    FixedPath(operation.path),
    body,
    current,
    exchange,
  )
}

///|
/// The response-selected confirmation uses the same retained grant scope and
/// an ordinary declared read.
pub async fn[Cause] NativeInitialEffectGrant::observe_initial_effect_confirmation(
  self : Self,
  operation : NativeCredentialOperation,
  target : @io.CredentialReadTarget,
  body : Bytes,
  current : () -> Bool,
  exchange : NativeLocalCredentialExchange[Cause],
) -> Result[
  NativeCredentialResponse,
  @effect.EffectSendFailure[NativeLocalCredentialExchangeIssue[Cause]],
] noraise {
  self.observe_initial_effect_operation_request(
    operation,
    DeclaredReadTarget(target),
    body,
    current,
    exchange,
  )
}

///|
async fn[Cause] NativeInitialEffectGrant::observe_initial_effect_operation_request(
  self : Self,
  operation : NativeCredentialOperation,
  target : NativeCredentialTargetSelection,
  body : Bytes,
  current : () -> Bool,
  exchange : NativeLocalCredentialExchange[Cause],
) -> Result[
  NativeCredentialResponse,
  @effect.EffectSendFailure[NativeLocalCredentialExchangeIssue[Cause]],
] noraise {
  if !current() {
    return Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(AccessDenied)))
  }
  let grant = self.grant
  let grant_cid = @credential.credential_grant_cid(grant)
  let service = match
    install_native_credential_resource_service_with_clock(
      self.database,
      None,
      [operation],
      original => {
        original.grant_cid == grant_cid &&
        original.request is Some(request) &&
        request.verb == operation.verb &&
        request.path == operation.path &&
        request.body == body &&
        current()
      },
      () => @env.now().reinterpret_as_int64(),
      host_resolver=true,
      signed_patch=target is FixedPath(_),
    ) {
    Ok(service) => service
    Err(issue) =>
      return Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(issue)))
  }
  observe_native_owned_credential_exchange(
    service,
    RemoteGrant(grant),
    self.scope.dispatch_request_cid,
    RemoteScope(self.scope),
    target,
    body,
    current,
    exchange,
    allow_missing_target=false,
    observe_body=_ => (),
  ).map(value => value.0)
}

///|
async fn[Cause, Observation] observe_native_owned_credential_exchange(
  service : NativeCredentialResourceService,
  grant : NativeOwnedCredentialGrant,
  use_id : String,
  scope : NativeOwnedCredentialScope,
  target : NativeCredentialTargetSelection,
  body : Bytes,
  current : () -> Bool,
  exchange : NativeLocalCredentialExchange[Cause],
  allow_missing_target~ : Bool,
  observe_body~ : (Bytes) -> Observation,
) -> Result[
  (NativeCredentialResponse, Observation),
  @effect.EffectSendFailure[NativeLocalCredentialExchangeIssue[Cause]],
] noraise {
  guard owned_operation_for(service, scope) is Some(configured) else {
    return Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(AccessDenied)))
  }
  let verb = configured.verb
  let prepared = match
    prepare_native_credential_resource_owned_scope(
      service,
      grant,
      use_id,
      scope,
      target,
      verb,
      body,
      Some(current),
    ) {
    Ok(value) => value
    Err(UseAlreadyClaimed) =>
      return Err(
        @effect.PossiblySent(CredentialExchangeOwner(UseAlreadyClaimed)),
      )
    Err(issue) =>
      return Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(issue)))
  }
  let original = prepared.request
  let operation = prepared.operation
  let request : NativeLocalCredentialExchangeRequest = {
    grant_cid: prepared.grant_cid,
    use_cid: prepared.use_cid,
    local_scope: match scope {
      LocalScope(bound) => Some(bound)
      RemoteScope(_) | PreparationScope(_) | SigningScope(_) => None
    },
    verb,
    operation: operation.operation,
    max_request_bytes: operation.max_request_bytes,
    url: operation.resource_origin + operation.path,
    path: operation.path,
    body: Bytes::from_array(original.body.to_array()),
    credential: operation.credential,
    expires_at_milliseconds: prepared.expires_at,
    request_headers: operation.request_headers,
    response_headers: operation.response_headers,
  }
  let still_current = () => {
    let permitted = authorize_owned_credential(service, prepared.scope, {
        stage: "send",
        grant_cid: prepared.grant_cid,
        use_cid: Some(prepared.use_cid),
        request: Some({
          ..original,
          body: Bytes::from_array(original.body.to_array()),
        }),
      }) &&
      current()
    permitted &&
    observe_trusted_clock(service) is Ok(at) &&
    native_credential_grant_revoked(service, prepared.grant_cid) is Ok(false) &&
    read_owned_credential_use(
      service,
      prepared.grant,
      prepared.use_id,
      target=Some(target),
    )
    is Ok(original) &&
    owned_credential_use_cid(original) == prepared.use_cid &&
    authorize_owned_credential_use(
      prepared.credential_use,
      at,
      false,
      prepared.scope,
    )
    is Ok(_)
  }
  match exchange(request, still_current) {
    Ok(response) => {
      let observed = observe_body(response.body)
      finish_native_credential_resource_response(
        service,
        prepared,
        response,
        allow_missing_target~,
        allow_read_retry=target is DeclaredReadTarget(_),
      )
      .map(receipt => (receipt, observed))
      .map_err(issue => @effect.PossiblySent(CredentialExchangeOwner(issue)))
    }
    Err(@effect.DefinitelyNotSent(cause)) =>
      match
        finish_native_credential_resource_failure(
          service,
          prepared,
          evidence=@io.DefinitelyNotSent,
        ) {
        Ok(_) =>
          Err(@effect.DefinitelyNotSent(CredentialExchangePhysical(cause)))
        Err(issue) =>
          Err(@effect.DefinitelyNotSent(CredentialExchangeOwner(issue)))
      }
    Err(@effect.PossiblySent(cause)) =>
      match finish_native_credential_resource_failure(service, prepared) {
        Ok(_) => Err(@effect.PossiblySent(CredentialExchangePhysical(cause)))
        Err(issue) => Err(@effect.PossiblySent(CredentialExchangeOwner(issue)))
      }
  }
}

///|
/// Adapt the existing Native HTTPS client to the same guarded physical port.
/// Credential resolution and the entry check happen inside the original client.
pub fn native_credential_http_exchange(
  client : @http.Client,
  max_secret_bytes : Int32,
  adopted_ca~ : Bytes? = None,
  max_response_bytes~ : Int32? = None,
  direct_origin~ : Bool = false,
  resolve_secret~ : (() -> Bytes?)? = None,
  authentication~ : @io.RestAuth = @io.rest_bearer_auth(),
  acquired_secret~ : Bytes? = None,
  keyed_deadline~ : Bool = false,
) -> (NativeLocalCredentialExchangeRequest, () -> Bool) -> Result[
  @http.NativeHttpResponse,
  @effect.EffectSendFailure[@http.NativeHttpIssue],
] {
  (request, current) => {
    let credential : @http.NativeHttpBearer = match
      (acquired_secret, request.credential) {
      (Some(token), _) => AcquiredHeaderValue(token)
      (None, SecretFile(path)) => BearerFile(path)
      (None, HostResolver) => {
        guard resolve_secret is Some(resolve) && resolve() is Some(secret) else {
          return Err(@effect.DefinitelyNotSent(@http.CredentialUnavailable))
        }
        ResolvedBearer(secret)
      }
    }
    let entered = Ref(false)
    let observed = client.request_with_bearer(
      request.verb,
      request.url,
      @http.native_credential_request_headers(
        request.request_headers,
        request.verb,
      ),
      request.body,
      credential,
      request.expires_at_milliseconds,
      request_target=@io.credential_request_target(request.path),
      response_headers=request.response_headers,
      max_secret_bytes~,
      max_response_bytes~,
      adopted_ca~,
      direct_origin~,
      authentication~,
      keyed_deadline~,
      before_send=() => {
        let permitted = current()
        entered.val = permitted
        permitted
      },
    )
    observed.map_err(issue => {
      if entered.val {
        @effect.PossiblySent(issue)
      } else {
        @effect.DefinitelyNotSent(issue)
      }
    })
  }
}
