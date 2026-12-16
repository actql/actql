///|
extern "js" fn is_account_string(value : JsHubSpotHttpValue) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn account_string_length(value : JsHubSpotHttpValue) -> Int32 = "value => value.length"

///|
extern "js" fn is_account_binding(value : JsHubSpotHttpValue) -> Bool = "value => value !== null && typeof value === 'object'"

///|
extern "js" fn is_account_callback(value : JsHubSpotHttpValue) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn is_account_integer(value : Double) -> Bool = "Number.isSafeInteger"

///|
fn account_limit_valid(value : Double) -> Bool {
  is_account_integer(value) && value > 0.0 && value < 2147483647.0
}

///|
#export_name("hubspotValidateAccountObservation")
pub fn hubspot_validate_account_observation(
  portal : JsHubSpotHttpValue,
  binding : JsHubSpotHttpValue,
  bytes : Double,
  nodes : Double,
  depth : Double,
  project : JsHubSpotHttpValue,
  current : JsHubSpotHttpValue,
  charge : JsHubSpotHttpValue,
  consume : JsHubSpotHttpValue,
  send : JsHubSpotHttpValue,
) -> Unit {
  if !is_account_string(portal) ||
    account_string_length(portal) < 1 ||
    account_string_length(portal) > 11 ||
    !is_account_binding(binding) ||
    !account_limit_valid(bytes) ||
    !account_limit_valid(nodes) ||
    !account_limit_valid(depth) ||
    !is_account_callback(project) ||
    !is_account_callback(current) ||
    !is_account_callback(charge) ||
    !is_account_callback(consume) ||
    !is_account_callback(send) {
    throw_hubspot_http_error("InvalidHubSpotAccountObservation")
  }
}

///|
pub(all) struct HubSpotAccountObservationPorts {
  stop : () -> Unit
  current : () -> @js_async.Promise[JsHubSpotHttpValue]
  send : (JsHubSpotHttpValue) -> @js_async.Promise[JsHubSpotHttpValue]
  charge : (JsHubSpotHttpValue) -> @js_async.Promise[JsHubSpotHttpValue]
  project : (JsHubSpotHttpValue) -> JsHubSpotHttpValue
  consume : (JsHubSpotHttpValue) -> @js_async.Promise[JsHubSpotHttpValue]
  failure : (
    String,
    String,
    JsHubSpotHttpValue,
    JsHubSpotHttpValue,
    JsHubSpotHttpValue,
  ) -> JsHubSpotHttpValue
}

///|
extern "js" fn run_hubspot_account_callback(
  run : () -> Unit,
  reject : (JsHubSpotHttpValue) -> Unit,
) -> Unit = "(run, reject) => { try { run(); } catch (error) { reject(error); } }"

///|
fn[A] checked_account_callback(run : () -> A) -> Result[A, JsHubSpotHttpValue] {
  let result = Ref(None)
  run_hubspot_account_callback(() => result.val = Some(Ok(run())), error => {
    result.val = Some(Err(error))
  })
  result.val.unwrap()
}

///|
extern "js" fn account_response_acceptance(
  response : JsHubSpotHttpValue,
) -> Bool = "response => response.accepted"

///|
extern "js" fn account_response_status(response : JsHubSpotHttpValue) -> Double = "response => response.statusCode"

///|
extern "js" fn account_response_body(
  response : JsHubSpotHttpValue,
) -> JsHubSpotHttpValue = "response => response.body"

///|
extern "js" fn account_error_field(
  error : JsHubSpotHttpValue,
  name : String,
) -> JsHubSpotHttpValue = "(error, name) => error?.[name]"

///|
extern "js" fn account_error_string(value : JsHubSpotHttpValue) -> String = "value => value"

///|
extern "js" fn account_nullish(value : JsHubSpotHttpValue) -> Bool = "value => value == null"

///|
extern "js" fn account_error_code(code : String) -> JsHubSpotHttpValue = "value => value"

///|
extern "js" fn reject_account_observation(
  error : JsHubSpotHttpValue,
) -> JsHubSpotHttpValue = "error => Promise.reject(error)"

///|
extern "js" fn account_observation_value(
  identity : JsHubSpotHttpValue,
  response : JsHubSpotHttpValue,
) -> JsHubSpotHttpValue = "(identity, response) => Object.freeze({identity, response})"

///|
async fn current_account_read(
  ports : HubSpotAccountObservationPorts,
) -> Result[Unit, JsHubSpotHttpValue] {
  match await_hubspot_http(ports.current) {
    Err(error) => Err(error)
    Ok(_) => checked_account_callback(ports.stop)
  }
}

///|
async fn consume_account_response(
  ports : HubSpotAccountObservationPorts,
  response : JsHubSpotHttpValue,
) -> Result[JsHubSpotHttpValue, JsHubSpotHttpValue] {
  let accepted = match
    checked_account_callback(() => {
      @http.accepted_credential_http_status(
        account_response_acceptance(response),
        () => account_response_status(response),
        false,
      )
    }) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let charge = match
    await_hubspot_http(() => (ports.charge)(account_response_body(response))) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if current_account_read(ports) is Err(error) {
    return Err(error)
  }
  if !accepted {
    return Err(hubspot_http_error("HubSpotAccountObservationRejected"))
  }
  let identity = match
    checked_account_callback(() => {
      (ports.project)(account_response_body(response))
    }) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if await_hubspot_http(() => (ports.consume)(charge)) is Err(error) {
    return Err(error)
  }
  current_account_read(ports).map(_ => {
    account_observation_value(identity, response)
  })
}

///|
#export_name("hubspotRunAccountObservation")
pub fn hubspot_run_account_observation(
  scope_operation : String,
  ports : HubSpotAccountObservationPorts,
) -> @js_async.Promise[JsHubSpotHttpValue] {
  @js_async.Promise::from_async(() => {
    if scope_operation != "hubspot:account:details" {
      return reject_account_observation(
        hubspot_http_error("ForeignHubSpotAccountOperation"),
      )
    }
    if checked_account_callback(ports.stop) is Err(error) {
      return reject_account_observation(error)
    }
    if current_account_read(ports) is Err(error) {
      return reject_account_observation(error)
    }
    let response = match
      await_hubspot_http(() => (ports.send)(hubspot_http_account_request())) {
      Ok(value) => value
      Err(error) => return reject_account_observation(error)
    }
    match consume_account_response(ports, response) {
      Ok(value) => value
      Err(cause) => {
        let message = account_error_field(cause, "message")
        let name = account_error_field(cause, "name")
        let code = account_error_field(cause, "code")
        let fallback = "HubSpotAccountObservationFailed"
        reject_account_observation(
          (ports.failure)(
            if is_account_string(message) {
              account_error_string(message)
            } else {
              fallback
            },
            if is_account_string(name) {
              account_error_string(name)
            } else {
              "Error"
            },
            if account_nullish(code) {
              account_error_code(fallback)
            } else {
              code
            },
            cause,
            response,
          ),
        )
      }
    }
  })
}
