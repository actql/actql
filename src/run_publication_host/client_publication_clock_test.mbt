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
test "publication clock preserves the confirmed floor of the same live owner" {
  let at = "2026-12-04T00:00:00.000Z"
  let sample = @run_publication_host.admit_client_publication_clock_sample(at).unwrap()
  let later = @run_publication_host.admit_client_publication_clock_sample(
    "2026-12-04T00:00:00.001Z",
  ).unwrap()
  let owner = @run_publication_host.ClientPublicationClockConfirmation::new()
  guard sample.change("clock", None, clock_owner=Some(owner))
    is WriteClock(first) else {
    fail("the first clock sample was refused")
  }
  assert_eq(first.target.namespace_name, "trusted_clock")
  assert_eq(first.target.key, "clock")
  assert_eq(first.expected_revision, None)
  owner.confirm("clock", at)
  owner.confirm("clock", "2026-12-03T23:59:59.999Z")
  assert_true(
    later.change("clock", None, clock_owner=Some(owner)) is ClockRegression,
  )
  assert_true(
    later.change(
      "clock",
      Some((1L, b"2026-12-03T23:59:59.999Z")),
      clock_owner=Some(owner),
    )
    is ClockRegression,
  )
  assert_true(
    sample.change("clock", Some((0L, first.body)), clock_owner=Some(owner))
    is RetainClock,
  )
  assert_true(
    later.change("clock", Some((0L, first.body)), clock_owner=Some(owner))
    is WriteClock(_),
  )
  assert_true(
    sample.change("another clock", None, clock_owner=Some(owner))
    is WriteClock(_),
  )
  let reopened = @run_publication_host.ClientPublicationClockConfirmation::new()
  assert_true(
    sample.change("clock", None, clock_owner=Some(reopened)) is WriteClock(_),
  )
}
