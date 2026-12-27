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

///|
test "installed HTTP admits the captured configuration and authorization before the Account loan" {
  let opening : InstalledHttpHostOpening = {
    directory: "/operator/project",
    maximum: default_http_request_bytes().to_double(),
    workspaceType: "string",
    authenticateType: "function",
    loopbackType: "boolean",
  }
  let authorization : InstalledHttpAuthorizationOpening = {
    principalType: "string",
    connectionType: "string",
    realizationType: "string",
    currentAccountType: "function",
    decideType: "undefined",
  }
  assert_true(opening.accepts())
  assert_true(authorization.accepts())
  assert_true({ ..authorization, decideType: "function", }.accepts())
  for
    invalid in [
      { ..opening, directory: "", },
      { ..opening, maximum: 2147483519.0, },
      { ..opening, workspaceType: "object", },
      { ..opening, authenticateType: "undefined", },
      { ..opening, loopbackType: "number", },
    ] {
    assert_false(invalid.accepts())
  }
  for
    invalid in [
      { ..authorization, principalType: "undefined", },
      { ..authorization, connectionType: "number", },
      { ..authorization, realizationType: "object", },
      { ..authorization, currentAccountType: "object", },
      { ..authorization, decideType: "object", },
    ] {
    assert_false(invalid.accepts())
  }
}
