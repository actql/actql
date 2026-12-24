///|
#export_name("clientProgramDuckDBQueryReceiveLimits")
pub fn client_program_duckdb_query_receive_limits(
  rows : Int32,
  cells : Int32,
  bytes : Int32,
  columns : Int32,
  frame_rows : Int32,
  frame_bytes : Int32,
) -> @duckdb_host.ClientQueryReceiveLimits {
  @duckdb_host.ClientQueryReceiveLimits::from_node_source(
    rows, cells, bytes, columns, frame_rows, frame_bytes,
  )
}

///|
/// Pending-source capacity is not a selected acquisition or a read grant.
#export_name("clientProgramPrepareDuckDBCaptureCapacity")
pub fn client_program_prepare_duckdb_capture_capacity(
  requirement : @planning.QueryRequirement,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
  receive : @duckdb_host.ClientQueryReceiveLimits,
) -> Result[
  @duckdb_host.ClientDuckDBCaptureCapacity,
  @duckdb_host.ClientDuckDBAcquisitionIssue,
] {
  @duckdb_host.prepare_client_duckdb_capture_capacity(
    requirement,
    database_schema,
    table,
    query_contract_body,
    evidence_contract_body,
    receive~,
  )
}

///|
pub fn client_program_duckdb_capture_capacity_values(
  capacity : @duckdb_host.ClientDuckDBCaptureCapacity,
) -> Array[Int64] {
  @duckdb_host.client_duckdb_capture_capacity_values(capacity)
}

///|
#export_name("clientProgramDuckDBCaptureCapacityAccepts")
pub fn client_program_duckdb_capture_capacity_accepts(
  capacity : @duckdb_host.ClientDuckDBCaptureCapacity,
  selected : @duckdb_host.CaptureConfiguration,
) -> Bool {
  @duckdb_host.client_duckdb_capture_capacity_accepts(capacity, selected)
}

///|
#export_name("clientProgramInstalledDuckDBCaptureCapacityAccepts")
pub fn client_program_installed_duckdb_capture_capacity_accepts(
  capacity : @client_local_host.ClientInstalledCaptureCapacity,
  selected : @duckdb_host.CaptureConfiguration,
) -> Bool {
  guard @client_local_host.installed_query_capture_capacity_parts(capacity)
    is Some((requirement, retained, execution)) else {
    return false
  }
  @duckdb_host.duckdb_capture_capacity_accepts(
    requirement, retained, execution, selected,
  )
}

///|
#export_name("clientProgramDuckDBCaptureCapacityValues")
pub fn client_program_duckdb_capture_capacity_values__js(
  js_arg_0 : @duckdb_host.ClientDuckDBCaptureCapacity,
) -> FixedArray[Int64] {
  let js_boundary_export_result = client_program_duckdb_capture_capacity_values(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
