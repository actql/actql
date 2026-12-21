///|
extern "js" fn absent_configured_https_site() -> NodeConfiguredHttpsSite =
  #| () => undefined

///|
test "HTTPS without an adopted Site decodes an absent physical port" {
  assert_true(absent_configured_https_site().physical_ports() is None)
}

///|
extern "js" fn site_read_refusal_fixture(
  code : String,
  stopped : Bool,
  recover : () -> @js_async.Promise[Bool],
) -> NodeConfiguredHttpsSiteOutcome =
  #| (failureCode, stopped, recover) => stopped
  #|   ? {failureCode, close: () => true, stopped}
  #|   : {failureCode, recover}

///|
test "HTTPS Site retains only admitted terminal diagnostics after immediate stop" {
  let recover = () => @js_async.Promise::from_async(() => false)
  let row_limit = site_read_refusal_fixture("GitHubReadRowLimit", true, recover).observe()
  assert_true(row_limit.stopped)
  assert_true(row_limit.failure is Some(@installed_host.GitHubReadRowLimit))
  let unknown = site_read_refusal_fixture(
    "ArbitraryProviderText", true, recover,
  ).observe()
  assert_true(unknown.failure is None)
}

///|
async test "HTTPS Site returns the same cleanup after the physical acknowledgement" {
  let closes = Ref(0)
  let outcome = site_read_refusal_fixture("GitHubReadRowLimit", false, () => {
    @js_async.Promise::from_async(() => {
      closes.val += 1
      closes.val == 2
    })
  }).observe()
  assert_false(outcome.stopped)
  let retire = outcome.close
  assert_false(retire())
  assert_false(retire())
  @async.sleep(1)
  assert_eq(closes.val, 1)
  assert_false(retire())
  assert_false(retire())
  @async.sleep(1)
  assert_eq(closes.val, 2)
  assert_true(retire())
  assert_true(retire())
  assert_eq(closes.val, 2)
  assert_true(outcome.failure is Some(@installed_host.GitHubReadRowLimit))
}
