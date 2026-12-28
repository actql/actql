///|
/// The checkpoint answer retains any uncertain physical close until it returns.
priv struct InstalledRegisteredEffectWork {
  site : NodeConfiguredHttpsSite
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
    self.site.stop_port().map(stop => stop()) |> ignore
    return false
  }
  if self.start_transport_return() is Some(_) {
    return false
  }
  true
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
  credential_environment : String?
  authentication_name : String
  authentication_prefix : String
  resolve_command : (() -> @js_async.Promise[Bytes?])?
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
  let resolve_command = installed_http_command_resolver(
    physical.credential_command,
    secret_bytes,
    original.source_credential_command,
  ).map(resolve => {
    () => {
      @js_async.Promise::from_async(() => resolve().map(value => value.bytes))
    }
  })
  let exchange = original_credential_http_exchange(
    (request, verb, names, values, body) => {
      let (authentication_name, authentication_prefix) = physical.authentication.header()
      self.site.prepare_adopted_create_http({
        origin: physical.origin,
        credential_environment: physical.credential_environment,
        authentication_name,
        authentication_prefix,
        resolve_command,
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
  ports : InstalledLocalCheckpointPorts,
  configured_reviewer : (String, () -> Bytes?)?,
  effect_current_account~ : ((String) -> Bytes?)? = None,
  answer_connection~ : @host.ClientLocalConnectionLease? = None,
) -> Result[
  @installed_host.NativeClientSavedRunState,
  InstalledLocalRuntimeIssue,
] noraise {
  let original = self.original
  let site = ports.site
  let (work, journal, runtime) = match
    original.open_checkpoint_answer(Some(self.connection)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let effect_owner = Ref(configured_reviewer)
  let observed_failure : Ref[(InstalledLocalRunRef, Int64, Int64)?] = Ref(None)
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
          recover_effect_stop_before_claim(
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
        let observe_failure = () => {
          observed_failure.val = saved
            .failed_application_observation_in_original_read(
              journal,
              now().to_int64(),
            )
            .map(observed => (reference, observed.0, observed.1))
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
          Err(issue) => {
            observe_failure()
            return Err(installed_saved_effect_answer_issue(issue))
          }
        }
        let registered = {
          site,
          active: true,
          transport: None,
          returning: None,
        }
        work.registered_effect = Some(registered)
        defer {
          registered.active = false
        }
        let applied = saved.continue_application_in_original_read(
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
          target_answer=ports.decide.host_answer(),
          stop=site.stop_port(),
        )
        if applied is Err(_) {
          observe_failure()
        }
        applied.map_err(installed_saved_effect_answer_issue)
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
  if returned is Ok(_) &&
    result is Err(issue) &&
    observed_failure.val is Some((reference, revision, expires_ms)) {
    for observer in original.effect_waits {
      observer.observe_returned_failure(reference, revision, expires_ms, issue)
    }
    if answer_connection is Some(connection) {
      original.retain_returned_effect_wait_failure(
        { connection, reference, revision, expires_ms, issue, },
        now().to_int64(),
      )
    }
  }
  result.bind(state => returned.map(_ => state))
}
