///|
test "ordered validation admits exactly one bounded full-table count witness" {
  let bigint = PhysicalType::Integer(bits=64, signed=true)
  let fields = [("n", bigint), ("k", bigint), ("invalid", bigint)]
  let receive = (n, k, invalid, max_rows, cells) => {
    ordered_validation_counts(
      fields,
      [result_cursor(n), result_cursor(k), result_cursor(invalid)],
      max_rows,
      cells,
      15,
    )
  }
  let full = "[\"100000\"]"
  let zero = "[\"0\"]"
  assert_eq(receive(full, full, zero, 100000, 1500000), Ok(100000))
  assert_eq(receive(zero, zero, zero, 0, 0), Ok(0))
  assert_eq(receive(full, full, zero, 99999, 1500000), Err(InputRowLimit))
  assert_eq(receive(full, full, zero, 100000, 1499999), Err(InvalidWitness))
  assert_eq(
    receive(full, "[\"99999\"]", zero, 100000, 1500000),
    Err(InvalidInput),
  )
  assert_eq(receive(full, full, "[\"1\"]", 100000, 1500000), Err(InvalidInput))
  assert_eq(
    receive(full, "[\"99999\"]", "[\"100001\"]", 100000, 1500000),
    Err(InvalidWitness),
  )
  assert_eq(
    receive(full, "[\"99999\"]", zero, 99999, 1500000),
    Err(InputRowLimit),
  )
  for
    bad in [
      "[]", "[null]", "[0]", "[\"00\"]", "[\"-1\"]", "[\"0\",\"1\"]", "[\"2147483648\"]",
    ] {
    assert_eq(receive(bad, bad, zero, 100000, 1500000), Err(InvalidWitness))
  }
  let sentinel = "[\"2147483648\"]"
  assert_eq(
    receive(sentinel, sentinel, zero, 2147483647, 2147483647),
    Err(InputRowLimit),
  )
  assert_eq(receive(full, full, zero, 99998, 1500000), Err(InvalidWitness))
  fields[0] = ("n", Float64)
  assert_eq(receive(full, full, zero, 100000, 1500000), Err(InvalidWitness))
}

///|
test "ordered validation checks numeric and boolean nullability before slicing" {
  let schema = @schema.from_fields(
    [
      (
        @schema.Unqualified("i\"d"),
        @contract.primitive(@contract.NumberType, nullable=false),
      ),
      (
        @schema.Unqualified("amount"),
        @contract.primitive(@contract.NumberType, nullable=true),
      ),
      (
        @schema.Unqualified("flag"),
        @contract.primitive(@contract.BooleanType, nullable=false),
      ),
    ],
    max_fields=3,
    max_name_bytes=100,
  ).unwrap()
  let text = ordered_validation_sql(
    schema, "i\"d", "SELECT * FROM t", 1024, 2147483647,
  )
  inspect(
    text,
    content="SELECT count(*) AS n, count(DISTINCT \"i\"\"d\") AS k, count(*) FILTER (WHERE FALSE OR NOT isfinite(\"amount\") OR (\"amount\" = 0 AND signbit(\"amount\")) OR \"flag\" IS NULL OR \"i\"\"d\" IS NULL OR NOT isfinite(\"i\"\"d\") OR (\"i\"\"d\" = 0 AND signbit(\"i\"\"d\"))) AS invalid FROM (SELECT * FROM t LIMIT 2147483648) AS checked_input",
  )
  assert_true(
    (Some(
      ordered_validation_sql(
        schema,
        "i\"d",
        "SELECT * FROM t",
        text.length() - 1,
        2147483647,
      ),
    ) catch {
      _ => None
    })
    is None,
  )
}
