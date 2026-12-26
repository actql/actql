///|
test "installed HTTP uses closed option groups and encoded body bounds" {
  assert_true(
    InstalledHttpFields::Host.accepts([
      "directory", "authorization", "modelSdkRegistrations",
    ]),
  )
  assert_true(
    InstalledHttpFields::Authorization.accepts([
      "principal", "currentAccount", "decide",
    ]),
  )
  assert_false(InstalledHttpFields::Host.accepts(["principal"]))
  assert_false(InstalledHttpFields::Authorization.accepts(["directory"]))
  assert_eq(default_http_request_bytes(), 65536)
  for n in [1.0, 65536.0, 2147483518.0] {
    assert_true(accepts_installed_http_request(".", n))
  }
  for n in [0.0, -1.0, 1.5, 2147483519.0] {
    assert_false(accepts_installed_http_request(".", n))
  }
  assert_false(accepts_installed_http_request("", 1.0))
}
