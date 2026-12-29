///|
test "saved JSONL quotes wide text from its framed row and observed nodes" {
  let fields = 263
  let wire = "{" +
    Array::makei(fields, index => {
      "\"f" + index.to_string() + "\":\"" + "x".repeat(64000) + "\""
    }).join(",") +
    "}"
  let bytes = @utf8.encode(wire).length()
  let limits : @source.ParseLimits = {
    max_input_bytes: 17 * 1048576,
    max_nodes: 17 * 1048576,
    max_depth: 64,
  }
  assert_true(bytes > 16777216)
  let (shape, _) = @source.preflight_json_source_with_width(
    wire,
    limits,
    data_keys=true,
  ).unwrap()
  assert_eq(shape.input_bytes, bytes)
  assert_eq(shape.fields, fields)
  let (codec, output, references) = saved_result_observed_text_cost(
    shape, limits,
  ).unwrap()
  assert_eq(output, bytes.to_int64() + 1L)
  assert_true(references >= fields.to_int64())
  let frame = result_read_frame_cost(limits.max_input_bytes, 16384).unwrap()
  assert_true(frame + codec < 512L * 1048576L)
  assert_true(
    result_read_row_cost(bytes, bytes / 2 + 1).unwrap() > 512L * 1048576L,
  )
}
