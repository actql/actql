///|
test "Result material rechecks original contracts and preserves signed64 presentation" {
  let schema = @run_publication.prepare_result_material_schema(
    "{\"id\":{\"type\":\"number\",\"nullable\":false},\"name\":{\"type\":\"string\",\"nullable\":false},\"large\":{\"type\":\"int64\",\"nullable\":false}}",
    ["id", "name", "large"],
    4096,
    256,
    16,
    8,
  ).unwrap()
  let row = @run_publication.admit_result_material_row(
    schema, "{\"large\":\"9223372036854775807\",\"name\":\"hello\",\"id\":1}",
  ).unwrap()
  assert_eq(
    @run_publication.render_result_material_table(schema, [row], 1, 4096),
    Ok(
      "id  name   large\n--  -----  -------------------\n1   hello  9223372036854775807\n",
    ),
  )
  for
    wire in [
      "{\"id\":\"1\",\"name\":\"hello\",\"large\":\"1\"}", "{\"id\":1,\"name\":\"hello\",\"large\":9223372036854775807}",
      "{\"id\":1,\"name\":\"hello\",\"large\":\"9223372036854775808\"}", "{\"id\":1,\"name\":\"hello\",\"large\":\"01\"}",
    ] {
    assert_true(
      @run_publication.admit_result_material_row(schema, wire)
      is Err(MaterialTypeMismatch),
    )
  }
}

///|
test "Result material table bounds foreign rows exact fields and terminal controls" {
  let wire = "{\"v\":{\"type\":\"string\",\"nullable\":false}}"
  let schema = @run_publication.prepare_result_material_schema(
    wire,
    ["v"],
    4096,
    256,
    16,
    8,
  ).unwrap()
  let other = @run_publication.prepare_result_material_schema(
    wire,
    ["v"],
    4096,
    256,
    16,
    8,
  ).unwrap()
  let row = @run_publication.admit_result_material_row(
    schema, "{\"v\":\"é\\n\\u001b\"}",
  ).unwrap()
  assert_eq(
    @run_publication.render_result_material_table(other, [row], 1, 4096),
    Err(MaterialForeignSchema),
  )
  assert_true(
    @run_publication.admit_result_material_row(
      schema, "{\"v\":\"a\",\"extra\":0}",
    )
    is Err(MaterialInvalidRow),
  )
  assert_true(
    @run_publication.admit_result_material_row(schema, "{}")
    is Err(MaterialInvalidRow),
  )
  assert_eq(
    @run_publication.render_result_material_table(schema, [row], 0, 4096),
    Err(MaterialInvalidLimits),
  )
  assert_eq(
    @run_publication.render_result_material_table(schema, [row], 1, 4),
    Err(MaterialOutputLimit),
  )
  let table = @run_publication.render_result_material_table(
    schema,
    [row],
    1,
    4096,
  ).unwrap()
  assert_true(table.contains("e\\u{301}\\u{a}\\u{1b}"))
  assert_false(table.contains("\u{1b}"))
}

///|
test "Result table presentation uses the admitted JSONL row budget only for rows" {
  let schema =
    #|{"cells":{"items":{"nullable":false,"type":"number"},"nullable":false,"type":"array"}}
  let fields = ["cells"]
  let metadata_nodes = 8192
  let row = @run_publication.durable_result_row_limits(65536, 64)
  let prepare = (metadata, nodes) => {
    @run_publication.prepare_result_material_schema(
      schema,
      fields,
      row.wire_bytes,
      metadata,
      row.depth,
      1,
      row_nodes=nodes,
    )
  }
  assert_true(prepare(1, Some(row.nodes)) is Err(MaterialInvalidSchema))
  let material = prepare(metadata_nodes, Some(row.nodes)).unwrap()
  let metadata_only = prepare(metadata_nodes, None).unwrap()
  for count in [8190, 8191, 20000] {
    let cells = "[" + Array::make(count, "0").join(",") + "]"
    let wire = "{\"cells\":" + cells + "}"
    if count > metadata_nodes {
      assert_true(
        @run_publication.admit_result_material_row(metadata_only, wire)
        is Err(MaterialInvalidRow),
      )
    }
    for
      (format, expected) in [
        ("json", "[" + wire + "]"),
        ("jsonl", wire + "\n"),
        ("csv", "\"cells\"\n\"" + cells + "\"\n"),
      ] {
      let delivery = @run_publication.prepare_result_delivery_serializer(
        format,
        schema,
        fields,
        row.wire_bytes,
        metadata_nodes,
        row.depth,
        row_nodes=Some(row.nodes),
      ).unwrap()
      let prefix = @run_publication.begin_result_delivery(delivery).unwrap()
      let body = @run_publication.next_result_delivery_row(delivery, wire).unwrap()
      let suffix = @run_publication.finish_result_delivery(delivery).unwrap()
      assert_eq(prefix + body + suffix, expected)
      if format == "jsonl" {
        let admitted = @run_publication.admit_result_material_row(
          material,
          body[:body.length() - 1].to_owned(),
        ).unwrap()
        assert_eq(
          @run_publication.render_result_material_table(
            material,
            [admitted],
            1,
            131072,
          ),
          Ok("cells\n" + "-".repeat(cells.length()) + "\n" + cells + "\n"),
        )
      }
    }
  }
}
