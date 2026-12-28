///|
priv enum OrderedOrigin {
  WholeRead(@execution.SuppliedRelationRead)
  ValidatedQuery(@acquisition.SourceAcquisition, OrderedTarget, Int64)
}

///|
/// A terminal ordered query has no original row buffer. Its installed verifier
/// owns the full count and value/key checks and the Take in one transaction.
pub fn capture_trusted_ordered_query(
  source : @acquisition.SourceAcquisition,
  program : @context.ProgramSourceIdentity,
  generated : @execution.CompletionPreparation,
  take_step : Int32,
  max_work : Int32,
  rows : @execution.AdmittedOutputRows,
  validated_rows : Int64,
  wire_limits : @execution.RowWireLimits,
  decision : CapturedSourcePushdown,
  live : () -> Bool,
) -> Result[
  (CapturedInputSource, @execution.RowWireIdentity),
  CapturedSourceIssue,
] {
  let sequence = @execution.completion_preparation_sequence(generated)
  guard live() &&
    @lower.sequence_step(sequence, take_step) is Some(@lower.RowStep(take)) &&
    ordered_target(source, program, sequence, take, max_work, true) is Ok(port) &&
    ordered_query_decision_matches(port, decision) &&
    ordered_source_count_matches(
      validated_rows,
      validated_rows,
      port.count,
      port.offset,
      @execution.admitted_output_row_count(rows).to_int64(),
    ) else {
    return Err(Unavailable)
  }
  let output = match
    @execution.prepare_trusted_output_port(
      generated,
      port.target,
      wire_limits.max_columns,
      wire_limits.max_bytes,
      fn(proof : @execution.AdmittedOutputRows) {
        if physical_equal(proof, rows) && live() {
          Some(rows)
        } else {
          None
        }
      },
    ).bind(output => @execution.complete_trusted_output(output, rows)) {
    Ok(output) => output
    Err(issue) => return Err(Completion(issue))
  }
  guard @execution.completed_output_matches_port(
      output,
      port.owner,
      port.target,
    ) &&
    @execution.identify_completed_rows(output, wire_limits) is Ok(identity) &&
    live() else {
    return Err(Unavailable)
  }
  Ok(
    (
      {
        program,
        owner: OrderedSourceCapture(
          port.owner,
          ValidatedQuery(source, port, validated_rows),
          Some(decision),
        ),
        output,
        live,
        wire_bytes: @execution.row_wire_usage(identity).0,
        ordered_result: None,
      },
      identity,
    ),
  )
}

///|
fn ordered_query_decision_matches(
  port : OrderedTarget,
  decision : CapturedSourcePushdown,
) -> Bool {
  decision.steps
  is [
    { step: sort, operation: OrderBy, decision: Exact, },
    { step: take, operation: Limit, decision: Exact, },
  ] &&
  sort == port.sort_step &&
  take == port.take_step
}

///|
/// Only for dispatching the selected task and projecting its observation.
/// This does not supply an input read, including during recovery.
pub fn captured_source_matches_selected_acquisition(
  source : CapturedInputSource,
  acquisition : @acquisition.SourceAcquisition,
) -> Bool {
  if source.owner is OrderedSourceCapture(_, ValidatedQuery(original, _, _), _) {
    physical_equal(original, acquisition) && (source.live)()
  } else {
    captured_source_matches_input_acquisition(source, acquisition)
  }
}

///|
pub fn captured_ordered_query_input(source : CapturedInputSource) -> Int32? {
  guard source.owner
    is OrderedSourceCapture(_, ValidatedQuery(_, checked, _), _) &&
    (source.live)() else {
    return None
  }
  Some(checked.input)
}

///|
pub fn bind_captured_ordered_query_task(
  source : CapturedInputSource,
  input : Int32,
) -> @execution.CompletedOutput? {
  guard captured_ordered_query_input(source) == Some(input) else { return None }
  Some(@execution.restrict_completed_output(source.output, source.live))
}

///|
/// Wire equality cannot associate a second reader or output with this receipt.
pub fn ordered_query_receipt_matches(
  source : CapturedInputSource,
  identity : @execution.RowWireIdentity,
  validated_rows : Int64,
  count : Int64,
  offset : Int64,
  live : () -> Bool,
) -> Bool {
  source.owner is OrderedSourceCapture(_, ValidatedQuery(_, target, full), _) &&
  full == validated_rows &&
  target.count == count &&
  target.offset == offset &&
  physical_equal(live, source.live) &&
  live() &&
  @execution.row_wire_matches_output(identity, source.output)
}
