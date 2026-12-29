///|
// Retain the checked coordinates, finite Host request budget and first-unit
// demand. The optional cardinality is never a Run budget or a request permit.
fn keyed_captured_local_installed_requirements(
  prepared : @publication_host.PreparedClientProgram,
  direct : ClientInstalledCaptureCapacity,
  keyed : @publication_host.ClientKeyedAcquisition,
  keyed_capacity : @row_source_host.RowKeyedCapacity,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  max_bytes : Int32,
  max_work : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  serialization~ : (Int32, Int32, Int64, Int64),
  original_requirement~ : @planning.QueryRequirement,
) -> (@resources.LedgerLimits, Int32, Int32, Int64)? {
  guard @publication_host.client_keyed_acquisition_matches_program(
      keyed, prepared,
    ) &&
    @publication_host.client_keyed_direct_acquisition_coordinates(keyed)
    is Some((stage, input, _)) &&
    @publication_host.client_keyed_acquisition_coordinates(keyed)
    is Some((_, keyed_task, join)) &&
    @row_source_host.keyed_row_capacity_matches(
      keyed_capacity,
      @publication_host.client_keyed_acquisition_owner(keyed),
      @publication_host.client_keyed_acquisition_facts(keyed),
    ) &&
    physical_equal(original_requirement, direct.requirement) &&
    @publication_host.client_query_requirement_matches_program(
      prepared, stage, input, original_requirement,
    ) &&
    values_body == installed_contracts.original.values_body &&
    fragment_body == installed_contracts.original.fragment_body &&
    ordered_body == installed_contracts.original.ordered_body &&
    @publication_host.client_keyed_lookup_capacity(keyed, max_bytes, max_work)
    is Some((_, _, lookup_retained, lookup_execution)) &&
    client_local_preparation_initial_limits(client_local_resource_policy())
    is Some(budget) else {
    return None
  }
  let graph = @publication_host.prepared_client_graph(prepared)
  let count = @strategy.graph_task_count(graph)
  let (task, step, prefix_retained, prefix_execution) = serialization
  guard count >= 1 &&
    keyed_task >= 0 &&
    keyed_task < count &&
    transport_bytes.length() == 2 &&
    transport_execution_bytes.length() == 2 &&
    prefix_retained >= 0L &&
    prefix_execution >= 0L &&
    @publication_host.client_keyed_acquisition_reaches_serialization(
      prepared, keyed, task, step,
    ) &&
    @publication_host.prepare_client_serialization(
      prepared,
      task,
      step,
      max_work=10000,
    )
    is Ok(_) &&
    join < step &&
    @publication_host.client_captured_content_workspace_capacity(
      max_bytes,
      inventory_count=0,
    )
    is Some((capture_retained, capture_execution)) &&
    capture_retained <= 9223372036854775807L - prefix_retained &&
    capture_execution <= 9223372036854775807L - prefix_execution else {
    return None
  }
  let (child_retained, child_execution) = @row_source_host.keyed_row_capacity_bytes(
    keyed_capacity,
  )
  let mut retained = prefix_retained + capture_retained
  let mut executing = prefix_execution + capture_execution
  let mut transfer = 0L
  let retained_parts = [direct.retained_bytes, lookup_retained, child_retained]
  let execution_parts = [
    direct.execution_bytes,
    lookup_execution,
    child_execution,
    transport_execution_bytes[0],
    transport_execution_bytes[1],
  ]
  // Start one actual processing unit. Completed per-key holdings are retained
  // under the same Run and next children admit their own bytes/attempts. No
  // whole-key maximum is charged before any Source rows have been obtained.
  for bytes in retained_parts {
    if bytes < 0L || bytes > 9223372036854775807L - retained {
      return None
    }
    retained += bytes
  }
  for bytes in execution_parts {
    if bytes < 0L || bytes > 9223372036854775807L - executing {
      return None
    }
    executing += bytes
  }
  for bytes in transport_bytes {
    if bytes < 0L || bytes > 9223372036854775807L - transfer {
      return None
    }
    transfer += bytes
  }
  Some(
    (
      {
        planning_work: 100000,
        attempts: count + 3,
        holdings: count + 2,
        transfer_bytes: transfer,
        retained_bytes: retained,
        execution_bytes: executing,
      },
      stage,
      input,
      budget.attempts.to_int64(),
    ),
  )
}
