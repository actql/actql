///|
fn intrinsic_join_row_bound_fixture(
  kind : @join.Kind,
  guard_value : @join.Guard?,
  inputs : Array[Int32],
) -> Int32? {
  collect_node_cardinality_inputs(inputs.length(), index => inputs.get(index)).bind(facts => {
      intrinsic_join_row_bound(kind, guard_value, facts)
    },
  )
}

///|
test "declared Join output bound is separate from input counts" {
  assert_eq(declared_join_row_bound(Some(@join.Literal(2000L)), 2), Some(2000))
  assert_eq(declared_join_row_bound(Some(@join.Literal(1L)), 2), Some(1))
  assert_eq(
    declared_join_row_bound(Some(@join.Literal(2147483647L)), 2),
    Some(2147483647),
  )
}

///|
test "declared Join output bound declines missing bound parameters and representation overflow" {
  assert_eq(declared_join_row_bound(None, 2), None)
  assert_eq(declared_join_row_bound(Some(@join.Parameter("limit")), 2), None)
  for rows in [-1L, 0L, 2147483648L, 9223372036854775807L] {
    assert_eq(declared_join_row_bound(Some(@join.Literal(rows)), 2), None)
  }
  for ports in [0, 1, 3] {
    assert_eq(declared_join_row_bound(Some(@join.Literal(10L)), ports), None)
  }
}

///|
test "intrinsic joins account for unmatched rows and empty sides" {
  for (left, right) in [(0, 0), (0, 3), (3, 0), (2, 3), (1, 1)] {
    assert_eq(
      intrinsic_join_row_bound_fixture(@join.Inner, None, [left, right]),
      Some(left * right),
    )
    assert_eq(
      intrinsic_join_row_bound_fixture(@join.Left, None, [left, right]),
      Some(left * Int32::max(1, right)),
    )
    assert_eq(
      intrinsic_join_row_bound_fixture(@join.Right, None, [left, right]),
      Some(Int32::max(1, left) * right),
    )
    assert_eq(
      intrinsic_join_row_bound_fixture(@join.Semi, None, [left, right]),
      Some(left),
    )
    assert_eq(
      intrinsic_join_row_bound_fixture(@join.Anti, None, [left, right]),
      Some(left),
    )
  }
  for
    (left, right, bound) in [
      (0, 0, 0),
      (0, 3, 3),
      (3, 0, 3),
      (1, 1, 2),
      (2, 3, 6),
    ] {
    assert_eq(
      intrinsic_join_row_bound_fixture(@join.Full, None, [left, right]),
      Some(bound),
    )
  }
}

///|
test "intrinsic join bounds preserve guard minima and representation limits" {
  assert_eq(
    intrinsic_join_row_bound_fixture(@join.Inner, Some(@join.Literal(3L)), [
      2, 3,
    ]),
    Some(3),
  )
  assert_eq(
    intrinsic_join_row_bound_fixture(@join.Left, Some(@join.Literal(2000L)), [
      1, 0,
    ]),
    Some(1),
  )
  assert_eq(
    intrinsic_join_row_bound_fixture(
      @join.Inner,
      Some(@join.Parameter("limit")),
      [2, 3],
    ),
    Some(6),
  )
  assert_eq(
    intrinsic_join_row_bound_fixture(@join.Inner, None, [2147483647, 2147483647]),
    None,
  )
  assert_eq(
    intrinsic_join_row_bound_fixture(@join.Inner, Some(@join.Literal(100L)), [
      2147483647, 2147483647,
    ]),
    Some(100),
  )
  assert_eq(
    intrinsic_join_row_bound_fixture(@join.Full, None, [2147483647, 2147483647]),
    None,
  )
  assert_eq(
    intrinsic_join_row_bound_fixture(@join.Full, Some(@join.Literal(100L)), [
      2147483647, 2147483647,
    ]),
    Some(100),
  )
  assert_eq(
    intrinsic_join_row_bound_fixture(@join.Right, None, [0, 2147483647]),
    Some(2147483647),
  )
  assert_eq(intrinsic_join_row_bound_fixture(@join.Left, None, [-1, 1]), None)
  assert_eq(intrinsic_join_row_bound_fixture(@join.Inner, None, [1]), None)
  assert_eq(
    intrinsic_join_row_bound_fixture(@join.Inner, Some(@join.Literal(0L)), [
      1, 1,
    ]),
    None,
  )
}

///|
test "nearest row proof uses both ports, the original k and checked multiplication" {
  assert_eq(nearest_row_count_bound(5, 3, 2L), Some(6))
  assert_eq(nearest_row_count_bound(2, 5, 3L), Some(10))
  assert_eq(nearest_row_count_bound(0, 5, 3L), Some(0))
  assert_true(nearest_row_count_bound(2, 2147483647, 2L) is None)
  assert_true(nearest_row_count_bound(3, -1, 1L) is None)
}
