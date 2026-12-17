///|
fn client_duckdb_order_shape(
  prepared : @publication_host.PreparedClientProgram,
) -> Bool {
  @client_local_host.installed_duckdb_order_shape(prepared)
}

///|
#export_name("clientProgramDuckDBStaticSourceOrder")
pub fn client_program_duckdb_static_source_order(
  capacity : @client_local_host.ClientInstalledWholeSourceCapacity,
  database_schema : String,
  table : String,
  sql_bytes : Int32,
  work : Int32,
) -> @publication_host.ClientStaticSourcePushdown? {
  @client_local_host.installed_duckdb_static_source_order(
    capacity, database_schema, table, sql_bytes, work,
  )
}

///|
#export_name("clientProgramPrepareDuckDBOrderedRead")
pub fn client_program_prepare_duckdb_ordered_read(
  prepared : @publication_host.PreparedClientProgram,
  run : @client_row_source_host.RowRun,
  capacity : @client_local_host.ClientInstalledWholeSourceCapacity,
  database_schema : String,
  table : String,
  sql_bytes : Int32,
  whole_rows : Int32,
  whole_cells : Int64,
  used_bytes : Int64,
  max_rows : Int32,
  max_cells : Int64,
  max_bytes : Int64,
  header_bytes : Int64,
  widest_row_bytes : Int64,
) -> Result[
  @client_local_host.ClientDuckDBOrderedRead?,
  @client_row_source_host.RowHostIssue,
] {
  @client_local_host.prepare_installed_duckdb_ordered_read(
    prepared, run, capacity, database_schema, table, sql_bytes, whole_rows, whole_cells,
    used_bytes, max_rows, max_cells, max_bytes, header_bytes, widest_row_bytes,
  )
}

///|
#export_name("clientProgramDuckDBOrderedStatement")
pub fn client_program_duckdb_ordered_statement(
  read : @client_local_host.ClientDuckDBOrderedRead,
) -> String {
  @client_local_host.installed_duckdb_ordered_statement(read)
}

///|
#export_name("clientProgramAcceptDuckDBOrderedPage")
pub fn client_program_accept_duckdb_ordered_page(
  read : @client_local_host.ClientDuckDBOrderedRead,
  charge : @client_row_source_host.RowPageCharge,
  fields_wire : String,
  columns_wire : String,
  rows : Int32,
) -> Result[Unit, @client_row_source_host.RowHostIssue] {
  @client_local_host.accept_installed_duckdb_ordered_page(
    read, charge, fields_wire, columns_wire, rows,
  )
}

///|
#export_name("clientProgramFinishDuckDBOrderedRead")
pub fn client_program_finish_duckdb_ordered_read(
  read : @client_local_host.ClientDuckDBOrderedRead,
  captured : @client_row_source_host.RowSourceCapture,
) -> Result[Unit, @client_row_source_host.RowHostIssue] {
  @client_local_host.finish_installed_duckdb_ordered_read(read, captured)
}

///|
#export_name("clientProgramDrainDuckDBOrderedRead")
pub fn client_program_drain_duckdb_ordered_read(
  read : @client_local_host.ClientDuckDBOrderedRead,
  yield_turn : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Result[Unit, @client_row_source_host.RowHostIssue]] {
  @js_async.Promise::from_async(() => {
    @client_local_host.drain_installed_duckdb_ordered_read(read, async fn() noraise {
      try yield_turn().wait() catch {
        _ => false
      } noraise {
        _ => true
      }
    })
  })
}
