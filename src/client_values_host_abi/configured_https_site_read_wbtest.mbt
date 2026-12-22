///|
extern "js" fn absent_configured_https_site() -> NodeConfiguredHttpsSite =
  #| () => undefined

///|
test "HTTPS without an adopted Site decodes an absent physical port" {
  assert_true(absent_configured_https_site().physical_ports() is None)
}

///|
extern "js" fn site_read_refusal_fixture(
  message : String,
  row_limit : Bool,
  stopped : Bool,
  recover : () -> @js_async.Promise[Bool],
) -> NodeConfiguredHttpsSiteOutcome =
  #| (message, rowLimit, stopped, recover) => {
  #|   const refusal = rowLimit ? {kind: 'row_limit', message} : undefined;
  #|   return stopped ? {refusal, close: () => true, stopped} : {refusal, recover};
  #| }

///|
test "HTTPS Site retains only admitted terminal diagnostics after immediate stop" {
  let recover = () => @js_async.Promise::from_async(() => false)
  let row_limit = site_read_refusal_fixture(
    "GitHubReadRowLimit", true, true, recover,
  ).observe()
  assert_true(row_limit.stopped)
  assert_true(
    row_limit.failure is Some(@installed_host.RowLimit("GitHubReadRowLimit")),
  )
  let unknown = site_read_refusal_fixture(
    "GitHubReadRowLimit", false, true, recover,
  ).observe()
  assert_true(unknown.failure is None)
  let other = site_read_refusal_fixture(
    "OtherProviderRowLimit", true, true, recover,
  ).observe()
  assert_true(
    other.failure is Some(@installed_host.RowLimit("OtherProviderRowLimit")),
  )
}

///|
async test "HTTPS Site returns the same cleanup after the physical acknowledgement" {
  let closes = Ref(0)
  let outcome = site_read_refusal_fixture("GitHubReadRowLimit", true, false, () => {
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
  assert_true(
    outcome.failure is Some(@installed_host.RowLimit("GitHubReadRowLimit")),
  )
}

///|
extern "js" fn site_read_unconfirmed_failure() -> NodeConfiguredHttpsSiteOutcome =
  #| () => ({capture: undefined, close: () => false, stopped: false})

///|
test "HTTPS Site does not confirm stop for a Source refusal without a recovery handle" {
  let outcome = site_read_unconfirmed_failure().observe()
  assert_true(outcome.capture is None)
  assert_false(outcome.stopped)
  assert_false((outcome.close)())
  assert_false((outcome.close)())
}

///|
test "adopted HTTPS selects only a unique matching Source in the package catalog" {
  let github = {
    profile_version: "actql-installed-github-source/0.1",
    registration: "github",
  }
  let acme = {
    profile_version: "actql-installed-acme-rest-source/0.1",
    registration: "acme",
  }
  assert_eq(
    configured_https_source_registration([github, acme], github.profile_version),
    Some("github"),
  )
  assert_eq(
    configured_https_source_registration([github, acme], acme.profile_version),
    Some("acme"),
  )
  assert_eq(
    configured_https_source_registration([acme], github.profile_version),
    None,
  )
  assert_eq(
    configured_https_source_registration(
      [github, github],
      github.profile_version,
    ),
    None,
  )
}
