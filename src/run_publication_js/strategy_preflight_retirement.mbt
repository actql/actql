///|
#external
pub type JsStrategyPreflightPorts

///|
extern "js" fn preflight_primary(
  ports : JsStrategyPreflightPorts,
) -> JsDeliveryValue = "ports => ports.primary"

///|
extern "js" fn preflight_has_receiver(ports : JsStrategyPreflightPorts) -> Bool = "ports => ports.retain !== undefined"

///|
extern "js" fn preflight_retain(
  ports : JsStrategyPreflightPorts,
  owner : JsDeliveryValue,
) -> Unit = "(ports, owner) => { ports.retain(owner); }"

///|
extern "js" fn preflight_stop(ports : JsStrategyPreflightPorts) -> Unit = "ports => { ports.stop(); }"

///|
extern "js" fn preflight_close_outputs(
  ports : JsStrategyPreflightPorts,
) -> Unit = "ports => { ports.closeOutputs(); }"

///|
extern "js" fn preflight_has_site(ports : JsStrategyPreflightPorts) -> Bool = "ports => ports.siteStatus !== undefined"

///|
extern "js" fn preflight_site_pending(ports : JsStrategyPreflightPorts) -> Bool = "ports => ports.siteStatus()?.pending !== false"

///|
extern "js" fn preflight_retry_site(ports : JsStrategyPreflightPorts) -> Unit = "ports => { ports.retrySite(); }"

///|
extern "js" fn preflight_usage_pending(
  ports : JsStrategyPreflightPorts,
) -> Bool = "ports => ports.usagePending()"

///|
extern "js" fn preflight_usage_isolated(
  ports : JsStrategyPreflightPorts,
) -> Bool = "ports => ports.usageIsolated?.() === true"

///|
extern "js" fn preflight_clear_active(ports : JsStrategyPreflightPorts) -> Unit = "ports => { ports.clearActive(); }"

///|
extern "js" fn preflight_remember_retirement(
  ports : JsStrategyPreflightPorts,
) -> Unit = "ports => { ports.rememberRetirement(); }"

///|
extern "js" fn preflight_pending_error(
  ports : JsStrategyPreflightPorts,
  code : String,
) -> JsDeliveryValue = "(ports, code) => ports.pendingError(code)"

///|
extern "js" fn preflight_cleanup_failure(
  ports : JsStrategyPreflightPorts,
  cause : JsDeliveryValue,
) -> JsDeliveryValue =
  #|(ports, cause) => {
  #|  const failure = ports.originalFailure();
  #|  failure.cleanupPending = true;
  #|  failure.cleanupErrors = Object.freeze([...failure.cleanupErrors, cause]);
  #|  return failure;
  #|}

///|
extern "js" fn preflight_failure_handle(
  cause : JsDeliveryValue,
) -> JsDeliveryValue =
  #|cause => {
  #|  if (cause === null || (typeof cause !== 'object' && typeof cause !== 'function')) return undefined;
  #|  try { return cause.cleanupHandle; } catch { return undefined; }
  #|}

///|
extern "js" fn preflight_attach_owner(
  failure : JsDeliveryValue,
  owner : JsDeliveryValue,
) -> Unit = "(failure, owner) => { failure.cleanupHandle = owner; }"

///|
extern "js" fn preflight_undefined() -> JsDeliveryValue = "() => undefined"

///|
extern "js" fn preflight_is_undefined(value : JsDeliveryValue) -> Bool = "value => value === undefined"

///|
extern "js" fn preflight_throw(cause : JsDeliveryValue) -> Unit = "cause => { throw cause; }"

///|
extern "js" fn preflight_status(
  pending : Bool,
  errors : FixedArray[JsDeliveryValue],
) -> JsDeliveryValue = "(pending, errors) => Object.freeze({pending, errors: Object.freeze(errors)})"

///|
extern "js" fn preflight_view(
  close : () -> Unit,
  cleanup : () -> Bool,
  cleanup_pending : () -> Bool,
  status : () -> JsDeliveryValue,
  retry : () -> JsDeliveryValue,
) -> JsDeliveryValue =
  #|(close, cleanup, cleanupPending, status, retry) =>
  #|  Object.freeze({close, cleanup, cleanupPending, status, retry})

///|
fn[T] preflight_call(action : () -> T) -> Result[T, JsDeliveryValue] {
  Ok(delivery_sync(action)) catch {
    JsDeliveryRefusal(cause) => Err(cause)
  }
}

///|
fn preflight_owner(
  ports : JsStrategyPreflightPorts,
) -> (JsDeliveryValue, () -> Result[Unit, JsDeliveryValue]) {
  let owner : @strategy_host.StrategyPreflightCleanup[JsDeliveryValue] = @strategy_host.begin_strategy_preflight_cleanup()
  let has_site = preflight_has_site(ports)
  let physical : @strategy_host.StrategyPreflightCleanupPorts[JsDeliveryValue] = {
    stop: () => preflight_call(() => preflight_stop(ports)),
    close_outputs: () => preflight_call(() => preflight_close_outputs(ports)),
    site_pending: () => {
      preflight_call(() => has_site && preflight_site_pending(ports))
    },
    retry_site: () => preflight_call(() => preflight_retry_site(ports)),
    usage_pending: () => preflight_call(() => preflight_usage_pending(ports)),
    usage_isolated: () => preflight_call(() => preflight_usage_isolated(ports)),
    pending_error: issue => {
      let code = match issue {
        SiteCleanupPending => "ExecutionSiteCleanupPending"
        SetupCleanupPending => "PublicationPreflightCleanupPending"
      }
      preflight_pending_error(ports, code)
    },
    release: () => {
      preflight_clear_active(ports)
      preflight_remember_retirement(ports)
    },
  }
  let close = () => {
    @strategy_host.close_strategy_preflight_cleanup(owner, physical)
  }
  let cleanup = () => {
    match @strategy_host.retry_strategy_preflight_cleanup(owner, physical) {
      Ok(_) => true
      Err(cause) => {
        preflight_throw(cause)
        false
      }
    }
  }
  let pending = () => @strategy_host.strategy_preflight_cleanup_status(owner).0
  let status = () => {
    let (pending, failure) = @strategy_host.strategy_preflight_cleanup_status(
      owner,
    )
    preflight_status(
      pending,
      if pending {
        [failure.unwrap_or_else(preflight_undefined)]
      } else {
        []
      },
    )
  }
  let view = preflight_view(
    () => if close() is Err(cause) { preflight_throw(cause) },
    cleanup,
    pending,
    status,
    () => {
      ignore(cleanup())
      status()
    },
  )
  (view, close)
}

///|
fn reject_preflight_with_receiver(
  ports : JsStrategyPreflightPorts,
) -> JsDeliveryValue {
  let (owner, close) = preflight_owner(ports)
  // Give the original receiver custody before the first fallible stop.
  if preflight_call(() => preflight_retain(ports, owner)) is Err(cause) {
    return preflight_cleanup_failure(ports, cause)
  }
  match close() {
    Ok(_) => preflight_primary(ports)
    Err(cause) => {
      let failure = preflight_cleanup_failure(ports, cause)
      preflight_attach_owner(failure, owner)
      failure
    }
  }
}

///|
fn reject_preflight_without_receiver(
  ports : JsStrategyPreflightPorts,
) -> JsDeliveryValue {
  // A refusal before cleanup custody exists only stops the original setup.
  let stopped = preflight_call(() => preflight_stop(ports))
  preflight_clear_active(ports)
  match stopped {
    Ok(_) => preflight_primary(ports)
    Err(cause) => {
      let failure = preflight_cleanup_failure(ports, cause)
      let handle = preflight_failure_handle(cause)
      if !preflight_is_undefined(handle) {
        preflight_attach_owner(failure, handle)
      }
      failure
    }
  }
}

///|
pub fn reject_strategy_preflight_js(ports : JsStrategyPreflightPorts) -> Unit {
  let failure = if preflight_has_receiver(ports) {
    reject_preflight_with_receiver(ports)
  } else {
    reject_preflight_without_receiver(ports)
  }
  preflight_throw(failure)
}
