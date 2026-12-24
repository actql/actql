///|
test "projected HTTP rows retain the original key with a bounded selected wire" {
  let base = installed_json_source_reader_policy(0, 0).unwrap().limits
  let projection : InstalledProjectedHttpRead = {
    columns: ["title", "labels"],
    limits: {
      ..base,
      page_rows: 2,
      identity_bytes: 16,
      wire_bytes: 64,
      wire_nodes: 16,
      wire_depth: 8,
    },
    content: Map([]),
    max_requests: 4,
    max_request_bytes: 1024,
    max_rows: 2,
  }
  let rows : Array[Json] = [
    {
      "title": "first",
      "number": "9007199254740993",
      "labels": ["first", "second"],
    },
  ]
  guard projection.rows(rows, "number", Done, 1L).unwrap() is Rows(page) else {
    abort("expected the selected row page")
  }
  assert_eq(page.row_keys, ["9007199254740993"])
  assert_eq(
    page.rows_wire,
    "[{\"title\":\"first\",\"labels\":[\"first\",\"second\"]}]",
  )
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
