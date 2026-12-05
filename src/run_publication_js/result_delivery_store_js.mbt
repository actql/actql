///|
#external
priv type JsResultDeliveryStore

///|
#external
priv type JsDeliveryContract

///|
#external
priv type JsDeliveryClaim

///|
#external
priv type JsDeliveryLatest

///|
#external
priv type JsDeliveryPair

///|
#external
priv type JsDeliveryCleanupStatus

///|
#external
priv type JsDeliveryCleanupHandle

///|
type JsDeliveryAppend = (JsDeliveryContract) -> @js_async.Promise[Unit]

///|
type JsDeliveryComplete = (
  JsDeliveryContract,
  JsDeliveryContract,
  JsDeliveryContract,
) -> @js_async.Promise[Unit]

///|
type JsDeliveryChild = (
  JsDeliveryValue,
  (() -> @js_async.Promise[Bool], () -> @js_async.Promise[Unit]) -> Unit,
) -> Unit

///|
type JsDeliveryFailure = (String, JsDeliveryValue, JsDeliveryCleanupHandle) -> JsDeliveryValue

///|
type DeliveryClaim = @publication.DeliveryAttemptClaim[JsDeliveryContract]

///|
type DeliveryOriginal = @publication.DeliveryAttemptOriginal[JsDeliveryContract]

///|
type JsBindDeliveryStore = (
  (String) -> JsDeliveryContract,
  (JsDeliveryContract, () -> JsResultDeliveryRowReply) -> @js_async.Promise[
    JsDeliveryClaim,
  ],
  (JsDeliveryContract) -> @js_async.Promise[JsDeliveryLatest],
  JsDeliveryAppend,
  (String) -> @js_async.Promise[JsDeliveryContract],
  (JsDeliveryContract, String) -> JsDeliveryContract,
  (JsDeliveryContract, JsDeliveryContract, String, Double, String) -> JsDeliveryContract,
  (JsDeliveryContract, JsDeliveryContract, String, String, Double) -> JsDeliveryPair,
  JsDeliveryAppend,
  JsDeliveryAppend,
  ((JsDeliveryComplete) -> Unit) -> Unit,
  JsDeliveryChild,
  JsDeliveryFailure,
) -> @publication.ResultDeliveryStoreIO[JsDeliveryContract]

///|
extern "js" fn with_result_delivery_store(
  store : JsResultDeliveryStore,
  bind : JsBindDeliveryStore,
) -> @publication.ResultDeliveryStoreIO[JsDeliveryContract] =
  #|(store, bind) => bind(store.issueAttempt, store.claim, store.latest,
  #|  store.confirm, store.readReceipt, store.issueStreaming, store.issueFailure,
  #|  store.issueSuccess, store.putReceipt, store.append,
  #|  use => { if (store.appendCompletion !== undefined) use(store.appendCompletion); },
  #|  store.child, store.retainFailure)

///|
extern "js" fn read_delivery_claim(
  claim : JsDeliveryClaim,
  issued : () -> DeliveryOriginal,
  stored : (JsDeliveryContract, String) -> DeliveryOriginal,
  fresh : (DeliveryOriginal) -> DeliveryClaim,
  joint : (DeliveryOriginal, JsDeliveryContract) -> DeliveryClaim,
  retained : (DeliveryOriginal) -> DeliveryClaim,
) -> DeliveryClaim =
  #|(claim, issued, stored, fresh, joint, retained) => {
  #|  const source = claim.original;
  #|  const original = source.kind === 'issued' ? issued() : stored(source.contract, source.requestedAt);
  #|  if (claim.kind === 'retained') return retained(original);
  #|  return claim.streaming === undefined ? fresh(original) : joint(original, claim.streaming);
  #|}

///|
extern "js" fn read_latest_delivery(
  latest : JsDeliveryLatest,
  absent : () -> (JsDeliveryContract, @publication.PublicationContract)?,
  found : (JsDeliveryContract, @publication.PublicationContract) -> (
    JsDeliveryContract,
    @publication.PublicationContract,
  )?,
) -> (JsDeliveryContract, @publication.PublicationContract)? =
  #|(latest, absent, found) => latest === undefined
  #|  ? absent() : found(latest.record, latest.original)

///|
extern "js" fn read_delivery_pair(
  latest : JsDeliveryPair,
  found : (JsDeliveryContract, JsDeliveryContract) -> (
    JsDeliveryContract,
    JsDeliveryContract,
  ),
) -> (JsDeliveryContract, JsDeliveryContract) = "(pair, found) => found(pair.receipt, pair.record)"

///|
extern "js" fn same_delivery_contract(
  a : JsDeliveryContract,
  b : JsDeliveryContract,
) -> Bool = "(a, b) => a.identity === b.identity && a.wire === b.wire"

///|
extern "js" fn same_delivery_wire(
  a : JsDeliveryContract,
  b : JsDeliveryContract,
) -> Bool = "(a, b) => a.wire === b.wire"

///|
extern "js" fn delivery_cleanup_status(
  pending : Bool,
  errors : FixedArray[JsDeliveryValue],
) -> JsDeliveryCleanupStatus = "(pending, errors) => Object.freeze({pending, errors: Object.freeze(errors)})"

///|
extern "js" fn delivery_cleanup_handle(
  status : () -> JsDeliveryCleanupStatus,
  retry : () -> @js_async.Promise[JsResultDeliveryRowReply],
) -> JsDeliveryCleanupHandle = "(status, retry) => ({status, retry})"

///|
fn capture_delivery_child(
  child : JsDeliveryChild,
  error : JsDeliveryValue,
) -> @publication.DeliveryRecordCleanup? raise JsDeliveryRefusal {
  let handle : Ref[@publication.DeliveryRecordCleanup?] = Ref(None)
  delivery_sync(() => {
    child(error, (stopped, retry) => {
      handle.val = Some({
        stopped: () => delivery_await(stopped),
        retry: () => delivery_await(retry),
      })
    })
  })
  handle.val
}

///|
fn bind_result_delivery_store(
  port : JsResultDeliveryStore,
  failure : (String) -> JsDeliveryValue,
) -> @publication.ResultDeliveryStoreIO[JsDeliveryContract] {
  with_result_delivery_store(port, (
    issuer,
    claim,
    latest,
    confirm,
    read_receipt,
    issue_streaming,
    issue_failure,
    issue_success,
    put_receipt,
    append,
    completion,
    child,
    retain,
  ) => {
    let joint : Ref[
      (async (JsDeliveryContract, JsDeliveryContract, JsDeliveryContract) -> Unit)?,
    ] = Ref(None)
    completion(write => {
      joint.val = Some((attempt, receipt, record) => {
        delivery_await(() => write(attempt, receipt, record))
      })
    })
    {
      issue_attempt: at => delivery_sync(() => issuer(at)),
      claim: (attempt, initial) => {
        let facts = delivery_await(() => {
          claim(attempt, () => {
            let streaming = Ok(initial()) catch { cause => Err(cause) }
            match streaming {
              Ok(value) => delivery_reply(false, delivery_value(value))
              Err(cause) =>
                delivery_reply(true, delivery_failure_value(cause, failure))
            }
          })
        })
        read_delivery_claim(
          facts,
          () => @publication.IssuedAttempt,
          (contract, at) => @publication.StoredAttempt(contract, at),
          original => @publication.NewAttempt(original, None),
          (original, streaming) => {
            @publication.NewAttempt(original, Some(streaming))
          },
          original => @publication.RetainedAttempt(original),
        )
      },
      same_contract: (a, b) => delivery_sync(() => same_delivery_contract(a, b)),
      same_wire: (a, b) => delivery_sync(() => same_delivery_wire(a, b)),
      latest: attempt => {
        read_latest_delivery(
          delivery_await(() => latest(attempt)),
          () => None,
          (record, original) => Some((record, original)),
        )
      },
      confirm: record => delivery_await(() => confirm(record)),
      read_receipt: cid => delivery_await(() => read_receipt(cid)),
      issue_streaming: (attempt, at) => {
        delivery_sync(() => issue_streaming(attempt, at))
      },
      issue_failure: (attempt, streaming, action, confirmed, at) => {
        delivery_sync(() => {
          issue_failure(
            attempt,
            streaming,
            @publication.delivery_failure_terminal_state(action),
            confirmed.to_double(),
            at,
          )
        })
      },
      issue_success: (attempt, streaming, sha, at, confirmed) => {
        read_delivery_pair(
          delivery_sync(() => {
            issue_success(attempt, streaming, sha, at, confirmed.to_double())
          }),
          (receipt, record) => (receipt, record),
        )
      },
      put_receipt: receipt => delivery_await(() => put_receipt(receipt)),
      append: record => delivery_await(() => append(record)),
      append_completion: joint.val,
      retain_failure: (kind, cause, records, physical, save) => {
        let owner = @publication.DeliveryRecordRetry::new(
          records,
          save,
          physical,
          error => {
            capture_delivery_child(
              child,
              delivery_failure_value(error, failure),
            )
          },
        )
        let status = () => {
          let snapshot = owner.status()
          delivery_cleanup_status(
            snapshot.pending,
            snapshot.errors.map(error => delivery_failure_value(error, failure)),
          )
        }
        let handle = delivery_cleanup_handle(status, () => {
          @js_async.Promise::from_async(() => {
            delivery_reply_from_async(
              () => {
                owner.retry()
                status()
              },
              failure,
            )
          })
        })
        let code = match kind {
          @publication.DeliveryUnconfirmed => "ResultDeliveryDurabilityPending"
          @publication.DeliveryInterrupted => "ResultDeliveryFailed"
        }
        let primary = delivery_failure_value(cause, failure)
        JsDeliveryRefusal(delivery_sync(() => retain(code, primary, handle)))
      },
    }
  })
}
