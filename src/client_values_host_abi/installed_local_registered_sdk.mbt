///|
#external
pub type InstalledRegisteredSdkAttempt

///|
#external
priv type InstalledRegisteredSdkObservation

///|
pub struct InstalledRegisteredSdkHttpLimits {
  request_bytes : Int32
  response_bytes : Int32
  chunk_bytes : Int32
  chunks : Int32
  header_bytes : Int32
  request_header_count : Int32
  response_headers : FixedArray[String]
}

///|
pub type InstalledRegisteredSdkPrepare = (
  String,
  String,
  String,
  @model.AdmittedStructuredModelProvider,
  (String, String, String, String, String, String, String),
  (String, Double, Double, Int64, Int64?),
  InstalledRegisteredSdkHttpLimits,
) -> InstalledRegisteredSdkAttempt

///|
pub struct InstalledRegisteredSdk {
  provider_original : (String) -> String?
  prepare : InstalledRegisteredSdkPrepare
}

///|
#export_name("clientInstalledLocalRegisteredSdkSelected")
pub fn client_installed_local_registered_sdk_selected(
  selection : InstalledLocalOptionsSelection,
) -> Bool {
  selection.registered_sdk
}

///|
#export_name("clientInstallLocalRegisteredSdk")
pub fn client_install_local_registered_sdk(
  owner : InstalledLocalRuntime,
  provider_original : (String) -> String?,
  prepare : InstalledRegisteredSdkPrepare,
) -> Bool {
  guard owner.requires_registered_sdk &&
    owner.journal is Some(_) &&
    owner.registered_sdk is None &&
    owner.submissions.is_empty() else {
    return false
  }
  owner.registered_sdk = Some({ provider_original, prepare, })
  true
}

///|
#export_name("clientInstalledLocalRegisteredSdkRouteMatches")
pub fn client_installed_local_registered_sdk_route_matches(
  admitted : @model.AdmittedStructuredModelProvider,
  selector : String,
  model_id : String,
  api_mode : String,
  endpoint : String,
) -> Bool {
  @model.admitted_structured_model_route_matches(admitted, {
    selector,
    model_id,
    adapter_kind: "ai-sdk",
    api_mode,
    endpoint,
  })
}

///|
// The physical callback returns a JavaScript handle or undefined.
extern "js" fn InstalledRegisteredSdkAttempt::is_missing(self : Self) -> Bool = "value => value === undefined"

///|
#external
priv type InstalledRegisteredSdkPreparationPoll

///|
extern "js" fn InstalledRegisteredSdkAttempt::poll(
  self : Self,
) -> InstalledRegisteredSdkPreparationPoll = "port => port.poll()"

///|
extern "js" fn InstalledRegisteredSdkPreparationPoll::kind(
  self : Self,
) -> String = "item => item.kind"

///|
extern "js" fn InstalledRegisteredSdkPreparationPoll::bytes(
  self : Self,
) -> Int32 = "item => item.bytes"

///|
extern "js" fn InstalledRegisteredSdkPreparationPoll::additional_request_refused(
  self : Self,
) -> Bool = "item => item.issue === 'SdkAdditionalRequestRefused'"

///|
extern "js" fn InstalledRegisteredSdkAttempt::invoke(
  self : Self,
  ca : Bytes,
  connect_ms : Int32,
  headers_ms : Int32,
  body_ms : Int32,
  call_ms : Int32,
  authorize : () -> Bool,
) -> @js_async.Promise[InstalledRegisteredSdkObservation] =
  #| (port, ca, connectMs, headersMs, bodyMs, callMs, authorize) =>
  #|   port.invoke(ca, {connectMs, headersMs, bodyMs, callMs}, authorize)

///|
extern "js" fn InstalledRegisteredSdkObservation::start(self : Self) -> String = "value => value.start"

///|
extern "js" fn InstalledRegisteredSdkObservation::status(self : Self) -> Int32 = "value => value.raw === undefined ? 0 : value.raw.status"

///|
extern "js" fn InstalledRegisteredSdkObservation::body(self : Self) -> Bytes = "value => value.raw.body"

///|
extern "js" fn InstalledRegisteredSdkObservation::headers(
  self : Self,
) -> FixedArray[String] = "value => value.raw.headers.flatMap(([name, field]) => [name, field])"

///|
extern "js" fn InstalledRegisteredSdkObservation::complete(self : Self) -> Bool = "value => value.raw?.transportComplete === true"

///|
extern "js" fn InstalledRegisteredSdkObservation::stop(
  self : Self,
) -> (() -> Bool)? = "value => value.stopPending"

///|
extern "js" fn InstalledRegisteredSdkAttempt::confirm_saved(
  self : Self,
  receipt : @model.ModelSavedRawReceipt,
  bytes : Bytes,
) -> @js_async.Promise[Unit] = "(port, receipt, bytes) => port.confirmSaved(receipt, bytes)"

///|
extern "js" fn InstalledRegisteredSdkAttempt::read_decoded(
  self : Self,
  receipt : @model.ModelSavedRawReceipt,
  bytes : Bytes,
) -> @model.ModelSavedSdkReport? =
  #| (port, receipt, bytes) => {
  #|   const report = port.readDecoded(receipt, bytes);
  #|   if (report === undefined) return undefined;
  #|   return {_0: report.text, _1: report.finish, _2: report.inputTokens,
  #|     _3: report.outputTokens, _4: report.model, _5: report.requestId,
  #|     _6: report.finishReason, _7: report.complete, _8: report.metadataName,
  #|     _9: report.metadataValue};
  #| }

///|
extern "js" fn InstalledRegisteredSdkAttempt::cancel(self : Self) -> Unit = "port => port.cancel()"

///|
extern "js" fn InstalledRegisteredSdkAttempt::cleanup(self : Self) -> Bool = "port => port.cleanup()"

///|
extern "js" fn InstalledRegisteredSdkAttempt::retire_unentered(
  self : Self,
  timeout : Int32,
) -> @js_async.Promise[Bool] = "(port, timeout) => port.retireUnentered(timeout)"

///|
fn InstalledRegisteredSdk::bind_model_port(
  self : Self,
  provider : String,
  selector : String,
  credential : String,
  limits : @environment.ModelResponseProfileLimits,
) -> @installed_host.NativeRegisteredSdkPort {
  let http_limits : InstalledRegisteredSdkHttpLimits = {
    request_bytes: limits.request_bytes,
    response_bytes: limits.response_bytes,
    chunk_bytes: limits.chunk_bytes,
    chunks: limits.chunks,
    header_bytes: limits.header_bytes,
    request_header_count: @model.MODEL_REGISTERED_SDK_REQUEST_HEADER_COUNT,
    response_headers: FixedArray::from_array(
      @model.model_original_http_response_headers(),
    ),
  }
  (admitted, projection, policy) => {
    let attempt = (self.prepare)(
      provider, selector, credential, admitted, projection, policy, http_limits,
    )
    if attempt.is_missing() {
      return Err(@model.InvalidProvider)
    }
    Ok({
      advance: () => {
        let observed = attempt.poll()
        match observed.kind() {
          "pending" => return Ok(None)
          "rejected" if observed.additional_request_refused() =>
            return Err(@model.AdditionalRequestRefused)
          "prepared" => ()
          _ => return Err(@model.InvalidProvider)
        }
        let bytes = observed.bytes()
        if bytes < 0 {
          return Err(@model.InvalidProvider)
        }
        if bytes == 0 {
          return Ok(None)
        }
        Ok(
          Some({
            wire_bytes: bytes.to_int64(),
            invoke: async fn(use_cid, policy, ca, authorize) noraise {
              installed_registered_sdk_observation(
                attempt, use_cid, policy, ca, authorize,
              )
            },
            cancel: () => attempt.cancel(),
            retire_unentered: async fn(timeout) noraise {
              attempt.retire_unentered(timeout).wait() catch {
                _ => false
              }
            },
            confirm_saved: async fn(receipt, body) noraise {
              attempt.confirm_saved(receipt, body).wait() catch {
                _ => ()
              }
            },
            read_decoded: (_, receipt, body) => {
              attempt.read_decoded(receipt, body)
            },
          }),
        )
      },
      cleanup: () => attempt.cleanup(),
    })
  }
}

///|
async fn installed_registered_sdk_observation(
  attempt : InstalledRegisteredSdkAttempt,
  use_cid : String,
  policy : @installed_host.NativeModelCooperativeHttpPolicy,
  ca : Bytes?,
  authorize : () -> Bool,
) -> @installed_host.NativeModelCooperativeHttpObservation noraise {
  guard ca is Some(ca) && policy.connect_timeout_ms is Some(connect) else {
    return {
      start: HttpRefused(PreparationUnavailable),
      receipt: None,
      transport_eof: false,
      stop_pending: Some(() => attempt.cleanup()),
    }
  }
  let mut authorized = false
  let operation = policy.operation_timeout_ms
  let observed = attempt
    .invoke(ca, connect, operation, operation, operation, () => {
      let allowed = authorize()
      if allowed {
        authorized = true
      }
      allowed
    })
    .wait() catch {
      _ =>
        return {
          start: if authorized {
            HttpEntered
          } else {
            HttpRefused(PreparationUnavailable)
          },
          receipt: None,
          transport_eof: false,
          stop_pending: Some(() => attempt.cleanup()),
        }
    }
  let status = observed.status()
  let receipt = if status == 0 {
    None
  } else {
    let headers = observed.headers()
    Some(@connector_io.Receipt::{
      use_cid,
      response: {
        accepted: @connector_io.http_status_succeeded(status),
        status,
        headers: Array::makei(headers.length() / 2, index => {
          (headers[2 * index], headers[2 * index + 1])
        }),
        body: observed.body(),
      },
    })
  }
  let stop_pending : (async () -> Bool noraise)? = observed
    .stop()
    .map(stop => () => stop())
  {
    start: match observed.start() {
      "entered" => HttpEntered
      "credential_unavailable" => HttpRefused(CredentialUnavailable)
      "authorization_refused" => HttpRefused(AuthorizationRefused)
      "cancelled" => HttpCancelled
      _ => HttpRefused(PreparationUnavailable)
    },
    receipt,
    transport_eof: observed.complete(),
    stop_pending,
  }
}

///|
fn InstalledLocalRuntime::prepare_registered_model_materials(
  self : Self,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
  lend_transport~ : Bool,
  saved~ : @environment.ModelExecutionContract? = None,
) -> Result[
  (
    @environment.ModelExecutionContract,
    @installed_host.NativeRegisteredSdkModelRecovery,
  )?,
  @installed_host.NativeClientModelHttpIssue,
] {
  guard self.journal is Some(journal) else { return Err(ForeignOriginal) }
  let physical = self.registered_sdk.map(sdk => @installed_host.NativeRegisteredSdkPorts::{
    provider_original: sdk.provider_original,
    model_port: (provider, selector, credential, bounds) => {
      sdk.bind_model_port(provider, selector, credential, bounds)
    },
  })
  journal.prepare_registered_model_materials_in_original_read(
    occurrence,
    limits,
    physical,
    lend_transport~,
    saved~,
  )
}
