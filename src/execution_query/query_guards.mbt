///|
/// Physical measurement limits, separate from the acquisition's logical guards
/// and the evaluator's existing logical work/live-root budgets.
pub(all) struct QueryGuardMeasureLimits {
  max_work : Int32
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
/// Scan and result are measured by one cumulative counter. Each canonical
/// node occupies at least one byte. Neither allowance is a live allocation.
pub fn query_residual_wire_bound(received : Int32) -> Int32 {
  if received < 0 {
    return -1
  }
  Int64::min(2L * received.to_int64(), 2147483647L).to_int()
}

///|
/// The receipt bounds fixed-input residual execution and guard measurement.
/// The scan and output share the guard budget independently of execution.
pub fn query_residual_limits(
  values : @execution.ValueLimits,
  rows~ : Int32,
  frames~ : Int32,
  received_bytes~ : Int32,
  guard_depth~ : Int32,
) -> (@execution.SequenceExecutionLimits, QueryGuardMeasureLimits) {
  let measured = query_residual_wire_bound(received_bytes)
  (
    {
      rows: {
        max_rows: rows,
        metadata_entries: 10000,
        retained_entries: 10000,
        operation_entries: 10000,
        input_values: values,
        output_values: values,
      },
      max_work: values.max_work,
      max_frames: frames,
    },
    {
      max_work: values.max_work,
      max_bytes: measured,
      max_nodes: measured,
      max_depth: guard_depth,
    },
  )
}

///|
pub(all) enum QueryGuardPhase {
  Scan
  Output
}

///|
pub(all) enum QueryGuardIssue {
  InvalidLimits
  ForeignReceipt
  MeasurementWork
  Measurement(QueryGuardPhase, Int32, Int32, @encode.EncodeFailure)
  ValueBytes(QueryGuardPhase, Int32, Int32)
  InvalidLayout
  Execution(QuerySequenceIssue)
  OutputRows
  MissingOutput
}

///|
fn query_guard_phase(
  phase : @execution.FixedInputGuardPhase,
) -> QueryGuardPhase {
  match phase {
    InputValues => Scan
    Output => Output
  }
}

///|
/// Query ownership and port selection wrap the acquisition-independent engine.
pub fn execute_query_receipt_guarded(
  prepared : QuerySequence,
  receipt : QueryReceipt,
  execution : @execution.SequenceExecutionLimits,
  max_output_rows~ : Int32,
  max_value_bytes~ : Int32,
  physical : QueryGuardMeasureLimits,
) -> Result[
  (@execution.CompletedSequence, (Int32, Int32, Int32)),
  QueryGuardIssue,
] {
  if max_output_rows < 0 ||
    max_value_bytes < 0 ||
    physical.max_work < 0 ||
    physical.max_bytes < 0 ||
    physical.max_nodes < 0 ||
    physical.max_depth < 0 {
    return Err(InvalidLimits)
  }
  if !physical_equal(prepared, receipt.owner) {
    return Err(ForeignReceipt)
  }
  // The guarded legacy driver also executes the whole checked owner. An
  // admitted acquisition prefix must use bounded execution, not this driver.
  if !query_has_complete_synchronous_shape(prepared) {
    return Err(Execution(UnsupportedExecutionShape))
  }
  match
    @execution.execute_fixed_input_guarded(
      prepared.generated,
      receipt.rows,
      @acquisition.query_acquisition_capture(prepared.query),
      execution,
      max_output_rows~,
      max_value_bytes~,
      record_values=true,
      {
        max_work: physical.max_work,
        max_bytes: physical.max_bytes,
        max_nodes: physical.max_nodes,
        max_depth: physical.max_depth,
      },
    ) {
    Ok(value) => Ok(value)
    Err(issue) =>
      Err(
        match issue {
          InvalidLimits => InvalidLimits
          ForeignInput => ForeignReceipt
          MeasurementWork => MeasurementWork
          Measurement(phase, row, column, issue) =>
            Measurement(query_guard_phase(phase), row, column, issue)
          ValueBytes(phase, row, column) =>
            ValueBytes(query_guard_phase(phase), row, column)
          InvalidLayout => InvalidLayout
          Execution(issue) => Execution(QuerySequenceIssue::Execution(issue))
          OutputRows => OutputRows
          // Acquisition does not apply the fixed-Compute input-row ceiling.
          // This variant cannot be emitted by execute_fixed_input_guarded.
          InputRows | InputRepresentationRequired(_) => InvalidLayout
          MissingOutput => MissingOutput
        },
      )
  }
}
