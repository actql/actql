///|
async test "Host close drains a borrowed Source decision and discards its late permit" {
  let request = source_decision_test_request()
  let connections = @host.ClientLocalConnectionOwner::new()
  let connection = connections.connect().unwrap()
  let owner = client_values_host_open_requests()
  let entered = @async.Cond()
  let release = @async.Cond()
  let events : Array[String] = []
  let answer = source_decision_test_callback(
      _ => {
        @js_async.Promise::from_async(() => {
          events.push("callback entered")
          entered.broadcast()
          release.wait()
          events.push("callback returned")
          source_decision_test_permit(request)
        })
      },
      () => !connection.is_open(),
    )
    .host_answer()
    .unwrap()
  let result = Ref(None)
  let work = owner.handle(
    () => {
      @js_async.Promise::from_async(() => {
        result.val = Some(answer(request))
        events.push("request returned")
        entered.broadcast()
      })
    },
    () => abort("the original Request must enter"),
  )
  while events.is_empty() {
    entered.wait()
  }
  assert_eq(events, ["callback entered"])
  // Sealing revokes the original Request's loan. The callback still owns
  // its view until the outstanding Promise returns.
  connection.seal()
  let closing = owner.close(() => {
    events.push("Host returned")
    connection.release()
    original_test_host_close_reply()
  })
  @async.pause()
  assert_true(result.val is None)
  assert_eq(events, ["callback entered"])
  assert_eq(owner.handling.length(), 1)
  assert_false(connections.begin_close())
  release.broadcast()
  work.wait()
  closing.wait() |> ignore
  assert_true(result.val is Some(Failure(Unavailable)))
  assert_eq(events, [
    "callback entered", "callback returned", "request returned", "Host returned",
  ])
  assert_true(owner.handling.is_empty())
  assert_true(connections.begin_close())
}
