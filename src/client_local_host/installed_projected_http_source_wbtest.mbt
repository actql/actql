///|
test "projected HTTP rows retain the original key with a bounded selected wire" {
  let base = installed_json_source_reader_policy(0, 0).unwrap().limits
  let limits = {
    ..base,
    page_rows: 2,
    max_rows: 3,
    quoted_responses: 4,
    identity_bytes: 16,
    wire_bytes: 64,
    wire_nodes: 16,
    wire_depth: 8,
  }
  let bounds = installed_projected_read_bounds(limits, 1024)
  assert_eq(bounds.page_size, 2)
  assert_eq(bounds.max_rows, 3)
  assert_eq(bounds.max_requests, 4)
  assert_eq(bounds.max_request_bytes, 1024)
  let projection : InstalledProjectedHttpRead = {
    columns: ["title", "labels"],
    column_contract: index => {
      let text = @contract.primitive(StringType, nullable=false)
      if index == 0 {
        Some(text)
      } else {
        @contract.array_contract(text, nullable=false)
      }
    },
    limits,
    bounds,
  }
  let rows : Array[Json] = [
    {
      "title": "first",
      "number": "9007199254740993",
      "labels": ["first", "second"],
    },
  ]
  let original : @reader.Page[Array[Json]] = Rows(rows, 1, Done, "original-use")
  guard projection.project_page(original, "number", 1L).unwrap() is Rows(page) else {
    abort("expected the selected row page")
  }
  assert_eq(page.row_keys, ["9007199254740993"])
  assert_eq(
    page.rows_wire,
    "[{\"title\":\"first\",\"labels\":[\"first\",\"second\"]}]",
  )
  let visible_number = {
    ..projection,
    columns: ["number"],
    column_contract: _ => {
      Some(@contract.primitive(Signed64Type, nullable=false))
    },
  }
  guard visible_number.rows(rows, "number", Done, 1L).unwrap() is Rows(number) else {
    abort("expected the signed integer in the selected row")
  }
  assert_eq(number.rows_wire, "[{\"number\":\"9007199254740993\"}]")
  assert_true(projection.rows(rows, "number", Done, 0L) is Err(RowBound))
  let short = {
    ..projection,
    limits: { ..projection.limits, wire_bytes: page.rows_wire.length() - 1, },
  }
  assert_true(short.rows(rows, "number", Done, 1L) is Err(ResponseCapacity))
}

///|
test "projected HTTP capacity counts prior received bodies and rejects a prefix above its bound" {
  let limits : InstalledJsonSourceReaderLimits = {
    response_bytes: 1024,
    total_response_bytes: 2048L,
    response_nodes: 32,
    response_depth: 12,
    page_rows: 2,
    max_rows: 2,
    quoted_responses: 3,
    page_size: 2,
    cursor_bytes: 32L,
    identity_bytes: 32,
    target_bytes: 256,
    value_nodes: 64,
    value_text_bytes: 1024,
    wire_nodes: 64,
    wire_bytes: 1024,
    wire_depth: 12,
  }
  let first = accepted_list_fixture(b"{\"data\":[]}")
  let two = {
    ..first,
    received_bytes: first.received_bytes * 2L,
    received_responses: 2,
  }
  let single = installed_projected_http_response_capacity(limits, 2, 256, first).unwrap()
  let prefix = installed_projected_http_response_capacity(limits, 2, 256, two).unwrap()
  let output_only = installed_projected_http_response_capacity(
    limits, 1, 256, two,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(prefix) >
    @execution.execution_capacity_retained_bytes(single),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(prefix) >
    @execution.execution_capacity_execution_bytes(output_only),
  )
  assert_true(
    installed_projected_http_response_capacity(limits, 2, 256, {
      ..two,
      received_bytes: limits.total_response_bytes + 1L,
    })
    is Err(ResponseCapacity),
  )
}
