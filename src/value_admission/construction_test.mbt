///|
test "safe scalar constructors preserve admitted invariants" {
  assert_true(@value_admission.null_value() is Null)
  assert_true(@value_admission.boolean_value(true) is Boolean(true))
  assert_true(@value_admission.number_value(1.5) is Some(Number(1.5)))
  assert_true(@value_admission.number_value(0.0) is Some(Number(0.0)))
  assert_true(@value_admission.number_value(-0.0) is None)
  assert_true(@value_admission.number_value(0.0 / 0.0) is None)
  assert_true(@value_admission.number_value(1.0 / 0.0) is None)
  assert_true(@value_admission.text_value("é", 2) is Some(Text("é")))
  assert_true(@value_admission.text_value("é", 1) is None)
  assert_true(
    @value_admission.text_value("e\u{0301}", 3) is Some(Text("e\u{0301}")),
  )
}

///|
test "closed object construction detaches sorts and rejects invalid names" {
  let source = [
    ("z", @value_admission.number_value(2.0).unwrap()),
    ("__proto__", @value_admission.null_value()),
    ("a", @value_admission.boolean_value(true)),
  ]
  guard @value_admission.object_value(source) is Some(Object(fields)) else {
    fail("object")
  }
  source.clear()
  assert_eq(@value_admission.element_count(fields), 3)
  assert_eq(
    @value_admission.element_at(fields, 0).map(entry => entry.0),
    Some("__proto__"),
  )
  assert_eq(
    @value_admission.element_at(fields, 1).map(entry => entry.0),
    Some("a"),
  )
  assert_eq(
    @value_admission.element_at(fields, 2).map(entry => entry.0),
    Some("z"),
  )
  assert_true(
    @value_admission.object_value([
      ("a", @value_admission.null_value()),
      ("a", @value_admission.boolean_value(false)),
    ])
    is None,
  )
  assert_true(
    @value_admission.object_value([("e\u{0301}", @value_admission.null_value())])
    is None,
  )
}

///|
test "owned array builder closes exact backing without reopening" {
  assert_true(@value_admission.prepare_array_value(-1) is None)
  let builder = @value_admission.prepare_array_value(2).unwrap()
  assert_true(
    @value_admission.append_array_item(
      builder,
      @value_admission.number_value(1.0).unwrap(),
    ),
  )
  assert_true(
    @value_admission.append_array_item(
      builder,
      @value_admission.boolean_value(true),
    ),
  )
  assert_false(
    @value_admission.append_array_item(builder, @value_admission.null_value()),
  )
  guard @value_admission.finish_array_value(builder) is Some(Array(items)) else {
    fail("array")
  }
  assert_eq(@value_admission.element_count(items), 2)
  assert_true(@value_admission.element_at(items, 0) is Some(Number(1.0)))
  assert_true(@value_admission.element_at(items, 1) is Some(Boolean(true)))
  assert_false(
    @value_admission.append_array_item(builder, @value_admission.null_value()),
  )
  assert_true(@value_admission.finish_array_value(builder) is None)

  let incomplete = @value_admission.prepare_array_value(1).unwrap()
  assert_true(@value_admission.finish_array_value(incomplete) is None)
}

///|
test "bounded array and canonical object builders seal owned backing" {
  let array = @value_admission.prepare_array_value(3).unwrap()
  assert_true(
    @value_admission.append_array_item(
      array,
      @value_admission.number_value(1.0).unwrap(),
    ),
  )
  guard @value_admission.finish_bounded_array_value(array) is Some(Array(items)) else {
    fail("bounded array")
  }
  assert_eq(@value_admission.element_count(items), 1)
  assert_false(
    @value_admission.append_array_item(
      array,
      @value_admission.number_value(2.0).unwrap(),
    ),
  )

  let object = @value_admission.prepare_object_value(2).unwrap()
  assert_true(
    @value_admission.append_object_field(
      object,
      "a",
      @value_admission.boolean_value(true),
    ),
  )
  assert_true(
    @value_admission.append_object_field(
      object,
      "z",
      @value_admission.null_value(),
    ),
  )
  guard @value_admission.finish_object_value(object) is Some(Object(fields)) else {
    fail("canonical object")
  }
  assert_eq(
    @value_admission.element_at(fields, 0).map(entry => entry.0),
    Some("a"),
  )
  assert_eq(
    @value_admission.element_at(fields, 1).map(entry => entry.0),
    Some("z"),
  )

  let invalid = @value_admission.prepare_object_value(2).unwrap()
  assert_true(
    @value_admission.append_object_field(
      invalid,
      "z",
      @value_admission.null_value(),
    ),
  )
  assert_false(
    @value_admission.append_object_field(
      invalid,
      "a",
      @value_admission.null_value(),
    ),
  )
  assert_true(@value_admission.finish_object_value(invalid) is None)

  let cancelled = @value_admission.prepare_array_value(2).unwrap()
  assert_true(
    @value_admission.append_array_item(cancelled, @value_admission.null_value()),
  )
  assert_true(@value_admission.cancel_array_value(cancelled))
  assert_false(
    @value_admission.append_array_item(cancelled, @value_admission.null_value()),
  )
}
