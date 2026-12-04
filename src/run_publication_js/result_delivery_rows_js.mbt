///|
#external
pub type JsResultDeliveryRowIO

///|
#external
pub type JsResultDeliveryRowReply

///|
#external
priv type JsDeliveryValue

///|
priv suberror JsDeliveryRefusal {
  JsDeliveryRefusal(JsDeliveryValue)
}

///|
fn[T] delivery_value(value : T) -> JsDeliveryValue = "%identity"

///|
fn[T] delivery_cast(value : JsDeliveryValue) -> T = "%identity"

///|
extern "js" fn delivery_call(
  action : () -> JsDeliveryValue,
  returned : (JsDeliveryValue) -> Unit,
  failed : (JsDeliveryValue) -> Unit,
) -> Unit =
  #|(action, returned, failed) => {
  #|  let value;
  #|  try { value = action(); } catch (cause) { failed(cause); return; }
  #|  returned(value);
  #|}

///|
extern "js" fn delivery_wait(
  action : () -> JsDeliveryValue,
  returned : (JsDeliveryValue) -> Unit,
  failed : (JsDeliveryValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (action, returned, failed) => {
  #|  let value;
  #|  try { value = await action(); } catch (cause) { failed(cause); return; }
  #|  returned(value);
  #|}

///|
fn[T] delivery_sync(action : () -> T) -> T raise JsDeliveryRefusal {
  let result : Ref[Result[T, JsDeliveryValue]?] = Ref(None)
  delivery_call(
    () => delivery_value(action()),
    value => result.val = Some(Ok(delivery_cast(value))),
    cause => result.val = Some(Err(cause)),
  )
  match result.val.unwrap() {
    Ok(value) => value
    Err(cause) => raise JsDeliveryRefusal(cause)
  }
}

///|
async fn[T] delivery_await(action : () -> @js_async.Promise[T]) -> T {
  let result : Ref[Result[T, JsDeliveryValue]?] = Ref(None)
  delivery_wait(
    () => delivery_value(action()),
    value => result.val = Some(Ok(delivery_cast(value))),
    cause => result.val = Some(Err(cause)),
  ).wait()
  match result.val.unwrap() {
    Ok(value) => value
    Err(cause) => raise JsDeliveryRefusal(cause)
  }
}

///|
extern "js" fn delivery_reply(
  failed : Bool,
  value : JsDeliveryValue,
) -> JsResultDeliveryRowReply = "(failed, value) => ({failed, value})"

///|
extern "js" fn delivery_internal_error(message : String) -> JsDeliveryValue = "(message) => new Error(message)"

///|
extern "js" fn delivery_attempt_error(
  failure : (String) -> JsDeliveryValue,
  cause : JsDeliveryValue,
) -> JsDeliveryValue = "(failure, cause) => failure('InvalidResultDeliveryAttemptState', cause)"

///|
async fn[T] delivery_reply_from_async(
  action : async () -> T,
  failure : (String) -> JsDeliveryValue,
) -> JsResultDeliveryRowReply {
  delivery_reply(false, delivery_value(action())) catch {
    cause => delivery_reply(true, delivery_failure_value(cause, failure))
  }
}

///|
fn delivery_failure_value(
  cause : Error,
  failure : (String) -> JsDeliveryValue,
) -> JsDeliveryValue {
  match cause {
    JsDeliveryRefusal(value) => value
    @publication.InvalidDeliveryWorkspace =>
      failure("InvalidResultDeliveryWorkspace")
    @publication.DeliveryAuthorizationDenied => failure("ResultDeliveryDenied")
    @publication.DeliveryGrantExpired => failure("ResultDeliveryGrantExpired")
    @publication.DeliveryByteLimit => failure("ResultDeliveryByteLimit")
    @publication.DeliveryInvalidDigest => failure("InvalidResultDeliveryDigest")
    @publication.DeliveryInvalidAttempt =>
      failure("InvalidResultDeliveryAttemptState")
    @publication.DeliveryAttemptReissueFailed(error) =>
      delivery_attempt_error(failure, delivery_failure_value(error, failure))
    @publication.DeliveryRecordChildPending =>
      failure("ResultDeliveryDurabilityPending")
    @publication.DeliveryUnresolvedAttempt =>
      failure("ResultDeliveryAttemptUnresolved")
    @publication.DeliveryTerminalAttempt =>
      failure("ResultDeliveryAttemptTerminal")
    cause => delivery_internal_error(cause.to_string())
  }
}

///|
type JsRowReader = (
  (String) -> @js_async.Promise[JsResultDeliveryRowReply],
  (Int32) -> @js_async.Promise[JsResultDeliveryRowReply],
  Bool,
) -> @js_async.Promise[Unit]

///|
type JsRowPort = (
  () -> Double,
  (Int32) -> FixedArray[Double],
  (String) -> @js_async.Promise[FixedArray[Double]],
  (Int32, String) -> Bytes,
  JsRowReader,
  (Bytes) -> @js_async.Promise[Unit],
  () -> Unit,
  (String) -> JsDeliveryValue,
) -> @js_async.Promise[JsResultDeliveryRowReply]

///|
extern "js" fn with_delivery_row_port(
  port : JsResultDeliveryRowIO,
  drive : JsRowPort,
) -> @js_async.Promise[JsResultDeliveryRowReply] =
  #|(port, drive) => drive(port.window, port.grow, port.fund, port.encode,
  #|  port.read, port.write, port.current, port.failure)

///|
fn delivery_row_admission(
  values : FixedArray[Double],
) -> @publication.ResultDeliveryRowAdmission {
  { units: values[0], window: values[1], }
}

///|
fn drive_result_delivery_rows_js(
  port : JsResultDeliveryRowIO,
  funded : Bool,
  limit : Double,
) -> @js_async.Promise[JsResultDeliveryRowReply] {
  with_delivery_row_port(port, (
    window,
    grow,
    fund,
    encode,
    read,
    write,
    current,
    failure,
  ) => {
    @js_async.Promise::from_async(() => {
      delivery_reply_from_async(
        () => {
          let workspace : @publication.ResultDeliveryRowWorkspace? = if funded {
            Some({
              window: delivery_sync(window),
              grow: units => {
                delivery_row_admission(delivery_sync(() => grow(units)))
              },
              retain: row => {
                delivery_row_admission(delivery_await(() => fund(row)))
              },
            })
          } else {
            None
          }
          @publication.drive_result_delivery_rows(
            {
              begin: () => delivery_sync(() => encode(0, "")),
              row: row => delivery_sync(() => encode(1, row)),
              end: () => delivery_sync(() => encode(2, "")),
              current: () => delivery_sync(current),
              write: bytes => delivery_await(() => write(bytes)),
              read: (accept, before_grow) => {
                delivery_await(() => {
                  read(
                    row => {
                      @js_async.Promise::from_async(() => {
                        delivery_reply_from_async(() => accept(row), failure)
                      })
                    },
                    units => {
                      @js_async.Promise::from_async(() => {
                        delivery_reply_from_async(
                          () => before_grow.unwrap()(units),
                          failure,
                        )
                      })
                    },
                    before_grow is Some(_),
                  )
                })
              },
            },
            workspace,
            limit,
          )
        },
        failure,
      )
    })
  })
}
