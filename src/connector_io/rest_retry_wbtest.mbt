///|
fn retry_header(
  value : String,
  occurrences : Int32,
) -> CredentialObservedHeader {
  { name: "retry-after", value, occurrences, }
}

///|
test "Retry-After accepts one declared seconds or HTTP date within the remaining deadline" {
  let allowance = {
    remaining_attempts: 1,
    remaining_ms: 3000L,
    observed_at_ms: 946684799000L,
    transient_delay_ms: 10L,
    retryable_read_statuses: [503],
    retry_lost_read_reply: true,
  }
  assert_eq(
    choose_http_retry(ReadOnly, Received(429), allowance, headers=[
      retry_header("2", 1),
    ]),
    RetryAfter(2000L),
  )
  assert_eq(
    choose_http_retry(ReadOnly, Received(429), allowance, headers=[
      retry_header("3", 1),
    ]),
    ReturnObservation,
  )
  assert_eq(
    choose_http_retry(ReadOnly, Received(429), allowance, headers=[
      retry_header("1", 2),
    ]),
    ReturnObservation,
  )
  assert_eq(
    retry_after_delay_ms(
      [retry_header("Sat, 01 Jan 2000 00:00:00 GMT", 1)],
      allowance.observed_at_ms,
    ),
    Some(1000L),
  )
  assert_eq(
    retry_after_delay_ms(
      [retry_header("9223372036854776", 1)],
      allowance.observed_at_ms,
    ),
    None,
  )
}

///|
test "writes retry only on a certified pre-send failure and always reconcile a lost reply" {
  let allowance = {
    remaining_attempts: 1,
    remaining_ms: 3000L,
    observed_at_ms: 0L,
    transient_delay_ms: 10L,
    retryable_read_statuses: [503],
    retry_lost_read_reply: true,
  }
  assert_eq(
    choose_http_retry(Write, DefinitelyNotSent, allowance),
    RetryAfter(10L),
  )
  assert_eq(
    choose_http_retry(Write, Received(503), allowance),
    ReturnObservation,
  )
  assert_eq(
    choose_http_retry(Write, PossiblySent, {
      ..allowance,
      remaining_attempts: 0,
      remaining_ms: 0L,
    }),
    ReconcileOriginal,
  )
}
