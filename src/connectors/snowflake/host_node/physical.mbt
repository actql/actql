///|
fn[T] erase(value : T) -> JsSnowflakeValue = "%identity"

///|
fn[T] restore(value : JsSnowflakeValue) -> T = "%identity"

///|
extern "js" fn property(
  ports : JsSnowflakeValue,
  key : String,
) -> JsSnowflakeValue =
  #|(ports, key) => ports[key]

///|
fn[T] port(ports : JsSnowflakeValue, key : String) -> T {
  restore(property(ports, key))
}

///|
extern "js" fn host_failure(cause : JsSnowflakeValue) -> @journal.HostError =
  #|cause => Object.assign(new Error("MoonBitHostFailure", {cause}), {code: "MoonBitHostFailure"})

///|
extern "js" fn response_body(response : JsSnowflakeValue) -> Bytes =
  #|response => response.body

///|
extern "js" fn response_status(value : JsSnowflakeValue) -> Int32 =
  #|value => {
  #|  const status = value?.statusCode;
  #|  return Number.isInteger(status) && (status | 0) === status ? status : 0;
  #|}

///|
extern "js" fn response_has_status(value : JsSnowflakeValue) -> Bool =
  #|value => Number.isInteger(value?.statusCode)

///|
extern "js" fn response_status_number(value : JsSnowflakeValue) -> Double =
  #|value => value.statusCode

///|
extern "js" fn response_encoding(response : JsSnowflakeValue) -> String =
  #|response => response.headers?.find(pair => pair[0] === "content-encoding")?.[1] ?? "identity"

///|
extern "js" fn same_response_body(
  left : JsSnowflakeValue,
  right : JsSnowflakeValue,
) -> Bool =
  #|(left, right) => left?.body === right.body

///|
fn select_observation(
  retained : JsSnowflakeValue,
  observed : JsSnowflakeValue?,
) -> JsSnowflakeValue {
  if observed is Some(response) && same_response_body(retained, response) {
    response
  } else {
    retained
  }
}

///|
fn observed_rejection(
  observation : JsSnowflakeValue,
  original : JsSnowflakeValue?,
) -> Bool {
  guard original is Some(response) &&
    physical_equal(observation, response) &&
    response_has_status(observation) else {
    return false
  }
  let status = response_status_number(observation)
  status != 202.0 && status != 408.0 && status < 500.0
}

///|
extern "js" fn make_request(
  original : @snowflake.StatementRequest,
  http_method : String,
  path : String,
  body : String?,
  authentication_type : String,
) -> JsSnowflakeValue =
  #|(original, method, path, body, authenticationType) => Object.freeze({
  #|  original,
  #|  request: Object.freeze({method, path, ...(body == null ? {} : {body}),
  #|    headers: [["user-agent", "actql-snowflake/0.1"],
  #|      ["x-snowflake-authorization-token-type", authenticationType]],
  #|    responseHeaders: ["content-encoding"]}),
  #|  project: observed => observed,
  #|})

///|
extern "js" fn set_detail(
  failure : @journal.HostError,
  key : String,
  value : @journal.HostError,
) -> Unit =
  #|(failure, key, value) => { Object.defineProperty(failure, key, {value}); }

///|
extern "js" fn set_observation(
  failure : @journal.HostError,
  value : JsSnowflakeValue,
) -> Unit =
  #|(failure, value) => {
  #|  if (value !== undefined) Object.defineProperty(failure, "observation", {value});
  #|}

///|
extern "js" fn set_original(
  failure : @journal.HostError,
  request_id : String,
  handle : String?,
) -> Unit =
  #|(failure, requestId, handle) => {
  #|  failure.originalStatement = Object.freeze({requestId, statementHandle: handle ?? undefined});
  #|}

///|
extern "js" fn successful_read() -> JsSnowflakeValue =
  #|() => ({ok: true})

///|
extern "js" fn failed_read(cause : @journal.HostError) -> JsSnowflakeValue =
  #|cause => ({ok: false, cause})

///|
extern "js" fn settle_read(
  pending : @js_async.Promise[JsSnowflakeValue],
) -> @js_async.Promise[Unit] =
  #|pending => pending.then(result => { if (!result.ok) throw result.cause; })

///|
extern "js" fn bind_read(
  read : (JsSnowflakeValue) -> @js_async.Promise[Unit],
  on_error : (
    @journal.HostError,
    JsSnowflakeValue,
    () -> Bool,
    (@journal.HostError, String) -> @journal.HostError,
  ) -> @journal.HostError,
  retire : () -> Bool,
) -> JsSnowflakeValue =
  #|(read, onError, retire) => Object.freeze({read, onError, retire})
