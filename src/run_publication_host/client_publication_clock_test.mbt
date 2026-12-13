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
