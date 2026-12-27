///|
test "registered Model package evidence preserves the authored timeout values" {
  let original : Json = {
    "connectMs": 1500,
    "headersMs": 30,
    "bodyMs": 60,
    "callMs": 4000,
  }
  assert_eq(registered_sdk_timeouts(original), Some((1500, 30, 60, 4000)))
  let fractional : Json = {
    "connectMs": 1500,
    "headersMs": 30.5,
    "bodyMs": 60,
    "callMs": 4000,
  }
  assert_eq(registered_sdk_timeouts(fractional), None)
}

///|
test "only a saved selector absent from a current registration is unavailable" {
  let routes : Array[Json] = [{ "selector": "replacement" }]
  assert_true(
    registered_sdk_selected_route(routes, "original", "replacement", true)
    is Err(SavedSelectorUnavailable),
  )
  assert_true(
    registered_sdk_selected_route(routes, "original", "replacement", false)
    is Err(Original(CustodyLost)),
  )
  assert_true(
    registered_sdk_selected_route(routes, "original", "absent", true)
    is Err(Original(CustodyLost)),
  )
  assert_true(
    registered_sdk_selected_route(routes, "replacement", "replacement", true)
    is Ok(_),
  )
  assert_true(
    NativeClientModelHttpIssue::SavedSelectorUnavailable.preparation_refusal_problem()
    is None,
  )
}
