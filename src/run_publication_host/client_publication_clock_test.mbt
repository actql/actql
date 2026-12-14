///|
test "stored publication clocks use the same strict UTF-8 on every target" {
  assert_true(
    @run_publication_host.admit_client_publication_clock_sample("invalid")
    is None,
  )
  guard @run_publication_host.admit_client_publication_clock_sample(
      "2026-12-04T00:00:00.000Z",
    )
    is Some(sample) else {
    fail("canonical clock sample refused")
  }
  assert_true(
    sample.change("clock", Some((0L, b"2026-12-04T00:00:00.000Z")))
    is RetainClock,
  )
  assert_true(
    sample.change("clock", Some((0L, b"\xef\xbb\xbf2026-12-04T00:00:00.000Z")))
    is ClockRegression,
  )
  assert_true(sample.change("clock", Some((0L, b"\xff"))) is MalformedClock)
}

///|
test "publication clock only creates a missing row on first observation" {
  let at = "2026-12-04T00:00:00.000Z"
  let sample = @run_publication_host.admit_client_publication_clock_sample(at).unwrap()
  let owner = @run_publication_host.ClientPublicationClockConfirmation::new()
  guard sample.change(
      "clock",
      None,
      require_existing=owner.requires_existing("clock"),
    )
    is WriteClock(first) else {
    fail("the first clock sample was refused")
  }
  assert_eq(first.target.namespace_name, "trusted_clock")
  assert_eq(first.target.key, "clock")
  assert_eq(first.expected_revision, None)
  owner.confirm("clock")
  assert_true(owner.requires_existing("clock"))
  assert_false(owner.requires_existing("another clock"))
  let reopened = @run_publication_host.ClientPublicationClockConfirmation::new()
  assert_false(reopened.requires_existing("clock"))
  assert_true(
    sample.change("clock", None, require_existing=true) is ClockRegression,
  )
  assert_true(
    sample.change("clock", Some((0L, first.body)), require_existing=true)
    is RetainClock,
  )
}
