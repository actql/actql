///|
test "native scan matches the checked query and validates its result schema" {
  let (_, owner) = query_sequence_fixture(
    catalog=Some(query_amount_nullable_catalog()),
  )
  let query = @duckdb.compile_native_filter_select(
    owner,
    "odd\"schema",
    "source",
    native_compile_limits(),
  ).unwrap()
  let sql = @duckdb.native_query_sql(query)
  let scan = @duckdb.prepare_native_scan(query, 1, sql.length()).unwrap()
  assert_true(physical_equal(@duckdb.native_scan_query(scan), query))
  assert_eq(
    sql, "SELECT \"id\" AS \"id\" FROM \"odd\"\"schema\".\"source\" WHERE CAST(\"id\" AS DOUBLE) > ?",
  )
  assert_true(@duckdb.prepare_native_scan(query, 0, 1000) is Err(Limit))
  assert_true(
    @duckdb.prepare_native_scan(query, 1, sql.length() - 1) is Err(Limit),
  )
  let limits : @duckdb.PhysicalResultLimits = {
    max_rows: 10,
    max_cells: 100,
    max_nodes: 100,
    max_text_bytes: 1000,
  }
  let output = @duckdb.prepare_scan_output_receiver(
    scan,
    [("id", @duckdb.Float64)],
    limits,
    1000,
  ).unwrap()
  assert_eq(@schema.field_count(@duckdb.physical_result_schema(output)), 1)
  assert_true(
    @duckdb.prepare_scan_output_receiver(
      scan,
      [("id", @duckdb.Float64), ("amount", @duckdb.Float64)],
      limits,
      1000,
    )
    is Err(SchemaMismatch),
  )
}
