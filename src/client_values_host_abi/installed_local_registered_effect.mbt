///|
/// The checkpoint answer retains the same installed mapping and any
/// uncertain physical close until the connector returns them.
priv struct InstalledRegisteredEffectWork {
  site : NodeConfiguredHttpsSite
  mut mapping : InstalledEffectMappingBorrow?
  mut active : Bool
  mut transport : @js_http.JsOriginalHttpTransport?
  mut returning : @js_async.Promise[Bool]?
}

///|
fn InstalledRegisteredEffectWork::start_transport_return(
  self : Self,
) -> @js_async.Promise[Bool]? {
  if self.returning is Some(pending) {
    return Some(pending)
  }
  guard self.transport is Some(transport) else { return None }
  let pending = @js_async.Promise::from_async(async fn() {
    let returned = transport.stop()
    if returned {
      self.transport = None
    }
    self.returning = None
    returned
  })
  self.returning = Some(pending)
  Some(pending)
}

///|
async fn InstalledRegisteredEffectWork::return_transport(
  self : Self,
) -> Bool noraise {
  match self.start_transport_return() {
    None => true
    Some(pending) => pending.wait() catch { _ => false }
  }
}

///|
fn InstalledRegisteredEffectWork::close(self : Self) -> Bool {
  if self.active {
    self.site.abort()
    return false
  }
  if self.start_transport_return() is Some(_) {
    return false
  }
  self.mapping.map(mapping => mapping.release()).unwrap_or(true)
}

///|
#external
priv type InstalledSavedEffectRows

///|
priv struct InstalledSavedEffectProfileLoan {
  profile : @installed_host.NativeRegisteredEffectProfileSelection
  savedRequest : (Int32) -> @installed_host.NativeRegisteredEffectSavedRequest?
}

///|
extern "js" fn InstalledEffectMappingBorrow::borrow_saved_rows(
  self : Self,
  input : @installed_host.NativeRegisteredEffectRecoveryRead,
  bind_profile : (@installed_host.NativeLocalAdoptedHttpsEffectDocuments) -> InstalledSavedEffectProfileLoan?,
) -> InstalledSavedEffectRows =
  #| (owner, input, bindProfile) => {
  #|   try {
  #|     return owner.borrowSavedRows({member: input.selected_effect,
  #|       recovery: input.recovery, rows: input.rows, current: input.current,
  #|       afterValueWire: input.after_value_wire, previewWire: input.preview_wire,
  #|       checkedPreview: input.checked_preview, reserveRecovery: input.reserve, bindProfile});
  #|   } catch (error) {
  #|     return {refusal: error?.code};
  #|   }
  #| }

///|
extern "js" fn InstalledSavedEffectRows::supplied(self : Self) -> Bool = "rows => typeof rows?.projectRequest === 'function'"

///|
extern "js" fn InstalledSavedEffectRows::profile(
  self : Self,
) -> @installed_host.NativeRegisteredEffectProfileSelection? = "rows => rows.profile"

///|
extern "js" fn InstalledSavedEffectRows::refused(self : Self) -> Bool =
  #| rows => ['InstalledEffectRecoveryUnavailable', 'InstalledRowEffectContinuationMismatch',
  #|   'InstalledRowEffectMappingNotInstalled', 'InstalledRowEffectInstallationChanged',
  #|   'InvalidInstalledRowWrite', 'OriginalEffectTargetUnavailable',
  #|   'ForeignInstalledEffectOccurrence', 'InstalledEffectTargetCleanupPending'].includes(rows?.refusal)

///|
extern "js" fn InstalledSavedEffectRows::extent(
  self : Self,
) -> @client.ClientInstalledEffectOperationExtent = "rows => rows.physicalExtent"

///|
extern "js" fn InstalledSavedEffectRows::confirmation_extent(
  self : Self,
) -> @client.ClientInstalledEffectOperationExtent? = "rows => rows.confirmationExtent"

///|
extern "js" fn InstalledSavedEffectRows::prepare_member_checks(
  self : Self,
) -> FixedArray[InstalledSavedEffectRead] = "rows => rows.prepareMemberChecks()"

///|
#external
priv type InstalledSavedEffectRowCheck

///|
extern "js" fn InstalledSavedEffectRows::row_checks(
  self : Self,
) -> FixedArray[InstalledSavedEffectRowCheck] = "rows => rows.rowChecks"

///|
extern "js" fn InstalledSavedEffectRowCheck::extent(
  self : Self,
) -> @client.ClientInstalledEffectOperationExtent = "check => check.physicalExtent"

///|
extern "js" fn InstalledSavedEffectRowCheck::checks_target(self : Self) -> Bool = "check => check.checksTarget"

///|
priv struct InstalledRegisteredEffectRequest {
  authority : String
  connectorRegistration : String
  connection : String
  connectorRevision : String
  http : InstalledEffectHttpRequest
  requestCid : String
  dispatchKeyCid : String
}

///|
#external
priv type InstalledEffectHttpRequest

///|
priv struct InstalledEffectHttpFields {
  origin : String
  resource : String
  operation : String
  verb : String
  path : String
  body : String
  headerFields : FixedArray[String]
  responseHeaders : FixedArray[String]
  secretPath : String
  maxRequestBytes : Int32
  maxResponseBytes : Int32
}

///|
extern "js" fn InstalledEffectHttpRequest::fields(
  self : Self,
) -> InstalledEffectHttpFields =
  #| row => ({...row, verb: row.method, body: row.body ?? '', headerFields: row.headers.flat()})

///|
extern "js" fn InstalledSavedEffectRows::physical_request(
  self : Self,
  ordinal : Int32,
) -> InstalledRegisteredEffectRequest? =
  #| (rows, ordinal) => {
  #|   try {
  #|     const row = rows.projectRequest(ordinal);
  #|     return {...row, http: row};
  #|   } catch { return undefined; }
  #| }

///|
fn InstalledEffectHttpFields::native_operation(
  self : Self,
) -> Result[
  (
    @installed_host.NativeOperatorEffectHttpRequest,
    @credential_resource.NativeCredentialOperation,
  ),
  @installed_host.NativeLocalInitialHostAttestationIssue,
] {
  let fields = self.headerFields
  let names = self.responseHeaders
  guard @connector_io.credential_request_headers(
      Array::makei(fields.length() / 2, index => {
        (fields[2 * index], fields[2 * index + 1])
      }),
    )
    is Ok(headers) &&
    @connector_io.credential_response_header_names(
      Array::makei(names.length(), index => names[index]),
    )
    is Some(response_headers) else {
    return Err(HostAttestationUnavailable)
  }
  let request : @installed_host.NativeOperatorEffectHttpRequest = {
    operation: self.operation,
    verb: self.verb,
    path: self.path,
    body: self.body,
  }
  guard request.physical_method() is Some(verb) else {
    return Err(HostAttestationUnavailable)
  }
  Ok(
    (
      request,
      {
        resource_origin: self.origin,
        operation: self.operation,
        path: self.path,
        credential: SecretFile(self.secretPath),
        verb,
        max_request_bytes: self.maxRequestBytes,
        request_headers: Some(headers),
        response_headers: Some(response_headers),
      },
    ),
  )
}

///|
fn InstalledSavedEffectRows::request(
  self : Self,
  ordinal : Int32,
  profile : @installed_host.NativeRegisteredEffectProfileSelection,
) -> Result[
  @installed_host.NativeRegisteredEffectHttpRow,
  @installed_host.NativeLocalInitialHostAttestationIssue,
] {
  guard self.physical_request(ordinal) is Some(row) else {
    return Err(HostAttestationUnavailable)
  }
  let http = row.http.fields()
  let (request, operation) = match http.native_operation() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    authority: row.authority,
    registration: row.connectorRegistration,
    connection: row.connection,
    revision: row.connectorRevision,
    resource: http.resource,
    request_cid: row.requestCid,
    dispatch_key_cid: row.dispatchKeyCid,
    profile_selection: Some(profile),
    request,
    operation,
    response_bytes: http.maxResponseBytes,
  })
}

///|
extern "js" fn NodeConfiguredHttpsSite::prepare_effect_http(
  self : Self,
  url : String,
  path : String,
  expires : Double,
  verb : String,
  names : FixedArray[String],
  values : FixedArray[String],
  body : String,
) -> @js_async.Promise[@js_http.JsOriginalHttpTransport] =
  #| async (site, url, path, expires, verb, names, values, body) =>
  #|   site.prepareEffectHttp(url, path, expires, verb, names, values, body)

///|
priv struct InstalledEffectHttpSelection {
  maxResponseBytes : Int32
  readQuantum : Int32
  maxReads : Int32
}

///|
extern "js" fn InstalledSavedEffectRows::select_http(
  self : Self,
  ordinal : Int32,
  key_cid : String,
  request_cid : String,
  grant_cid : String,
) -> InstalledEffectHttpSelection? =
  #| (rows, ordinal, dispatchKeyCid, requestCid, grantCid) => {
  #|   try { return rows.selectEffectHttp(ordinal, {dispatchKeyCid, requestCid}, grantCid); }
  #|   catch { return undefined; }
  #| }

///|
#external
priv type InstalledSavedEffectProjection

///|
extern "js" fn NodeConfiguredHttpsSite::project_saved_response(
  self : Self,
  ordinal : Int32,
  response : @installed_host.NativeRegisteredEffectSavedResponse,
) -> @js_async.Promise[InstalledSavedEffectProjection] =
  #| async (site, ordinal, response) => {
  #|   const head = {dispatchKeyCid: response.dispatch_key_cid, requestCid: response.request_cid};
  #|   const observation = {useCid: response.use_cid, statusCode: response.status_code, body: response.body};
  #|   return site.projectSavedResponse(ordinal, head, {observation});
  #| }

///|
extern "js" fn InstalledSavedEffectProjection::kind(self : Self) -> String = "value => value?.kind ?? ''"

///|
extern "js" fn InstalledSavedEffectProjection::has_evidence(
  self : Self,
) -> Bool = "value => value?.providerEvidence !== undefined"

///|
extern "js" fn InstalledSavedEffectProjection::outcome_wire(
  self : Self,
) -> String? = "value => value?.outcomeWire"

///|
#external
priv type InstalledSavedEffectRead

///|
extern "js" fn InstalledSavedEffectRowCheck::prepare(
  self : Self,
  ordinal : Int32,
  dispatch_key_cid : String,
  request_cid : String,
) -> InstalledSavedEffectRead =
  #| (slot, ordinal, dispatchKeyCid, requestCid) => {
  #|   try { return slot.prepare(ordinal, {dispatchKeyCid, requestCid}); }
  #|   catch { return undefined; }
  #| }

///|
extern "js" fn InstalledSavedEffectRows::prepare_confirmation(
  self : Self,
  ordinal : Int32,
  response : @installed_host.NativeRegisteredEffectSavedResponse,
  projection : InstalledSavedEffectProjection,
) -> InstalledSavedEffectRead =
  #| (rows, ordinal, response, projected) => {
  #|   const head = {dispatchKeyCid: response.dispatch_key_cid, requestCid: response.request_cid};
  #|   try { return rows.prepareConfirmation(ordinal, head, projected.providerEvidence); }
  #|   catch { return undefined; }
  #| }

///|
extern "js" fn InstalledSavedEffectRead::supplied(self : Self) -> Bool = "confirmation => confirmation !== undefined"

///|
extern "js" fn InstalledSavedEffectRead::request(
  self : Self,
) -> InstalledEffectHttpRequest = "confirmation => confirmation.request"

///|
extern "js" fn InstalledSavedEffectRead::extent(
  self : Self,
) -> @client.ClientInstalledEffectOperationExtent = "confirmation => confirmation.physicalExtent"

///|
extern "js" fn InstalledSavedEffectRead::select_http(
  self : Self,
  grant_cid : String,
) -> InstalledEffectHttpSelection? =
  #| (confirmation, grantCid) => {
  #|   try { return confirmation.selectEffectHttp(grantCid); }
  #|   catch { return undefined; }
  #| }

///|
extern "js" fn InstalledSavedEffectRead::project_response(
  self : Self,
  use_cid : String,
  status : Int32,
  body : Bytes,
  accepted : Bool,
  names : FixedArray[String],
  values : FixedArray[String],
) -> InstalledSavedEffectProjection =
  #| (read, useCid, statusCode, body, accepted, names, values) => {
  #|   try {
  #|     return read.projectResponse({observation: {useCid, statusCode, body}, accepted,
  #|       headers: names.map((name, index) => [name, values[index]])});
  #|   } catch { return undefined; }
  #| }

///|
extern "js" fn InstalledSavedEffectProjection::target_current(
  self : Self,
) -> Bool = "value => value?.targetCurrent === true"

///|
extern "js" fn InstalledSavedEffectProjection::has_target_decision(
  self : Self,
) -> Bool = "value => typeof value?.targetCurrent === 'boolean'"

///|
extern "js" fn InstalledSavedEffectProjection::target_version(
  self : Self,
) -> String? = "value => typeof value?.versionCid === 'string' ? value.versionCid : undefined"

///|
extern "js" fn InstalledSavedEffectProjection::target_absent(
  self : Self,
) -> Bool =
  #| value => value?.state === 'absent'

///|
fn InstalledSavedEffectProjection::matches_saved_target(
  self : Self,
  expected_version : String?,
  expects_absent : Bool,
) -> Bool? {
  if expects_absent {
    if self.target_absent() {
      return Some(true)
    }
    return self.target_version().map(_ => false)
  }
  match expected_version {
    Some(expected) =>
      match self.target_version() {
        Some(version) => Some(version == expected)
        None if self.target_absent() => Some(false)
        None => None
      }
    None => Some(self.target_current())
  }
}

///|
fn InstalledRegisteredEffectWork::exchange(
  self : Self,
  select : (String) -> InstalledEffectHttpSelection?,
) -> @credential_resource.NativeLocalCredentialExchange[
  @js_http.JsOriginalHttpIssue,
] {
  async fn(request, current) noraise {
    guard select(request.grant_cid) is Some(selected) else {
      return Err(@effect.DefinitelyNotSent(InvalidOriginalHttpRequest))
    }
    client_original_credential_http_exchange(
      (url, path, expires, verb, names, values, body) => {
        self.site.prepare_effect_http(
          url, path, expires, verb, names, values, body,
        )
      },
      transport => self.transport = Some(transport),
      selected.maxResponseBytes,
      selected.readQuantum,
      selected.maxReads,
    )(request, current)
  }
}

///|
fn[Reply] InstalledRegisteredEffectWork::bind_read(
  self : Self,
  read : InstalledSavedEffectRead,
  extent : @client.ClientInstalledEffectOperationExtent,
  reply : (InstalledSavedEffectProjection) -> Reply?,
) -> Result[
  @installed_host.NativeRegisteredEffectRead[
    Reply,
    @js_http.JsOriginalHttpIssue,
  ],
  @installed_host.NativeLocalInitialHostAttestationIssue,
] {
  let http = read.request().fields()
  http
  .native_operation()
  .map(pair => {
    let (request, operation) = pair
    {
      resource: http.resource,
      request,
      operation,
      extent,
      exchange: self.exchange(cid => read.select_http(cid)),
      project: answer => {
        reply(
          read.project_response(
            answer.use_cid,
            answer.status,
            answer.body,
            @connector_io.http_status_succeeded(answer.status),
            FixedArray::from_array(answer.headers.map(header => header.name)),
            FixedArray::from_array(answer.headers.map(header => header.value)),
          ),
        )
      },
    }
  })
}

///|
async fn InstalledRegisteredEffectWork::project(
  self : Self,
  rows : InstalledSavedEffectRows,
  ordinal : Int32,
  response : @installed_host.NativeRegisteredEffectSavedResponse,
) -> Result[
  @installed_host.NativeRegisteredEffectProjection[@js_http.JsOriginalHttpIssue],
  @installed_host.NativeLocalInitialHostAttestationIssue,
] noraise {
  let value = self.site.project_saved_response(ordinal, response).wait() catch {
      _ => return Err(HostAttestationUnavailable)
    }
  let kind : @effect.EffectResponseProjection = match value.kind() {
    "provider-response" => ProviderResponse
    "typed-response" | "typed-success-response" | "typed-failure-response" =>
      TerminalResponse
    _ => Unverified
  }
  if @effect.effect_response_needs_confirmation(kind, () => value.has_evidence()) {
    let confirmation = rows.prepare_confirmation(ordinal, response, value)
    guard confirmation.supplied() else {
      return Err(HostAttestationUnavailable)
    }
    return self
      .bind_read(confirmation, confirmation.extent(), value => {
        value.outcome_wire()
      })
      .map(value => RegisteredConfirmation(value))
  }
  match (kind, value.outcome_wire()) {
    (TerminalResponse, Some(wire)) => Ok(RegisteredTerminal(wire))
    _ => Err(HostAttestationUnavailable)
  }
}

///|
fn installed_current_check_reply(
  reply : InstalledSavedEffectProjection,
) -> Bool? {
  if reply.has_target_decision() {
    Some(reply.target_current())
  } else {
    None
  }
}

///|
fn InstalledRegisteredEffectWork::borrow(
  self : Self,
  input : @installed_host.NativeRegisteredEffectRecoveryRead,
) -> Result[
  @installed_host.NativeRegisteredEffectApplication[
    @js_http.JsOriginalHttpIssue,
  ],
  @installed_host.NativeLocalInitialHostAttestationIssue,
] {
  guard self.mapping is Some(mapping) else {
    return Err(HostAttestationUnavailable)
  }
  let binding_issue = Ref(None)
  let rows = mapping.borrow_saved_rows(input, documents => {
    match (input.bind_profile)(documents) {
      Ok(profile) =>
        Some({
          profile,
          savedRequest: ordinal => profile.saved_request(ordinal),
        })
      Err(issue) => {
        binding_issue.val = Some(issue)
        None
      }
    }
  })
  if binding_issue.val is Some(issue) {
    return Err(HostAttestationOriginal(issue))
  }
  guard rows.supplied() else {
    return if rows.refused() {
      Err(HostAttestationUnavailable)
    } else {
      Err(HostAttestationOriginal(TransactionUnknown))
    }
  }
  guard rows.profile() is Some(profile) else {
    return Err(HostAttestationUnavailable)
  }
  let selected_checks = rows.prepare_member_checks()
  guard !(input.selected_effect.kind is ("update" | "upsert")) ||
    !selected_checks.is_empty() else {
    return Err(HostAttestationUnavailable)
  }
  let member_checks = Array(capacity=selected_checks.length())
  for check in selected_checks {
    guard check.supplied() else { return Err(HostAttestationUnavailable) }
    match self.bind_read(check, check.extent(), installed_current_check_reply) {
      Ok(read) => member_checks.push(read)
      Err(issue) => return Err(issue)
    }
  }
  Ok({
    extent: rows.extent(),
    confirmation_extent: rows.confirmation_extent(),
    member_checks: FixedArray::from_array(member_checks),
    row_checks: rows
    .row_checks()
    .map(slot => {
      let extent = slot.extent()
      let checks_target = slot.checks_target()
      {
        extent,
        checks_target,
        prepare: (ordinal, row) => {
          let check = slot.prepare(
            ordinal,
            row.dispatch_key_cid,
            row.request_cid,
          )
          guard check.supplied() && input.rows.get(ordinal) is Some(selected) else {
            return Err(HostAttestationUnavailable)
          }
          self.bind_read(check, extent, reply => {
            if checks_target {
              let expected_version = selected.guard_version_cid
              let expects_absent = input.selected_effect.kind == "upsert" &&
                expected_version is None
              reply.matches_saved_target(expected_version, expects_absent)
            } else {
              installed_current_check_reply(reply)
            }
          })
        },
      }
    }),
    request: ordinal => rows.request(ordinal, profile),
    exchange: (ordinal, key_cid, request_cid) => {
      self.exchange(cid => rows.select_http(ordinal, key_cid, request_cid, cid))
    },
    unsent: InvalidOriginalHttpRequest,
    project: (ordinal, response) => self.project(rows, ordinal, response),
    return_transport: () => self.return_transport(),
  })
}

///|
priv struct InstalledCreateJsHttpSizing {
  response_header_bytes : Int32
  response_read_quantum : Int32
  max_reads : Int32
}

///|
extern "js" fn NodeConfiguredHttpsSite::adopted_create_http_sizing(
  self : Self,
) -> InstalledCreateJsHttpSizing = "site => site.effectHttpSizing"

///|
extern "js" fn NodeConfiguredHttpsSite::has_create_transport(
  self : Self,
) -> Bool = "site => typeof site?.prepareAdoptedCreateHttp === 'function'"

///|
fn NodeConfiguredHttpsSite::registered_create_sizing(
  self : Self,
) -> @installed_host.NativeSavedCreateTransportSizing {
  let sizing = self.adopted_create_http_sizing()
  {
    secret_bytes: @host.client_standard_program_preparation_limits().checking.input.tree.max_string_bytes,
    response_header_bytes: sizing.response_header_bytes,
    response_read_quantum: sizing.response_read_quantum,
  }
}

///|
priv struct InstalledCreateHttpRequest {
  origin : String
  credential_environment : String
  ca : Bytes?
  max_secret_bytes : Int32
  max_response_bytes : Int32
  url : String
  path : String
  operation : String
  max_request_bytes : Int32
  grant_cid : String
  expires_at_milliseconds : Double
  principal : String
  connector_registration : String
  namespace_id : String
  environment : String
  site_key : String
  site_generation : Int32
  verb : String
  headers : FixedArray[@physical_http.NativeHttpHeader]
  response_headers : FixedArray[String]
  names : FixedArray[String]
  values : FixedArray[String]
  body : String
}

///|
extern "js" fn NodeConfiguredHttpsSite::prepare_adopted_create_http(
  self : Self,
  request : InstalledCreateHttpRequest,
) -> @js_async.Promise[@js_http.JsOriginalHttpTransport] = "(site, request) => site.prepareAdoptedCreateHttp(request)"

///|
fn InstalledRegisteredEffectWork::lend_adopted_create_http(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  original : InstalledLocalRuntime,
  physical : @installed_host.NativeRegisteredCreateHttp,
  secret_bytes : Int32,
  sizing : InstalledCreateJsHttpSizing,
) -> Result[
  @credential_resource.NativeLocalCredentialExchange[
    @js_http.JsOriginalHttpIssue,
  ],
  @installed_host.NativeLocalInitialHostAttestationIssue,
] {
  let ca = match physical.certificate_authority_path {
    None => None
    Some(path) =>
      match
        original.http_source_cleanup.read_configured_file(
          journal,
          path,
          None,
          original.diagnostic_ceiling,
          primitives=original.root_primitives,
        ) {
        Ok(bytes) if !bytes.is_empty() => Some(bytes)
        Ok(_) => return Err(HostAttestationOriginal(InvalidInput))
        Err(issue) => return Err(HostAttestationOriginal(issue))
      }
  }
  let exchange = original_credential_http_exchange(
    (request, verb, names, values, body) => {
      self.site.prepare_adopted_create_http({
        origin: physical.origin,
        credential_environment: physical.credential_environment,
        ca,
        max_secret_bytes: secret_bytes,
        max_response_bytes: physical.max_response_bytes,
        url: request.url,
        path: request.path,
        operation: request.operation,
        max_request_bytes: request.max_request_bytes,
        grant_cid: request.grant_cid,
        expires_at_milliseconds: request.expires_at_milliseconds.to_double(),
        principal: physical.principal,
        connector_registration: physical.registration,
        namespace_id: physical.site.namespace_id,
        environment: physical.site.environment,
        site_key: physical.site.site_key,
        site_generation: physical.site.site_generation,
        verb,
        headers: request.request_headers
        .map(headers => {
          FixedArray::from_array(
            headers
            .entries()
            .map(pair => @physical_http.NativeHttpHeader::{
              name: pair.0,
              value: pair.1,
            }),
          )
        })
        .unwrap_or([]),
        response_headers: request.response_headers
        .map(headers => FixedArray::from_array(headers.names()))
        .unwrap_or([]),
        names,
        values,
        body,
      })
    },
    pending => self.transport = Some(pending),
    physical.max_response_bytes,
    Int32::min(sizing.response_read_quantum, physical.max_response_bytes),
    sizing.max_reads,
  )
  Ok(async fn(request, current) noraise {
    guard request.local_scope
      .map(scope => {
        scope.principal == physical.principal &&
        scope.connector_registration == physical.registration
      })
      .unwrap_or(true) &&
      request.credential is HostResolver &&
      request.url == physical.origin + request.path else {
      return Err(@effect.DefinitelyNotSent(InvalidOriginalHttpRequest))
    }
    exchange(request, current)
  })
}

///|
fn InstalledRegisteredEffectWork::create_transport(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  original : InstalledLocalRuntime,
) -> @installed_host.NativeRegisteredCreateTransport[
  @js_http.JsOriginalHttpIssue,
] {
  let http = self.site.adopted_create_http_sizing()
  let sizing = self.site.registered_create_sizing()
  {
    sizing,
    lend: physical => {
      self.lend_adopted_create_http(
        journal,
        original,
        physical,
        sizing.secret_bytes,
        http,
      )
    },
    unsent: InvalidOriginalHttpRequest,
    return_transport: () => self.return_transport(),
  }
}

///|
async fn InstalledLocalSdkLease::drive_original_effect_target(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  now : () -> Double,
  site : NodeConfiguredHttpsSite,
  configured_reviewer : (String, () -> Bytes?)?,
  effect_current_account~ : ((String) -> Bytes?)? = None,
) -> Result[
  @installed_host.NativeClientSavedRunState,
  InstalledLocalRuntimeIssue,
] noraise {
  let original = self.original
  let (work, journal, runtime) = match
    original.open_checkpoint_answer(Some(self.connection)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let effect_owner = Ref(configured_reviewer)
  let result = journal
    .with_original_read_async(
      async fn(_) noraise {
        let policy = match
          installed_checkpoint_run_policy(journal, runtime, configured_reviewer) {
          Ok(policy) => policy
          Err(issue) => return Err(issue)
        }
        guard policy.sdk_publication_store() is Some(installation) else {
          return Err(Adoption(CustodyLost))
        }
        if effect_current_account is Some(current_account) {
          let (principal, _) = policy.subjects()
          effect_owner.val = Some((principal, () => current_account(principal)))
        }
        // Earlier answers in the batch may have occupied the original worker
        // while this approved Run was cancelled. Settle that exact pending
        // approval before opening the dispatch continuation.
        let reference = {
          namespace_id: installation.namespace_id,
          scope: @host.client_request_authority_scope_cid(selected.request()),
          definition_cid: selected.run_definition_cid(),
        }
        match
          recover_cancelled_effect_before_claim(
            original,
            work,
            journal,
            runtime,
            policy,
            installation,
            reference,
            now(),
          ) {
          Ok(Some(stopped)) => return Ok(stopped)
          Ok(None) => ()
          Err(issue) => return Err(issue)
        }
        let (saved, operation, store) = match
          work.open_saved_effect_answer(
            original, journal, runtime, installation,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        match
          saved.restore_application_in_original_read(
            original.request_limits,
            journal,
            operation,
            store,
            runtime,
            policy,
            installation,
            selected,
            now(),
            configured_reviewer~,
            configured_effect_owner=effect_owner.val,
            effect_current_account~,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(installed_saved_effect_answer_issue(issue))
        }
        let registered = {
          site,
          mapping: None,
          active: true,
          transport: None,
          returning: None,
        }
        work.registered_effect = Some(registered)
        defer {
          registered.active = false
        }
        saved
        .continue_application_in_original_read(
          journal,
          operation,
          store,
          policy,
          installation,
          now,
          if site.has_create_transport() {
            Some(registered.create_transport(journal, original))
          } else {
            None
          },
          legacy=Some(input => {
            let mapping = site.borrow_effect_mapping(
              policy.source_diagnostic_visibility(journal),
            )
            guard mapping.supplied() else {
              return Err(HostAttestationUnavailable)
            }
            registered.mapping = Some(mapping)
            registered.borrow(input)
          }),
          stop=site.stop_port(),
        )
        .map_err(installed_saved_effect_answer_issue)
      },
      retained_metadata=work.metadata,
    )
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  let returned = original.close_checkpoint_answer()
  if returned is Ok(_) && work.effect is Some(answer) {
    match
      answer.observe_returned_registered_effect_stop(
        journal,
        selected,
        effect_owner.val,
      ) {
      Ok(Some(stopped)) => {
        if !answer.has_returned_registered_unsent_refusal(stopped) {
          return Ok(stopped)
        }
        // Stop is already durable. This loan keeps any pending return under
        // checkpoint_answer without changing the stopped observation.
        let _ = with_installed_checkpoint_store(
          original,
          Some(self.connection),
          (original, work, journal, runtime) => {
            installed_checkpoint_run_policy(
              journal, runtime, configured_reviewer,
            ).bind(policy => {
              guard policy.sdk_publication_store() is Some(installation) else {
                return Err(Adoption(CustodyLost))
              }
              work.with_store(original, runtime, journal, installation, store => {
                answer
                .retire_returned_registered_unsent_refusal_in_original_read(
                  journal,
                  store,
                  installation.namespace_id,
                  selected,
                  stopped,
                )
                .map_err(issue => Adoption(issue))
              })
            })
          },
        )
        return Ok(stopped)
      }
      Ok(None) => ()
      Err(issue) => return result.bind(_ => Err(Adoption(issue)))
    }
  }
  result.bind(state => returned.map(_ => state))
}
