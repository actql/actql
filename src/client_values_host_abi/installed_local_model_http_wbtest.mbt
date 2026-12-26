///|
test "adopted Model funds the original public and credential headers together" {
  let public_headers = [("x", "青")]
  let credential = ("y", "Bearer a")
  assert_true(installed_model_http_headers_fit(public_headers, credential, 13))
  assert_false(installed_model_http_headers_fit(public_headers, credential, 12))
  assert_true(
    installed_model_http_headers_fit(Array::make(31, ("x", "")), credential, 40),
  )
  assert_false(
    installed_model_http_headers_fit(Array::make(32, ("x", "")), credential, 41),
  )
}
