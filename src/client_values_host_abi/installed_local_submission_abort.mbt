///|
extern "js" fn register_installed_submission_abort_wakeup(
  signal : @js_async.AbortSignal,
  wake : () -> Unit,
) -> () -> Unit =
  #| (signal, wake) => {
  #|   let active = true;
  #|   const onAbort = () => queueMicrotask(() => { if (active) wake(); });
  #|   signal.addEventListener('abort', onAbort, {once: true});
  #|   return () => {
  #|     active = false;
  #|     signal.removeEventListener('abort', onAbort);
  #|   };
  #| }

///|
fn wake_installed_submission_on_abort(
  signal : @js_async.AbortSignal,
) -> () -> Unit {
  // Promise::from_async's AbortSignal handler queues the cancelled waiter.
  // The original Read may be waiting on external I/O, with no callback to
  // run that queue. Wake it after all listeners have processed the abort.
  register_installed_submission_abort_wakeup(signal, () => {
    ignore(@js_async.Promise::from_async(() => ()))
  })
}
