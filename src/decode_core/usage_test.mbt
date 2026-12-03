///|
test "admission retains exact sizes independently of the original mutable tree" {
  let items = [node(@source.String("😀")), node(@source.Null)]
  let fields = [entry("é", node(@source.Array(items)))]
  let raw = node(@source.Object(fields))
  let cursor = @decode_core.admit(raw, budget()).unwrap()
  let expected : @decode_core.AdmissionUsage = {
    nodes: 4,
    depth: 2,
    largest_string_bytes: 4,
    total_string_bytes: 6,
  }
  assert_eq(@decode_core.admission_usage(cursor), expected)
  let child = @decode_core.field_at(cursor, 0).unwrap().1
  assert_eq(@decode_core.admission_usage(child), expected)
  assert_eq(
    @decode_core.admission_usage(@decode_core.element_at(child, 1).unwrap()),
    expected,
  )
  assert_eq(
    @decode_core.admission_usage(@decode_core.elements(child).unwrap()[0]),
    expected,
  )
  assert_eq(
    @decode_core.admission_usage(
      @decode_core.lookup(@decode_core.open_object(cursor).unwrap(), "é").unwrap(),
    ),
    expected,
  )
  guard @decode_core.view(child) is ArrayValue(detached) else { abort("array") }
  assert_eq(@decode_core.admission_usage(detached[0]), expected)
  items.push(node(@source.String("changed")))
  fields.push(entry("longer-field-name", node(@source.Null)))
  assert_eq(@decode_core.admission_usage(cursor), expected)
  assert_eq(@decode_core.array_length(child), Some(2))
  assert_true(@decode_core.admit(raw, budget(nodes=4)) is Err(_))
}

///|
test "admission measurements cover field names and scalar depth zero" {
  assert_eq(@decode_core.admission_usage(owned(@source.String(""))), {
    nodes: 1,
    depth: 0,
    largest_string_bytes: 0,
    total_string_bytes: 0,
  })
  let root = node(
    @source.Object([entry("long-name", node(@source.String("x")))]),
  )
  let caps = budget(nodes=2, depth=1, string_bytes=9, total_bytes=10)
  assert_eq(
    @decode_core.admission_usage(@decode_core.admit(root, caps).unwrap()),
    { nodes: 2, depth: 1, largest_string_bytes: 9, total_string_bytes: 10, },
  )
  for
    small in [
      budget(nodes=1),
      budget(depth=0),
      budget(string_bytes=8),
      budget(total_bytes=9),
    ] {
    assert_eq(rejection(@decode_core.admit(root, small)).kind, BudgetExceeded)
  }
}
