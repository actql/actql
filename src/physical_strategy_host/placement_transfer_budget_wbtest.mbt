///|
test "Site placement adds shared Transfer cost once to Compute capacity" {
  let assess = limit => {
    plan_site_candidate_view(
      Some(1L),
      Some(3L),
      true,
      true,
      true,
      Some(2L),
      [true, true],
      [false, true],
      [false, false],
      [true, true],
      [5L, 5L],
      [5L, 5L],
      [5L, 5L],
      placement_capacity=Some(
        (
          8L,
          8L,
          (retained, execution) => retained <= limit && execution <= limit,
        ),
      ),
    )
  }
  assert_eq(assess(10L), SiteCandidateCapacityExceeded)
  assert_eq(assess(20L), SiteCandidateAccepted(6L))
  assert_eq(assess(13L), SiteCandidateAccepted(6L))
}

///|
test "Site placement sums distinct Transfer retention and uses peak serial scratch" {
  let fits = (max_retained, max_execution) => {
    (retained, execution) => {
      retained <= max_retained && execution <= max_execution
    }
  }
  let assess = (shared, supports) => {
    plan_site_candidate_view(
      Some(1L),
      Some(0L),
      true,
      true,
      true,
      Some(3L),
      [true, true],
      [false, shared],
      [false, false],
      [true, true],
      [4L, 4L],
      [4L, 4L],
      [6L, 6L],
      placement_capacity=Some((2L, 2L, supports)),
    )
  }
  assert_eq(assess(false, fits(10L, 8L)), SiteCandidateAccepted(7L))
  assert_eq(assess(false, fits(9L, 8L)), SiteCandidateCapacityExceeded)
  assert_eq(assess(false, fits(10L, 7L)), SiteCandidateCapacityExceeded)
  assert_eq(assess(true, fits(6L, 8L)), SiteCandidateAccepted(4L))
  assert_eq(assess(true, fits(5L, 8L)), SiteCandidateCapacityExceeded)
}
