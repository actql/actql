///|
fn batch_work_trace(
  text : String,
  bound : ParseLimits,
  q : Int32,
) -> (Int32, ParseError?) raise {
  let p = start_json_parse(text, bound, source_path="work.json").unwrap()
  let mut used = 0
  for _ in 0..<500 {
    match advance_json_parse(p, q).unwrap() {
      JsonParseContinue(work~) => {
        assert_eq(work, q)
        used += work
      }
      JsonParseComplete(_, work~) => return (used + work, None)
      JsonParseFailed(err, work~) => return (used + work, Some(err))
    }
  }
  fail("work failed to terminate")
}

///|
test "batch preserves exact work, duplicate key, invalid syntax and node limit" {
  for
    (text, bound) in [
      ("[1, 2, 3]", limits(nodes=4)),
      ("[1, 2, 3]", limits(nodes=3)),
      ("{\"a\": 42,\"a\":false}", limits()),
      ("{\"s\":\"é\\n\", \"a\": -3.14e2,", limits()),
      ("{\"s\":\"é\\n\", \"a\": -3.14e2}", limits()),
    ] {
    let one = batch_work_trace(text, bound, 1)
    for q in [2, 3, 7, 8192] {
      assert_eq(batch_work_trace(text, bound, q), one)
    }
  }
}

///|
test "large batch stops at pending projected item and honours cancellation" {
  let cursor = start_json_array_projection(
    b"{\"rows\":[[1],[2]]}",
    limits(),
    ["rows"],
    7,
    100,
  ).unwrap()
  guard advance_json_parse(cursor, 8192) is Ok(JsonParseContinue(work~)) else {
    fail("expected first row")
  }
  assert_true(work > 0 && work < 8192)
  assert_true(advance_json_parse(cursor, 8192) is Ok(JsonParseContinue(work=0)))
  assert_true(take_json_projected_array_item(cursor) is Some(_))
  cancel_json_parse(cursor)
  assert_true(advance_json_parse(cursor, 8192) is Err(Terminal))
  assert_true(take_json_projected_array_item(cursor) is None)
}
