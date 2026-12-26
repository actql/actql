///|
test "cursor comparison preserves decoded keys, scalar types and array positions" {
  let fields = (key, text, value) => {
    [
      entry(key, node(@source.String(text))),
      entry("list", node(@source.Array([node(@source.Null), node(value)]))),
    ]
  }
  let body = owned(@source.Object(fields("é", "e\u0301", @source.Bool(false))))
  let original = fields("é", "e\u0301", @source.Bool(false))
  let reordered = [original[1], original[0]]
  assert_eq(
    @decode_core.compare_values(body, owned(@source.Object(reordered))),
    Some((true, 5)),
  )
  assert_eq(@decode_core.compare_values(body, body, max_work=4), None)
  for
    other in [
      fields("e\u0301", "e\u0301", @source.Bool(false)),
      fields("é", "é", @source.Bool(false)),
      fields("é", "e\u0301", @source.Number(0)),
      fields("é", "e\u0301", @source.String("false")),
      fields("é", "e\u0301", @source.Null),
    ] {
    assert_true(
      @decode_core.compare_values(body, owned(@source.Object(other)))
      is Some((false, _)),
    )
  }
  let distinct = owned(
    @source.Object([
      entry("é", node(@source.Number(1))),
      entry("e\u0301", node(@source.Number(2))),
    ]),
  )
  let permutation = owned(
    @source.Object([
      entry("e\u0301", node(@source.Number(2), start=40), start=30),
      entry("é", node(@source.Number(1), start=70), start=60),
    ]),
  )
  assert_eq(@decode_core.compare_values(distinct, permutation), Some((true, 3)))
  let array = @decode_core.lookup_original_field(body, "list").unwrap()
  let swapped = owned(
    @source.Array([node(@source.Bool(false)), node(@source.Null)]),
  )
  assert_eq(@decode_core.compare_values(array, swapped), Some((false, 2)))
  assert_eq(@decode_core.compare_values(swapped, body), Some((false, 1)))
}

///|
test "cursor comparison stays iterative and reserves pending work before children" {
  let mut tree = node(@source.Number(3))
  for _ in 0..<10000 {
    tree = node(@source.Array([tree]))
  }
  let a = @decode_core.admit(tree, budget()).unwrap()
  let b = @decode_core.admit(tree, budget()).unwrap()
  assert_eq(@decode_core.compare_values(a, b, max_work=10000), None)
  assert_eq(
    @decode_core.compare_values(a, b, max_work=10001),
    Some((true, 10001)),
  )
}
