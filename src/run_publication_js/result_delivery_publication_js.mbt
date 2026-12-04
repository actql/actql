///|
#external
pub type JsResultDeliveryIO

///|
type JsResultDeliveryRows = (JsResultDeliveryRowIO, Bool, Double) -> @js_async.Promise[
  JsResultDeliveryRowReply,
]

///|
type JsResultDeliveryTransfer = (
  JsResultDeliveryRows,
  (Bytes) -> @js_async.Promise[JsResultDeliveryRowReply],
) -> @js_async.Promise[Unit]

///|
type JsResultDeliveryPublication = (
  () -> @js_async.Promise[Bool],
  () -> String,
  (String) -> @js_async.Promise[Bool],
  (String, Double, Double) -> @js_async.Promise[Bool],
  (String, Double) -> @js_async.Promise[Bool],
  (String, Double) -> @js_async.Promise[Bool],
  (String) -> @js_async.Promise[Int32],
  () -> @js_async.Promise[Unit],
  () -> @js_async.Promise[Unit],
  () -> @js_async.Promise[Unit],
  JsResultDeliveryTransfer,
  (Bytes) -> @js_async.Promise[Unit],
  () -> @js_async.Promise[Unit],
  (String) -> Bool,
  (Double) -> Bool,
  (Bytes) -> Unit,
  () -> @js_async.Promise[String],
  (String, String, Double) -> @js_async.Promise[Unit],
  (JsDeliveryValue, Double) -> @js_async.Promise[Unit],
  (String) -> JsDeliveryValue,
) -> @js_async.Promise[JsResultDeliveryRowReply]

///|
extern "js" fn with_delivery_publication_port(
  port : JsResultDeliveryIO,
  run : JsResultDeliveryPublication,
) -> @js_async.Promise[JsResultDeliveryRowReply] =
  #|(port, run) => run(port.resolve, port.clock, port.authorizeAttempt,
  #|  port.authorizeWrite, port.authorizeFinish, port.authorizeReceipt, port.start,
  #|  port.confirmExisting, port.readReceipt, port.openStream, port.transfer,
  #|  port.write, port.finish, port.grantValidAt, port.grantAllowsBytes,
  #|  port.hash, port.digest, port.publish, port.fail, port.failure)

///|
pub fn drive_result_delivery_js(
  port : JsResultDeliveryIO,
) -> @js_async.Promise[JsResultDeliveryRowReply] {
  with_delivery_publication_port(port, (
    resolve,
    clock,
    authorize_attempt,
    authorize_write,
    authorize_finish,
    authorize_receipt,
    start,
    confirm_existing,
    read_receipt,
    open_stream,
    transfer,
    write,
    finish,
    grant_valid_at,
    grant_allows_bytes,
    hash,
    digest,
    publish,
    fail,
    failure,
  ) => {
    @js_async.Promise::from_async(() => {
      delivery_reply_from_async(
        () => {
          @publication.drive_result_delivery_publication({
            resolve: () => delivery_await(resolve),
            clock: () => delivery_sync(clock),
            authorize_attempt: at => delivery_await(() => authorize_attempt(at)),
            authorize_write: (at, confirmed, next) => {
              delivery_await(() => authorize_write(at, confirmed, next))
            },
            authorize_finish: (at, confirmed) => {
              delivery_await(() => authorize_finish(at, confirmed))
            },
            authorize_receipt: (at, confirmed) => {
              delivery_await(() => authorize_receipt(at, confirmed))
            },
            start: at => {
              match delivery_await(() => start(at)) {
                0 => @publication.OpenDeliveryStream
                1 => @publication.ConfirmExistingDelivery
                2 => @publication.UnresolvedDelivery
                3 => @publication.ClosedDelivery
                _ =>
                  raise JsDeliveryRefusal(
                    failure("InvalidResultDeliveryAttemptState"),
                  )
              }
            },
            confirm_existing: () => delivery_await(confirm_existing),
            read_receipt: () => delivery_await(read_receipt),
            open_stream: () => delivery_await(open_stream),
            transfer: offer => {
              delivery_await(() => {
                transfer(drive_result_delivery_rows_js, bytes => {
                  @js_async.Promise::from_async(() => {
                    delivery_reply_from_async(() => offer(bytes), failure)
                  })
                })
              })
            },
            write: bytes => delivery_await(() => write(bytes)),
            finish: () => delivery_await(finish),
            grant_valid_at: at => delivery_sync(() => grant_valid_at(at)),
            grant_allows_bytes: bytes => {
              delivery_sync(() => grant_allows_bytes(bytes))
            },
            hash: bytes => delivery_sync(() => hash(bytes)),
            digest: () => delivery_await(digest),
            publish: (sha, at, confirmed) => {
              delivery_await(() => publish(sha, at, confirmed))
            },
            fail: (cause, confirmed) => {
              delivery_await(() => {
                fail(delivery_failure_value(cause, failure), confirmed)
              })
            },
          })
        },
        failure,
      )
    })
  })
}
