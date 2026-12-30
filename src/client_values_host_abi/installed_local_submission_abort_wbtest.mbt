///|
extern "js" fn cancel_while_submission_read_is_held(
  controller : @js_async.AbortController,
  stopped : @js_async.Promise[Unit],
) -> @js_async.Promise[Bool] =
  #| (controller, stopped) => new Promise(resolve => {
  #|   const deadline = setTimeout(() => resolve(false), 250);
  #|   stopped.then(
  #|     () => { clearTimeout(deadline); resolve(false); },
  #|     error => { clearTimeout(deadline); resolve(error.name === 'AbortError'); },
  #|   );
  #|   queueMicrotask(() => controller.abort());
  #| })

///|
async test "a stopped submission returns before the original Read and leaves the other waiter pending" {
  let read_returned = @async.Cond()
  let stopped_controller = @js_async.AbortController()
  let stopped_signal = stopped_controller.signal()
  let remove_wakeup = wake_installed_submission_on_abort(stopped_signal)
  defer remove_wakeup()
  let parked = Ref(0)
  let continued = Ref(0)
  let entered = Ref(false)
  let ready = Ref(false)
  let allowed = @js_async.Promise::from_async(() => {
    parked.val += 1
    while !ready.val {
      read_returned.wait()
    }
    continued.val += 1
  })
  let stopped = @js_async.Promise::from_async(abort_signal=stopped_signal, () => {
    parked.val += 1
    while !ready.val {
      read_returned.wait()
    }
    entered.val = true
  })
  while parked.val != 2 {
    @async.pause()
  }
  let cancelled = cancel_while_submission_read_is_held(
    stopped_controller, stopped,
  ).wait()
  let continued_before_return = continued.val
  ready.val = true
  read_returned.broadcast()
  allowed.wait()
  assert_true(cancelled)
  assert_eq(continued_before_return, 0)
  assert_eq(continued.val, 1)
  assert_false(entered.val)
}
