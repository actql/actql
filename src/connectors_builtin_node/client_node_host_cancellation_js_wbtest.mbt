///|
extern "js" fn cancellation_test_attempt_ref() -> ClientNodeHostCancellationAttemptRef = "() => Object.freeze({operation: 'cancel', attemptId: 'refused-attempt'})"

///|
extern "js" fn cancellation_test_refusal_matches(
  result : ClientNodeHostCancellationAttempt,
  original : ClientNodeHostCancellationAttemptRef,
) -> Bool =
  #| (result, original) => Object.isFrozen(result) && result.attemptRef === original &&
  #|   result.kind === 'refused' && result.guarantee === 'attempt_uncommitted_unconsumed' &&
  #|   result.reason === 'authorization' && Object.keys(result).length === 4

///|
test "Run cancellation keeps the first refusal distinct from losing authorization before writing" {
  let events : Array[String] = []
  let original = cancellation_test_attempt_ref()
  let refused = client_run_node_host_cancellation(
    () => {
      events.push("authorize")
      false
    },
    original,
    () => panic(),
    () => panic(),
    _ => panic(),
  )
  assert_eq(events, ["authorize"])
  assert_true(cancellation_test_refusal_matches(refused, original))
  events.clear()
  let revoked = client_run_node_host_cancellation(
    () => {
      events.push("authorize")
      events.length() == 1
    },
    original,
    () => {
      events.push("denied")
      refused
    },
    () => panic(),
    _ => panic(),
  )
  assert_eq(events, ["authorize", "authorize", "denied"])
  assert_true(cancellation_test_refusal_matches(revoked, original))
}

///|
test "Run cancellation observes only an accepted or already satisfied receipt" {
  let original = cancellation_test_attempt_ref()
  for kind in ["accepted", "already_satisfied", "refused", "conflict"] {
    let receipt = node_host_cancellation_attempt(kind, original, "", "")
    let events : Array[String] = []
    let actual = client_run_node_host_cancellation(
      () => {
        events.push("authorize")
        true
      },
      original,
      () => panic(),
      () => {
        events.push("write")
        receipt
      },
      _ => events.push("observe"),
    )
    let expected = ["authorize", "authorize", "write"]
    if kind == "accepted" || kind == "already_satisfied" {
      expected.push("observe")
    }
    assert_eq(events, expected)
    assert_eq(node_host_cancellation_attempt_kind(actual), kind)
  }
}

///|
extern "js" fn cancellation_test_pending_effect() -> ClientNodeHostCancelledEffect = "() => Object.freeze({saved: true})"

///|
extern "js" fn cancellation_test_no_pending_effect() -> ClientNodeHostCancelledEffect = "() => undefined"

///|
test "committed cancellation stops before scheduling cleanup and an approved effect" {
  let events : Array[String] = []
  let effect = cancellation_test_pending_effect()
  client_finish_node_host_cancellation(
    true,
    effect,
    () => events.push("stop"),
    () => events.push("retire"),
    _ => events.push("launch"),
  )
  assert_eq(events, ["stop", "retire", "launch"])
  events.clear()
  client_finish_node_host_cancellation(
    false,
    cancellation_test_no_pending_effect(),
    () => events.push("stop"),
    () => panic(),
    _ => panic(),
  )
  assert_eq(events, ["stop"])
}
