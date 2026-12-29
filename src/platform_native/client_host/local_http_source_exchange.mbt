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
  KeyedDeadline
  InvalidResponse
  CredentialDenied
  Unavailable
}

///|
pub(all) struct NativeLocalHttpSourceTransport[Issue] {
  gzip : @local.InstalledHttpSourceGzip
  resolve : async (
    @credential_resource.NativeCredentialScope,
    NativeLocalHttpSourceAccess,
    @credential_resource.NativeLocalCredentialExchangeRequest,
  ) -> Result[NativeLocalHttpSourceToken, Issue] noraise
  exchange : (
    @credential_resource.NativeCredentialScope,
    NativeLocalHttpSourceAccess,
  ) -> async (
    @credential_resource.NativeLocalCredentialExchangeRequest,
    Bytes,
    Int32,
    () -> Bool,
    Bool,
  ) -> Result[@http.NativeHttpResponse, @effect.EffectSendFailure[Issue]] noraise
  close : () -> Bool
  finish : async () -> Bool noraise
  wait : async (Int64) -> Result[Unit, Issue] noraise
  failure : (Issue) -> NativeLocalHttpPhysicalFailure
}

///|
type NativeBoundedSourceHttpExchange[Issue] = async (
  @credential_resource.NativeLocalCredentialExchangeRequest,
  Int32,
  () -> Bool,
) -> Result[@http.NativeHttpResponse, @effect.EffectSendFailure[Issue]] noraise

///|
fn[Issue] native_local_http_source_send(
  physical : NativeLocalHttpSourceTransport[Issue],
  scope : @credential_resource.NativeCredentialScope,
  access : NativeLocalHttpSourceAccess,
  credential : Ref[NativeLocalHttpSourceToken?],
  deadline_ms? : Int64,
) -> NativeBoundedSourceHttpExchange[Issue] {
  let send = (physical.exchange)(scope, access)
  async fn(original, bound, permitted) noraise {
    let request = match deadline_ms {
      None => original
      Some(deadline) =>
        {
          ..original,
          expires_at_milliseconds: Int64::min(
            original.expires_at_milliseconds,
            deadline,
          ),
        }
    }
    let token = match credential.val {
      Some(token) => token
      None =>
        match (physical.resolve)(scope, access, request) {
          Err(issue) => return Err(@effect.DefinitelyNotSent(issue))
          Ok(token) => {
            credential.val = Some(token)
            token
          }
        }
    }
    let authorized_expiry = Int64::min(
      original.expires_at_milliseconds,
      token.expires_at_milliseconds.unwrap_or(original.expires_at_milliseconds),
    )
    // A tie still belongs to credential authority.
    let keyed_deadline = request.expires_at_milliseconds < authorized_expiry
    let request = if request.expires_at_milliseconds <= authorized_expiry {
      request
    } else {
      { ..request, expires_at_milliseconds: authorized_expiry, }
    }
    send(request, token.bytes, bound, permitted, keyed_deadline)
  }
}

///|
fn clear_native_local_http_source_token(
  credential : Ref[NativeLocalHttpSourceToken?],
) -> Unit {
  if credential.val is Some(token) {
    (token.clear)()
    credential.val = None
  }
}

///|
type NativeLocalObservedHttpSourceExchange[Issue, Observation] = async (
  @connector_io.Request,
  Int32,
  () -> Bool,
  (Bytes) -> Observation,
) -> Result[(@local.InstalledHttpSourceObservation, Observation), Issue] noraise

///|
priv struct NativeLocalHttpSourceOperationExchange[Issue, Observation] {
  exchange : NativeLocalObservedHttpSourceExchange[
    NativeLocalHttpSourceExchangeIssue[Issue],
    Observation,
  ]
  returned_grant : () -> @credential_resource.NativeReturnedSourceReadGrant?
}

///|
/// Allocate one signed grant lazily, after the RowRun has admitted capacity
/// for its first response. The same grant owns all pages and retry ordinals.
fn[PhysicalIssue, Observation] prepare_native_local_http_source_exchange(
  journal : NativeLocalJournalCapture,
  issuer : @credential_resource.NativeSourceReadCredentialIssuer,
  operation : @credential_resource.NativeCredentialOperation,
  scope : @credential_resource.NativeCredentialScope,
  route : @connector_io.CredentialReadRoute,
  max_requests : Int32,
  request : NativeLocalHttpSourceAccess,
  selected_site_current~ : (() -> Bool)?,
  metadata~ : NativeLocalSiteReadMetadata? = None,
  grant_original~ : Ref[@credential_resource.NativeSourceReadGrant?]? = None,
  physical : NativeBoundedSourceHttpExchange[PhysicalIssue],
) -> NativeLocalHttpSourceOperationExchange[PhysicalIssue, Observation] {
  let original = Ref(None)
  let issuer_grant = grant_original.unwrap_or(Ref(None))
  let selected_current = selected_site_current.unwrap_or(() => true)
  let current = () => {
    match (metadata, selected_site_current) {
      (None, None) => (request.current)()
      _ => request.site_current(journal, metadata, selected_current)
    }
  }
  let exchange = async fn(
    http : @connector_io.Request,
    ordinal,
    enter,
    meter,
  ) noraise {
    guard http.max_response_bytes > 0 else { return Err(InvalidSourceRequest) }
    if original.val is None {
      guard (request.live)() else { return Err(InvalidSourceRequest) }
      // The adopted key belongs to the original Read. Return that loan
      // before resuming the same Source execution and sending its request.
      let held = match issuer_grant.val {
        Some(original) => original
        None =>
          match
            request.with_original_read_authorization(
              journal,
              authorize => {
                authorize().bind(_ => {
                  guard selected_current() else {
                    return Err(AuthorizationDenied)
                  }
                  Ok(issuer.prepare(scope, max_requests))
                })
              },
              metadata~,
            ) {
            Ok(Ok(Ok(original))) => original
            Ok(Ok(Err(issue))) => return Err(Grant(issue))
            Ok(Err(issue)) | Err(issue) => return Err(ReadScope(issue))
          }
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
          held.retain_for_use(use_id, verb=Some(operation.verb))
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
fn[PhysicalIssue, Observation] native_local_http_source_exchange(
  service : @credential_resource.NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  scope : @credential_resource.NativeCredentialScope,
  operation : @credential_resource.NativeCredentialOperation,
  route : @connector_io.CredentialReadRoute,
  current : () -> Bool,
  physical : NativeBoundedSourceHttpExchange[PhysicalIssue],
  allow_missing_target~ : Bool = false,
) -> NativeLocalObservedHttpSourceExchange[
  NativeLocalHttpSourceExchangeIssue[PhysicalIssue],
  Observation,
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
      (selected, guarded) => {
        physical(selected, request.max_response_bytes, () => {
          guarded() && enter()
        })
      },
      meter,
      allow_missing_target~,
    )
    response
    .map_err(issue => NativeLocalHttpSourceExchangeIssue::Credential(issue))
    .map(pair => {
      (
        @local.InstalledHttpSourceObservation::{
          response: pair.0.http_receipt(),
          retry_after: pair.0.headers
          .iter()
          .find_first(header => header.name == "retry-after"),
          observed_at_ms: @env.now().reinterpret_as_int64(),
          authorised_until_ms: expiry,
        },
        pair.1,
      )
    })
  }
}

///|
/// Row acquisition uses the adopted RowRun charge. Discovery supplies its
/// own observation to the same exchange and has no RowRun.
fn[Issue] native_local_http_source_row_charge(
  observed : Result[
    (
      @local.InstalledHttpSourceObservation,
      Result[@rows.RowPageCharge, @rows.RowHostIssue],
    ),
    NativeLocalHttpSourceExchangeIssue[Issue],
  ],
) -> Result[
  (@local.InstalledHttpSourceObservation, @rows.RowPageCharge),
  NativeLocalHttpSourceExchangeIssue[Issue],
] {
  observed.bind(pair => {
    pair.1.map_err(issue => Charge(issue)).map(charge => (pair.0, charge))
  })
}

///|
/// Both the Source page and keyed reads meter the original returned body
/// through their RowRun and invalidate only a confirmed refused credential.
async fn[Issue] observe_native_local_http_source_row(
  operation : NativeLocalHttpSourceOperationExchange[
    Issue,
    Result[@rows.RowPageCharge, @rows.RowHostIssue],
  ],
  request : @connector_io.Request,
  ordinal : Int32,
  enter : () -> Bool,
  charge : (Bytes) -> Result[@rows.RowPageCharge, @rows.RowHostIssue],
  credential : Ref[NativeLocalHttpSourceToken?],
) -> Result[
  (@local.InstalledHttpSourceObservation, @rows.RowPageCharge),
  NativeLocalHttpSourceExchangeIssue[Issue],
] noraise {
  let returned = native_local_http_source_row_charge(
    (operation.exchange)(request, ordinal, enter, charge),
  )
  if returned is Err(issue) {
    invalidate_confirmed_http_source_token(issue, credential.val)
  }
  returned
}

///|
fn native_local_http_source_charge_failure(
  issue : @rows.RowHostIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    _ if issue.is_memory_limit() => HttpResponseLimit
    Physical(TransferLimit) => HttpResponseLimit
    InputKeys(DuplicateKey(_, _))
    | Residual(Execution(InputKey(_, DuplicateKey(_, _)))) => HttpDuplicateKey
    Physical(DurationLimit) | Source(ListingLimit(ListingDuration)) =>
      HttpDurationLimit
    Source(ListingLimit(ListingItems)) =>
      RowLimit("Source read exceeded its row limit")
    Source(ListingLimit(RequestAttempts)) => HttpRequestLimit
    Source(ListingLimit(ListingPages)) => HttpPageLimit
    Source(
      ListingLimit(
        ExaminedItems
        | ListingBytes
        | ListingPathLength
        | GlobPatternUnits
        | GlobWork
        | ListingWork
        | ListingEvidence,
      ),
    ) => HttpResponseLimit
    _ => native_row_residual_failure(issue)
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
    Charge(issue) => native_local_http_source_charge_failure(issue)
    ReadScope(SourceAccountDenied) => AccountDenied
    ReadScope(SourceDelegationUnavailable) => DelegationUnavailable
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
    Credential(
      DefinitelyNotSent(CredentialExchangePhysical(issue))
      | PossiblySent(CredentialExchangePhysical(issue)) as sent,
    ) =>
      match classify(issue) {
        ResponseLimit => HttpResponseLimit
        KeyedDeadline if sent is PossiblySent(_) => HttpDurationLimit
        InvalidResponse => HttpInvalidResponse
        CredentialDenied => HttpCredentialDenied
        KeyedDeadline | Unavailable => SourceUnavailable
      }
    ReadScope(_) | Grant(_) | Credential(_) => SourceUnavailable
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
