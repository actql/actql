///|
test "SQL API pages lend values against the checked columns and original handle" {
  let limits : @response.ResponseLimits = {
    max_bytes: 4096,
    max_nodes: 256,
    max_depth: 16,
    max_columns: 8,
    max_name_units: 128,
    max_handle_units: 128,
    max_partitions: 2,
    max_rows: 1,
    max_total_rows: 2L,
  }
  let first = @utf8.encode(
    (
      #|{"statementHandle":"original","sqlState":"00000","resultSetMetaData":{"format":"jsonv2","numRows":2,"rowType":[{"name":"COUNT","type":"FIXED","precision":38,"scale":0,"nullable":false}],"partitionInfo":[{"rowCount":1},{"rowCount":1}]},"data":[["99999999999999999999999999999999999999"]]}
    ),
  )
  let contract = @contract.decimal_contract(38, 0, nullable=false).unwrap()
  let columns = [("COUNT", contract)]
  let running = b"{\"code\":\"333334\",\"statementHandle\":\"original\"}"
  assert_true(
    project_statement_reply(SubmitQuery, 202, running, limits, None)
    is Ok(Running("original")),
  )
  assert_true(
    project_statement_reply(PollQuery, 202, running, limits, Some("foreign"))
    is Err(ForeignHandle),
  )
  assert_true(
    project_statement_reply(
      ReadQueryPage(1),
      202,
      running,
      limits,
      Some("original"),
    )
    is Err(InvalidResponse),
  )
  assert_true(
    project_statement_first_result(first, limits, columns, 10, Some("foreign"))
    is Err(WrongStatement),
  )
  assert_true(
    project_statement_first_result(
      first,
      limits,
      [("FOREIGN", contract)],
      10,
      None,
    )
    is Err(SchemaMismatch("FOREIGN")),
  )
  let (original, rows) = project_statement_first_result(
    first,
    limits,
    columns,
    10,
    Some("original"),
  ).unwrap()
  assert_eq(rows.length(), 1)
  assert_eq(
    @admitted.canonical_scalar_text(rows[0][0], 64),
    Some("99999999999999999999999999999999999999"),
  )
  let next = @utf8.encode(
    (
      #|{"data":[["0"]]}
    ),
  )
  assert_true(
    project_statement_partition(next, original, 0, limits)
    is Err(Response(@response.InvalidPartition)),
  )
  let rows = project_statement_partition(next, original, 1, limits).unwrap()
  assert_eq(rows.length(), 1)
  assert_eq(@admitted.canonical_scalar_text(rows[0][0], 64), Some("0"))
}
