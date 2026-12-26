///|
test "capacity values admit only nonnegative safe integers" {
  for
    n in [
      -9223372036854775807L - 1L,
      -1L,
      9007199254740992L,
      9223372036854775807L,
    ] {
    assert_eq(@capacity_arithmetic.read(n), Err(InvalidValue))
  }
  for n in [0L, 1L, 9007199254740990L, 9007199254740991L] {
    assert_eq(
      @capacity_arithmetic.value(@capacity_arithmetic.read(n).unwrap()),
      n,
    )
  }
}

///|
test "small capacity arithmetic matches exact integer arithmetic" {
  for a = 0; a <= 64; a = a + 1 {
    for b = 0; b <= 64; b = b + 1 {
      let x = @capacity_arithmetic.read(a.to_int64()).unwrap()
      let y = @capacity_arithmetic.read(b.to_int64()).unwrap()
      assert_eq(
        @capacity_arithmetic.value(@capacity_arithmetic.add(x, y).unwrap()),
        (a + b).to_int64(),
      )
      assert_eq(
        @capacity_arithmetic.value(@capacity_arithmetic.multiply(x, y).unwrap()),
        (a * b).to_int64(),
      )
      assert_eq(
        @capacity_arithmetic.value(@capacity_arithmetic.minimum(x, y)),
        (if a < b { a } else { b }).to_int64(),
      )
      assert_eq(
        @capacity_arithmetic.clamp(Some(x), y),
        @capacity_arithmetic.minimum(x, y),
      )
      assert_eq(@capacity_arithmetic.clamp(None, y), y)
    }
  }
}

///|
test "capacity addition rejects the first unsafe integer in either order" {
  let max = 9007199254740991L
  for n = 0; n <= 4096; n = n + 1 {
    let left = @capacity_arithmetic.read(max - n.to_int64()).unwrap()
    let right = @capacity_arithmetic.read(n.to_int64()).unwrap()
    assert_eq(
      @capacity_arithmetic.value(@capacity_arithmetic.add(left, right).unwrap()),
      max,
    )
    assert_eq(
      @capacity_arithmetic.add(left, right),
      @capacity_arithmetic.add(right, left),
    )
    let excess = @capacity_arithmetic.read(n.to_int64() + 1L).unwrap()
    assert_eq(@capacity_arithmetic.add(left, excess), Err(Overflow))
    assert_eq(@capacity_arithmetic.add(excess, left), Err(Overflow))
  }
}

///|
test "capacity multiplication uses exact quotient boundaries" {
  let max = 9007199254740991L
  for n = 2; n <= 4096; n = n + 1 {
    let factor = n.to_int64()
    let quotient = max / factor
    let x = @capacity_arithmetic.read(quotient).unwrap()
    let y = @capacity_arithmetic.read(factor).unwrap()
    assert_eq(
      @capacity_arithmetic.value(@capacity_arithmetic.multiply(x, y).unwrap()),
      quotient * factor,
    )
    assert_eq(
      @capacity_arithmetic.multiply(x, y),
      @capacity_arithmetic.multiply(y, x),
    )
    let excess = @capacity_arithmetic.read(quotient + 1L).unwrap()
    assert_eq(@capacity_arithmetic.multiply(excess, y), Err(Overflow))
    assert_eq(@capacity_arithmetic.multiply(y, excess), Err(Overflow))
  }
  let largest = @capacity_arithmetic.read(max).unwrap()
  let zero = @capacity_arithmetic.read(0L).unwrap()
  let one = @capacity_arithmetic.read(1L).unwrap()
  assert_eq(@capacity_arithmetic.multiply(largest, zero), Ok(zero))
  assert_eq(@capacity_arithmetic.multiply(zero, largest), Ok(zero))
  assert_eq(@capacity_arithmetic.multiply(largest, one), Ok(largest))
  assert_eq(@capacity_arithmetic.multiply(largest, largest), Err(Overflow))
}

///|
test "preparation count products retain full Int64 boundaries without saturation" {
  let maximum = 9223372036854775807L
  for coefficient in [1L, 2L, 3L, 8L, 16L, 127L, 65536L, maximum] {
    for total in [0L, 1L, maximum - 1L, maximum] {
      let count = (maximum - total) / coefficient
      assert_eq(
        @capacity_arithmetic.checked_nonnegative_add_product(
          total, count, coefficient,
        ),
        Some(total + count * coefficient),
      )
      if count < maximum {
        assert_true(
          @capacity_arithmetic.checked_nonnegative_add_product(
            total,
            count + 1L,
            coefficient,
          )
          is None,
        )
      }
    }
  }
  assert_eq(
    @capacity_arithmetic.checked_nonnegative_add_product(maximum, 0L, 16L),
    Some(maximum),
  )
  assert_eq(
    @capacity_arithmetic.checked_nonnegative_add_product(maximum - 16L, 1L, 16L),
    Some(maximum),
  )
  assert_true(
    @capacity_arithmetic.checked_nonnegative_add_product(maximum - 15L, 1L, 16L)
    is None,
  )
  for
    (total, count, coefficient) in [
      (-1L, 0L, 1L),
      (0L, -1L, 1L),
      (0L, 0L, 0L),
      (0L, 1L, -1L),
      (-9223372036854775807L - 1L, 0L, 1L),
    ] {
    assert_true(
      @capacity_arithmetic.checked_nonnegative_add_product(
        total, count, coefficient,
      )
      is None,
    )
  }
}

///|
test "preparation Int64 counts cannot promote a language safe-integer bound" {
  let safe_maximum = 9007199254740991L
  assert_eq(
    @capacity_arithmetic.checked_nonnegative_add_product(safe_maximum, 1L, 1L),
    Some(9007199254740992L),
  )
  assert_eq(@capacity_arithmetic.read(9007199254740992L), Err(InvalidValue))
  assert_eq(
    @capacity_arithmetic.checked_nonnegative_add_product(0L, safe_maximum, 2L),
    Some(18014398509481982L),
  )
  assert_eq(
    @capacity_arithmetic.multiply(
      @capacity_arithmetic.read(safe_maximum).unwrap(),
      @capacity_arithmetic.read(2L).unwrap(),
    ),
    Err(Overflow),
  )
  assert_eq(
    @capacity_arithmetic.value(@capacity_arithmetic.read(safe_maximum).unwrap()),
    safe_maximum,
  )
}

///|
test "Journal totals track exact rows including zero and signed width" {
  let huge = 9007199254740993L
  assert_true(
    @capacity_arithmetic.journal_reservation_fits(
      (4095L, 0L),
      (1L, 0L),
      (4096L, 0L),
    ),
  )
  assert_false(
    @capacity_arithmetic.journal_reservation_fits(
      (4096L, 0L),
      (1L, 0L),
      (4096L, 0L),
    ),
  )
  assert_true(
    @capacity_arithmetic.journal_reservation_totals_after(
      (0L, 0L, 0L),
      Some((0L, 0L)),
      Some((0L, 0L)),
    )
    is Err(DifferentTotals),
  )
  assert_eq(
    @capacity_arithmetic.journal_reservation_totals_after(
      (0L, 0L, 0L),
      None,
      Some((0L, 0L)),
    ).unwrap(),
    (1L, 0L, 0L),
  )
  assert_eq(
    @capacity_arithmetic.journal_reservation_totals_after(
      (2L, huge, 1L),
      Some((0L, 0L)),
      Some((2L, 3L)),
    ).unwrap(),
    (2L, huge + 2L, 4L),
  )
  assert_eq(
    @capacity_arithmetic.journal_reservation_totals_after(
      (1L, huge, 1L),
      Some((huge, 1L)),
      None,
    ).unwrap(),
    (0L, 0L, 0L),
  )
  assert_true(
    @capacity_arithmetic.journal_reservation_totals_after(
      (1L, 2L, 0L),
      Some((1L, 0L)),
      None,
    )
    is Err(DifferentTotals),
  )
  assert_true(
    @capacity_arithmetic.journal_reservation_totals_after(
      (1L, 1L, 0L),
      Some((2L, 0L)),
      None,
    )
    is Err(DifferentTotals),
  )
  assert_true(
    @capacity_arithmetic.journal_reservation_totals_after(
      (1L, 9223372036854775807L, 1L),
      None,
      Some((1L, 0L)),
    )
    is Err(TotalsOverflow),
  )
}

///|
test "journal usage totals select the exact mutation and require one changed row" {
  assert_true(
    @capacity_arithmetic.journal_namespace_usage_write(0L, 1L)
    is InsertNamespaceUsage,
  )
  assert_true(
    @capacity_arithmetic.journal_namespace_usage_write(1L, 1L)
    is ReplaceNamespaceUsage,
  )
  assert_true(
    @capacity_arithmetic.journal_namespace_usage_write(1L, 2L)
    is ReplaceNamespaceUsage,
  )
  assert_true(
    @capacity_arithmetic.journal_namespace_usage_write(1L, 0L)
    is RemoveNamespaceUsage,
  )
  assert_false(@capacity_arithmetic.journal_usage_write_confirmed(0L))
  assert_true(@capacity_arithmetic.journal_usage_write_confirmed(1L))
  assert_false(@capacity_arithmetic.journal_usage_write_confirmed(2L))
}

///|
test "unboxed preparation arithmetic preserves the exact refusal boundary" {
  let limit = 9223372036854775807L
  for
    (total, count, price, expected) in [
      (0L, 0L, 1L, 0L),
      (limit - 16L, 2L, 8L, limit),
      (limit - 15L, 2L, 8L, -1L),
      (limit, 0L, 1L, limit),
      (limit, 1L, 1L, -1L),
      (0L, limit, 2L, -1L),
      (-1L, 0L, 1L, -1L),
      (0L, -1L, 1L, -1L),
      (0L, 0L, 0L, -1L),
      (0L, 0L, -1L, -1L),
    ] {
    assert_eq(
      @capacity_arithmetic.checked_nonnegative_add_product_value(
        total, count, price,
      ),
      expected,
    )
    assert_eq(
      @capacity_arithmetic.checked_nonnegative_add_product(total, count, price),
      if expected < 0L {
        None
      } else {
        Some(expected)
      },
    )
  }
}

///|
test "an absent layout dimension cannot clear a failed count" {
  let limit = 9223372036854775807L
  for
    (total, n, copies, expected) in [
      (limit, limit, 0L, limit),
      (limit - 6L, 3L, 2L, limit),
      (limit - 5L, 3L, 2L, -1L),
      (-1L, 0L, 0L, -1L),
      (0L, -1L, 0L, -1L),
      (0L, 0L, -1L, -1L),
    ] {
    assert_eq(
      @capacity_arithmetic.checked_nonnegative_add_scaled_value(
        total, n, copies,
      ),
      expected,
    )
  }
}
