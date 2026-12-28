///|
pub type JsPrepareCredentialExchange = (
  String,
  String,
  Double,
  String,
  FixedArray[String],
  FixedArray[String],
  String,
) -> @js_async.Promise[@js_http.JsOriginalHttpTransport]

///|
/// Bind the installed physical exchange to the existing original-use owner.
/// The caller retains the same unfinished cleanup handle even when the
/// original HTTP response has already been received.
#export_name("clientOriginalCredentialHttpExchange")
pub fn client_original_credential_http_exchange(
  prepare : JsPrepareCredentialExchange,
  retain_cleanup : (@js_http.JsOriginalHttpTransport) -> Unit,
  max_response_bytes : Int32,
  chunk_extent : Int32,
  max_reads : Int32,
) -> @credential_resource.NativeLocalCredentialExchange[
  @js_http.JsOriginalHttpIssue,
] {
  (request, current) => {
    guard request.credential is SecretFile(path) else {
      return Err(@effect.DefinitelyNotSent(InvalidOriginalHttpRequest))
    }
    original_credential_http_exchange(
      (original, verb, names, values, body) => {
        prepare(
          original.url,
          path,
          original.expires_at_milliseconds.to_double(),
          verb,
          names,
          values,
          body,
        )
      },
      retain_cleanup,
      max_response_bytes,
      chunk_extent,
      max_reads,
    )(request, current)
  }
}

///|
fn original_credential_http_exchange(
  prepare : (
    @credential_resource.NativeLocalCredentialExchangeRequest,
    String,
    FixedArray[String],
    FixedArray[String],
    String,
  ) -> @js_async.Promise[@js_http.JsOriginalHttpTransport],
  retain_cleanup : (@js_http.JsOriginalHttpTransport) -> Unit,
  max_response_bytes : Int32,
  chunk_extent : Int32,
  max_reads : Int32,
  prepared~ : (@js_http.JsOriginalHttpTransport) -> Unit = _ => (),
  recognize_keyed_deadline~ : Bool = false,
  recognize_response_limit~ : Bool = false,
) -> @credential_resource.NativeLocalCredentialExchange[
  @js_http.JsOriginalHttpIssue,
] {
  (original, current) => {
    let request = original.bounded_http_request(max_response_bytes)
    let observed = @js_http.observe_guarded_js_original_http(
      request,
      original.use_cid,
      chunk_extent,
      max_reads,
      (verb_name, _, names, values, body) => {
        prepare(original, verb_name, names, values, body)
      },
      current,
      counted_headers=original.response_headers,
      prepared~,
      recognize_keyed_deadline~,
      recognize_response_limit~,
    )
    if observed.observation.cleanup_pending is Some(transport) {
      retain_cleanup(transport)
    }
    match observed.observation.result {
      Ok(receipt) => {
        let response : @physical_http.NativeHttpResponse = {
          status: receipt.response.status,
          body: receipt.response.body,
          headers: observed.response_headers,
        }
        Ok(response)
      }
      Err(issue) if observed.entered => Err(@effect.PossiblySent(issue))
      Err(issue) => Err(@effect.DefinitelyNotSent(issue))
    }
  }
}
