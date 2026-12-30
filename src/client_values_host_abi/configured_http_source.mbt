///|
#external
pub type JsInstalledSourceCredentialHeader

///|
extern "js" fn js_installed_source_credential_header(
  name : String,
  prefix : String,
) -> JsInstalledSourceCredentialHeader = "(name, prefix) => ({name, prefix})"

///|
#external
pub type JsInstalledSourceCredentialResolution

///|
#external
pub type JsInstalledSourceKeyPair

///|
extern "js" fn js_source_key_pair(
  private_key_environment : String,
  passphrase_environment : String,
  issue : (Bytes, Double, Double, Int32, (Bytes) -> Bytes) -> JsInstalledSourceCredentialResolution,
) -> JsInstalledSourceKeyPair = "(privateKeyEnvironment, passphraseEnvironment, issue) => ({privateKeyEnvironment, passphraseEnvironment: passphraseEnvironment || undefined, issue})"

///|
extern "js" fn js_key_pair_issued(
  bytes : Bytes,
  expiry : Double,
) -> JsInstalledSourceCredentialResolution = "(bytes, expiresAt) => ({kind:'acquired', bytes, expiresAt})"

///|
extern "js" fn js_key_pair_unavailable() -> JsInstalledSourceCredentialResolution = "() => undefined"

///|
extern "js" fn js_key_pair_expired() -> JsInstalledSourceCredentialResolution = "() => { throw new TypeError('SourceCredentialExpired') }"

///|
extern "js" fn js_no_source_key_pair() -> JsInstalledSourceKeyPair = "() => undefined"

///|
fn js_installed_source_key_pair(
  selection : @client.InstalledHttpSourceKeyPair?,
) -> JsInstalledSourceKeyPair {
  match selection {
    None => js_no_source_key_pair()
    Some(plan) =>
      js_source_key_pair(
        plan.private_key_environment,
        plan.passphrase_environment.unwrap_or(""),
        (digest, now, deadline, maximum, sign) => {
          guard now.is_finite() && deadline.is_finite() else {
            return js_key_pair_unavailable()
          }
          match
            plan.issue(
              now.to_int64(),
              maximum,
              () => Some(digest),
              unsigned => Some(sign(unsigned)),
              deadline=Some(deadline.to_int64()),
            ) {
            Ok((token, expiry)) =>
              js_key_pair_issued(token, expiry.to_double())
            Err(KeyPairUnavailable) => js_key_pair_unavailable()
            Err(KeyPairDeadline) => js_key_pair_expired()
          }
        },
      )
  }
}

///|
#external
pub type JsInstalledHttpSourceDecodedBody

///|
pub type JsDecodeInstalledHttpSourceBody = (Bytes, Int32) -> JsInstalledHttpSourceDecodedBody

///|
extern "js" fn JsInstalledHttpSourceDecodedBody::kind(self : Self) -> String = "result => result.kind"

///|
extern "js" fn JsInstalledHttpSourceDecodedBody::body(self : Self) -> Bytes = "result => result.body"

///|
extern "js" fn js_source_credential_bytes(
  result : JsInstalledSourceCredentialResolution,
) -> Bytes? = "(result) => result.kind === 'acquired' ? result.bytes : undefined"

///|
extern "js" fn js_source_credential_expiry(
  result : JsInstalledSourceCredentialResolution,
) -> Double = "result => result.expiresAt ?? 0"

///|
extern "js" fn js_source_credential_error(
  result : JsInstalledSourceCredentialResolution,
) -> Error = "(result) => result.issue"

///|
extern "js" fn js_return_failed_source_credential(
  result : JsInstalledSourceCredentialResolution,
) -> @js_async.Promise[Bool] = "(result) => result.close()"

///|
/// Return the original resolver before synchronous RowRun cleanup. A pending
/// return remains owned by the transport and cannot confirm a physical stop.
async fn return_failed_source_credential(
  pending : Ref[JsInstalledSourceCredentialResolution?],
) -> Bool noraise {
  guard pending.val is Some(resolution) else { return true }
  guard (js_return_failed_source_credential(resolution).wait() catch {
    _ => false
  }) else {
    return false
  }
  pending.val = None
  true
}

///|
extern "js" fn js_clear_source_credential(bytes : Bytes) -> Unit = "(bytes) => { bytes.fill(0) }"

///|
extern "js" fn js_source_credential_refused() -> Error = "() => Object.assign(new Error('SourceCredentialUnavailable'), {code: 'SourceCredentialUnavailable'})"

///|
extern "js" fn js_source_credential_unavailable(error : Error) -> Bool = "(error) => error?.code === 'SourceCredentialUnavailable'"

///|
pub type JsResolveInstalledHttpSource = (
  @client.InstalledHttpSourceSecret,
  Int32,
  Double,
  @credential_resource.NativeCredentialScope,
  String,
  JsInstalledSourceKeyPair,
) -> @js_async.Promise[JsInstalledSourceCredentialResolution]

///|
pub type JsPrepareInstalledHttpSource = (
  Bytes?,
  Int32,
  Int32,
  Int32,
  String,
  String,
  Bytes,
  JsInstalledSourceCredentialHeader,
  Double,
  Int32,
  String,
  FixedArray[String],
  FixedArray[String],
  FixedArray[String],
  String,
  Bool,
) -> @js_async.Promise[@js_http.JsOriginalHttpTransport]

///|
pub type JsRunSourceCredentialCommand = (
  String,
  FixedArray[String],
  FixedArray[String],
  FixedArray[String],
  Int32,
  Int32,
) -> @js_async.Promise[Bytes?]

///|
fn configured_http_source_body_reads(max_response_bytes : Int32) -> Int32 {
  // Each successful data pull makes at least one byte of progress. The same
  // response needs one final pull to observe EOF or prove a byte overflow.
  Int64::min(max_response_bytes.to_int64() + 1L, 2147483647L).to_int()
}

///|
fn InstalledLocalRuntime::bind_configured_http_sources(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  originals : Array[@installed_host.NativeLocalHttpSourceOriginal],
  runtime : @installed_host.NativeLocalPackagedRuntime,
  prepare : JsPrepareInstalledHttpSource,
  resolve : JsResolveInstalledHttpSource,
  run_command : JsRunSourceCredentialCommand?,
  decode : JsDecodeInstalledHttpSourceBody,
) -> Result[Unit, @installed_host.NativeLocalAdoptionIssue] {
  self.http_source_cleanup
  .assemble_sources(
    journal,
    runtime,
    originals,
    self.crypto,
    self.diagnostic_ceiling,
    physical => {
      Ok(
        configured_http_source_transport(
          physical, prepare, resolve, run_command, decode,
        ),
      )
    },
    sources=self.http_sources,
    discoveries=self.http_discoveries,
    host_resolver=true,
    primitives=self.root_primitives,
  )
  .map(_ => self.source_credential_command = run_command)
}

///|
fn installed_http_command_resolver(
  plan : @client.InstalledHttpSourceCommandCredential?,
  max_secret_bytes : Int32,
  run_command : JsRunSourceCredentialCommand?,
) -> (async () -> @installed_host.NativeLocalHttpSourceToken? noraise)? {
  match (plan, run_command) {
    (Some(plan), Some(run)) =>
      Some(
        @installed_host.native_local_http_source_command_credential(
          plan,
          max_secret_bytes,
          installed_check_monotonic_time,
          async fn(executable, arguments, environment) noraise {
            let names = []
            let values = []
            for name, value in environment {
              names.push(name)
              values.push(value)
            }
            run(
              executable,
              FixedArray::from_array(arguments.to_owned()),
              FixedArray::from_array(names),
              FixedArray::from_array(values),
              @installed_host.SOURCE_CREDENTIAL_COMMAND_OUTPUT_BYTES,
              @installed_host.SOURCE_CREDENTIAL_COMMAND_TIMEOUT_MS,
            ).wait() catch {
              _ => None
            }
          },
          js_clear_source_credential,
        ),
      )
    _ => None
  }
}

///|
fn configured_http_source_transport(
  physical : @installed_host.NativeLocalHttpSourcePhysical,
  prepare : JsPrepareInstalledHttpSource,
  resolve : JsResolveInstalledHttpSource,
  run_command : JsRunSourceCredentialCommand?,
  decode : JsDecodeInstalledHttpSourceBody,
) -> () -> @installed_host.NativeLocalHttpSourceTransport[
  @js_http.JsOriginalHttpIssue,
] {
  let command = installed_http_command_resolver(
    physical.command,
    physical.max_secret_bytes,
    run_command,
  )
  let (name, prefix) = physical.authentication.header()
  let credential_header = js_installed_source_credential_header(name, prefix)
  () => {
    let pending : Ref[@js_http.JsOriginalHttpTransport?] = Ref(None)
    let failed_credential : Ref[JsInstalledSourceCredentialResolution?] = Ref(
      None,
    )
    let return_physical = () => {
      @js_async.Promise::from_async(() => {
        if !return_failed_source_credential(failed_credential) {
          return false
        }
        match pending.val {
          None => true
          Some(transport) if transport.stop() => {
            pending.val = None
            true
          }
          Some(_) => false
        }
      })
    }
    let close = retry_site_physical_close(return_physical)
    @installed_host.NativeLocalHttpSourceTransport::{
      gzip: (body, maximum) => {
        let result = decode(body, maximum)
        match result.kind() {
          "decoded" => Ok(result.body())
          "limit" => Err(ResponseCapacity)
          _ => Err(InvalidResponse)
        }
      },
      resolve: async fn(scope, _, request) noraise {
        if command is Some(resolve) {
          guard resolve() is Some(token) else {
            return Err(
              @js_http.OriginalHttpTransport(js_source_credential_refused()),
            )
          }
          return Ok(token)
        }
        let acquired = resolve(
          physical.secret,
          physical.max_secret_bytes,
          request.expires_at_milliseconds.to_double(),
          scope,
          request.grant_cid,
          js_installed_source_key_pair(physical.key_pair),
        ).wait() catch {
          error => return Err(@js_http.OriginalHttpTransport(error))
        }
        guard js_source_credential_bytes(acquired) is Some(bytes) else {
          let issue = js_source_credential_error(acquired)
          failed_credential.val = Some(acquired)
          ignore(return_failed_source_credential(failed_credential))
          return Err(@js_http.OriginalHttpTransport(issue))
        }
        let expiry = js_source_credential_expiry(acquired)
        Ok(@installed_host.NativeLocalHttpSourceToken::{
          bytes,
          expires_at_milliseconds: if expiry > 0.0 {
            Some(expiry.to_int64())
          } else {
            None
          },
          clear: () => js_clear_source_credential(bytes),
          authentication_refused: () => (),
        })
      },
      exchange: (_, source) => {
        async fn(
          request,
          token,
          response_bound,
          current,
          keyed_deadline,
        ) noraise {
          guard response_bound <= physical.max_response_bytes else {
            return Err(
              @effect.DefinitelyNotSent(@js_http.InvalidOriginalHttpRequest),
            )
          }
          let quantum = @js_http.source_http_chunk_extent(response_bound)
          let reads = configured_http_source_body_reads(response_bound)
          let active : Ref[@js_http.JsOriginalHttpTransport?] = Ref(None)
          let dispatch = original_credential_http_exchange(
            (request, verb, names, values, body) => {
              prepare(
                physical.ca,
                response_bound,
                quantum,
                request.max_request_bytes,
                physical.origin,
                request.url,
                token,
                credential_header,
                request.expires_at_milliseconds.to_double(),
                @client.INSTALLED_HTTP_SOURCE_REQUEST_TIMEOUT_MS,
                verb,
                names,
                values,
                request.response_headers
                .map(names => FixedArray::from_array(names.names()))
                .unwrap_or([]),
                body,
                keyed_deadline,
              )
            },
            transport => pending.val = Some(transport),
            response_bound,
            quantum,
            reads,
            prepared=transport => active.val = Some(transport),
            recognize_keyed_deadline=keyed_deadline,
            recognize_response_limit=true,
          )
          source.with_physical_stop(
            () => if active.val is Some(transport) { transport.request_stop() },
            () => dispatch(request, current),
          )
        }
      },
      close: () => {
        (pending.val is None && failed_credential.val is None) || close()
      },
      finish: () => return_physical().wait() catch { _ => false },
      failure: issue => {
        match issue {
          OriginalHttpBody(BodyByteLimit | BodyReadLimit) => ResponseLimit
          OriginalHttpKeyedDeadline => KeyedDeadline
          OriginalHttpBody(InvalidBodyRead) | InvalidOriginalHttpRequest =>
            InvalidResponse
          OriginalHttpTransport(error) if js_source_credential_unavailable(
              error,
            ) => CredentialDenied
          _ => Unavailable
        }
      },
      wait: async fn(
        delay,
      ) -> Result[Unit, @js_http.JsOriginalHttpIssue] noraise {
        if delay < 0L || delay > 2147483647L {
          return Err(InvalidOriginalHttpRequest)
        }
        @async.sleep(delay.to_int())
        Ok(())
      },
    }
  }
}

///|
fn InstalledLocalRuntime::site_source_ports(
  self : Self,
) -> @installed_host.NativeLocalSiteInventory? {
  @installed_host.combine_native_local_site_sources(self.http_sources)
}
