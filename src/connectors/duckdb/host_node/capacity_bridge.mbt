///|
#export_name("duckdbNodeCapacityQuote")
pub fn duckdb_node_capacity_quote(
  database_bytes : Int64,
  transfer_bytes : Int64,
  cells : Int64,
  columns : Int64,
  parameters : Int64,
  sql_bytes : Int64,
  chunk_rows : Int64,
  chunk_bytes : Int64,
  singleton_bytes : Int64,
  container_bytes : Int64,
) -> FixedArray[Int64] {
  @acquisition_host.duckdb_node_capacity_quote(
    database_bytes, transfer_bytes, cells, columns, parameters, sql_bytes, chunk_rows,
    chunk_bytes, singleton_bytes, container_bytes,
  )
}
