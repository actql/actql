///|
#external
pub type JsHubSpotHttpValue

///|
extern "js" fn hubspot_http_error(code : String) -> JsHubSpotHttpValue =
  #|code => Object.assign(new Error(code), {code})

///|
extern "js" fn throw_hubspot_http_error(code : String) -> Unit =
  #|code => { throw Object.assign(new Error(code), {code}); }

///|
extern "js" fn hubspot_http_failure(
  error : JsHubSpotHttpValue,
) -> JsHubSpotHttpValue =
  #|error => ({ok: false, error})

///|
extern "js" fn hubspot_http_success(
  value : JsHubSpotHttpValue,
) -> JsHubSpotHttpValue =
  #|value => ({ok: true, value})

///|
extern "js" fn hubspot_http_undefined() -> JsHubSpotHttpValue =
  #|() => undefined

///|
extern "js" fn settle_hubspot_http(
  action : () -> @js_async.Promise[JsHubSpotHttpValue],
  fulfilled : (JsHubSpotHttpValue) -> Unit,
  rejected : (JsHubSpotHttpValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(action, fulfilled, rejected) => Promise.resolve().then(action).then(fulfilled, rejected)

///|
async fn await_hubspot_http(
  action : () -> @js_async.Promise[JsHubSpotHttpValue],
) -> Result[JsHubSpotHttpValue, JsHubSpotHttpValue] {
  let result = Ref(Err(hubspot_http_error("HubSpotHttpInterrupted")))
  settle_hubspot_http(action, value => result.val = Ok(value), error => {
    result.val = Err(error)
  }).wait() catch {
    _ => ()
  }
  result.val
}

///|
extern "js" fn hubspot_path_segment(value : String) -> String =
  #|value => encodeURIComponent(value).replace(/[!'()*]/gu, unit => "%" + unit.charCodeAt(0).toString(16).toUpperCase())

///|
extern "js" fn hubspot_query_pair(
  name : String,
  value : String,
) -> JsHubSpotHttpValue =
  #|(name, value) => [name, value]

///|
extern "js" fn hubspot_http_request(
  http_method : String,
  path : String,
  query : FixedArray[JsHubSpotHttpValue],
  body : String,
  has_body : Bool,
) -> JsHubSpotHttpValue =
  #|(method, path, query, body, hasBody) => Object.freeze({method, path, query, headers: Object.freeze([Object.freeze(["accept", "application/json"])]), responseHeaders: Object.freeze([]), ...(hasBody ? {body} : {})})

///|
fn hubspot_declared_http_request(
  request : (@http.Method, String, Array[(String, String)]),
  body : String,
  has_body : Bool,
) -> JsHubSpotHttpValue {
  let (verb, path, query) = request
  hubspot_http_request(
    verb.name(),
    path,
    FixedArray::from_array(
      query.map(pair => hubspot_query_pair(pair.0, pair.1))[:],
    ),
    body,
    has_body,
  )
}

///|
#export_name("hubspotRequireHttpReadStatus")
pub fn hubspot_require_http_read_status(
  accepted : Bool,
  status : () -> Double,
  code : String,
) -> Unit {
  if !@http.accepted_credential_http_status(accepted, status, false) {
    throw_hubspot_http_error(code)
  }
}

///|
fn hubspot_http_properties_path(object_type : String) -> String {
  let (_, path, _) = object_properties_http_read(
    hubspot_path_segment(object_type),
  )
  path
}

///|
#export_name("hubspotHttpAccountRequest")
pub fn hubspot_http_account_request() -> JsHubSpotHttpValue {
  hubspot_declared_http_request(account_details_http_read(), "", false)
}

///|
#export_name("hubspotHttpPropertiesRequest")
pub fn hubspot_http_properties_request(
  object_type : String,
) -> JsHubSpotHttpValue {
  hubspot_declared_http_request(
    object_properties_http_read(hubspot_path_segment(object_type)),
    "",
    false,
  )
}

///|
extern "js" fn hubspot_http_utf8_length(body : String) -> Int32 =
  #|body => Buffer.byteLength(body)

///|
#export_name("hubspotHttpTargetRequest")
pub fn hubspot_http_target_request(
  object_type : String,
  body : String,
  max_bytes : Int32,
) -> JsHubSpotHttpValue {
  if hubspot_http_utf8_length(body) > max_bytes {
    throw_hubspot_http_error("HubSpotUpdateTargetRequestLimit")
  }
  hubspot_declared_http_request(
    object_batch_read_http_read(hubspot_path_segment(object_type)),
    body,
    true,
  )
}

///|
#export_name("hubspotHttpUpdateRequest")
pub fn hubspot_http_update_request(
  object_type : String,
  path_prefix : String,
  path_suffix : String,
  body : String,
  max_bytes : Int32,
  check_current : () -> Unit,
) -> JsHubSpotHttpValue {
  if hubspot_http_utf8_length(body) > max_bytes {
    throw_hubspot_http_error("HubSpotUpdateRequestLimit")
  }
  check_current()
  hubspot_http_request(
    "POST",
    path_prefix + hubspot_path_segment(object_type) + path_suffix,
    [],
    body,
    true,
  )
}

///|
#export_name("hubspotHttpEffectReadUsesTargetGate")
pub fn hubspot_http_effect_read_uses_target_gate(
  slot : String,
  has_gate : Bool,
) -> Bool {
  has_gate && slot == "target"
}

///|
extern "js" fn hubspot_http_origin_matches(
  current : JsHubSpotHttpValue,
  expected : String,
) -> Bool =
  #|(current, expected) => current === expected

///|
#export_name("hubspotRequireHttpUpdateOrigin")
pub fn hubspot_require_http_update_origin(
  current : JsHubSpotHttpValue,
  expected : String,
) -> Unit {
  if !hubspot_http_origin_matches(current, expected) {
    throw_hubspot_http_error("ForeignHubSpotUpdateOrigin")
  }
}

///|
extern "js" fn hubspot_unclassified_http_update() -> JsHubSpotHttpValue =
  #|() => Object.freeze({kind: "unclassified-response"})

///|
extern "js" fn hubspot_applied_http_update(
  target : String,
) -> JsHubSpotHttpValue =
  #|target => Object.freeze({kind: "typed-success-response", outcome: Object.freeze({state: "applied", action: "updated", result: Object.freeze({id: target})})})

///|
#export_name("hubspotProjectHttpUpdate")
pub fn hubspot_project_http_update(
  request : @catalog.RecordBatchRequest,
  status : Double,
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  expected_target : () -> JsHubSpotHttpValue,
) -> JsHubSpotHttpValue {
  if status - status != 0.0 || status != status.floor() {
    throw_hubspot_http_error("InvalidHubSpotWriteObservation")
  }
  let success_status = status == 200.0
  let provider_status = if success_status { 200 } else { 0 }
  let projected = @catalog.project_record_write_success(
    request, provider_status, body, max_bytes, max_nodes, max_depth, max_rows,
  )
  match @http.classify_write_http_projection(success_status, projected) {
    Unclassified(_) | UntypedProviderResponse(_) =>
      hubspot_unclassified_http_update()
    Classified(response) => {
      let expected = expected_target()
      guard @catalog.record_write_response_count(response) == 1 &&
        @catalog.record_write_response_result(response, 0)
        is Some({ id, created: false, }) &&
        hubspot_http_origin_matches(expected, id) else {
        throw_hubspot_http_error("ForeignHubSpotUpdateResponse")
        panic()
      }
      hubspot_applied_http_update(id)
    }
  }
}
