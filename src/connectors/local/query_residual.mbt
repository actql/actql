///|
pub(all) enum QueryResidualPreparationIssue {
  Guard(@execution.FixedInputGuardIssue)
  Input(@execution.ProducerReadIssue)
  Local(@connector.FixedComputeIssue)
}

///|
/// Prepare the existing guarded child from the caller's bound receipt.
/// The acquisition owner retains admission, liveness, and cleanup.
pub fn prepare_query_residual_execution(
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  live : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_output_rows : Int32,
  max_value_bytes : Int32,
  max_name_bytes~ : Int32,
) -> Result[GuardedRelationExecution, QueryResidualPreparationIssue] {
  let (sequence, measured) = match
    @execution.prepare_fixed_input_guard_roots(
      @query.query_generated_sequence(query),
      max_value_bytes,
      true,
      measurement,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Guard(issue))
  }
  let read = match
    @execution.prepare_supplied_relation_read(
      @query.query_sequence_owner(query),
      @query.query_receipt_input_index(query),
      @query.query_receipt_rows(receipt),
      live,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Input(issue))
  }
  prepare_guarded_supplied_relation(
    sequence,
    read,
    execution,
    measured,
    max_output_rows,
    max_value_bytes,
    max_name_bytes~,
  ).map_err(issue => Local(issue))
}

///|
pub(all) enum ClientQueryResidualIssue {
  InvalidLimits
  ForeignReceipt
  InputUnavailable
  UnsupportedProgram
  Local(@connector.FixedComputeIssue)
  Input(@execution.ProducerReadIssue)
  Guard(@execution.FixedInputGuardIssue)
}

///|
struct ClientQueryResidual {
  query : @query.QuerySequence
  receipt : @query.QueryReceipt
  owner : GuardedRelationExecution
  max_rows : Int32
  max_value_bytes : Int32
  execution_limits : @execution.SequenceExecutionLimits
  measurement_limits : @execution.FixedInputGuardMeasureLimits
}

///|
pub fn client_query_residual_execution(
  residual : ClientQueryResidual,
) -> ManagedProviderExecution {
  guarded_relation_execution(residual.owner)
}

///|
/// Return only the guarded completion for this exact query and receipt.
/// Acquisition still owns transport, issuer and capture admission checks.
pub fn client_query_residual_output(
  residual : ClientQueryResidual,
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  max_rows : Int32,
  max_value_bytes : Int32,
) -> @execution.CompletedOutput? {
  guard physical_equal(residual.query, query) &&
    physical_equal(residual.receipt, receipt) &&
    residual.max_rows == max_rows &&
    residual.max_value_bytes == max_value_bytes else {
    return None
  }
  guarded_relation_completed_output(residual.owner)
}

///|
pub fn start_client_query_residual(
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  live : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_output_rows : Int32,
  max_value_bytes : Int32,
  max_name_bytes~ : Int32,
) -> Result[ManagedProviderExecution, ClientQueryResidualIssue] {
  prepare_client_query_residual(
    query,
    receipt,
    live,
    execution,
    measurement,
    max_output_rows,
    max_value_bytes,
    max_name_bytes~,
  ).map(client_query_residual_execution)
}

///|
/// Execute only the already admitted acquisition prefix. The acquisition owner
/// retains source authority and all receipt/capture guards. This returns a
/// normal Local child, not a captured observation or publication authority.
/// Keep `live` tied to that acquisition until the child confirms its stop.
pub fn prepare_client_query_residual(
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  live : () -> Bool,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_output_rows : Int32,
  max_value_bytes : Int32,
  max_name_bytes~ : Int32,
) -> Result[ClientQueryResidual, ClientQueryResidualIssue] {
  if max_output_rows < 0 ||
    max_value_bytes < 0 ||
    max_name_bytes < 0 ||
    execution.max_work < 0 {
    return Err(InvalidLimits)
  }
  if !@query.query_receipt_matches(receipt, query) {
    return Err(ForeignReceipt)
  }
  if !live() {
    return Err(InputUnavailable)
  }
  let owner = match
    prepare_query_residual_execution(
      query,
      receipt,
      live,
      execution,
      measurement,
      max_output_rows,
      max_value_bytes,
      max_name_bytes~,
    ) {
    Ok(value) => value
    Err(Guard(issue)) => return Err(Guard(issue))
    Err(Input(issue)) => return Err(Input(issue))
    Err(Local(issue)) => return Err(Local(issue))
  }
  Ok({
    query,
    receipt,
    owner,
    max_rows: max_output_rows,
    max_value_bytes,
    execution_limits: execution,
    measurement_limits: measurement,
  })
}

///|
pub fn client_query_residual_receipt(
  residual : ClientQueryResidual,
) -> @query.QueryReceipt {
  residual.receipt
}

///|
pub fn client_query_residual_matches_limits(
  residual : ClientQueryResidual,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> Bool {
  let original = residual.measurement_limits
  physical_equal(residual.execution_limits, execution) &&
  original.max_work == measurement.max_work &&
  original.max_bytes == measurement.max_bytes &&
  original.max_nodes == measurement.max_nodes &&
  original.max_depth == measurement.max_depth
}
