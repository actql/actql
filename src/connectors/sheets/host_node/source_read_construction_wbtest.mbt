///|
test "Sheets standard Source request constructor composes through same Core reader without an HTTP grant" {
  let schema = "[{\"name\":\"text\",\"type\":\"string\",\"nullable\":false}]"
  let native = @sheets_host.sheets_grid_read_construction_capacity(
    @utf8.encode(schema).length(),
    1,
    7,
    0,
    2,
    0,
    1,
  )
  assert_true(native is Some(_))
  let limits : @client_host.InstalledJsonSourceReaderLimits = {
    response_bytes: 4,
    total_response_bytes: 6L,
    response_nodes: 3,
    response_depth: 4,
    page_rows: 2,
    max_rows: 3,
    quoted_responses: 2,
    page_size: 2,
    cursor_bytes: 5L,
    identity_bytes: 7,
    target_bytes: 8,
    value_nodes: 2,
    value_text_bytes: 9,
    wire_bytes: 10,
    wire_nodes: 11,
    wire_depth: 4,
  }
  let original = @client_host.installed_json_source_reader_capacity(
    limits, 1, 3,
  ).unwrap()
  let combined = @client_host.installed_json_source_reader_capacity_with_request(
    limits, 1, 3, native,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(combined) >
    @execution.execution_capacity_retained_bytes(original),
  )
  let output = sheets_grid_request(schema, 7, 0, 2, 0, 1, 4096, 100, 12, 100)
  assert_eq(
    output,
    Ok(
      "{\"dataFilters\":[{\"gridRange\":{\"sheetId\":7,\"startRowIndex\":0,\"endRowIndex\":2,\"startColumnIndex\":0,\"endColumnIndex\":1}}],\"includeGridData\":true}",
    ),
  )
  assert_true(
    @sheets_host.sheets_grid_read_construction_capacity(1, 0, 0, 0, 1, 0, 1)
    is None,
  )
  assert_true(
    @sheets_host.sheets_grid_read_construction_capacity(1, 65, 0, 0, 1, 0, 1)
    is None,
  )
}
