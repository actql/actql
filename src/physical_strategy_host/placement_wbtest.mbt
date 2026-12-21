///|
test "Site candidate choice is independent of registration order" {
  assert_eq(plan_placement_index([5L, 5L], ["z-site", "a-site"]), 1)
  assert_eq(plan_placement_index([5L, 5L], ["a-site", "z-site"]), 0)
  assert_eq(plan_placement_index([2L, 1L], ["a-site", "z-site"]), 1)
  assert_eq(plan_placement_index([5L, 5L], ["duckdb", "local"]), 0)
}

///|
test "Site candidate choice rejects malformed and duplicate facts" {
  assert_eq(plan_placement_index([], []), -1)
  assert_eq(plan_placement_index([1L], []), -2)
  assert_eq(plan_placement_index([-1L], ["site"]), -2)
  assert_eq(plan_placement_index([1L], [""]), -2)
  assert_eq(plan_placement_index([1L, 2L], ["site", "site"]), -3)
}

///|
test "Site candidate plan owns applicability and distinct Transfer cost" {
  let accepted = plan_site_candidate_view(
    Some(10L),
    Some(2L),
    true,
    true,
    true,
    Some(3L),
    [false, true, true],
    [false, false, true],
    [false, false, false],
    [false, true, true],
    [0L, 8L, 8L],
    [0L, 16L, 16L],
    [0L, 4L, 4L],
  )
  assert_eq(accepted, SiteCandidateAccepted(15L))
  assert_eq(
    plan_site_candidate_view(
      Some(10L),
      Some(2L),
      true,
      false,
      true,
      Some(3L),
      [true],
      [false],
      [false],
      [true],
      [8L],
      [16L],
      [4L],
    ),
    SiteCandidateTransferUnsupported,
  )
  assert_eq(
    plan_site_candidate_view(
      Some(10L),
      Some(2L),
      true,
      true,
      true,
      Some(3L),
      [true],
      [false],
      [true],
      [true],
      [8L],
      [16L],
      [4L],
    ),
    SiteCandidateSourceRevoked,
  )
  assert_eq(
    plan_site_candidate_view(
      Some(10L),
      Some(2L),
      false,
      true,
      true,
      Some(3L),
      [],
      [],
      [],
      [],
      [],
      [],
      [],
    ),
    SiteCandidateCapacityExceeded,
  )
}

///|
test "Site candidate plan rejects malformed facts and duration overflow" {
  assert_eq(
    plan_site_candidate_view(
      Some(9223372036854775807L),
      Some(1L),
      true,
      true,
      true,
      Some(1L),
      [],
      [],
      [],
      [],
      [],
      [],
      [],
    ),
    SiteCandidateInvalid,
  )
  assert_eq(
    plan_site_candidate_view(
      Some(1L),
      Some(1L),
      true,
      true,
      true,
      Some(1L),
      [false],
      [false],
      [false],
      [true],
      [0L],
      [0L],
      [0L],
    ),
    SiteCandidateInvalid,
  )
}

///|
test "Site candidate projection preserves startup and capacity precedence" {
  for
    (duration, startup, capacity_supported, expected) in [
      (None, None, false, (1, 0L)),
      (Some(-1L), None, false, (1, 0L)),
      (Some(-1L), Some(1L), false, (7, 0L)),
      (Some(0L), Some(0L), false, (2, 0L)),
      (Some(0L), Some(0L), true, (0, 0L)),
    ] {
    let result = plan_site_candidate_view(
      duration,
      startup,
      capacity_supported,
      false,
      false,
      None,
      [],
      [],
      [],
      [],
      [],
      [],
      [],
    )
    assert_eq(site_candidate_plan_projection(result), expected)
  }
  let malformed = plan_site_candidate_view(
    None,
    None,
    false,
    false,
    false,
    None,
    [true],
    [],
    [],
    [],
    [],
    [],
    [],
  )
  assert_eq(site_candidate_plan_projection(malformed), (7, 0L))
}

///|
test "Site candidate projection preserves Transfer precedence and sharing" {
  for
    (
      accepts,
      provider,
      required,
      shared,
      revoked,
      estimated,
      bytes,
      time,
      expected,
    ) in [
      (false, false, true, false, true, false, -1L, None, (3, 0L)),
      (true, false, true, false, true, false, -1L, None, (4, 0L)),
      (true, true, true, false, true, false, -1L, None, (5, 0L)),
      (true, true, true, false, false, false, -1L, None, (6, 0L)),
      (true, true, true, false, false, true, -1L, None, (7, 0L)),
      (true, true, true, false, false, true, 1L, None, (1, 0L)),
      (
        true,
        true,
        true,
        false,
        false,
        true,
        1L,
        Some(9223372036854775807L),
        (7, 0L),
      ),
      (true, true, true, true, false, true, 1L, None, (5, 0L)),
      (false, false, false, true, false, false, 0L, None, (7, 0L)),
    ] {
    let result = plan_site_candidate_view(
      Some(1L),
      Some(1L),
      true,
      accepts,
      provider,
      time,
      [required, true],
      [shared, false],
      [revoked, true],
      [estimated, true],
      [bytes, 1L],
      [bytes, 1L],
      [bytes, 1L],
    )
    assert_eq(site_candidate_plan_projection(result), expected)
  }
}

///|
test "Site candidate preserves the provenance of the Compute estimate" {
  let assess = (duration, origin) => {
    plan_site_candidate_view(
      duration,
      Some(2L),
      true,
      true,
      true,
      Some(1L),
      [true],
      [false],
      [false],
      [true],
      [8L],
      [10L],
      [4L],
      compute_origin=Some(origin),
    )
  }
  let defaulted = assess(None, DefaultSiteComputeEstimate)
  let measured = assess(
    Some(RESIDENT_NATIVE_COMPUTE_FIXED_MS),
    MeasuredSiteComputeEstimate,
  )
  let total = RESIDENT_NATIVE_COMPUTE_FIXED_MS + 3L
  assert_eq(
    defaulted,
    SiteCandidateEstimated(total, DefaultSiteComputeEstimate),
  )
  assert_eq(
    measured,
    SiteCandidateEstimated(total, MeasuredSiteComputeEstimate),
  )
  assert_eq(site_candidate_accepted_duration(defaulted), Some(total))
  assert_eq(site_candidate_plan_projection(defaulted), (0, total))
  assert_eq(
    assess(None, MeasuredSiteComputeEstimate),
    SiteCandidateMissingDuration,
  )
}
