///|
test "selected JSON array keeps one item and only the required envelope paths" {
  let cursor = start_json_array_projection(
    b"{\"records\":{\"rows\":[[1],[2],[3]],\"key\":[\"id\"]},\"suffix\":true}",
    { max_input_bytes: 100, max_nodes: 100, max_depth: 8, },
    ["records", "rows"],
    7,
    100,
    key_path=Some(["records", "key"]),
  ).unwrap()
  let mut rows = 0
  while true {
    match advance_json_parse(cursor, 2).unwrap() {
      JsonParseContinue(..) =>
        if take_json_projected_array_item(cursor) is Some(item) {
          rows += 1
          guard item.value is Array([element]) &&
            element.value is Number(number) else {
            fail("missing original item")
          }
          assert_eq(number, rows.to_double())
        }
      JsonParseComplete(parsed, ..) => {
        guard parsed.node.value is Object([records]) &&
          records.value.value is Object([body, key]) &&
          body.value.value is Array([]) &&
          key.value.value is Array([_]) else {
          fail("envelope or selected array changed")
        }
        assert_eq(rows, 3)
        assert_eq(json_projected_discarded_envelope(cursor), Some((1, 6)))
        break
      }
      JsonParseFailed(_, ..) => fail("valid envelope did not complete")
    }
  }
}

///|
test "selected JSON array still rejects the original trailing syntax" {
  let cursor = start_json_array_projection(
    b"{\"rows\":[\"a\",\"b\"],\"key\":\"first\",\"key\":\"second\"}",
    { max_input_bytes: 100, max_nodes: 100, max_depth: 8, },
    ["rows"],
    5,
    100,
  ).unwrap()
  let mut rows = 0
  while true {
    match advance_json_parse(cursor, 100).unwrap() {
      JsonParseContinue(..) =>
        if take_json_projected_array_item(cursor) is Some(_) {
          rows += 1
        }
      JsonParseComplete(_, ..) => fail("invalid envelope completed")
      JsonParseFailed(issue, ..) => {
        assert_true(issue.issue is DuplicateKey("key"))
        assert_eq(rows, 2)
        break
      }
    }
  }
}

///|
test "selected JSON array rejects a string exceeding the live byte window" {
  let bytes = b"{\"rows\":[\"1234567890123456789012345678901234567890\"]}"
  let cursor = start_json_array_projection(
    bytes,
    { max_input_bytes: 100, max_nodes: 100, max_depth: 8, },
    ["rows"],
    10,
    32,
  ).unwrap()
  guard advance_json_parse(cursor, 100).unwrap() is JsonParseFailed(issue, ..) else {
    fail("oversized item escaped the decoder window")
  }
  assert_true(issue.issue is InputLimit)
  assert_true(take_json_projected_array_item(cursor) is None)
}

///|
test "selected JSON array funds live syntax before retaining it" {
  let bytes = b"{\"rows\":[[1,2],[3,4],[5,6]],\"key\":[\"a\",\"b\"]}"
  let limits = {
    max_input_bytes: bytes.length(),
    max_nodes: bytes.length(),
    max_depth: 8,
  }
  let funded = Ref((1, 1))
  let cursor = start_json_array_projection(
    bytes,
    limits,
    ["rows"],
    1,
    1,
    key_path=Some(["key"]),
    fund_window=Some((nodes, size) => {
      let (prior_nodes, prior_size) = funded.val
      assert_true(nodes >= prior_nodes && size >= prior_size) catch {
        _ => return false
      }
      funded.val = (nodes, size)
      true
    }),
  ).unwrap()
  let mut rows = 0
  while true {
    match advance_json_parse(cursor, 8).unwrap() {
      JsonParseContinue(..) =>
        if take_json_projected_array_item(cursor) is Some(_) {
          rows += 1
        }
      JsonParseComplete(parsed, ..) => {
        guard parsed.node.value is Object([body, key]) &&
          body.value.value is Array([]) &&
          key.value.value is Array([_, _]) else {
          fail("projection lost its checked envelope")
        }
        break
      }
      JsonParseFailed(_, ..) => fail("funded syntax failed")
    }
  }
  assert_eq(rows, 3)
  assert_eq(funded.val.0, 5)
  assert_true(funded.val.1 < bytes.length())

  let refused = start_json_array_projection(
    bytes,
    limits,
    ["rows"],
    1,
    1,
    fund_window=Some((nodes, _) => nodes < 5),
  ).unwrap()
  guard advance_json_parse(refused, 100).unwrap() is JsonParseFailed(issue, ..) else {
    fail("unfunded syntax entered the reader")
  }
  assert_true(issue.issue is NodeLimit)
  assert_true(take_json_projected_array_item(refused) is None)
}

///|
test "pruned JSON siblings contribute their decoded UTF8 and nodes" {
  let cursor = start_json_array_projection(
    b"{\"discard\":[\"\\uD83D\\uDE00\",{\"x\":\"\\n\"}],\"rows\":[[1]],\"key\":[\"id\"]}",
    { max_input_bytes: 128, max_nodes: 128, max_depth: 8, },
    ["rows"],
    30,
    128,
    key_path=Some(["key"]),
  ).unwrap()
  let mut rows = 0
  while true {
    match advance_json_parse(cursor, 100).unwrap() {
      JsonParseContinue(..) =>
        if take_json_projected_array_item(cursor) is Some(_) {
          rows += 1
        }
      JsonParseComplete(parsed, ..) => {
        assert_eq(rows, 1)
        assert_true(parsed.node.value is Object([_, _]))
        assert_eq(json_projected_discarded_envelope(cursor), Some((4, 13)))
        break
      }
      JsonParseFailed(_, ..) => fail("valid discarded envelope failed")
    }
  }
}

///|
test "pruned JSON siblings keep duplicate key and array refusal coordinates" {
  let cursor = start_json_array_projection(
    b"{\"skip\":[{}, {\"a\":1,\"\\u0061\":2}],\"rows\":[[1]]}",
    { max_input_bytes: 128, max_nodes: 128, max_depth: 8, },
    ["rows"],
    20,
    128,
  ).unwrap()
  guard advance_json_parse(cursor, 100).unwrap() is JsonParseFailed(issue, ..) else {
    fail("duplicate in discarded array passed")
  }
  assert_eq(issue.issue, DuplicateKey("a"))
  assert_eq(
    issue.path,
    Some(FixedArray::from_array([Key("skip"), Index(1), Key("a")])),
  )
  assert_true(json_projected_discarded_envelope(cursor) is None)
}

///|
test "projected row retains scalar token geometry and exact grammar checks" {
  let bytes = b"{\"rows\":[{\"text\":\"\\u00e9\\ud83d\\ude00\",\"id\":9223372036854775807}, {\"id\":-1,\"id\":0}],\"other\":[1,2]}"
  let cursor = start_json_array_projection(
    bytes,
    { max_input_bytes: bytes.length(), max_nodes: 100, max_depth: 8, },
    ["rows"],
    8,
    110,
    collect_rows=true,
  ).unwrap()
  let mut rows = 0
  while true {
    match advance_json_parse(cursor, 1).unwrap() {
      JsonParseContinue(..) => {
        assert_true(take_json_projected_array_item(cursor) is None)
        if take_json_projected_row(cursor) is Some(row) {
          rows += 1
          assert_eq(json_projected_row_nodes(row), 3)
          let fields = json_projected_row_fields(row)
          assert_eq(fields.length(), 2)
          assert_eq(fields[0].key, "text")
          assert_true(fields[0].value is String("é😀"))
          assert_eq(fields[0].text_bytes, Some(6))
          let span = fields[1].span
          assert_eq(
            bytes[span.start_byte:span.end_byte].to_owned(),
            b"9223372036854775807",
          )
          let outer = json_projected_row_span(row)
          assert_eq(bytes[outer.start_byte], b'{')
          assert_eq(bytes[outer.end_byte - 1], b'}')
        }
      }
      JsonParseComplete(_, ..) => fail("duplicate field was accepted")
      JsonParseFailed(issue, ..) => {
        assert_eq(rows, 1)
        assert_true(issue.issue is DuplicateKey("id"))
        assert_eq(issue.path, Some([Key("rows"), Index(1), Key("id")]))
        break
      }
    }
  }
}
