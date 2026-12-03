///|
/// Pending-source capacity is not a selected acquisition or a read grant.
#export_name("clientProgramPrepareDuckDBCaptureCapacity")
pub fn client_program_prepare_duckdb_capture_capacity(
  requirement : @planning.QueryRequirement,
  database_schema : String,
  table : String,
  query_contract_body : String,
  evidence_contract_body : String,
  two_receipt_contract_body : String,
) -> Result[
  @client_local_host.ClientDuckDBCaptureCapacity,
  @client_local_host.ClientDuckDBAcquisitionIssue,
] {
  @client_local_host.prepare_client_duckdb_capture_capacity(
    requirement, database_schema, table, query_contract_body, evidence_contract_body,
    two_receipt_contract_body,
  )
}

///|
pub fn client_program_duckdb_capture_capacity_values(
  capacity : @client_local_host.ClientDuckDBCaptureCapacity,
) -> Array[Int64] {
  @client_local_host.client_duckdb_capture_capacity_values(capacity)
}

///|
#export_name("clientProgramDuckDBCaptureCapacityAccepts")
pub fn client_program_duckdb_capture_capacity_accepts(
  capacity : @client_local_host.ClientDuckDBCaptureCapacity,
  selected : @duckdb_host.CaptureConfiguration,
) -> Bool {
  @client_local_host.client_duckdb_capture_capacity_accepts(capacity, selected)
}

///|
pub fn client_program_prepare_multi_captured_effect_capacity_ledger(
  prepared : @publication_host.PreparedClientEffectComputation,
  capacities : Array[@client_local_host.ClientDuckDBCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> @resources.Ledger? {
  @client_local_host.prepare_multi_captured_effect_capacity_ledger(
    prepared, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
    values_body, fragment_body, ordered_body,
  )
}

///|
pub fn client_program_prepare_multi_captured_local_capacity_ledger(
  prepared : @publication_host.PreparedClientProgram,
  capacities : Array[@client_local_host.ClientDuckDBCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  installed_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
) -> @resources.Ledger? {
  @client_local_host.prepare_multi_captured_local_capacity_ledger(
    prepared, capacities, transport_bytes, transport_execution_bytes, installed_contracts,
    values_body, fragment_body, ordered_body,
  )
}

///|
#export_name("clientProgramInstalledDuckDBCaptureCapacityAccepts")
pub fn client_program_installed_duckdb_capture_capacity_accepts(
  capacity : @client_local_host.ClientInstalledCaptureCapacity,
  selected : @duckdb_host.CaptureConfiguration,
) -> Bool {
  @client_local_host.installed_duckdb_capture_capacity_accepts(
    capacity, selected,
  )
}

///|
#export_name("clientProgramDuckDBCaptureCapacityValues")
pub fn client_program_duckdb_capture_capacity_values__js(
  js_arg_0 : @client_local_host.ClientDuckDBCaptureCapacity,
) -> FixedArray[Int64] {
  let js_boundary_export_result = client_program_duckdb_capture_capacity_values(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramPrepareMultiCapturedEffectCapacityLedger")
pub fn client_program_prepare_multi_captured_effect_capacity_ledger__js(
  js_arg_0 : @publication_host.PreparedClientEffectComputation,
  js_arg_1 : FixedArray[@client_local_host.ClientDuckDBCaptureCapacity],
  js_arg_2 : FixedArray[Int64],
  js_arg_3 : FixedArray[Int64],
  js_arg_4 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_5 : String,
  js_arg_6 : String?,
  js_arg_7 : String?,
) -> @resources.Ledger? {
  let js_boundary_export_result = client_program_prepare_multi_captured_effect_capacity_ledger(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareMultiCapturedLocalCapacityLedger")
pub fn client_program_prepare_multi_captured_local_capacity_ledger__js(
  js_arg_0 : @publication_host.PreparedClientProgram,
  js_arg_1 : FixedArray[@client_local_host.ClientDuckDBCaptureCapacity],
  js_arg_2 : FixedArray[Int64],
  js_arg_3 : FixedArray[Int64],
  js_arg_4 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_5 : String,
  js_arg_6 : String?,
  js_arg_7 : String?,
) -> @resources.Ledger? {
  let js_boundary_export_result = client_program_prepare_multi_captured_local_capacity_ledger(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}
