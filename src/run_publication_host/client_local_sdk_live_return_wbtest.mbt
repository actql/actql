///|
test "live return observes the same bounded Run between exclusive clock checks" {
  let key = "sha256:" + "a".repeat(64)
  let original : ClientLocalSDKLiveReturn = {
    key: { namespace_name: "client_runs", key, },
    revision: 7L,
    body_bytes: 229L,
    expires_at_ms: 1000L,
  }
  let calls : Array[String] = []
  let now = Ref(999L)
  let current = kind => {
    guard kind is UnixMilliseconds else { abort("unexpected clock") }
    calls.push("clock")
    Ok(now.val)
  }
  let observe = target => {
    guard target is ReadKey(selected) && selected == original.key else {
      abort("unexpected Run observation")
    }
    calls.push("header")
    Ok(Some({ key, revision: 7L, body_bytes: 229L, }))
  }
  let first : Result[Unit, ClientLocalSDKLiveReturnIssue[Int32]] = observe_client_local_sdk_live_return(
    original, current, observe,
  )
  assert_true(first is Ok(_))
  assert_eq(calls, ["clock", "header", "clock"])
  calls.clear()
  now.val = 1000L
  let expired : Result[Unit, ClientLocalSDKLiveReturnIssue[Int32]] = observe_client_local_sdk_live_return(
    original, current, observe,
  )
  assert_true(expired is Err(Expired))
  assert_eq(calls, ["clock"])
  calls.clear()
  now.val = 999L
  let after : Result[Unit, ClientLocalSDKLiveReturnIssue[Int32]] = observe_client_local_sdk_live_return(
    original,
    current,
    target => {
      now.val = 1000L
      observe(target)
    },
  )
  assert_true(after is Err(Expired))
  assert_eq(calls, ["clock", "header", "clock"])
  calls.clear()
  now.val = 999L
  let changed : Result[Unit, ClientLocalSDKLiveReturnIssue[Int32]] = observe_client_local_sdk_live_return(
    original,
    current,
    _ => {
      calls.push("header")
      Ok(Some({ key, revision: 7L, body_bytes: 230L, }))
    },
  )
  assert_true(changed is Err(ChangedRun))
  assert_eq(calls, ["clock", "header"])
}
