///|
test "indexed child reads preserve null ownership source order and coordinates" {
  let fields = [
    entry("z/~", node(@source.Null, start=8), start=2),
    entry(
      "a",
      node(@source.Array([node(@source.Bool(true), start=12)])),
      start=10,
    ),
  ]
  let root = @decode_core.admit(node(@source.Object(fields)), budget()).unwrap()
  fields[0] = entry("changed", node(@source.Number(1)))
  assert_eq(@decode_core.object_length(root), Some(2))
  assert_eq(@decode_core.array_length(root), None)
  assert_true(@decode_core.element_at(root, 0) is None)
  let (name, child) = @decode_core.field_at(root, 0).unwrap()
  assert_eq(name, "z/~")
  assert_true(@decode_core.is_null(child))
  assert_eq(@decode_core.cursor_path(child), [@source.Key("z/~")])
  assert_eq(@decode_core.cursor_span(child), mark(8))
  assert_eq(@decode_core.cursor_key_span(child), Some(mark(2)))
  assert_eq(@decode_core.object_length(child), None)
  assert_eq(@decode_core.array_length(child), None)
  let (_, array) = @decode_core.field_at(root, 1).unwrap()
  assert_eq(@decode_core.array_length(array), Some(1))
  let leaf = @decode_core.element_at(array, 0).unwrap()
  assert_eq(@decode_core.boolean(leaf), Ok(true))
  assert_eq(@decode_core.cursor_path(leaf), [@source.Key("a"), @source.Index(0)])
  for i in [-1, 2, 2147483647] {
    assert_true(@decode_core.field_at(root, i) is None)
  }
  for i in [-1, 1, 2147483647] {
    assert_true(@decode_core.element_at(array, i) is None)
  }
  assert_true(@decode_core.field_at(array, 0) is None)
  assert_true(@decode_core.field_at(child, 0) is None)
  assert_true(@decode_core.element_at(child, 0) is None)
}

///|
test "indexed construction counts both original boxed Option tags" {
  // Logical model: scalar Int Some owns payload+tag2W; Cursor index1W;
  // returned Cursor Some tag1W. Ref-valued field input Some and returned
  // pair Some own one tag each, plus the same Cursor index1W.
  let child = @decode_core.indexed_child_construction_extent()
  let field = @decode_core.indexed_field_construction_extent()
  assert_eq(
    (child.record_headers, child.reference_slots, child.scalar_words),
    (4L, 4L, 4L),
  )
  assert_eq(
    (field.record_headers, field.reference_slots, field.scalar_words),
    (5L, 7L, 3L),
  )
}
