///|
pub(all) enum NativeCredentialResourceIssue {
  InvalidConfiguration
  AccessDenied
  UseAlreadyClaimed
  ResourceRejected(Int32)
  Credential(@credential.RemoteCredentialIssue)
  Signature(@signature.NativeSignatureIssue)
  Journal(@sqlite.NativeSqliteIssue)
  Transport(@http.NativeHttpIssue)
  TrustedClockRollback
  TerminalRecordFailed(String, @sqlite.NativeSqliteIssue)
  RawObservation(@publication.NativePublicationStoreIssue)
}

///|
pub(all) struct NativeCredentialAuthority {
  issuer_authority : String
  key_id : String
  public_key_pem : String
  admit_new_grants : Bool
}

///|
pub(all) struct NativeCredentialScope {
  principal : String
  namespace_id : String
  environment : String
  site_key : String
  site_generation : Int32
  runtime_bundle_cid : String
  connector_registration : String
  connector_revision : String
  resource_origin : String
  operation : String
  run_invocation_cid : String
  task_attempt : Int32
  dispatch_request_cid : String
}

///|
#derive(Eq)
pub(all) enum NativeCredentialMaterial {
  SecretFile(String)
  HostResolver
}

///|
pub(all) struct NativeCredentialOperation {
  resource_origin : String
  operation : String
  path : String
  credential : NativeCredentialMaterial
  verb : @http.NativeHttpMethod
  max_request_bytes : Int32
  request_headers : @io.CredentialRequestHeaders?
  response_headers : @io.CredentialResponseHeaderNames?
}

///|
pub(all) struct NativeCredentialAuthorization {
  stage : String
  grant_cid : String
  use_cid : String?
  scope : NativeCredentialScope
  request : NativeCredentialRequest?
}

///|
/// Exact bytes presented to the current authorization callback. The caller
/// must obtain these from its checked request Owner, not from an untrusted
/// Program or an approval for a different target.
pub(all) struct NativeCredentialRequest {
  verb : @http.NativeHttpMethod
  path : String
  body : Bytes
}

///|
pub(all) struct NativeCredentialResponse {
  use_cid : String
  status : Int32
  body : Bytes
  headers : Array[@io.CredentialObservedHeader]
}

///|
pub(all) struct NativeCredentialUseStatus {
  use_cid : String
  outcome : String
  status : Int32?
}

///|
priv enum NativeCredentialTargetSelection {
  InstalledPath
  FixedPath(String)
  ExactLocalRead(@io.CredentialRequestTarget)
  DeclaredReadTarget(@io.CredentialReadTarget)
}

///|
struct NativeCredentialResourceService {
  database : @sqlite.Database
  client : @http.Client?
  operations : Array[NativeCredentialOperation]
  authorize : (NativeCredentialAuthorization) -> Bool
  authorize_local : ((NativeLocalCredentialAuthorization) -> Bool)?
  authorize_preparation : ((NativeLocalPreparationCredentialAuthorization) -> Bool)?
  preparation_operation : ((String) -> String?)?
  preparation_installations : Array[
    NativeLocalPreparationCredentialInstallation,
  ]
  preparation_raw_store : NativeLocalPreparationRawStore?
  retain_remote_use : ((@credential.RemoteCredentialUse) -> Result[
    Unit,
    NativeCredentialResourceIssue,
  ])?
  claim_initial_remote_use : ((
    @credential.RemoteCredentialGrant,
    String,
    NativeCredentialScope,
  ) -> Result[Unit, NativeCredentialResourceIssue])?
  clock : () -> Int64
}

///|
fn valid_operation(
  value : NativeCredentialOperation,
  host_resolver~ : Bool = false,
  signed_patch~ : Bool = false,
) -> Bool {
  @io.valid_credential_request_bytes(
    value.verb.connector_method(),
    0,
    value.max_request_bytes,
  ) &&
  (!(value.verb is (@http.Get | @http.Delete)) || value.max_request_bytes == 0) &&
  @credential.valid_origin(value.resource_origin) &&
  !value.operation.is_empty() &&
  value.operation.length() <= 512 &&
  @io.credential_request_target(value.path) is Some(_) &&
  (match value.credential {
    SecretFile(path) =>
      !path.is_empty() && path.length() <= 4096 && !path.contains("\u{0}")
    HostResolver =>
      host_resolver &&
      (
        value.verb is @http.Get ||
        (
          (
            value.verb is @http.Post ||
            (signed_patch && value.verb is @http.Patch)
          ) &&
          value.max_request_bytes > 0
        )
      )
  })
}

///|
pub fn admit_signed_native_credential_grant(
  library : @signature.Library,
  envelope : @credential.RemoteCredentialSignatureEnvelope,
  authorities : Array[NativeCredentialAuthority],
) -> Result[@credential.RemoteCredentialGrant, NativeCredentialResourceIssue] {
  let projection = @credential.credential_signature_envelope_projection(
    envelope,
  )
  if projection.length() != 6 {
    return Err(Credential(@credential.InvalidCredentialSignature))
  }
  let mut public_key = None
  for authority in authorities {
    if authority.admit_new_grants &&
      authority.issuer_authority == projection[5] &&
      authority.key_id == projection[1] {
      if public_key is Some(_) {
        return Err(Credential(@credential.InvalidCredentialSignature))
      }
      public_key = Some(authority.public_key_pem)
    }
  }
  guard public_key is Some(key) else {
    return Err(Credential(@credential.InvalidCredentialSignature))
  }
  let grant = @credential.credential_signature_envelope_grant(envelope)
  let preimage = match @credential.credential_grant_signature_preimage(grant) {
    Ok(value) => value
    Err(issue) => return Err(Credential(issue))
  }
  match library.verify_ed25519(key, preimage, projection[4]) {
    Ok(true) => Ok(grant)
    Ok(false) => Err(Credential(@credential.InvalidCredentialSignature))
    Err(issue) => Err(Signature(issue))
  }
}

///|
fn operation_for(
  service : NativeCredentialResourceService,
  scope : NativeCredentialScope,
) -> NativeCredentialOperation? {
  let mut found = None
  for operation in service.operations {
    if operation.resource_origin == scope.resource_origin &&
      operation.operation == scope.operation {
      if found is Some(_) {
        return None
      }
      found = Some(operation)
    }
  }
  found
}

///|
/// Read the lifetime of this exact credential and request scope.
pub fn native_credential_scope_expiry(
  grant : @credential.RemoteCredentialGrant,
  scope : NativeCredentialScope,
) -> Int64? {
  grant_matches_scope(grant, scope).map(limits => limits.1)
}

///|
fn parse_positive_int(value : String) -> Int32? {
  if value.is_empty() {
    return None
  }
  let mut result = 0
  for index = 0; index < value.length(); index = index + 1 {
    let digit = value[index].to_int() - 48
    if digit < 0 || digit > 9 || result > (2147483647 - digit) / 10 {
      return None
    }
    result = result * 10 + digit
  }
  if result > 0 {
    Some(result)
  } else {
    None
  }
}

///|
fn parse_positive_int64(value : String) -> Int64? {
  if value.is_empty() {
    return None
  }
  let mut result = 0L
  for index = 0; index < value.length(); index = index + 1 {
    let digit = value[index].to_int() - 48
    if digit < 0 ||
      digit > 9 ||
      result > (9223372036854775807L - digit.to_int64()) / 10L {
      return None
    }
    result = result * 10L + digit.to_int64()
  }
  if result > 0L {
    Some(result)
  } else {
    None
  }
}

///|
fn first_newline(value : String) -> Int32? {
  for index = 0; index < value.length(); index = index + 1 {
    if value[index].to_int() == 10 {
      return Some(index)
    }
  }
  None
}

///|
fn grant_matches_scope(
  grant : @credential.RemoteCredentialGrant,
  scope : NativeCredentialScope,
) -> (Int32, Int64)? {
  let fields = @credential.credential_grant_projection(grant)
  guard fields.length() == 17 &&
    fields[2] == scope.principal &&
    fields[3] == scope.namespace_id &&
    fields[4] == scope.environment &&
    fields[5] == scope.site_key &&
    fields[6] == scope.site_generation.to_string() &&
    fields[7] == scope.runtime_bundle_cid &&
    fields[8] == scope.connector_registration &&
    fields[9] == scope.connector_revision &&
    fields[10] == scope.resource_origin &&
    fields[11] == scope.operation &&
    fields[12] == scope.run_invocation_cid &&
    fields[13] == scope.task_attempt.to_string() &&
    fields[14] == scope.dispatch_request_cid else {
    return None
  }
  guard parse_positive_int(fields[16]) is Some(max_uses) &&
    parse_positive_int64(fields[15]) is Some(expires_at) else {
    return None
  }
  Some((max_uses, expires_at))
}

///|
fn use_scope(grant_cid : String) -> String {
  "native-credential-use:" + grant_cid
}

///|
fn outcome_scope(grant_cid : String) -> String {
  "native-credential-outcome:" + grant_cid
}

///|
fn revocation_scope() -> String {
  "native-credential-revocation"
}

///|
fn native_credential_grant_revoked(
  service : NativeCredentialResourceService,
  grant_cid : String,
) -> Result[Bool, NativeCredentialResourceIssue] {
  read_credential_grant_revocation(service.database, grant_cid)
}

///|
// Shared original-journal observation. A read-only recovery does not install
// a transport client or acquire another credential use to inspect revocation.
fn read_credential_grant_revocation(
  database : @sqlite.Database,
  grant_cid : String,
  access~ : @trusted_clock.NativeTrustedClockJournalAccess? = None,
) -> Result[Bool, NativeCredentialResourceIssue] {
  match
    read_original_credential_journal(
      database,
      revocation_scope(),
      grant_cid,
      access,
    ) {
    Err(@sqlite.NotFound) => Ok(false)
    Err(issue) => Err(Journal(issue))
    Ok(value) =>
      if value.body == @utf8.encode(grant_cid) {
        Ok(true)
      } else {
        Err(Journal(@sqlite.Collision))
      }
  }
}

///|
fn read_original_credential_journal(
  database : @sqlite.Database,
  scope : String,
  key : String,
  access : @trusted_clock.NativeTrustedClockJournalAccess?,
) -> Result[@sqlite.NativeJournalValue, @sqlite.NativeSqliteIssue] {
  match access {
    None => database.read(scope, key)
    Some(original) if physical_equal(database, original.database) =>
      (original.read)(scope, key)
    Some(_) => Err(@sqlite.Collision)
  }
}

///|
pub fn revoke_native_credential_grant(
  service : NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
) -> Result[Unit, NativeCredentialResourceIssue] {
  let grant_cid = @credential.credential_grant_cid(grant)
  revoke_native_owned_credential_grant(service, grant_cid)
}

///|
fn revoke_native_owned_credential_grant(
  service : NativeCredentialResourceService,
  grant_cid : String,
) -> Result[Unit, NativeCredentialResourceIssue] {
  let body = @utf8.encode(grant_cid)
  match service.database.insert(revocation_scope(), grant_cid, body) {
    Ok(_) => Ok(())
    Err(@sqlite.Collision) =>
      match service.database.read(revocation_scope(), grant_cid) {
        Ok(existing) if existing.body == body => Ok(())
        Ok(_) => Err(Journal(@sqlite.Collision))
        Err(issue) => Err(Journal(issue))
      }
    Err(issue) => Err(Journal(issue))
  }
}

///|
fn record_credential_http_outcome(
  service : NativeCredentialResourceService,
  grant_cid : String,
  use_id : String,
  verb : @io.Method,
  evidence : @io.CredentialHttpEvidence,
) -> Result[@io.CredentialHttpOutcome, NativeCredentialResourceIssue] {
  let outcome = @io.classify_credential_http_outcome(verb, evidence)
  let (name, status) = match outcome {
    Unsent => ("failed", None)
    Unknown(status) => ("unknown", status)
    Succeeded(status) => ("succeeded", Some(status))
    Failed(status) => ("failed", Some(status))
  }
  let body = @utf8.encode(
    name + "\n" + status.map(value => value.to_string()).unwrap_or(""),
  )
  let record_scope = outcome_scope(grant_cid)
  match service.database.insert(record_scope, use_id, body) {
    Ok(_) => Ok(outcome)
    Err(@sqlite.Collision) =>
      match service.database.read(record_scope, use_id) {
        Ok(existing) if existing.body == body => Ok(outcome)
        Ok(_) => Err(TerminalRecordFailed(name, @sqlite.Collision))
        Err(issue) => Err(TerminalRecordFailed(name, issue))
      }
    Err(issue) => Err(TerminalRecordFailed(name, issue))
  }
}

///|
fn install_native_credential_resource_service_with_clock(
  database : @sqlite.Database,
  client : @http.Client?,
  operations : Array[NativeCredentialOperation],
  authorize : (NativeCredentialAuthorization) -> Bool,
  clock : () -> Int64,
  host_resolver~ : Bool = false,
  signed_patch~ : Bool = false,
  authorize_local~ : ((NativeLocalCredentialAuthorization) -> Bool)? = None,
  authorize_preparation~ : ((NativeLocalPreparationCredentialAuthorization) -> Bool)? = None,
  preparation_operation~ : ((String) -> String?)? = None,
  preparation_installations~ : Array[
    NativeLocalPreparationCredentialInstallation,
  ] = [],
  preparation_raw_store~ : NativeLocalPreparationRawStore? = None,
  retain_remote_use~ : ((@credential.RemoteCredentialUse) -> Result[
    Unit,
    NativeCredentialResourceIssue,
  ])? = None,
  claim_initial_remote_use~ : ((
    @credential.RemoteCredentialGrant,
    String,
    NativeCredentialScope,
  ) -> Result[Unit, NativeCredentialResourceIssue])? = None,
) -> Result[NativeCredentialResourceService, NativeCredentialResourceIssue] {
  if claim_initial_remote_use is Some(_) && retain_remote_use is None {
    return Err(InvalidConfiguration)
  }
  if operations.is_empty() ||
    operations.any(operation => {
      !valid_operation(operation, host_resolver~, signed_patch~) ||
      (
        operation.verb == @http.Delete &&
        (client is Some(_) || authorize_local is None)
      )
    }) {
    return Err(InvalidConfiguration)
  }
  for index, operation in operations {
    for prior = 0; prior < index; prior = prior + 1 {
      if operations[prior].resource_origin == operation.resource_origin &&
        operations[prior].operation == operation.operation {
        return Err(InvalidConfiguration)
      }
    }
  }
  Ok({
    database,
    client,
    operations: operations.map(value => value),
    authorize,
    authorize_local,
    authorize_preparation,
    preparation_operation,
    preparation_installations: preparation_installations.map(value => value),
    preparation_raw_store,
    retain_remote_use,
    claim_initial_remote_use,
    clock,
  })
}

///|
pub fn install_native_credential_resource_service(
  database : @sqlite.Database,
  client : @http.Client,
  operations : Array[NativeCredentialOperation],
  authorize : (NativeCredentialAuthorization) -> Bool,
) -> Result[NativeCredentialResourceService, NativeCredentialResourceIssue] {
  install_native_credential_resource_service_with_clock(
    database,
    Some(client),
    operations,
    authorize,
    fn() { @env.now().reinterpret_as_int64() },
  )
}

///|
fn observe_trusted_clock(
  service : NativeCredentialResourceService,
) -> Result[Int64, NativeCredentialResourceIssue] {
  let observed = (service.clock)()
  observe_credential_journal_clock(service.database, observed)
}

///|
fn observe_credential_journal_clock(
  database : @sqlite.Database,
  observed : Int64,
  access~ : @trusted_clock.NativeTrustedClockJournalAccess? = None,
) -> Result[Int64, NativeCredentialResourceIssue] {
  match
    @trusted_clock.advance_lower_bound(
      database,
      "credential-clock-v1",
      "host-lower-bound",
      observed,
      access~,
    ) {
    Ok(value) => Ok(value)
    Err(@trusted_clock.Rollback) | Err(@trusted_clock.InvalidConfiguration) =>
      Err(TrustedClockRollback)
    Err(@trusted_clock.Physical(issue)) => Err(Journal(issue))
    Err(@trusted_clock.Closed) => Err(Journal(@sqlite.DatabaseClosed))
  }
}

///|
pub fn call_native_credential_resource(
  service : NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : NativeCredentialScope,
) -> Result[NativeCredentialResponse, NativeCredentialResourceIssue] {
  call_native_credential_resource_owned(
    service,
    grant,
    use_id,
    scope,
    None,
    @http.Get,
    b"",
    None,
  )
}

///|
/// Require the checked target path to match the installed operation before
/// authorization, durable grant consumption or physical I/O. This cannot widen
/// the installation's allowlist or replace its current authorization checks.
pub fn call_native_credential_resource_at_path(
  service : NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : NativeCredentialScope,
  expected_path : String,
) -> Result[NativeCredentialResponse, NativeCredentialResourceIssue] {
  call_native_credential_resource_owned(
    service,
    grant,
    use_id,
    scope,
    Some(expected_path),
    @http.Get,
    b"",
    None,
  )
}

///|
/// Send one exact installed operation through the existing durable credential
/// use Owner. A claim is never permission to resend after a failed or uncertain
/// response. Effect callers must additionally claim their common Effect Ledger.
pub fn call_native_credential_resource_request_at_path(
  service : NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : NativeCredentialScope,
  verb : @http.NativeHttpMethod,
  expected_path : String,
  body : Bytes,
) -> Result[NativeCredentialResponse, NativeCredentialResourceIssue] {
  call_native_credential_resource_owned(
    service,
    grant,
    use_id,
    scope,
    Some(expected_path),
    verb,
    body,
    None,
  )
}

///|
/// Keep an installed caller's current execution fence separate from credential
/// authorization. Check it after Host callbacks, before consuming a use and
/// again after the final clock observation immediately before physical I/O.
/// This guard cannot replace the credential grant, exact request allowlist or
/// the caller's durable Effect claim. A false final guard does not permit replay.
pub fn call_native_credential_resource_guarded_request_at_path(
  service : NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : NativeCredentialScope,
  verb : @http.NativeHttpMethod,
  expected_path : String,
  body : Bytes,
  current : () -> Bool,
) -> Result[NativeCredentialResponse, NativeCredentialResourceIssue] {
  call_native_credential_resource_owned(
    service,
    grant,
    use_id,
    scope,
    Some(expected_path),
    verb,
    body,
    Some(current),
  )
}

///|
fn call_native_credential_resource_owned(
  service : NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : NativeCredentialScope,
  expected_path : String?,
  verb : @http.NativeHttpMethod,
  body : Bytes,
  current : (() -> Bool)?,
) -> Result[NativeCredentialResponse, NativeCredentialResourceIssue] {
  call_native_credential_resource_owned_scope(
    service,
    RemoteGrant(grant),
    use_id,
    RemoteScope(scope),
    expected_path,
    verb,
    body,
    current,
  )
}

///|
// One durable credential claim/send Owner for both typed domains. Public
// Remote entrypoints keep their existing grant/scope/wire contract.
fn call_native_credential_resource_owned_scope(
  service : NativeCredentialResourceService,
  grant : NativeOwnedCredentialGrant,
  use_id : String,
  scope : NativeOwnedCredentialScope,
  expected_path : String?,
  verb : @http.NativeHttpMethod,
  body : Bytes,
  current : (() -> Bool)?,
) -> Result[NativeCredentialResponse, NativeCredentialResourceIssue] {
  guard service.client is Some(client) else { return Err(InvalidConfiguration) }
  let target = match expected_path {
    None => InstalledPath
    Some(path) => FixedPath(path)
  }
  let prepared = match
    prepare_native_credential_resource_owned_scope(
      service, grant, use_id, scope, target, verb, body, current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let { request, request_target, operation, expires_at, preparation_file, .. } = prepared
  let verb = request.verb
  let transport = match preparation_file {
    Some(original) =>
      client.get_local_preparation(
        operation.resource_origin + operation.path,
        original,
        expires_at,
        request_target=Some(request_target),
        request_headers=operation.request_headers,
        response_headers=operation.response_headers,
      )
    None => {
      guard operation.credential is SecretFile(path) else {
        return Err(InvalidConfiguration)
      }
      client.request_bearer_file(
        verb,
        operation.resource_origin + operation.path,
        @http.native_credential_request_headers(operation.request_headers, verb),
        request.body,
        path,
        expires_at,
        request_target=Some(request_target),
        response_headers=operation.response_headers,
      )
    }
  }
  match transport {
    Ok(response) =>
      finish_native_credential_resource_response(service, prepared, response)
    Err(issue) =>
      finish_native_credential_resource_failure(service, prepared).bind(_ => {
        Err(Transport(issue))
      })
  }
}

///|
// The same admitted request, claimed use and authorization evidence live for
// exactly one physical operation. This carrier does not claim or renew a use.
priv struct NativePreparedCredentialHttp {
  grant : NativeOwnedCredentialGrant
  grant_cid : String
  credential_use : NativeOwnedCredentialUse
  use_id : String
  use_cid : String
  scope : NativeOwnedCredentialScope
  current : (() -> Bool)?
  raw_custody : @publication.LocalPreparationRawCustody?
  request : NativeCredentialRequest
  request_target : @io.CredentialRequestTarget
  operation : NativeCredentialOperation
  expires_at : Int64
  preparation_file : @filesystem.PrivateFileProjection?
}

///|
fn prepare_native_credential_resource_owned_scope(
  service : NativeCredentialResourceService,
  grant : NativeOwnedCredentialGrant,
  use_id : String,
  scope : NativeOwnedCredentialScope,
  target : NativeCredentialTargetSelection,
  verb : @http.NativeHttpMethod,
  body : Bytes,
  current : (() -> Bool)?,
) -> Result[NativePreparedCredentialHttp, NativeCredentialResourceIssue] {
  guard owned_operation_for(service, scope) is Some(configured) &&
    configured.verb == verb else {
    return Err(AccessDenied)
  }
  let operation = match target {
    InstalledPath => configured
    FixedPath(path) => {
      guard path == configured.path else { return Err(AccessDenied) }
      configured
    }
    ExactLocalRead(original) => {
      // This is the original signed Effect check, never a routed read.
      // An exact read has no pagination, path substitution or retry right.
      // The common scope check below compares the path, method and body.
      guard scope is LocalScope(_) &&
        verb is @http.Get &&
        original.text().contains("?") &&
        original.text() == configured.path else {
        return Err(AccessDenied)
      }
      configured
    }
    DeclaredReadTarget(target) => {
      guard scope is RemoteScope(_) &&
        (verb is @http.Get || verb is @http.Post) &&
        target.matches_path(configured.path) else {
        return Err(AccessDenied)
      }
      { ..configured, path: target.target.text(), }
    }
  }
  guard @io.client_credential_http_admission(
      verb.connector_method().name(),
      operation.path,
      !body.is_empty(),
      body.length().to_double(),
      operation.max_request_bytes.to_double(),
      None,
      () => {
        (
          operation.request_headers
          .map(headers => headers.entries())
          .unwrap_or([]),
          operation.response_headers
          .map(headers => headers.names())
          .unwrap_or([]),
        )
      },
    )
    is Ok(request_target) else {
    return Err(AccessDenied)
  }
  if target is DeclaredReadTarget(_) && verb is @http.Post {
    // The JS physical request accepts a UTF-8 string. Refuse bytes that
    // cannot make that round trip before either Host claims the use.
    let text = @utf8.decode(body) catch { _ => return Err(AccessDenied) }
    guard @utf8.encode(text) == body else { return Err(AccessDenied) }
  }
  let preparation_file = preparation_installation_for(service, scope)
  if scope is PreparationScope(_) {
    if preparation_file is None {
      return Err(AccessDenied)
    }
  }
  // Isolate the bytes from caller mutation during authorization callbacks.
  let saved_body = Bytes::from_array(body.to_array())
  let scope_path = match target {
    ExactLocalRead(original) => original.path()
    _ => operation.path
  }
  if !owned_request_matches_scope(
      scope,
      verb,
      scope_path,
      saved_body,
      preparation_operation=service.preparation_operation,
    ) {
    return Err(AccessDenied)
  }
  let request : NativeCredentialRequest = {
    verb,
    path: operation.path,
    body: saved_body,
  }
  let trusted_now_ms = match observe_trusted_clock(service) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let grant_cid = owned_credential_grant_cid(grant)
  let revoked = match native_credential_grant_revoked(service, grant_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard !revoked &&
    owned_grant_matches_scope(grant, scope) is Some((max_uses, expires_at)) &&
    !use_id.is_empty() &&
    use_id.length() <= 256 &&
    trusted_now_ms >= 0L &&
    trusted_now_ms < expires_at else {
    return Err(Credential(@credential.CredentialGrantInactive))
  }
  if !authorize_owned_credential(service, scope, {
      stage: "claim",
      grant_cid,
      use_cid: None,
      request: Some({
        ..request,
        body: Bytes::from_array(saved_body.to_array()),
      }),
    }) {
    return Err(AccessDenied)
  }
  if current is Some(check) && !check() {
    return Err(AccessDenied)
  }
  // The preparation profile has no unretained-response fallback. This check
  // follows current authorization but precedes ordinal claim and physical I/O.
  if scope is PreparationScope(_) && service.preparation_raw_store is None {
    return Err(InvalidConfiguration)
  }
  // A missing credential record is only an observation. The installed original
  // Journal claim must independently prove initial eligibility before a new
  // ordinal/use can be selected. Neither a replacement DB nor a lost claim
  // reply can manufacture that proof. Existing uses take the original retained
  // ordinal path below without claiming the initial responsibility again.
  if service.claim_initial_remote_use is Some(claim) &&
    grant is RemoteGrant(original_grant) &&
    scope is RemoteScope(original_scope) {
    match read_owned_credential_use(service, grant, use_id) {
      Ok(_) => ()
      Err(Journal(@sqlite.NotFound)) => {
        match claim(original_grant, use_id, original_scope) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        // The callback can persist a claim, lose current permission or outlive
        // the grant. Keep its original responsibility but consume no Resource
        // ordinal after a refused current authorization/lifetime/revocation.
        if !(target is DeclaredReadTarget(_)) &&
          !authorize_owned_credential(service, scope, {
            stage: "claim",
            grant_cid,
            use_cid: None,
            request: Some({
              ..request,
              body: Bytes::from_array(saved_body.to_array()),
            }),
          }) {
          return Err(AccessDenied)
        }
        let final_claim_time = match observe_trusted_clock(service) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if current is Some(check) && !check() {
          return Err(AccessDenied)
        }
        let claim_revoked = match
          native_credential_grant_revoked(service, grant_cid) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if claim_revoked || final_claim_time >= expires_at {
          return Err(Credential(@credential.CredentialGrantInactive))
        }
      }
      Err(issue) => return Err(issue)
    }
  }
  let credential_use = match
    claim_original_owned_credential_use(
      service.database,
      grant,
      use_id,
      trusted_now_ms,
      revoked,
      scope,
      max_uses,
      target~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let use_cid = owned_credential_use_cid(credential_use)
  let raw_custody = match
    prepare_original_raw_custody(service, grant, credential_use) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if raw_custody is Some(custody) {
    match custody.reserve() {
      Ok(_) => ()
      Err(issue) => return Err(RawObservation(issue))
    }
  }
  // The actual use is already durable. Retain it in the installed original
  // custody before the final authorization/clock/revocation fences and I/O.
  // Unconfirmed retention leaves the claimed use unresolved, not failed/sent.
  match
    retain_remote_use_before_send(credential_use, service.retain_remote_use) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let prepared = {
    grant,
    grant_cid,
    credential_use,
    use_id,
    use_cid,
    scope,
    current,
    raw_custody,
    request,
    request_target,
    operation,
    expires_at,
    preparation_file,
  }
  // A declared read target always enters through guarded exchange, which
  // authorizes after physical preparation and immediately before its send.
  if target is DeclaredReadTarget(_) {
    return Ok(prepared)
  }
  let send_time = match observe_trusted_clock(service) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let http_method = verb.connector_method()
  if send_time >= expires_at {
    if record_credential_http_outcome(
        service,
        grant_cid,
        use_id,
        http_method,
        DefinitelyNotSent,
      )
      is Err(issue) {
      return Err(issue)
    }
    return Err(Credential(@credential.CredentialGrantInactive))
  }
  let authorized_by_host = authorize_owned_credential(service, scope, {
    stage: "send",
    grant_cid,
    use_cid: Some(use_cid),
    request: Some({ ..request, body: Bytes::from_array(saved_body.to_array()), }),
  })
  // The authorization callback may revoke a grant or take time. Re-read the
  // durable revocation and trusted lifetime after it, immediately before I/O.
  let current_send_time = match observe_trusted_clock(service) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The caller's guard may observe a Run cancellation or reviewer revocation
  // caused by an installed Host callback. No callback follows this final guard.
  let current_by_caller = match current {
    Some(check) => check()
    None => true
  }
  // The guard itself may revoke the credential. Read durable revocation after
  // all callbacks rather than trusting the earlier pre-claim observation.
  let send_revoked = match native_credential_grant_revoked(service, grant_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if send_revoked || current_send_time >= expires_at {
    if record_credential_http_outcome(
        service,
        grant_cid,
        use_id,
        http_method,
        DefinitelyNotSent,
      )
      is Err(issue) {
      return Err(issue)
    }
    return Err(Credential(@credential.CredentialGrantInactive))
  }
  let authorized = authorized_by_host &&
    current_by_caller &&
    authorize_owned_credential_use(
      credential_use, current_send_time, send_revoked, scope,
    )
    is Ok(_)
  if !authorized {
    if record_credential_http_outcome(
        service,
        grant_cid,
        use_id,
        http_method,
        DefinitelyNotSent,
      )
      is Err(issue) {
      return Err(issue)
    }
    return Err(AccessDenied)
  }
  Ok(prepared)
}

///|
fn finish_native_credential_resource_failure(
  service : NativeCredentialResourceService,
  prepared : NativePreparedCredentialHttp,
  evidence~ : @io.CredentialHttpEvidence = PossiblySent,
) -> Result[Unit, NativeCredentialResourceIssue] {
  record_credential_http_outcome(
    service,
    prepared.grant_cid,
    prepared.use_id,
    prepared.request.verb.connector_method(),
    evidence,
  ).map(_ => ())
}

///|
fn finish_native_credential_resource_response(
  service : NativeCredentialResourceService,
  prepared : NativePreparedCredentialHttp,
  response : @http.NativeHttpResponse,
  allow_missing_target~ : Bool = false,
  allow_read_retry~ : Bool = false,
) -> Result[NativeCredentialResponse, NativeCredentialResourceIssue] {
  let {
    grant,
    grant_cid,
    credential_use,
    use_id,
    use_cid,
    scope,
    current,
    raw_custody,
    request,
    ..
  } = prepared
  let verb = request.verb
  let http_method = verb.connector_method()
  if raw_custody is Some(custody) {
    // Preserve claimed until the same raw response is durable and readable.
    match custody.persist(response.status, response.body) {
      Ok(_) => ()
      Err(issue) => return Err(RawObservation(issue))
    }
    match custody.confirm() {
      Ok(original) if original.use_cid == use_cid &&
        original.status == response.status &&
        original.body == response.body => ()
      Ok(_) => return Err(RawObservation(@publication.StateCollision))
      Err(issue) => return Err(RawObservation(issue))
    }
  }
  let outcome = match
    record_credential_http_outcome(
      service,
      grant_cid,
      use_id,
      http_method,
      Received(response.status),
    ) {
    Ok(outcome) => outcome
    Err(issue) => return Err(issue)
  }
  let authorized = match raw_custody {
    Some(_) =>
      authorize_original_raw_return(
        service, grant, credential_use, scope, current,
      )
    None =>
      authorize_original_response_access(
        service,
        grant,
        credential_use,
        scope,
        current.unwrap_or(() => true),
        { ..request, body: Bytes::from_array(request.body.to_array()), },
        "http-return",
      )
  }
  if authorized is Err(issue) {
    return Err(issue)
  }
  let missing_target = allow_missing_target &&
    verb == @http.Get &&
    response.status == 404
  let throttled_read = allow_read_retry &&
    verb == @http.Get &&
    response.status == 429
  if @io.credential_http_is_redirect(response.status) ||
    (
      verb == @http.Get &&
      !(outcome is Succeeded(_)) &&
      !missing_target &&
      !throttled_read
    ) {
    return Err(ResourceRejected(response.status))
  }
  // Authorized Effect callers still receive provider rejections for their own
  // verdict. HTTP status alone does not settle an Effect.
  Ok({
    use_cid,
    status: response.status,
    body: response.body,
    headers: response.headers,
  })
}

///|
fn authorize_original_response_access(
  service : NativeCredentialResourceService,
  grant : NativeOwnedCredentialGrant,
  credential_use : NativeOwnedCredentialUse,
  scope : NativeOwnedCredentialScope,
  current : () -> Bool,
  request : NativeCredentialRequest,
  stage : String,
) -> Result[Unit, NativeCredentialResourceIssue] {
  let grant_cid = owned_credential_grant_cid(grant)
  let allowed = authorize_owned_credential(service, scope, {
    stage,
    grant_cid,
    use_cid: Some(owned_credential_use_cid(credential_use)),
    request: Some(request),
  })
  let current_time = match observe_trusted_clock(service) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let fence = current()
  // Read revocation after every Host/clock/fence callback. Current read/fence
  // failure cannot release or replace the saved original cleanup custody.
  let revoked = match native_credential_grant_revoked(service, grant_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !allowed || !fence {
    return Err(AccessDenied)
  }
  authorize_owned_credential_use(credential_use, current_time, revoked, scope).map_err(issue => {
      Credential(issue)
    },
  )
}

///|
pub fn query_native_credential_use(
  service : NativeCredentialResourceService,
  grant : @credential.RemoteCredentialGrant,
  use_id : String,
  scope : NativeCredentialScope,
) -> Result[NativeCredentialUseStatus, NativeCredentialResourceIssue] {
  query_native_owned_credential_use(
    service,
    RemoteGrant(grant),
    use_id,
    RemoteScope(scope),
  )
}

///|
fn query_native_owned_credential_use(
  service : NativeCredentialResourceService,
  grant : NativeOwnedCredentialGrant,
  use_id : String,
  scope : NativeOwnedCredentialScope,
) -> Result[NativeCredentialUseStatus, NativeCredentialResourceIssue] {
  guard owned_operation_for(service, scope) is Some(operation) &&
    owned_grant_matches_scope(grant, scope) is Some(_) &&
    !use_id.is_empty() &&
    use_id.length() <= 256 else {
    return Err(Credential(@credential.CredentialGrantInactive))
  }
  let grant_cid = owned_credential_grant_cid(grant)
  if !authorize_owned_credential(service, scope, {
      stage: "query",
      grant_cid,
      use_cid: None,
      request: None,
    }) {
    return Err(AccessDenied)
  }
  let target = if scope is LocalScope(bound) &&
    operation.verb is @http.Get &&
    operation.path.contains("?") {
    guard @io.credential_request_target(operation.path) is Some(original) &&
      bound.request_method == "GET" &&
      original.path() == bound.request_path else {
      return Err(AccessDenied)
    }
    Some(NativeCredentialTargetSelection::ExactLocalRead(original))
  } else {
    None
  }
  let admitted_use = match
    read_owned_credential_use(service, grant, use_id, target~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let use_cid = owned_credential_use_cid(admitted_use)
  if !authorize_owned_credential(service, scope, {
      stage: "return",
      grant_cid,
      use_cid: Some(use_cid),
      request: None,
    }) {
    return Err(AccessDenied)
  }
  read_credential_use_outcome(service.database, grant_cid, use_id, use_cid)
}

///|
// The existing outcome reader is shared by transport-backed query and
// original raw recovery. Absence preserves claimed; it never proves unsent.
fn read_credential_use_outcome(
  database : @sqlite.Database,
  grant_cid : String,
  use_id : String,
  use_cid : String,
  access~ : @trusted_clock.NativeTrustedClockJournalAccess? = None,
) -> Result[NativeCredentialUseStatus, NativeCredentialResourceIssue] {
  let outcome = match
    read_original_credential_journal(
      database,
      outcome_scope(grant_cid),
      use_id,
      access,
    ) {
    Err(@sqlite.NotFound) =>
      return Ok({ use_cid, outcome: "claimed", status: None, })
    Err(issue) => return Err(Journal(issue))
    Ok(value) =>
      @utf8.decode(value.body) catch {
        _ => return Err(Journal(@sqlite.Collision))
      }
  }
  let newline = first_newline(outcome)
  guard newline is Some(index) else { return Err(Journal(@sqlite.Collision)) }
  let name = outcome.unsafe_substring(start=0, end=index)
  let status_text = outcome.unsafe_substring(
    start=index + 1,
    end=outcome.length(),
  )
  let status = if status_text.is_empty() {
    None
  } else {
    parse_positive_int(status_text)
  }
  if name != "succeeded" && name != "failed" && name != "unknown" {
    return Err(Journal(@sqlite.Collision))
  }
  Ok({ use_cid, outcome: name, status, })
}

///|
// Exact original use readmission shared by retained-claim refusal and query.
// This performs no claim, record repair, outcome inference or Provider I/O.
fn read_owned_credential_use(
  service : NativeCredentialResourceService,
  grant : NativeOwnedCredentialGrant,
  use_id : String,
  target~ : NativeCredentialTargetSelection? = None,
) -> Result[NativeOwnedCredentialUse, NativeCredentialResourceIssue] {
  read_owned_credential_use_record(service.database, grant, use_id, target~)
}

///|
fn read_owned_credential_use_record(
  database : @sqlite.Database,
  grant : NativeOwnedCredentialGrant,
  use_id : String,
  access~ : @trusted_clock.NativeTrustedClockJournalAccess? = None,
  target~ : NativeCredentialTargetSelection? = None,
) -> Result[NativeOwnedCredentialUse, NativeCredentialResourceIssue] {
  let grant_cid = owned_credential_grant_cid(grant)
  let use_record = match
    read_original_credential_journal(
      database,
      use_scope(grant_cid),
      use_id,
      access,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  admit_owned_credential_use_record(grant, use_id, use_record, target~)
}

///|
// Shared exact decoder only; the surrounding operation supplies original-row
// lifetime/current/claim checks. Existing HTTP readers retain their behavior.
fn admit_owned_credential_use_record(
  grant : NativeOwnedCredentialGrant,
  use_id : String,
  use_record : @sqlite.NativeJournalValue,
  target~ : NativeCredentialTargetSelection? = None,
) -> Result[NativeOwnedCredentialUse, NativeCredentialResourceIssue] {
  let use_record_text = @utf8.decode(use_record.body) catch {
    _ => return Err(Journal(@sqlite.Collision))
  }
  let fields = use_record_text
    .split("\n")
    .map(value => value.to_owned())
    .collect()
  let (use_cid, use_json) = match (fields, target) {
    ([cid, json], None | Some(InstalledPath | FixedPath(_))) => (cid, json)
    ([cid, json, path], Some(ExactLocalRead(original))) if grant
      is LocalGrant(_) &&
      original.text() == path => (cid, json)
    ([cid, json, path], None) if grant is RemoteGrant(_) &&
      @io.credential_request_target(path) is Some(_) => (cid, json)
    ([cid, json, path], Some(DeclaredReadTarget(expected))) if grant
      is RemoteGrant(_) &&
      path == expected.target.text() => (cid, json)
    _ => return Err(Journal(@sqlite.Collision))
  }
  let admitted_use = match
    admit_owned_credential_use(grant, use_json, use_cid) {
    Ok(value) => value
    Err(issue) => return Err(Credential(issue))
  }
  if owned_credential_use_id(admitted_use) != use_id {
    return Err(Journal(@sqlite.Collision))
  }
  Ok(admitted_use)
}
