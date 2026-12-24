///|
pub(all) enum NativeLocalHttpSourceExchangeIssue[PhysicalIssue] {
  InvalidSourceRequest
  Wait(PhysicalIssue)
  Charge(@rows.RowHostIssue)
  Grant(@credential_resource.NativeCredentialResourceIssue)
  ReadScope(NativeClientValuesWorkIssue)
  Credential(
    @effect.EffectSendFailure[
      @credential_resource.NativeLocalCredentialExchangeIssue[PhysicalIssue],
    ],
  )
}

///|
pub(all) enum NativeLocalHttpPhysicalFailure {
  ResponseLimit
  InvalidResponse
  CredentialDenied
  Unavailable
}

///|
pub(all) struct NativeLocalHttpSourceTransport[Issue] {
  resolve : async (
    @credential_resource.NativeCredentialScope,
    NativeLocalSiteReadRequest,
    @credential_resource.NativeLocalCredentialExchangeRequest,
  ) -> Result[NativeLocalHttpSourceToken, Issue] noraise
  exchange : (
    @credential_resource.NativeCredentialScope,
    NativeLocalSiteReadRequest,
  ) -> async (
    @credential_resource.NativeLocalCredentialExchangeRequest,
    Bytes,
    () -> Bool,
  ) -> Result[@http.NativeHttpResponse, @effect.EffectSendFailure[Issue]] noraise
  close : () -> Bool
  wait : async (Int64) -> Result[Unit, Issue] noraise
  failure : (Issue) -> NativeLocalHttpPhysicalFailure
}

///|
priv struct NativeLocalHttpSourceOperationExchange[Issue] {
  exchange : @local.InstalledHttpSourceExchange[
    NativeLocalHttpSourceExchangeIssue[Issue],
  ]
  returned_grant : () -> @credential_resource.NativeReturnedSourceReadGrant?
}

///|
/// Allocate one signed grant lazily, after the RowRun has admitted capacity
/// for its first response. The same grant owns all pages and retry ordinals.
fn[PhysicalIssue] prepare_native_local_http_source_exchange(
  journal : NativeLocalJournalCapture,
  issuer : @credential_resource.NativeSourceReadCredentialIssuer,
  operation : @credential_resource.NativeCredentialOperation,
  scope : @credential_resource.NativeCredentialScope,
  route : @connector_io.CredentialReadRoute,
  max_requests : Int32,
  request : NativeLocalSiteReadRequest,
  metadata~ : NativeLocalSiteReadMetadata? = None,
  physical : @credential_resource.NativeLocalCredentialExchange[PhysicalIssue],
) -> NativeLocalHttpSourceOperationExchange[PhysicalIssue] {
  let original = Ref(None)
  let issuer_grant = Ref(None)
  let current = () => {
    match metadata {
      None => (request.current)()
      Some(original) => request.metadata_current(journal, original)
    }
  }
  let exchange = async fn(http, ordinal, enter, meter) noraise {
    if original.val is None {
      guard (request.live)() else { return Err(InvalidSourceRequest) }
      // The adopted key belongs to the original Read. Return that loan
      // before resuming the same Source execution and sending its request.
      let prepare = () => issuer.prepare(scope, max_requests)
      let prepared = if request.read_scope is Some(_) || metadata is Some(_) {
        match
          request.with_original_read(
            journal,
            authorized => {
              if authorized() {
                prepare()
              } else {
                Err(@credential_resource.AccessDenied)
              }
            },
            metadata~,
          ) {
          Ok(result) => result
          Err(issue) => return Err(ReadScope(issue))
        }
      } else {
        prepare()
      }
      let held = match prepared {
        Ok(value) => value
        Err(issue) => return Err(Grant(issue))
      }
      let grant = held.grant()
      let service = @credential_resource.install_native_remote_credential_exchange_service(
        issuer.database,
        [operation],
        _ => current(),
        (claimed, use_id, _) => {
          if !physical_equal(claimed, grant) {
            return Err(AccessDenied)
          }
          held.retain_for_use(use_id)
        },
        _ => Ok(()),
      )
      match service {
        Ok(service) => {
          issuer_grant.val = Some(held)
          original.val = Some(
            native_local_http_source_exchange(
              service,
              grant,
              scope,
              operation,
              route,
              request.live,
              physical,
            ),
          )
        }
        Err(issue) => return Err(Grant(issue))
      }
    }
    guard original.val is Some(exchange) else {
      return Err(InvalidSourceRequest)
    }
    exchange(http, ordinal, enter, meter)
  }
  {
    exchange,
    returned_grant: () => {
      issuer_grant.val.bind(grant => grant.returned(operation.verb))
    },
  }
}

///|
/// Bind the original authorised Source grant to the existing credential
/// takeover and HTTP accounting. The selected physical port owns the send
/// and keeps any unreturned resources on that same attempt.
fn[PhysicalIssue] native_local_http_source_exchange(
  service : @credential_resource.NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  scope : @credential_resource.NativeCredentialScope,
  operation : @credential_resource.NativeCredentialOperation,
  route : @connector_io.CredentialReadRoute,
  current : () -> Bool,
  physical : @credential_resource.NativeLocalCredentialExchange[PhysicalIssue],
) -> @local.InstalledHttpSourceExchange[
  NativeLocalHttpSourceExchangeIssue[PhysicalIssue],
] {
  async fn(request, attempt, enter, meter) noraise {
    guard (match (operation.verb, request.verb) {
        (@http.Get, @connector_io.Get) | (@http.Post, @connector_io.Post) =>
          true
        _ => false
      }) &&
      request.operation == scope.operation &&
      @connector_io.credential_request_target(request.path) is Some(target) &&
      @credential_resource.native_credential_scope_expiry(grant, scope)
      is Some(expiry) else {
      return Err(InvalidSourceRequest)
    }
    let response = @credential_resource.observe_native_remote_credential_exchange(
      service,
      grant,
      "source-read-" + attempt.to_string(),
      scope,
      { route, target, },
      request.body,
      current,
      (request, guarded) => physical(request, () => guarded() && enter()),
      meter,
    )
    response
    .map_err(issue => NativeLocalHttpSourceExchangeIssue::Credential(issue))
    .bind(pair => {
      pair.1
      .map_err(issue => Charge(issue))
      .map(charge => {
        (
          @local.InstalledHttpSourceObservation::{
            response: pair.0.http_receipt(),
            retry_after: pair.0.headers
            .iter()
            .find_first(header => header.name == "retry-after"),
            observed_at_ms: @env.now().reinterpret_as_int64(),
            authorised_until_ms: expiry,
          },
          charge,
        )
      })
    })
  }
}

///|
fn[PhysicalIssue] NativeLocalHttpSourceExchangeIssue::source_failure(
  self : Self[PhysicalIssue],
  classify : (PhysicalIssue) -> NativeLocalHttpPhysicalFailure,
) -> NativeLocalSourceReadFailure {
  match self {
    InvalidSourceRequest => HttpInvalidResponse
    Wait(_) => HttpRetryWaitFailed
    Charge(Physical(RetentionLimit | ExecutionLimit | TransferLimit)) =>
      HttpResponseLimit
    Charge(_) => HttpUnavailable
    ReadScope(AuthorizationDenied)
    | Grant(AccessDenied | Credential(@credential.CredentialGrantInactive))
    | Credential(
      DefinitelyNotSent(
        CredentialExchangeOwner(
          AccessDenied
          | Credential(@credential.CredentialGrantInactive),
        ),
      )
      | PossiblySent(
        CredentialExchangeOwner(
          AccessDenied
          | Credential(@credential.CredentialGrantInactive),
        ),
      ),
    ) => HttpCredentialDenied
    Credential(PossiblySent(CredentialExchangeOwner(ResourceRejected(status)))) =>
      HttpStatus(status)
    Credential(DefinitelyNotSent(CredentialExchangePhysical(issue)))
    | Credential(PossiblySent(CredentialExchangePhysical(issue))) =>
      match classify(issue) {
        ResponseLimit => HttpResponseLimit
        InvalidResponse => HttpInvalidResponse
        CredentialDenied => HttpCredentialDenied
        Unavailable => HttpUnavailable
      }
    ReadScope(_) | Grant(_) | Credential(_) => HttpUnavailable
  }
}

///|
/// The credential exchange returns ResourceRejected only after recording the
/// original response and authorizing its return. Physical and custody failures
/// never invalidate a credential owner.
fn[Issue] invalidate_confirmed_http_source_token(
  issue : NativeLocalHttpSourceExchangeIssue[Issue],
  credential : NativeLocalHttpSourceToken?,
) -> Unit {
  if issue
    is Credential(PossiblySent(CredentialExchangeOwner(ResourceRejected(401)))) &&
    credential is Some(original) {
    (original.authentication_refused)()
  }
}
