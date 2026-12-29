///|
#cfg(any(target="js", target="native"))
test "saved text formats decode the same body beyond the metadata node limit" {
  let dense = "[" + Array::make(20000, "0").join(",") + "]"
  let text = "\"" + "x".repeat(64000) + "\""
  for
    (schema, value, csv_cell) in [
      (
        "{\"v\":{\"items\":{\"nullable\":false,\"type\":\"integer\"},\"nullable\":false,\"type\":\"array\"}}",
        dense,
        "\"" + dense + "\"",
      ),
      ("{\"v\":{\"nullable\":false,\"type\":\"string\"}}", text, text),
    ] {
    let row = "{\"v\":" + value + "}"
    let size = @utf8.encode(row).length()
    let body = @publication.durable_result_row_limits(size, 64)
    let limits : @source.ParseLimits = {
      max_input_bytes: body.wire_bytes,
      max_nodes: body.nodes,
      max_depth: body.depth,
    }
    let (shape, _) = @source.preflight_json_source_with_width(
      row,
      limits,
      data_keys=true,
    ).unwrap()
    assert_true(shape.node_upper < size)
    if value == dense {
      assert_true(shape.node_upper > 8192)
    }
    for
      (format, expected) in [
        ("json", "[" + row + "]"),
        ("jsonl", row + "\n"),
        ("csv", "\"v\"\n" + csv_cell + "\n"),
      ] {
      assert_true(
        @publication.prepare_result_delivery_serializer(
          format,
          schema,
          ["v"],
          { wire_bytes: size + 1, nodes: 2, depth: 64, },
          { wire_bytes: size + 1, nodes: body.nodes, depth: 64, },
        )
        is Err(DeliverySerializationInvalidSchema),
      )
      let serializer = @publication.prepare_result_delivery_serializer(
        format,
        schema,
        ["v"],
        { wire_bytes: size + 1, nodes: 8192, depth: 64, },
        { wire_bytes: size + 1, nodes: body.nodes, depth: 64, },
      ).unwrap()
      assert_true(
        @local.saved_result_observed_text_cost(
          shape,
          limits,
          csv_quoting_quantum=serializer.csv_quoting_quantum(),
        )
        is Some(_),
      )
      let prefix = @publication.begin_result_delivery(serializer).unwrap()
      let output = @publication.next_result_delivery_row(serializer, row).unwrap()
      let suffix = @publication.finish_result_delivery(serializer).unwrap()
      assert_eq(prefix + output + suffix, expected)
    }
  }
}
