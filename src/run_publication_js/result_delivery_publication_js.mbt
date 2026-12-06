///|
#external
pub type JsResultDeliverySinkReport

///|
#external
pub type JsResultDeliverySinkProgress

///|
extern "js" fn delivery_sink_write_report(
  source : JsResultDeliverySinkReport,
  reply : (Double) -> @publication.DeliverySinkWriteReport,
  malformed : (Double) -> @publication.DeliverySinkWriteReport,
  rejected_exact : (Double) -> @publication.DeliverySinkWriteReport,
  rejected_bounded : (Double, Double) -> @publication.DeliverySinkWriteReport,
) -> @publication.DeliverySinkWriteReport =
  #|(source, reply, malformed, rejectedExact, rejectedBounded) => {
  #|  if (source.kind === "reply") return reply(source.count);
  #|  if (source.kind === "malformed") return malformed(source.count);
  #|  return source.possible === undefined ? rejectedExact(source.count)
  #|    : rejectedBounded(source.count, source.possible);
  #|}

///|
extern "js" fn sink_write_exact(
  confirmed : Int32,
) -> JsResultDeliverySinkProgress = "(confirmed) => ({confirmed})"

///|
extern "js" fn sink_write_bounded(
  confirmed : Int32,
  possible : Int32,
) -> JsResultDeliverySinkProgress = "(confirmed, possible) => ({confirmed, possible})"

///|
pub fn observe_result_delivery_sink_js(
  offered : Int32,
  source : JsResultDeliverySinkReport,
) -> JsResultDeliverySinkProgress? {
  result_delivery_sink_refusal_js(offered, source).map(sink_write_progress_js)
}

///|
pub fn result_delivery_sink_refusal_js(
  offered : Int32,
  source : JsResultDeliverySinkReport,
) -> @publication.DeliverySinkWriteRefusal? {
  let report = delivery_sink_write_report(
    source,
    count => @publication.SinkWriteAcknowledged(count),
    count => @publication.SinkWriteMalformed(count),
    count => @publication.SinkWriteRejected(count, None),
    (count, possible) => @publication.SinkWriteRejected(count, Some(possible)),
  )
  match @publication.observe_delivery_sink_write(offered, report) {
    Ok(_) => None
    Err(refusal) => Some(refusal)
  }
}

///|
pub fn sink_write_progress_js(
  refusal : @publication.DeliverySinkWriteRefusal,
) -> JsResultDeliverySinkProgress {
  match refusal {
    @publication.InvalidSinkAcknowledgement(confirmed, possible)
    | @publication.ReportedSinkWriteFailure(confirmed, Some(possible)) =>
      sink_write_bounded(confirmed, possible)
    @publication.ReportedSinkWriteFailure(confirmed, None) =>
      sink_write_exact(confirmed)
  }
}

///|
#external
pub type JsResultDeliveryIO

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
  JsResultDeliveryTransfer,
  (Bytes) -> @js_async.Promise[JsResultDeliverySinkReport],
  (JsResultDeliverySinkReport, JsResultDeliverySinkProgress) -> JsDeliveryValue,
  () -> @js_async.Promise[Unit],
  (String) -> Bool,
  (Double) -> Bool,
  (Bytes) -> Unit,
  () -> @js_async.Promise[String],
  () -> Unit,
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
  #|  port.transfer, port.write, port.writeFailed, port.finish, port.grantValidAt,
  #|  port.grantAllowsBytes, port.hash, port.digest, port.checkCancellation,
  #|  port.cancellationObserved, port.store, port.failure)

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
  drive_result_delivery_at_js(port, DeliveryGrant)
}

///|
pub fn drive_authorized_result_js(
  port : JsResultDeliveryIO,
) -> @js_async.Promise[JsResultDeliveryRowReply] {
  drive_result_delivery_at_js(port, AuthorizedResult)
}

///|
priv enum ResultDeliveryEntrance {
  DeliveryGrant
  AuthorizedResult
}

///|
fn drive_result_delivery_at_js(
  port : JsResultDeliveryIO,
  entrance : ResultDeliveryEntrance,
) -> @js_async.Promise[JsResultDeliveryRowReply] {
  with_delivery_publication_port(port, (
    resolve,
    clock,
    authorize_attempt,
    transfer,
    write,
    write_failed,
    finish,
    grant_valid_at,
    grant_allows_bytes,
    hash,
    digest,
    check_cancellation,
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
              transfer: (attempt, offer) => {
                delivery_await(() => {
                  transfer(attempt, drive_result_delivery_rows_js, bytes => {
                    @js_async.Promise::from_async(() => {
                      delivery_reply_from_async(() => offer(bytes), failure)
                    })
                  })
                })
              },
              write: (bytes, offered) => {
                let report = delivery_await(() => write(bytes))
                if observe_result_delivery_sink_js(offered, report)
                  is Some(progress) {
                  raise JsDeliveryRefusal(write_failed(report, progress))
                }
              },
              finish: () => delivery_await(finish),
              grant_valid_at: at => delivery_sync(() => grant_valid_at(at)),
              grant_allows_bytes: bytes => {
                delivery_sync(() => grant_allows_bytes(bytes.to_double()))
              },
              hash: bytes => delivery_sync(() => hash(bytes)),
              digest: () => delivery_await(digest),
              check_cancellation: () => delivery_sync(check_cancellation),
              cancellation_observed: () => delivery_sync(cancellation_observed),
            },
            bind_result_delivery_store(store, failure),
          ) catch {
            @publication.DeliveryGrantExpired if entrance is AuthorizedResult =>
              raise JsDeliveryRefusal(failure("ResultDeliveryDenied"))
            cause => raise cause
          }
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
