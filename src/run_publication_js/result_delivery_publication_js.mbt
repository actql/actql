///|
#external
pub type JsResultDeliveryIO

///|
type JsResultDeliveryRows = (JsResultDeliveryRowIO, Bool, Double) -> @js_async.Promise[
  JsResultDeliveryRowReply,
]

///|
type JsResultDeliveryTransfer = (
  JsDeliveryContract,
  JsResultDeliveryRows,
  (Bytes) -> @js_async.Promise[JsResultDeliveryRowReply],
) -> @js_async.Promise[Unit]

///|
type JsResultDeliveryPublication = (
  () -> @js_async.Promise[Bool],
  () -> String,
  (String) -> @js_async.Promise[Bool],
  (String, JsDeliveryContract, Double, Double) -> @js_async.Promise[Bool],
  (String, JsDeliveryContract, Double) -> @js_async.Promise[Bool],
  (String, JsDeliveryContract, Double) -> @js_async.Promise[Bool],
  (String, JsDeliveryContract) -> @js_async.Promise[Bool],
  JsResultDeliveryTransfer,
  (Bytes) -> @js_async.Promise[Unit],
  () -> @js_async.Promise[Unit],
  (String) -> Bool,
  (Double) -> Bool,
  (Bytes) -> Unit,
  () -> @js_async.Promise[String],
  () -> Bool,
  JsResultDeliveryStore,
  (String) -> JsDeliveryValue,
) -> @js_async.Promise[JsResultDeliveryRowReply]

///|
extern "js" fn with_delivery_publication_port(
  port : JsResultDeliveryIO,
  run : JsResultDeliveryPublication,
) -> @js_async.Promise[JsResultDeliveryRowReply] =
  #|(port, run) => run(port.resolve, port.clock, port.authorizeAttempt,
  #|  port.authorizeWrite, port.authorizeFinish, port.authorizeReceipt,
  #|  (at, attempt) => port.authorizeReceipt(at, attempt), port.transfer,
  #|  port.write, port.finish, port.grantValidAt, port.grantAllowsBytes, port.hash,
  #|  port.digest, port.cancellationObserved, port.store, port.failure)

///|
extern "js" fn delivery_completion(
  attempt : JsDeliveryContract,
  record : JsDeliveryContract,
  receipt : JsDeliveryContract,
  idempotent : Bool,
  byte_count : Double,
  sha256 : String,
) -> JsDeliveryValue =
  #|(attempt, record, receipt, idempotent, byteCount, sha256) =>
  #|  Object.freeze({attempt, record, receipt, idempotent, byteCount, sha256})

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
    authorize_replay_receipt,
    transfer,
    write,
    finish,
    grant_valid_at,
    grant_allows_bytes,
    hash,
    digest,
    cancellation_observed,
    store,
    failure,
  ) => {
    @js_async.Promise::from_async(() => {
      delivery_reply_from_async(
        () => {
          let completed = @publication.drive_result_delivery_publication(
            {
              resolve: () => delivery_await(resolve),
              clock: () => delivery_sync(clock),
              authorize_attempt: at => {
                delivery_await(() => authorize_attempt(at))
              },
              authorize_write: (at, attempt, confirmed, next) => {
                delivery_await(() => {
                  authorize_write(
                    at,
                    attempt,
                    confirmed.to_double(),
                    next.to_double(),
                  )
                })
              },
              authorize_finish: (at, attempt, confirmed) => {
                delivery_await(() => {
                  authorize_finish(at, attempt, confirmed.to_double())
                })
              },
              authorize_receipt: (at, attempt, confirmed) => {
                match confirmed {
                  Some(count) =>
                    delivery_await(() => {
                      authorize_receipt(at, attempt, count.to_double())
                    })
                  None =>
                    delivery_await(() => authorize_replay_receipt(at, attempt))
                }
              },
              transfer: (attempt, offer) => {
                delivery_await(() => {
                  transfer(attempt, drive_result_delivery_rows_js, bytes => {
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
                delivery_sync(() => grant_allows_bytes(bytes.to_double()))
              },
              hash: bytes => delivery_sync(() => hash(bytes)),
              digest: () => delivery_await(digest),
              cancellation_observed: () => delivery_sync(cancellation_observed),
            },
            bind_result_delivery_store(store, failure),
          )
          delivery_completion(
            completed.attempt,
            completed.record,
            completed.receipt,
            completed.origin is @publication.ConfirmedDelivery,
            completed.confirmed.to_double(),
            completed.sha256,
          )
        },
        failure,
      )
    })
  })
}
