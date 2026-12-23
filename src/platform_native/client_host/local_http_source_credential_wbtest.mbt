///|
test "an installed HTTP acquisition retains its first credential across every operation" {
  let original = native_local_http_source_credential_check()
  assert_true(original(b"first-token"))
  assert_true(original(b"first-token"))
  assert_false(original(b"second-token"))
  assert_false(original(b"first-token"))
  assert_true(native_local_http_source_credential_check()(b"second-token"))

  let credential = native_local_http_source_credential_capacity(64).unwrap()
  let initial = @execution.execution_capacity(100L, 200L).unwrap()
  let grown = @execution.execution_capacity(200L, 300L).unwrap()
  let priced = add_http_source_credential_capacity(initial, credential).unwrap()
  let grown = add_http_source_credential_capacity(grown, credential).unwrap()
  inspect(
    @execution.execution_capacity_retained_bytes(grown) -
    @execution.execution_capacity_retained_bytes(priced),
    content="100",
  )
  inspect(
    @execution.execution_capacity_execution_bytes(grown) -
    @execution.execution_capacity_execution_bytes(priced),
    content="100",
  )
}
