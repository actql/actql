///|
test "adopted Query uses the same Native and Broad receipt and frame limits" {
  let receive = ClientQueryReceiveLimits::from_source(
    1100,
    { max_rows: 1200, max_cells: 2500, max_nodes: 4500, max_text_bytes: 64000, },
    { max_rows: 256, max_bytes: 65536, max_nodes: 5000, max_text_bytes: 64000, },
    { max_nodes: 8000, max_text_bytes: 80000, max_depth: 32, max_work: 120000, },
  )
  let native = client_duckdb_native_limits(2, receive~)
  let broad = client_duckdb_broad_limits(2, receive~)
  assert_eq(broad.completion.execution.max_work, 120000)
  assert_eq(broad.completion.guards.max_work, 120000)
  assert_eq(broad.completion.guards.max_bytes, 131072)
  assert_eq(broad.completion.guards.max_nodes, 131072)
  // A cumulative measurement counter never buys a second scan buffer.
  let unchanged = {
    ..broad,
    completion: {
      ..broad.completion,
      guards: {
        ..broad.completion.guards,
        max_bytes: 2147483647,
        max_nodes: 2147483647,
      },
    },
  }
  assert_eq(broad_receiving_scratch(unchanged), broad_receiving_scratch(broad))
  assert_eq(broad.completion.execution.rows.input_values.max_work, 120000)
  assert_eq(broad.completion.execution.rows.output_values.max_work, 120000)
  assert_eq(native.output_rows, 1100)
  assert_eq(broad.completion.execution.rows.max_rows, 1200)
  assert_eq(native.physical.max_rows, 1200)
  assert_eq(broad.physical.max_rows, 1200)
  assert_eq(native.physical.max_cells, 2500)
  assert_eq(broad.physical.max_cells, 2500)
  assert_eq(native.physical.max_nodes, 4500)
  assert_eq(broad.physical.max_nodes, 4500)
  assert_eq(native.completion.max_received_rows, 1200)
  assert_eq(native.completion.max_received_bytes, 65536)
  assert_eq(broad.completion.retention.received_wire_bytes, 65536)
  assert_eq(native.completion.max_retained_wire_bytes, 65536)
  assert_eq(broad.completion.retention.retained_wire_bytes, 65536)
  assert_eq(native.transport.max_rows, 256)
  assert_eq(broad.transport.max_rows, 256)
  assert_eq(native.transport.max_bytes, 65536)
  assert_eq(broad.transport.max_bytes, 65536)
  assert_eq(native.transport.max_columns, 2)
  assert_eq(broad.transport.max_columns, 2)
  assert_eq(native.retention.max_nodes, 8000)
  assert_eq(broad.retention.max_nodes, 8000)

  // A tighter adopted cell or byte bound must not inherit the legacy minimum.
  let tighter = {
    ..receive,
    physical: { ..receive.physical, max_cells: 7, },
    received_bytes: 31,
    transport: { ..receive.transport, max_bytes: 19, },
  }
  let native = client_duckdb_native_limits(2, receive=tighter)
  let broad = client_duckdb_broad_limits(2, receive=tighter)
  assert_eq(broad.completion.guards.max_bytes, 62)
  assert_eq(broad.completion.guards.max_nodes, 62)
  assert_eq(native.physical.max_cells, 7)
  assert_eq(broad.physical.max_cells, 7)
  assert_eq(native.completion.max_received_bytes, 31)
  assert_eq(broad.completion.retention.received_wire_bytes, 31)
}

///|
test "Node Query receipts use adopted cumulative limits independently of the frame" {
  let receive = ClientQueryReceiveLimits::from_node_source(
    1100, 2200, 100000, 2, 64, 4096,
  )
  let native = client_duckdb_native_limits(2, receive~)
  let broad = client_duckdb_broad_limits(2, receive~)
  assert_eq(native.physical.max_rows, 1100)
  assert_eq(broad.physical.max_cells, 2200)
  assert_eq(native.completion.max_received_bytes, 100000)
  assert_eq(broad.completion.retention.received_wire_bytes, 100000)
  assert_eq(native.transport.max_rows, 64)
  assert_eq(broad.transport.max_bytes, 4096)
  assert_eq(native.transport.max_nodes, 131)
}
