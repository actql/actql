///|
test "credential use needs physical proof to record an unsent attempt" {
  assert_true(
    classify_credential_http_outcome(Post, DefinitelyNotSent) is Unsent,
  )
  assert_true(
    classify_credential_http_outcome(Post, PossiblySent) is Unknown(None),
  )
}

///|
test "credential use records the status observed by the original exchange" {
  assert_true(
    classify_credential_http_outcome(Post, Received(201)) is Succeeded(201),
  )
  assert_true(
    classify_credential_http_outcome(Get, Received(403)) is Failed(403),
  )
  assert_true(
    classify_credential_http_outcome(Post, Received(429)) is Failed(429),
  )
}

///|
test "credential use records a redirect on a write as unknown" {
  assert_true(
    classify_credential_http_outcome(Get, Received(307)) is Failed(307),
  )
  for verb in [Post, Put, Patch, Delete] {
    assert_true(
      classify_credential_http_outcome(verb, Received(307))
      is Unknown(Some(307)),
    )
  }
}
