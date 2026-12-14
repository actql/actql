///|
test "HTTP connection credentials retain the format selected by the SDK entry point" {
  assert_true(
    @client_sdk.valid_http_connection_credential("a".repeat(8192), true),
  )
  assert_false(
    @client_sdk.valid_http_connection_credential("a".repeat(8193), true),
  )
  assert_true(
    @client_sdk.valid_http_connection_credential("a".repeat(8193), false),
  )
  assert_true(@client_sdk.valid_http_connection_credential("tokenÿ", true))
  assert_false(
    @client_sdk.valid_http_connection_credential("token with space", true),
  )
  assert_false(
    @client_sdk.valid_http_connection_credential("token\u007f", true),
  )
  assert_false(@client_sdk.valid_http_connection_credential("tokenĀ", true))
  assert_true(
    @client_sdk.valid_http_connection_credential("token with space", false),
  )
  for connection_string in [true, false] {
    for credential in ["", "token\rvalue", "token\nvalue"] {
      assert_false(
        @client_sdk.valid_http_connection_credential(
          credential, connection_string,
        ),
      )
    }
  }
}
