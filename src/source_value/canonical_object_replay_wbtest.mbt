///|
test "canonical object replay preserves DATA keys and scalar spelling" {
  let row = "{\"a\":[null,true,false,{\"e\u0301\":\"\u65e5\u672c\u8a9e😀\"}],\"z\":1}"
  let writer = @encode.writer(256, 32, 8)
  replay_canonical_object(
    row,
    { max_input_bytes: 256, max_nodes: 32, max_depth: 8, },
    token => {
      match token {
        OpenObject => @encode.begin_ordered_object(writer)
        OpenArray => @encode.begin_array(writer)
        CloseObject => @encode.end_object(writer)
        CloseArray => @encode.end_array(writer)
        Name(key) => @encode.ordered_key(writer, key)
        Text(value) => @encode.string_value(writer, value)
        NumberValue(value) => @encode.number_value(writer, value)
        BooleanValue(value) => @encode.bool_value(writer, value)
        NullValue => @encode.null_value(writer)
      }
    },
  )
  assert_eq(@encode.finish(writer), row)
}

///|
fn replay_refused(row : String, limits : ParseLimits) -> Bool {
  try {
    replay_canonical_object(row, limits, _ => ())
    false
  } catch {
    _ => true
  }
}

///|
test "canonical object replay refuses malformed and noncanonical rows" {
  let limits = { max_input_bytes: 128, max_nodes: 16, max_depth: 8, }
  for
    row in [
      "[]", "{\"a\":1,\"a\":1}", "{\"a\":{\"z\":0,\"a\":1}}", "{\"a\":1.0}", "{\"a\":-0}",
      "{\"a\":\"\\u0061\"}", "{\"a\": 1}", "{\"a\":[0,]}", "{\"a\":0,}", "{}{}",
    ] {
    assert_true(replay_refused(row, limits))
  }
  assert_true(replay_refused("{\"a\":[[0]]}", { ..limits, max_depth: 2, }))
  assert_true(replay_refused("{\"a\":[[0]]}", { ..limits, max_nodes: 3, }))
}
