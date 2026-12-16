///|
/// Explicit Host-selected physical limits, never replacements for the owned
/// acquisition guards. Configuration carries no transport verifier or callback.
pub(all) struct NativeHostLimits {
  physical : @duckdb.PhysicalResultLimits
  metadata_work : Int32
  measurement : @execution.FixedInputGuardMeasureLimits
  completion : @duckdb_query.DuckDBNativeCompletionLimits
  retention : @execution.ValueLimits
  output_rows : Int32
  output_entries : Int32
  output_name_bytes : Int32
  transport : @duckdb.TransportColumnLimits
}

///|
struct NativeHostConfiguration {
  contract : @planning.QueryEvidenceContracts
  requirement : @planning.QueryRequirement
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement]
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBNativePreparation,
  ]
  limits : NativeHostLimits
  funded_receipt : Bool
}

///|
/// Called by trusted application preparation using already owned checked data.
/// Startup performs candidate/authority admission before any source operation.
pub fn configure_native_host(
  contract : @planning.QueryEvidenceContracts,
  requirement : @planning.QueryRequirement,
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement],
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBNativePreparation,
  ],
  limits : NativeHostLimits,
  funded_receipt~ : Bool = false,
) -> NativeHostConfiguration {
  { contract, requirement, choice, candidate, limits, funded_receipt, }
}

///|
pub fn configured_native_host_limits(
  value : NativeHostConfiguration,
) -> NativeHostLimits {
  if !value.funded_receipt {
    return value.limits
  }
  // The receipt uses machine-sized counters. In this mode the original
  // reservation funds every admitted frame. The transport still has its
  // configured per-frame allowance.
  let limits = value.limits
  let maximum = 2147483647
  let max_rows = @planning.query_requirement_guards(value.requirement).max_rows
  let completion = limits.completion
  {
    ..limits,
    physical: {
      max_rows,
      max_cells: maximum,
      max_nodes: maximum,
      max_text_bytes: maximum,
    },
    measurement: {
      ..limits.measurement,
      max_work: maximum,
      max_bytes: maximum,
      max_nodes: maximum,
    },
    completion: {
      ..completion,
      receipts: {
        ..completion.receipts,
        max_bytes: maximum,
        max_nodes: maximum,
      },
      max_received_rows: max_rows,
      max_received_bytes: maximum,
      max_retained_wire_bytes: maximum,
    },
    retention: {
      ..limits.retention,
      max_nodes: maximum,
      max_text_bytes: maximum,
      max_work: maximum,
    },
    output_rows: max_rows,
  }
}

///|
pub fn configured_native_host_funded_receipt(
  value : NativeHostConfiguration,
) -> Bool {
  value.funded_receipt
}

///|
/// Read the actual admitted acquisition choice; this grants no new authority
/// and does not change the configured candidate or execution limits.
pub fn configured_native_host_choice(
  value : NativeHostConfiguration,
) -> @planning.AcquisitionChoice[@planning.QueryRequirement] {
  value.choice
}

///|
/// The checked logical Source selected by this configuration. Physical
/// location is independently supplied by the trusted Site binding.
pub fn configured_native_host_source(
  value : NativeHostConfiguration,
) -> (String, String) {
  @planning.query_requirement_source(value.requirement)
}

///|
pub fn start_configured_native_host(
  value : NativeHostConfiguration,
  nonce : String,
  verify : (@duckdb_query.DuckDBNativeAttempt) -> Bool,
  funded_receipt~ : Bool = false,
) -> Result[NativeHostRun, NativeHostIssue] {
  if value.funded_receipt != funded_receipt {
    return Err(InvalidState)
  }
  let limits = configured_native_host_limits(value)
  start_native_host(
    value.contract,
    value.requirement,
    value.choice,
    value.candidate,
    nonce,
    128,
    limits.physical,
    limits.metadata_work,
    limits.measurement,
    verify,
  )
}
