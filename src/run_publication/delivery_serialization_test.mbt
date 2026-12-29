///|
fn delivery_schema_wire() -> String {
  (
    #|{"amount":{"nullable":false,"precision":4,"scale":2,"type":"decimal"},"enabled":{"nullable":false,"type":"boolean"},"meta":{"additional_properties":false,"fields":{"k":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"missing":{"nullable":true,"type":"number"},"name":{"nullable":false,"type":"string"},"score":{"nullable":false,"type":"number"}}
  )
}

///|
test "JSON delivery retains domain tags data keys and declared column order" {
  let schema = "{\"j\":{\"nullable\":true,\"type\":\"json\"},\"sql\":{\"nullable\":true,\"type\":\"number\"}}"
  let value = @run_publication.prepare_result_delivery_serializer(
    "jsonl",
    schema,
    ["sql", "j"],
    { wire_bytes: 4096, nodes: 100, depth: 10, },
    { wire_bytes: 4096, nodes: 100, depth: 10, },
  ).unwrap()
  assert_eq(@run_publication.begin_result_delivery(value), Ok(""))
  for
    (wire, expected) in [
      (
        "{\"j\":{\"$json\":null},\"sql\":null}", "{\"sql\":null,\"j\":{\"$json\":null}}\n",
      ),
      (
        "{\"j\":{\"$json\":{\"e\u{301}\":1,\"é\":2}},\"sql\":null}", "{\"sql\":null,\"j\":{\"$json\":{\"e\u{301}\":1,\"é\":2}}}\n",
      ),
      ("{\"j\":null,\"sql\":null}", "{\"sql\":null,\"j\":null}\n"),
    ] {
    assert_eq(
      @run_publication.next_result_delivery_row(value, wire),
      Ok(expected),
    )
  }
  assert_eq(@run_publication.finish_result_delivery(value), Ok(""))
}

///|
fn delivery_fields() -> Array[String] {
  ["name", "score", "amount", "enabled", "missing", "meta"]
}

///|
fn serializer(format : String) -> @run_publication.ResultDeliverySerializer {
  @run_publication.prepare_result_delivery_serializer(
    format,
    delivery_schema_wire(),
    delivery_fields(),
    { wire_bytes: 4096, nodes: 64, depth: 8, },
    { wire_bytes: 4096, nodes: 64, depth: 8, },
  ).unwrap()
}

///|
test "canonical Result delivery preserves declared order and format rules" {
  let row =
    #|{"amount":"2.30","enabled":false,"meta":{"k":"é"},"missing":null,"name":"x,\"y","score":1.5}
  let expected_json =
    #|{"name":"x,\"y","score":1.5,"amount":"2.30","enabled":false,"missing":null,"meta":{"k":"é"}}
  let json = serializer("json")
  assert_eq(@run_publication.begin_result_delivery(json), Ok("["))
  assert_eq(
    @run_publication.next_result_delivery_row(json, row),
    Ok(expected_json),
  )
  assert_eq(@run_publication.finish_result_delivery(json), Ok("]"))

  let jsonl = serializer("jsonl")
  assert_eq(@run_publication.begin_result_delivery(jsonl), Ok(""))
  assert_eq(
    @run_publication.next_result_delivery_row(jsonl, row),
    Ok(expected_json + "\n"),
  )
  assert_eq(@run_publication.finish_result_delivery(jsonl), Ok(""))

  let csv = serializer("csv")
  assert_eq(
    @run_publication.begin_result_delivery(csv),
    Ok("\"name\",\"score\",\"amount\",\"enabled\",\"missing\",\"meta\"\n"),
  )
  assert_eq(
    @run_publication.next_result_delivery_row(csv, row),
    Ok("\"x,\"\"y\",1.5,2.30,false,\\N,\"{\"\"k\"\":\"\"é\"\"}\"\n"),
  )
  assert_eq(@run_publication.finish_result_delivery(csv), Ok(""))
}

///|
test "empty delivery has exact delimiters and CSV header" {
  let json = serializer("json")
  assert_eq(@run_publication.begin_result_delivery(json), Ok("["))
  assert_eq(@run_publication.finish_result_delivery(json), Ok("]"))
  let jsonl = serializer("jsonl")
  assert_eq(@run_publication.begin_result_delivery(jsonl), Ok(""))
  assert_eq(@run_publication.finish_result_delivery(jsonl), Ok(""))
  let csv = serializer("csv")
  assert_true(
    @run_publication.begin_result_delivery(csv).unwrap().has_suffix("\n"),
  )
  assert_eq(@run_publication.finish_result_delivery(csv), Ok(""))
}

///|
test "delivery rejects missing fields type mismatches NUL and reuse" {
  let missing = serializer("json")
  ignore(@run_publication.begin_result_delivery(missing))
  assert_true(
    @run_publication.next_result_delivery_row(
      missing,
      (
        #|{"amount":"2.30","enabled":false,"meta":{"k":"x"},"missing":null,"name":"x"}
      ),
    )
    is Err(DeliverySerializationInvalidRow),
  )
  let wrong = serializer("csv")
  ignore(@run_publication.begin_result_delivery(wrong))
  assert_true(
    @run_publication.next_result_delivery_row(
      wrong,
      (
        #|{"amount":"2.30","enabled":false,"meta":{"k":"x"},"missing":null,"name":"x","score":"1.5"}
      ),
    )
    is Err(DeliverySerializationTypeMismatch("number")),
  )
  let nul = serializer("csv")
  ignore(@run_publication.begin_result_delivery(nul))
  assert_true(
    @run_publication.next_result_delivery_row(
      nul, "{\"amount\":\"2.30\",\"enabled\":false,\"meta\":{\"k\":\"x\"},\"missing\":null,\"name\":\"x\\u0000y\",\"score\":1.5}",
    )
    is Err(DeliverySerializationNul),
  )
  let closed = serializer("json")
  assert_eq(@run_publication.begin_result_delivery(closed), Ok("["))
  assert_eq(@run_publication.finish_result_delivery(closed), Ok("]"))
  assert_true(
    @run_publication.next_result_delivery_row(closed, "{}")
    is Err(DeliverySerializationClosed),
  )
}

///|
test "serializer validates exact schema coverage and output bounds" {
  assert_true(
    @run_publication.prepare_result_delivery_serializer(
      "yaml",
      delivery_schema_wire(),
      delivery_fields(),
      { wire_bytes: 4096, nodes: 64, depth: 8, },
      { wire_bytes: 4096, nodes: 64, depth: 8, },
    )
    is Err(DeliverySerializationUnsupportedFormat("yaml")),
  )
  assert_true(
    @run_publication.prepare_result_delivery_serializer(
      "json",
      delivery_schema_wire(),
      ["name"],
      { wire_bytes: 4096, nodes: 64, depth: 8, },
      { wire_bytes: 4096, nodes: 64, depth: 8, },
    )
    is Err(DeliverySerializationInvalidFields),
  )
  let bounded = @run_publication.prepare_result_delivery_serializer(
    "json",
    "{\"x\":{\"nullable\":false,\"type\":\"string\"}}",
    ["x"],
    { wire_bytes: 48, nodes: 16, depth: 4, },
    { wire_bytes: 48, nodes: 16, depth: 4, },
  ).unwrap()
  assert_eq(@run_publication.begin_result_delivery(bounded), Ok("["))
  assert_true(
    @run_publication.next_result_delivery_row(
      bounded, "{\"x\":\"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\"}",
    )
    is Ok(_),
  )
  assert_true(
    @run_publication.next_result_delivery_row(
      bounded, "{\"x\":\"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\"}",
    )
    is Err(DeliverySerializationOutputLimit),
  )
}

///|
test "CSV delivery preserves admitted safe integers" {
  let integer = @run_publication.prepare_result_delivery_serializer(
    "csv",
    "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}",
    ["value"],
    { wire_bytes: 4096, nodes: 32, depth: 8, },
    { wire_bytes: 4096, nodes: 32, depth: 8, },
  ).unwrap()
  assert_eq(@run_publication.begin_result_delivery(integer), Ok("\"value\"\n"))
  assert_eq(
    @run_publication.next_result_delivery_row(integer, "{\"value\":7}"),
    Ok("7\n"),
  )
  assert_true(
    @run_publication.next_result_delivery_row(integer, "{\"value\":1.5}")
    is Err(DeliverySerializationTypeMismatch("integer")),
  )
}

///|
test "saved JSONL can admit a canonical row with more nodes than its schema budget" {
  let schema =
    #|{"cells":{"items":{"nullable":false,"type":"integer"},"nullable":false,"type":"array"}}
  let row = "{\"cells\":[" + Array::make(20000, "0").join(",") + "]}"
  let original = @run_publication.prepare_result_delivery_serializer(
    "jsonl",
    schema,
    ["cells"],
    { wire_bytes: 65536, nodes: 8192, depth: 64, },
    { wire_bytes: 65536, nodes: 8192, depth: 64, },
  ).unwrap()
  @run_publication.begin_result_delivery(original).unwrap() |> ignore
  assert_eq(
    @run_publication.next_result_delivery_row(original, row),
    Err(DeliverySerializationInvalidRow),
  )
  let row_nodes = row.length()
  assert_true(
    @run_publication.prepare_result_delivery_serializer(
      "jsonl",
      schema,
      ["cells"],
      { wire_bytes: 65536, nodes: 1, depth: 64, },
      { wire_bytes: 65536, nodes: row_nodes, depth: 64, },
    )
    is Err(DeliverySerializationInvalidSchema),
  )
  let admitted = @run_publication.prepare_result_delivery_serializer(
    "jsonl",
    schema,
    ["cells"],
    { wire_bytes: 65536, nodes: 8192, depth: 64, },
    { wire_bytes: 65536, nodes: row_nodes, depth: 64, },
  ).unwrap()
  @run_publication.begin_result_delivery(admitted).unwrap() |> ignore
  assert_eq(
    @run_publication.next_result_delivery_row(admitted, row),
    Ok(row + "\n"),
  )
}

///|
test "CSV delivery rejects noncanonical signed 64-bit cells" {
  for
    wire in [
      (
        #|{"n":9007199254740993}
      ),
      (
        #|{"n":"9223372036854775808"}
      ),
      (
        #|{"n":"-9223372036854775809"}
      ),
      (
        #|{"n":"01"}
      ),
      (
        #|{"n":"-0"}
      ),
      (
        #|{"n":"7,8"}
      ),
    ] {
    let serializer = @run_publication.prepare_result_delivery_serializer(
      "csv",
      "{\"n\":{\"type\":\"int64\",\"nullable\":false}}",
      ["n"],
      { wire_bytes: 1024, nodes: 10, depth: 3, },
      { wire_bytes: 1024, nodes: 10, depth: 3, },
    ).unwrap()
    ignore(@run_publication.begin_result_delivery(serializer))
    assert_true(
      @run_publication.next_result_delivery_row(serializer, wire)
      is Err(DeliverySerializationTypeMismatch("int64")),
    )
  }
}
