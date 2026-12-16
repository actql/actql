///|
#external
pub type JsHostCleanup

///|
#external
priv type CleanupReferences

///|
extern "js" fn cleanup_references() -> CleanupReferences = "() => new WeakMap()"

///|
extern "js" fn cleanup_reference_key(
  references : CleanupReferences,
  original : JsDeliveryValue,
) -> Int32 = "(references, original) => references.get(original) ?? 0"

///|
extern "js" fn remember_cleanup_reference(
  references : CleanupReferences,
  original : JsDeliveryValue,
  key : Int32,
) -> Unit = "(references, original, key) => { references.set(original, key); }"

///|
extern "js" fn observed_cleanup_pending(handle : JsDeliveryValue) -> Bool = "handle => Boolean(handle.status().pending)"

///|
extern "js" fn retry_cleanup_handle(
  handle : JsDeliveryValue,
) -> @js_async.Promise[Unit] = "handle => Promise.resolve(handle.retry())"

///|
extern "js" fn await_cleanup_closes(
  closes : FixedArray[JsDeliveryValue],
) -> @js_async.Promise[Unit] = "closes => Promise.all(closes)"

///|
extern "js" fn cleanup_aggregate(
  errors : FixedArray[JsDeliveryValue],
) -> JsDeliveryValue = "errors => new AggregateError(errors, 'Strategy cleanup failed')"

///|
extern "js" fn schedule_host_cleanup(
  run : () -> @js_async.Promise[Result[Bool, JsDeliveryValue]],
) -> @js_async.Promise[Result[Bool, JsDeliveryValue]] = "run => Promise.resolve().then(run)"

///|
extern "js" fn project_cleanup_promise(
  promise : @js_async.Promise[Result[Bool, JsDeliveryValue]],
  project : (
    Result[Bool, JsDeliveryValue],
    (Bool) -> Unit,
    (JsDeliveryValue) -> Unit,
  ) -> Unit,
) -> @js_async.Promise[Bool] =
  #|(promise, project) => new Promise((resolve, reject) => {
  #|  promise.then(result => project(result, resolve, reject), reject);
  #|})

///|
priv struct JsHostCleanupOwner {
  inventory : @strategy_host.HostCleanupInventory[
    JsDeliveryValue,
    JsDeliveryValue,
  ]
  references : CleanupReferences
  primary : Ref[JsDeliveryValue?]
  mut next_key : Int32
  mut closed : Bool
  mut in_flight : @js_async.Promise[Bool]?
}

///|
extern "js" fn no_host_execution_failure() -> JsDeliveryValue = "() => undefined"

///|
fn JsHostCleanupOwner::key(self : Self, original : JsDeliveryValue) -> Int32 {
  let key = cleanup_reference_key(self.references, original)
  if key != 0 {
    return key
  }
  self.next_key += 1
  remember_cleanup_reference(self.references, original, self.next_key)
  self.next_key
}

///|
fn cleanup_handle_pending(handle : JsDeliveryValue) -> Bool {
  match observe_js_call(() => observed_cleanup_pending(handle)) {
    Ok(value) => value
    Err(_) => true
  }
}

///|
async fn recover_cleanup_handle(
  handle : JsDeliveryValue,
) -> Result[Bool, JsDeliveryValue] noraise {
  let pending = match observe_js_call(() => observed_cleanup_pending(handle)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if pending &&
    observe_js_operation(() => retry_cleanup_handle(handle)) is Err(issue) {
    return Err(issue)
  }
  observe_js_call(() => observed_cleanup_pending(handle)).map(pending => {
    !pending
  })
}

///|
fn JsHostCleanupOwner::reclaim(self : Self) -> @js_async.Promise[Bool] {
  if self.in_flight is Some(prior) {
    return prior
  }
  // The physical observations may complete synchronously or reenter this
  // owner. Publish this pass before invoking the first callback.
  let result = schedule_host_cleanup(() => {
    @js_async.Promise::from_async(() => {
      defer {
        self.in_flight = None
      }
      match
        self.inventory.reclaim(cleanup_handle_pending, recover_cleanup_handle, closes => {
          observe_js_operation(() => {
            await_cleanup_closes(FixedArray::from_array(closes[:]))
          })
        }) {
        Ok(confirmed) => Ok(confirmed)
        Err(Close(issue)) => Err(issue)
        Err(Recovery(issues)) =>
          Err(cleanup_aggregate(FixedArray::from_array(issues[:])))
      }
    })
  })
  let promise = project_cleanup_promise(result, (outcome, resolve, reject) => {
    match outcome {
      Ok(confirmed) => resolve(confirmed)
      Err(issue) => reject(issue)
    }
  })
  self.in_flight = Some(promise)
  promise
}

///|
extern "js" fn bind_host_cleanup(
  remember_recovery : (JsDeliveryValue) -> Unit,
  remember_unconfirmed : (JsDeliveryValue) -> Unit,
  remember_close : (JsDeliveryValue) -> Unit,
  forget_close : (JsDeliveryValue) -> Unit,
  closes : () -> FixedArray[JsDeliveryValue],
  pending : () -> Bool,
  begin_close : () -> Bool,
  closed : () -> Bool,
  reclaim : () -> @js_async.Promise[Bool],
  failed : () -> Bool,
  failure : () -> JsDeliveryValue,
  drive : (
    () -> @js_async.Promise[FixedArray[Int32]],
    (Bool) -> @js_async.Promise[Bool],
    () -> Bool,
    () -> Unit,
    () -> Unit,
    FixedArray[JsDeliveryValue],
    (JsDeliveryValue) -> @js_async.Promise[Unit],
    (JsDeliveryValue) -> Unit,
    (JsDeliveryValue) -> Unit,
    (JsDeliveryValue, JsDeliveryValue) -> Unit,
  ) -> @js_async.Promise[Unit],
) -> JsHostCleanup =
  #|(rememberRecovery, rememberUnconfirmed, rememberClose, forgetClose, closes, pending, beginClose, closed, reclaim, failed, failure, drive) =>
  #|  Object.freeze({rememberRecovery, rememberUnconfirmed, rememberClose, forgetClose, closes, pending, beginClose, closed, reclaim, failed, failure, drive})

///|
pub fn open_js_host_cleanup() -> JsHostCleanup {
  let owner : JsHostCleanupOwner = {
    inventory: @strategy_host.host_cleanup_inventory(),
    references: cleanup_references(),
    primary: Ref(None),
    next_key: 0,
    closed: false,
    in_flight: None,
  }
  bind_host_cleanup(
    handle => owner.inventory.remember_recovery(owner.key(handle), handle),
    original => {
      owner.inventory.remember_unconfirmed(owner.key(original), original)
    },
    closing => owner.inventory.remember_close(owner.key(closing), closing),
    closing => owner.inventory.forget_close(owner.key(closing)),
    () => FixedArray::from_array(owner.inventory.closes()[:]),
    () => owner.inventory.pending(cleanup_handle_pending),
    () => {
      if owner.closed {
        return false
      }
      owner.closed = true
      true
    },
    () => owner.closed,
    () => owner.reclaim(),
    () => owner.primary.val is Some(_),
    () => owner.primary.val.unwrap_or_else(no_host_execution_failure),
    (
      begin,
      advance,
      checkpoint,
      confirm_completion,
      stop,
      entries,
      finish,
      run_fault,
      stop_fault,
      finish_fault,
    ) => {
      @js_async.Promise::from_async(() => {
        @strategy_host.drive_host_execution(owner.primary, entries, {
          begin: () => {
            observe_js_operation(begin).map(bounds => (bounds[0], bounds[1]))
          },
          advance: first => observe_js_operation(() => advance(first)),
          checkpoint_pending: checkpoint,
          confirm_completion: () => observe_js_call(confirm_completion),
          stop: () => observe_js_call(stop),
          finish: entry => observe_js_operation(() => finish(entry)),
          run_fault,
          stop_fault,
          finish_fault,
        })
      })
    },
  )
}
