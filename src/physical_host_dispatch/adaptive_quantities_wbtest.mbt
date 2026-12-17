///|
test "adaptive quantities retain occurrences unknowns and pair overflow" {
  let sum : Result[Int64?, AdaptiveEstimateIssue[Unit]] = sum_dispatch_quantities([
      Some(7L),
      Some(7L),
    ],
  )
  assert_eq(sum.unwrap(), Some(14L))
  let unknown : Result[Int64?, AdaptiveEstimateIssue[Unit]] = sum_dispatch_quantities([
      Some(7L),
      None,
    ],
  )
  assert_eq(unknown.unwrap(), None)
  let zero_pair : Result[Int64?, AdaptiveEstimateIssue[Unit]] = dispatch_pair_quantity(
    Some(0L),
    None,
  )
  assert_eq(zero_pair.unwrap(), Some(0L))
  let unknown_pair : Result[Int64?, AdaptiveEstimateIssue[Unit]] = dispatch_pair_quantity(
    Some(2L),
    None,
  )
  assert_eq(unknown_pair.unwrap(), None)
  let pairs : Result[Int64?, AdaptiveEstimateIssue[Unit]] = dispatch_pair_quantity(
    Some(2L),
    Some(3L),
  )
  assert_eq(pairs.unwrap(), Some(6L))
  let overflow_pair : Result[Int64?, AdaptiveEstimateIssue[Unit]] = dispatch_pair_quantity(
    Some(9223372036854775807L),
    Some(2L),
  )
  assert_true(overflow_pair is Err(EstimateOverflow))
  let overflow_sum : Result[Int64?, AdaptiveEstimateIssue[Unit]] = sum_dispatch_quantities([
      Some(9223372036854775807L),
      Some(1L),
    ],
  )
  assert_true(overflow_sum is Err(EstimateOverflow))
}

///|
test "DAG estimates use each captured producer and leave unobserved wire sizes unknown" {
  let captures = [Some((2L, 17L)), Some((3L, 101L))]
  let rows = [Some(2L), Some(3L), Some(1L)]
  let estimate : (Array[Int32], Int32) -> Result[
    TaskEstimateQuantities,
    AdaptiveEstimateIssue[Unit],
  ] = (producers, joins) => {
    adaptive_task_input_quantities(producers, rows, captures, joins)
  }
  let joined = estimate([0, 1], 1).unwrap()
  assert_eq(
    (joined.rows, joined.wire_bytes, joined.pairs),
    (Some(5L), Some(118L), Some(6L)),
  )
  let left = estimate([0], 0).unwrap()
  assert_eq(
    (left.rows, left.wire_bytes, left.pairs),
    (Some(2L), Some(17L), Some(0L)),
  )
  let downstream = estimate([1, 2], 1).unwrap()
  assert_eq(
    (downstream.rows, downstream.wire_bytes, downstream.pairs),
    (Some(4L), None, Some(3L)),
  )
  let fused = estimate([0, 1, 2], 2).unwrap()
  assert_eq(fused.pairs, None)
  let intrinsic = estimate([], 1).unwrap()
  assert_eq(intrinsic.pairs, None)
}
