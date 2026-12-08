///|
/// Exact typed request retention only; these values issue no stop/release ACK.
test "relayed release keeps the original request and deduplicates replay" {
  let original = holder_custody_test_request("source", "source-attempt")
  let consumer = holder_custody_test_request("consumer", "consumer-attempt")
  let retained : Map[String, HolderRelease] = Map([])
  assert_true(
    remember_holder_release(original, retained, original, 2) is Some(_),
  )
  assert_true(
    remember_holder_release(original, retained, consumer, 2) is Some(_),
  )
  assert_true(
    remember_holder_release(original, retained, original, 2) is Some(_),
  )
  assert_eq(retained.length(), 2)
  assert_true(
    physical_equal(
      retained.get(@remote.dispatch_request_identity(original)).unwrap().request,
      original,
    ),
  )
  assert_true(
    physical_equal(
      retained.get(@remote.dispatch_request_identity(consumer)).unwrap().request,
      consumer,
    ),
  )
}

///|
test "retention refusal cannot replace a prior delivered release" {
  let original = holder_custody_test_request("source", "source-attempt")
  let consumer = holder_custody_test_request("consumer", "consumer-attempt")
  let retained : Map[String, HolderRelease] = Map([])
  assert_true(
    remember_holder_release(original, retained, original, 1) is Some(_),
  )
  assert_true(remember_holder_release(original, retained, consumer, 1) is None)
  assert_eq(retained.length(), 1)
  assert_true(
    physical_equal(
      retained.get(@remote.dispatch_request_identity(original)).unwrap().request,
      original,
    ),
  )
}

///|
test "holder retries Release behind pending Output before the next Review" {
  let request = holder_custody_test_request("task_0", "busy-release")
  let identity = @remote.dispatch_request_identity(request)
  let frame = "release " + identity
  let retained = Map([])
  let release = remember_holder_release(request, retained, request, 1).unwrap()
  let offers : Array[String] = []
  let delivered : Array[String] = []
  let send = fn(line) {
    offers.push(line)
    if offers.length() == 1 {
      delivered.push("output pending")
      false
    } else if offers.length() == 2 {
      false
    } else {
      delivered.push(line)
      true
    }
  }

  assert_false(relay_holder_release(identity, release, send))
  assert_eq(delivered, ["output pending"])
  relay_holder_progress(retained, send)
  assert_eq(offers, [frame, frame])
  assert_eq(delivered, ["output pending"])
  relay_holder_progress(retained, send)
  assert_eq(offers, [frame, frame, frame, "effect-review"])
  assert_eq(delivered, ["output pending", frame, "effect-review"])
  assert_true(physical_equal(retained.get(identity).unwrap().request, request))

  // A successful write stops automatic retry and retains the recovery duty.
  relay_holder_progress(retained, send)
  assert_eq(delivered, [
    "output pending", frame, "effect-review", "effect-review",
  ])
  let replay = remember_holder_release(request, retained, request, 1).unwrap()
  assert_true(physical_equal(replay, release))
  assert_true(relay_holder_release(identity, replay, send))
  assert_eq(delivered.last(), Some(frame))
}
