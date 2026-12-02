///|
test "publication preflight checks cumulative occupancy and each cap" {
  let exact : FixedArray[Int64] = [20L, 2L, 5L, 1L, 15L, 3L, 40L, 6L, 8L, 8L]
  assert_true(publication_capacity_preflight_fits(exact))
  for position in [6, 7, 9] {
    let short = exact.copy()
    short[position] = short[position] - 1L
    assert_false(publication_capacity_preflight_fits(short))
  }
}

///|
test "publication preflight cannot overflow or accept negative occupancy" {
  let maximum = 9223372036854775807L
  let exact : FixedArray[Int64] = [
    maximum - 1L,
    0L,
    1L,
    0L,
    0L,
    0L,
    maximum,
    0L,
    0L,
    0L,
  ]
  assert_true(publication_capacity_preflight_fits(exact))
  exact[4] = 1L
  assert_false(publication_capacity_preflight_fits(exact))
  exact[4] = 0L
  exact[2] = -1L
  assert_false(publication_capacity_preflight_fits(exact))
  assert_false(publication_capacity_preflight_fits([0L]))
}
