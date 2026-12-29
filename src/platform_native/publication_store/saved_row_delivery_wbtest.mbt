///|
#cfg(any(target="js", target="native"))
test "saved JSONL workspace covers dense nested values and long text without a node per byte" {
  let dense = "[" + Array::make(20000, "0").join(",") + "]"
  let text = "\"" + "x".repeat(64000) + "\""
  for
    (schema, value) in [
      (
        "{\"v\":{\"items\":{\"nullable\":false,\"type\":\"integer\"},\"nullable\":false,\"type\":\"array\"}}",
        dense,
      ),
      ("{\"v\":{\"nullable\":false,\"type\":\"text\"}}", text),
    ] {
    let row = "{\"v\":" + value + "}"
    let size = @utf8.encode(row).length()
    let limits : @source.ParseLimits = {
      max_input_bytes: size + 1,
      max_nodes: size + 1,
      max_depth: 64,
    }
    let (shape, _) = @source.preflight_json_source_with_width(
      row,
      limits,
      data_keys=true,
    ).unwrap()
    assert_true(shape.node_upper < size)
    assert_true(@local.saved_jsonl_observed_row_cost(shape, limits) is Some(_))
    let serializer = @publication.prepare_result_delivery_serializer(
      "jsonl",
      schema,
      ["v"],
      size + 1,
      8192,
      64,
      row_nodes=Some(limits.max_nodes),
    ).unwrap()
    @publication.begin_result_delivery(serializer).unwrap() |> ignore
    assert_eq(
      @publication.next_result_delivery_row(serializer, row),
      Ok(row + "\n"),
    )
  }
}
