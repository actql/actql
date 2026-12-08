///|
fn complete_tree_json_literal(text : String) -> @admitted.Value {
  @admitted.admit_json_literal(text, {
    max_nodes: 100,
    max_depth: 20,
    max_text_bytes: 1000,
  }).unwrap().0.value
}

///|
fn assert_prepared_json_order(
  left : @admitted.Value,
  right : @admitted.Value,
  expected : Int32,
) -> Unit raise {
  assert_true(
    compare_prepared_admitted(left, right) is Ok(order) && order == expected,
  )
}

///|
test "prepared JSON comparison retains distinct payloads" {
  for
    (left, right, expected) in [
      ("1", "2", -1),
      ("2", "1", 1),
      ("null", "null", 0),
      ("null", "false", -1),
      ("false", "true", -1),
      ("[1,2]", "[1,3]", -1),
      ("{\"a\":[1,{\"b\":2}]}", "{\"a\":[1,{\"b\":3}]}", -1),
      ("{\"a\":[1,{\"b\":2}]}", "{\"a\":[1,{\"b\":2}]}", 0),
      ("{\"é\":1}", "{\"e\u{0301}\":1}", 1),
      ("{\"$json\":null}", "{\"$json\":0}", -1),
    ] {
    assert_prepared_json_order(
      complete_tree_json_literal(left),
      complete_tree_json_literal(right),
      expected,
    )
  }
}

///|
test "prepared JSON comparison descends through typed container members" {
  let json = @contract.primitive(JsonType, nullable=false)
  let array = @contract.array_contract(json, nullable=false).unwrap()
  let object = @contract.object_contract(
    [("j", json)],
    nullable=false,
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  let limits : @admitted.Limits = {
    max_nodes: 100,
    max_depth: 20,
    max_text_bytes: 1000,
  }
  for
    (contract, left, right) in [
      (array, "[1]", "[2]"),
      (object, "{\"j\":1}", "{\"j\":2}"),
    ] {
    assert_prepared_json_order(
      @admitted.admit(contract, input_cursor(left), limits).unwrap().value,
      @admitted.admit(contract, input_cursor(right), limits).unwrap().value,
      -1,
    )
  }
}

///|
test "prepared JSON comparison preserves SQL NULL and scalar domains" {
  let json_null = complete_tree_json_literal("null")
  let json_one = complete_tree_json_literal("1")
  let json_text = complete_tree_json_literal("\"x\"")
  let limits : @admitted.Limits = {
    max_nodes: 100,
    max_depth: 20,
    max_text_bytes: 1000,
  }
  let sql_null = @admitted.admit(
      @contract.primitive(NumberType, nullable=true),
      input_cursor("null"),
      limits,
    ).unwrap().value
  let number = @admitted.admit(
      @contract.primitive(NumberType, nullable=false),
      input_cursor("1"),
      limits,
    ).unwrap().value
  let text = @admitted.admit(
      @contract.primitive(StringType, nullable=false),
      input_cursor("\"x\""),
      limits,
    ).unwrap().value
  for
    (left, right, expected) in [
      (sql_null, json_null, -1),
      (json_null, sql_null, 1),
      (number, json_one, -1),
      (text, json_text, -1),
    ] {
    assert_prepared_json_order(left, right, expected)
  }
  assert_true(unary(@lower.IsNull, capture(json_null)) is Ok(Boolean(false)))
  assert_true(unary(@lower.IsNull, capture(sql_null)) is Ok(Boolean(true)))
  let control : ControlBudget = { remaining: 1, max_frames: 1, }
  assert_true(
    compare_complete_value(capture(sql_null), capture(json_null), control)
    is Ok(-1),
  )
  assert_eq(control.remaining, 0)
}

///|
test "prepared recursive JSON charges the admitted tree exactly once" {
  let left = Captured(complete_tree_json_literal("{\"a\":[1]}"))
  let right = Captured(complete_tree_json_literal("{\"a\":[2]}"))
  // JSON marker, object, key plus its byte, array, and number.
  let exact : ControlBudget = { remaining: 12, max_frames: 10, }
  let short : ControlBudget = { remaining: 11, max_frames: 10, }
  assert_true(charge_prepared_key(exact, left, 1L))
  assert_true(charge_prepared_key(exact, right, 1L))
  assert_eq(exact.remaining, 0)
  assert_true(charge_prepared_key(short, left, 1L))
  assert_false(charge_prepared_key(short, right, 1L))
  assert_true(compare_prepared_complete(left, right) is Ok(-1))
}
