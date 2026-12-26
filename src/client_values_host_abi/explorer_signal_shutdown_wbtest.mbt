///|
extern "js" fn explorer_close_test_reply(ok : Bool) -> @js_async.Promise[Unit] =
  #| ok => ok ? Promise.resolve() : Promise.reject(new Error('close pending'))

///|
async test "Explorer retries the original close only after a failed signal attempt" {
  let signals : Map[String, () -> Unit] = Map([])
  let calls = Ref(0)
  let failures = Ref(0)
  let last = Ref(None)
  client_values_host_watch_explorer_signals(
    (name, receive) => signals[name] = receive,
    () => {
      calls.val += 1
      let reply = explorer_close_test_reply(calls.val > 1)
      last.val = Some(reply)
      reply
    },
    () => failures.val += 1,
  )
  assert_eq(signals.length(), 2)
  let interrupt = signals.get("SIGINT").unwrap()
  let terminate = signals.get("SIGTERM").unwrap()
  interrupt()
  terminate()
  assert_eq(calls.val, 1)
  let refused = try last.val.unwrap().wait() catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
  assert_eq(failures.val, 1)
  terminate()
  assert_eq(calls.val, 2)
  last.val.unwrap().wait()
  interrupt()
  assert_eq(calls.val, 2)
  assert_eq(failures.val, 1)
}
