///|
fn headers(entries : Array[(String, String)]) -> HeaderObservation {
  { entries, }
}

///|
fn limits() -> PageLimits {
  { max_bytes: 100000, max_nodes: 10000, max_depth: 16, max_rows: 100, }
}

///|
test "request headers state the API version and user agent, never a secret" {
  assert_eq(request_headers(), [
    ("accept", "application/vnd.github+json"),
    ("x-github-api-version", "2026-03-10"),
    ("user-agent", "actql-github-connector/0.1"),
  ])
  for header in request_headers() {
    assert_true(header.0 != "authorization")
  }
}

///|
test "rate limits are 429, or 403 with a rate-limit basis; other 403 is denial" {
  for
    (status, entries, refused, remaining) in [
      (429, [], true, None),
      (403, [("retry-after", "0")], true, None),
      (403, [("x-ratelimit-remaining", "0")], true, Some(0L)),
      (403, [("x-ratelimit-remaining", "4999")], false, Some(4999L)),
      (403, [("retry-after", "invalid")], false, None),
      (403, [], false, None),
      (200, [("x-ratelimit-remaining", "0")], false, Some(0L)),
    ] {
    let headers = headers(entries)
    let (stop, basis) = observe_rate_limit(status, headers)
    assert_eq(stop, refused)
    assert_eq(basis.remaining, remaining)
    assert_eq(classify_failure(status, headers) is RateLimited(_), refused)
  }
  assert_eq(
    classify_failure(
      429,
      headers([("retry-after", "30"), ("x-ratelimit-resource", "core")]),
    ),
    RateLimited({
      retry_after_seconds: Some(30L),
      reset_epoch_seconds: None,
      remaining: None,
      resource: Some("core"),
    }),
  )
  assert_eq(
    classify_failure(
      403,
      headers([
        ("x-ratelimit-remaining", "0"),
        ("x-ratelimit-reset", "1790000000"),
      ]),
    ),
    RateLimited({
      retry_after_seconds: None,
      reset_epoch_seconds: Some(1790000000L),
      remaining: Some(0L),
      resource: None,
    }),
  )
  assert_eq(
    classify_failure(403, headers([("x-ratelimit-remaining", "4999")])),
    PermissionDenied,
  )
  assert_eq(classify_failure(403, headers([])), PermissionDenied)
  assert_eq(classify_failure(401, headers([])), PermissionDenied)
  assert_eq(classify_failure(404, headers([])), NotFound)
  assert_eq(classify_failure(410, headers([])), Gone)
  assert_eq(classify_failure(422, headers([])), Unprocessable)
  assert_eq(classify_failure(503, headers([])), ProviderUnavailable)
  assert_eq(classify_failure(302, headers([])), Unexpected(302))
  // A malformed basis is absent, not zero.
  assert_eq(
    classify_failure(403, headers([("x-ratelimit-remaining", "-1")])),
    PermissionDenied,
  )
}

///|
test "GitHub timestamps become the same instant in ActQL spelling" {
  assert_eq(
    canonical_timestamp("2026-10-01T12:34:56Z"),
    Some("2026-10-01T12:34:56.000Z"),
  )
  for
    invalid in [
      "2026-10-01T12:34:56.000Z", "2026-10-01T12:34:56+00:00", "2026-10-01 12:34:56Z",
      "2026-1a-01T12:34:56Z", "", "2026-10-01",
    ] {
    assert_eq(canonical_timestamp(invalid), None)
  }
}

///|
test "the original logical comment preserves Unicode text and the installed write resource" {
  let body = "decomposed e\u{301}\r\nnext 🛰"
  let comment = admit_logical_comment(
    "https://api.example", "issue_comments", "I_1", body,
  ).unwrap()
  assert_eq(comment.body, body)
  assert_eq(comment.subject_id, "I_1")
  assert_true(
    admit_logical_comment("https://api.example", "issues", "I_1", body)
    is Err(ForeignResource),
  )
  assert_true(
    admit_logical_comment("https://api.example", "issue_comments", "", body)
    is Err(InvalidRequest),
  )
}
