///|
#external
pub type JsBigQueryHttpValue

///|
fn[T] erase_http_value(value : T) -> JsBigQueryHttpValue = "%identity"

///|
fn[T] restore_http_value(value : JsBigQueryHttpValue) -> T = "%identity"

///|
extern "js" fn http_port_value(
  ports : JsBigQueryHttpValue,
  key : String,
) -> JsBigQueryHttpValue =
  #|(ports, key) => ports[key]

///|
fn[T] http_port(ports : JsBigQueryHttpValue, key : String) -> T {
  restore_http_value(http_port_value(ports, key))
}

///|
async fn[T] await_http_port(
  action : () -> @js_async.Promise[T],
) -> Result[T, @node_journal.HostError] noraise {
  let unavailable = @node_journal.coded_error("BigQueryHttpInterrupted")
  @node_journal.await_value(action, error => error, unavailable) catch {
    _ => Err(unavailable)
  }
}

///|
extern "js" fn settle_original_port(
  action : () -> @js_async.Promise[JsBigQueryHttpValue],
  close : () -> Unit,
  accept : (JsBigQueryHttpValue) -> Unit,
  refuse : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(action, close, accept, refuse) => Promise.resolve().then(action).then(
  #|  value => { close(); accept(value); }, error => { close(); refuse(error); })

///|
extern "js" fn original_send_handle(
  pending : @js_async.Promise[HttpSendResult],
  finish : (HttpSendResult) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(pending, finish) => {
  #|  const send = pending.then(finish);
  #|  void send.catch(() => {});
  #|  return send;
  #|}

///|
extern "js" fn reject_http_run(
  cause : @node_journal.HostError,
) -> @js_async.Promise[JsBigQueryHttpValue] =
  #|cause => Promise.reject(cause)

///|
extern "js" fn provider_http_error_value(
  cause : JsBigQueryHttpValue,
) -> @node_journal.HostError =
  #|cause => Object.assign(new Error("MoonBitHostFailure", {cause}), {code: "MoonBitHostFailure"})

///|
fn[T] provider_http_error(cause : T) -> @node_journal.HostError {
  provider_http_error_value(erase_http_value(cause))
}

///|
extern "js" fn http_cleanup_error(
  cause : @node_journal.HostError,
) -> @node_journal.HostError =
  #|cause => Object.assign(new Error("BigQueryReadCleanupPending", {cause}), {code: "BigQueryReadCleanupPending"})

///|
extern "js" fn response_body(response : JsBigQueryHttpValue) -> Bytes =
  #|response => response.body

///|
extern "js" fn response_status(response : JsBigQueryHttpValue) -> Int32 =
  #|response => response.statusCode

///|
extern "js" fn response_encoding(response : JsBigQueryHttpValue) -> String =
  #|response => {
  #|  const value = response.headers?.find(pair => pair[0] === "content-encoding")?.[1];
  #|  return value === undefined ? "identity" : value;
  #|}

///|
extern "js" fn make_http_exchange(
  sequence : Int32,
  http_method : String,
  path : String,
  response : JsBigQueryHttpValue,
  wire_sha256 : String,
  decoded_sha256 : String,
) -> JsBigQueryHttpValue =
  #|(sequence, method, path, response, wireSha256, decodedSha256) => Object.freeze({
  #|  sequence, method, path, statusCode: response.statusCode, useCid: response.useCid, wireSha256, decodedSha256
  #|})

///|
extern "js" fn no_http_exchange() -> JsBigQueryHttpValue = "() => undefined"

///|
extern "js" fn make_read_success(
  project : String,
  job_id : String,
  location : String,
  pages : Int32,
  rows : Int64,
  exchanges : Int32,
  wire_bytes : Int64,
  decoded_bytes : Int64,
  last_exchange : JsBigQueryHttpValue,
) -> JsBigQueryHttpValue =
  #|(project, jobId, location, pages, rows, exchanges, wireBytes, decodedBytes, lastExchange) =>
  #|  ({ok: true, value: Object.freeze({project, jobId, location, pages, rows, exchanges, wireBytes, decodedBytes, lastExchange})})

///|
extern "js" fn make_original_job(
  project : String,
  job_id : String,
  location : String,
) -> JsBigQueryHttpValue =
  #|(project, jobId, location) => Object.freeze({project, jobId, location})

///|
extern "js" fn make_http_detail_value(
  name : String,
  value : JsBigQueryHttpValue,
  enumerable : Bool,
) -> JsBigQueryHttpValue =
  #|(name, value, enumerable) => [name, {value, enumerable, writable: enumerable, configurable: enumerable}]

///|
fn[T] make_http_detail(
  name : String,
  value : T,
  enumerable : Bool,
) -> JsBigQueryHttpValue {
  make_http_detail_value(name, erase_http_value(value), enumerable)
}

///|
extern "js" fn make_read_failure(
  cause : @node_journal.HostError,
  outcome : String,
  details : FixedArray[JsBigQueryHttpValue],
) -> JsBigQueryHttpValue =
  #|(cause, outcome, details) => ({ok: false, cause, outcome, details})

///|
priv struct BigQueryHttpPorts {
  current : () -> @js_async.Promise[Unit]
  initial : () -> @js_async.Promise[JsBigQueryHttpValue]
  authorization : (Int32, JsBigQueryHttpValue) -> @js_async.Promise[
    JsBigQueryHttpValue,
  ]
  open : (JsBigQueryHttpValue, Int32) -> Unit
  close : () -> Bool
  retire : (@bigquery_read.Read) -> Unit
  original : (
    @bigquery_read.JobRead,
    @bigquery_read.JobRequest,
    @bigquery_read.JobOriginalRecord,
    String,
    () -> @js_async.Promise[Unit],
  ) -> @js_async.Promise[JsBigQueryHttpValue]
  send : (JsBigQueryHttpValue, String, String, String?, Int32, Int32) -> @js_async.Promise[
    JsBigQueryHttpValue,
  ]
  gunzip : (Bytes, Int32) -> Bytes
  sha256 : (Bytes) -> String
  wait_after_read : (Int32) -> @js_async.Promise[Unit]
}

///|
fn http_ports(ports : JsBigQueryHttpValue) -> BigQueryHttpPorts {
  {
    current: http_port(ports, "current"),
    initial: http_port(ports, "initial"),
    authorization: http_port(ports, "authorization"),
    open: http_port(ports, "open"),
    close: http_port(ports, "close"),
    retire: http_port(ports, "retire"),
    original: http_port(ports, "original"),
    send: http_port(ports, "send"),
    gunzip: http_port(ports, "gunzip"),
    sha256: http_port(ports, "sha256"),
    wait_after_read: http_port(ports, "waitAfterRead"),
  }
}
