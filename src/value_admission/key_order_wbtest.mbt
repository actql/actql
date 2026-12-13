///|
fn checked_key(contract : @contract.Contract, value : Value) -> CheckedValue {
  { contract, value, }
}

///|
fn nullable_bounded_order(
  left : CheckedValue,
  right : CheckedValue,
  author : Bool,
  quantum : Int32,
) -> Result[(Int32, Int32), KeyOrderIssue] {
  let active = match
    (if author {
      start_bounded_author_order_comparison(left, right)
    } else {
      start_bounded_group_key_comparison(left, right)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut total = 0
  while true {
    match advance_bounded_key_comparison(active, quantum) {
      Ok(KeyComparisonContinue(work~)) => total += work
      Ok(KeyComparisonComplete(order~, work~)) =>
        return Ok((order, total + work))
      Err(issue) => return Err(issue)
    }
  } nobreak {
    Err(InvalidKey)
  }
}

///|
test "bounded nullable order preserves domain and null placement" {
  let nullable = @contract.primitive(@contract.StringType, nullable=true)
  let required = @contract.primitive(@contract.StringType, nullable=false)
  let prefix = String::make(512, 'x')
  let text = checked_key(nullable, Text(prefix + "a"))
  let null = checked_key(nullable, Null)
  for quantum in [1, 7, 256] {
    assert_eq(nullable_bounded_order(text, null, false, quantum), Ok((1, 513)))
    assert_eq(nullable_bounded_order(null, text, false, quantum), Ok((-1, 513)))
    assert_eq(nullable_bounded_order(text, null, true, quantum), Ok((-1, 513)))
    assert_eq(nullable_bounded_order(null, text, true, quantum), Ok((1, 513)))
    assert_eq(nullable_bounded_order(null, null, true, quantum), Ok((0, 1)))
    assert_eq(
      nullable_bounded_order(checked_key(required, Null), text, false, quantum),
      Err(InvalidKey),
    )
  }
  let number = checked_key(
    @contract.primitive(@contract.NumberType, nullable=false),
    Number(1.0),
  )
  assert_eq(nullable_bounded_order(text, number, false, 1), Err(InvalidKey))
  assert_eq(nullable_bounded_order(text, number, true, 1), Err(InvalidKey))
}

///|
fn bounded_key_order(
  left : CheckedValue,
  right : CheckedValue,
  quantum : Int32,
) -> Result[(Int32, Int32), KeyOrderIssue] {
  let active = match start_bounded_key_comparison(left, right) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut work = 0
  while true {
    let poll = match advance_bounded_key_comparison(active, quantum) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match poll {
      KeyComparisonContinue(work=used) => work += used
      KeyComparisonComplete(order~, work=used) =>
        return Ok((order, work + used))
    }
  } nobreak {
    Err(InvalidKey)
  }
}

///|
test "key order preserves primitive and UTF16 semantics" {
  let number = @contract.primitive(@contract.NumberType, nullable=false)
  assert_eq(
    compare_key_values(
      checked_key(number, Number(2.0)),
      checked_key(number, Number(10.0)),
    ),
    Ok(-1),
  )
  let boolean = @contract.primitive(@contract.BooleanType, nullable=false)
  assert_eq(
    compare_key_values(
      checked_key(boolean, Boolean(false)),
      checked_key(boolean, Boolean(true)),
    ),
    Ok(-1),
  )
  let text = @contract.primitive(@contract.StringType, nullable=false)
  assert_eq(
    compare_key_values(
      checked_key(text, Text("𐀀")),
      checked_key(text, Text("\ue000")),
    ),
    Ok(-1),
  )
}

///|
test "key order compares decimal coefficients without binary64 conversion" {
  let tenth = @contract.decimal_contract(2, 1, nullable=false).unwrap()
  let hundredth = @contract.decimal_contract(3, 2, nullable=false).unwrap()
  assert_eq(
    compare_key_values(
      checked_key(
        tenth,
        Decimal({ coefficient: "12", precision: 2, scale: 1, }),
      ),
      checked_key(
        hundredth,
        Decimal({ coefficient: "121", precision: 3, scale: 2, }),
      ),
    ),
    Ok(-1),
  )
}

///|
test "author order accepts nullable values and places null last" {
  let nullable = @contract.primitive(@contract.StringType, nullable=true)
  let required = @contract.primitive(@contract.StringType, nullable=false)
  let text = checked_key(nullable, Text("x"))
  let null = checked_key(nullable, Null)
  assert_eq(compare_key_values(text, text), Err(InvalidKey))
  assert_eq(compare_author_order_values(text, text), Ok(0))
  assert_eq(compare_author_order_values(text, null), Ok(-1))
  assert_eq(compare_author_order_values(null, text), Ok(1))
  assert_eq(compare_author_order_values(null, null), Ok(0))
  assert_eq(
    compare_author_order_values(checked_key(required, Null), text),
    Err(InvalidKey),
  )
}

///|
test "group key order accepts nullable values and places null first" {
  let nullable = @contract.primitive(@contract.StringType, nullable=true)
  let required = @contract.primitive(@contract.StringType, nullable=false)
  let text = checked_key(nullable, Text("x"))
  let null = checked_key(nullable, Null)
  assert_eq(compare_group_key_values(text, text), Ok(0))
  assert_eq(compare_group_key_values(text, null), Ok(1))
  assert_eq(compare_group_key_values(null, text), Ok(-1))
  assert_eq(compare_group_key_values(null, null), Ok(0))
  assert_eq(
    compare_group_key_values(checked_key(required, Null), text),
    Err(InvalidKey),
  )
}

///|
test "checked numbers reject the wrong contract and negative zero" {
  let number = @contract.primitive(@contract.NumberType, nullable=false)
  let text = @contract.primitive(@contract.StringType, nullable=false)
  assert_true(checked_number_value(1.0, number) is Some(_))
  assert_true(checked_number_value(1.0, text) is None)
  assert_true(checked_number_value(-0.0, number) is None)
}

///|
test "bounded key order preserves typed order across long prefixes" {
  let text = @contract.primitive(@contract.StringType, nullable=false)
  let prefix = "x".repeat(512)
  let smaller = checked_key(text, Text(prefix + "a"))
  let larger = checked_key(text, Text(prefix + "b"))
  assert_eq(compare_key_values(smaller, larger), Ok(-1))
  assert_eq(bounded_key_order(smaller, larger, 1), Ok((-1, 513)))
  let active = start_bounded_key_comparison(smaller, larger).unwrap()
  for _ in 0..<100 {
    assert_true(
      advance_bounded_key_comparison(active, 1)
      is Ok(KeyComparisonContinue(work=1)),
    )
  }
  assert_eq(
    bounded_key_order(
      checked_key(text, Text("\u{10000}")),
      checked_key(text, Text("\u{e000}")),
      1,
    ).unwrap().0,
    -1,
  )
  let decimal_a = @contract.decimal_contract(2, 1, nullable=false).unwrap()
  let decimal_b = @contract.decimal_contract(3, 2, nullable=false).unwrap()
  let left = checked_key(
    decimal_a,
    Decimal({ coefficient: "12", precision: 2, scale: 1, }),
  )
  let right = checked_key(
    decimal_b,
    Decimal({ coefficient: "121", precision: 3, scale: 2, }),
  )
  assert_eq(bounded_key_order(left, right, 1).unwrap().0, -1)
  assert_eq(compare_key_values(left, right), Ok(-1))
  let nullable = @contract.primitive(@contract.StringType, nullable=true)
  assert_true(
    start_bounded_key_comparison(
      checked_key(nullable, Text("x")),
      checked_key(nullable, Text("x")),
    )
    is Err(InvalidKey),
  )
}

///|
test "present components of a nullable contract compare as keys" {
  let nullable = @contract.primitive(@contract.StringType, nullable=true)
  let a = checked_key(nullable, Text("a"))
  let b = checked_key(nullable, Text("b"))
  let null = checked_key(nullable, Null)
  // A key column that admits null is still not a key.
  assert_eq(compare_key_values(a, a), Err(InvalidKey))
  assert_eq(start_bounded_key_comparison(a, b).map(_ => ()), Err(InvalidKey))
  // A nullable component compares by its value, with nulls first.
  assert_eq(compare_present_key_values(a, b), Ok(-1))
  assert_eq(compare_present_key_values(b, a), Ok(1))
  assert_eq(compare_present_key_values(a, a), Ok(0))
  assert_eq(compare_present_key_values(a, null), Ok(1))
  assert_eq(compare_present_key_values(null, a), Ok(-1))
  assert_eq(compare_present_key_values(null, null), Ok(0))
  let active = start_bounded_present_key_comparison(b, a).unwrap()
  let mut order = None
  while order is None {
    match advance_bounded_key_comparison(active, 1).unwrap() {
      KeyComparisonContinue(_) => ()
      KeyComparisonComplete(order=value, ..) => order = Some(value)
    }
  }
  assert_eq(order, Some(1))
  let first = start_bounded_present_key_comparison(null, a).unwrap()
  assert_true(
    advance_bounded_key_comparison(first, 1)
    is Ok(KeyComparisonComplete(order=-1, ..)),
  )
}

///|
test "numeric leaf recheck has the same contract and bounds as generic recheck" {
  let accepted = @contract.primitive(@contract.NumberType, nullable=false)
  let nullable = @contract.primitive(@contract.NumberType, nullable=true)
  let rejected = @contract.primitive(@contract.StringType, nullable=false)
  let unit = { max_nodes: 1, max_text_bytes: 0, max_depth: 0, }
  for contract in [accepted, nullable, rejected] {
    for
      limits in [
        unit,
        { ..unit, max_nodes: 0, },
        { ..unit, max_text_bytes: -1, },
        { ..unit, max_depth: -1, },
      ] {
      for value in [0.0, 1.25, -1.25, -0.0, 0.0 / 0.0, 1.0 / 0.0] {
        let generic = recheck_runtime_value(Number(value), contract, limits)
        let specialized = recheck_number_value(value, contract, limits)
        assert_eq(generic is Some(_), specialized is Some(_))
        if specialized is Some(Number(checked)) {
          assert_eq(
            checked.reinterpret_as_uint64(),
            value.reinterpret_as_uint64(),
          )
        }
      }
    }
  }
}
