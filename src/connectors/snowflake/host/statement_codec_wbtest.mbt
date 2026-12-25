///|
test "only the original advertised zero-row partition is an empty tail" {
  let limits : @catalog.ResponseLimits = {
    max_bytes: 4096,
    max_nodes: 256,
    max_depth: 16,
    max_columns: 1,
    max_name_units: 128,
    max_handle_units: 128,
    max_partitions: 2,
    max_rows: 1,
    max_total_rows: 2L,
  }
  let first = @utf8.encode(
    (
      #|{"statementHandle":"original","sqlState":"00000","resultSetMetaData":{"format":"jsonv2","numRows":1,"rowType":[{"name":"COUNT","type":"FIXED","precision":38,"scale":0,"nullable":false}],"partitionInfo":[{"rowCount":1},{"rowCount":0}]},"data":[["9"]]}
    ),
  )
  let contract = @contract.decimal_contract(38, 0, nullable=false).unwrap()
  let columns = [("COUNT", contract)]
  let (metadata, rows) = @read.project_statement_first_result(
    first,
    limits,
    columns,
    10,
    Some("original"),
  ).unwrap()
  let projected = statement_page(metadata, 0, ["COUNT"], rows)
  assert_eq(projected.handle, "original")
  assert_true(projected.progress is PageAccepted(Some("1")))
  assert_true(
    projected.response.projection is TypedRows({ position: EmptyTail("1"), .. }),
  )
  assert_eq(projected.response.observed_rows, 1)
  assert_eq(@catalog.result_set_row_count(metadata), 0)
  let empty = @read.project_statement_partition(
    b"{\"data\":[]}", metadata, 1, limits,
  ).unwrap()
  let terminal = statement_page(metadata, 1, ["COUNT"], empty)
  assert_true(terminal.progress is PageAccepted(None))
  assert_true(terminal.response.projection is TypedRows({ position: Done, .. }))
  assert_true(
    @read.project_statement_partition(
      b"{\"data\":[[\"0\"]]}", metadata, 1, limits,
    )
    is Err(_),
  )
  assert_true(statement_phase(ReadQueryPage("01")) is Err(InvalidResponse))
}
