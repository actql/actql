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
    let nodes = saved_jsonl_row_node_bound(size)
    assert_true(
      @local.result_read_row_cost(size, nodes).unwrap() <
      @local.result_read_row_cost(size, size).unwrap(),
    )
    let serializer = @publication.prepare_result_delivery_serializer(
      "jsonl",
      schema,
      ["v"],
      size + 1,
      8192,
      64,
      row_nodes=Some(nodes),
    ).unwrap()
    @publication.begin_result_delivery(serializer).unwrap() |> ignore
    assert_eq(
      @publication.next_result_delivery_row(serializer, row),
      Ok(row + "\n"),
    )
  }
}
