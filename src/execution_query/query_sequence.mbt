///|
/// Local residual support for the shared, already derived acquisition boundary.
/// This is neither an acquisition admission nor a completed observation. Source
/// authority, actual receipt evidence and capture still belong to its caller.
struct QuerySequence {
  query : @acquisition.QueryAcquisition
  generated : @execution.GeneratedSequence
}

///|
/// Exact owned execution preparation; no mutable contexts or storage escape.
pub fn query_generated_sequence(
  prepared : QuerySequence,
) -> @execution.GeneratedSequence {
  prepared.generated
}

///|
/// Full selected-scan admission, bound to exactly one prepared query. This is
/// retained input material, not source authority or acquisition completion.
struct QueryReceipt {
  owner : QuerySequence
  rows : @execution.CapturedRows
}

///|
pub(all) enum QuerySequenceIssue {
  InvalidLimits
  Limit
  ForeignPipeline
  ForeignParameters
  ForeignReceipt
  UnsupportedExecutionShape
  CaptureNotRetained
  ReceiptAdmission(@execution.CaptureIssue)
  Execution(@execution.SequenceRunIssue)
}

///|
/// The sole driver executes every operation. Do not feed it a larger pipeline
/// and accidentally run downstream consumers before the acquisition capture.
/// A larger checked pipeline is accepted only through an owned two-step
/// execution prefix. It keeps the original pipeline and binding identities.
pub fn prepare_query_sequence(
  query : @acquisition.QueryAcquisition,
  generated : @execution.GeneratedSequence,
  max_work : Int32,
) -> Result[QuerySequence, QuerySequenceIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  let mut remaining = max_work
  if remaining < 1 {
    return Err(Limit)
  }
  remaining -= 1
  match @acquisition.query_acquisition_query_time(query) {
    Some(original) => {
      guard @execution.generated_sequence_query_time(generated) is Some(bound) &&
        physical_equal(original, bound) else {
        return Err(UnsupportedExecutionShape)
      }
    }
    None if @acquisition.query_acquisition_query_time_required(query) =>
      return Err(UnsupportedExecutionShape)
    None => ()
  }
  let owner = @execution.generated_sequence_owner(generated)
  let prepared = @lower.bound_preparation(owner)
  let pipeline = @lower.pipeline(prepared)
  if !physical_equal(pipeline, @acquisition.query_acquisition_pipeline(query)) {
    return Err(ForeignPipeline)
  }
  let parameters = @acquisition.request_parameter_values(
    @acquisition.pipeline_requests_parameters(
      @acquisition.query_acquisition_owner(query),
    ),
  )
  match @lower.parameter_bindings(owner) {
    Some(bound) =>
      if !physical_equal(bound, parameters) {
        return Err(ForeignParameters)
      }
    None =>
      if @parameter.bound_value_count(parameters) != 0 {
        return Err(ForeignParameters)
      }
  }
  if @lower.sequence_count(@execution.generated_prepared_sequence(generated)) !=
    2 ||
    @execution.generated_sequence_step_count(generated) != 2 ||
    @execution.generated_sequence_step_index_at(generated, 0) != Some(0) ||
    @execution.generated_sequence_step_index_at(generated, 1) != Some(1) ||
    @acquisition.query_acquisition_filter_index(query) != 0 ||
    @acquisition.query_acquisition_capture(query) != @pipeline.Step(1) {
    return Err(UnsupportedExecutionShape)
  }
  guard @acquisition.query_acquisition_input(query) is @pipeline.Input(input) &&
    input >= 0 &&
    input < @pipeline.input_count(pipeline) else {
    return Err(UnsupportedExecutionShape)
  }
  guard @lower.node_at(prepared, 1) is Some(node) else {
    return Err(UnsupportedExecutionShape)
  }
  // Only the capture output may be retained by this narrow residual adapter.
  // In particular, do not expose the unfiltered receipt or a pre-capture result.
  if @execution.generated_retained_count(generated) != 1 {
    return Err(CaptureNotRetained)
  }
  let expected = @lower.node_id(node)
  let retained = @execution.generated_retained_at(generated, 0).unwrap()
  for text in [expected, retained] {
    match @scalar.admit_utf8_length(text, remaining) {
      Ok(bytes) => remaining -= bytes
      Err(_) => return Err(Limit)
    }
  }
  if expected != retained {
    return Err(CaptureNotRetained)
  }
  Ok({ query, generated, })
}

///|
/// Broad receipt only: admit the entire selected scan under the original input
/// schema before evaluating the checked filter. This cannot stand in for native
/// full-scan validation evidence when the Host only receives selected rows.
/// Successful local computation does not discharge acquisition obligations.
pub fn evaluate_query_receipt(
  prepared : QuerySequence,
  rows : Array[@decode.Cursor],
  max_received_rows : Int32,
  admission : @execution.ValueLimits,
  execution : @execution.SequenceExecutionLimits,
) -> Result[@execution.CompletedSequence, QuerySequenceIssue] {
  if !query_has_complete_synchronous_shape(prepared) {
    return Err(UnsupportedExecutionShape)
  }
  let receipt = match
    admit_query_receipt(prepared, rows, max_received_rows, admission) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  execute_query_receipt(prepared, receipt, execution)
}

///|
/// Admit once and retain the immutable full scan, including rows and columns
/// that a native realization will not transmit. No filter runs on this path.
pub fn admit_query_receipt(
  prepared : QuerySequence,
  rows : Array[@decode.Cursor],
  max_received_rows : Int32,
  admission : @execution.ValueLimits,
) -> Result[QueryReceipt, QuerySequenceIssue] {
  let captured = match
    @execution.capture_input(
      @execution.generated_sequence_owner(prepared.generated),
      query_receipt_input_index(prepared),
      rows,
      max_rows=max_received_rows,
      admission,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ReceiptAdmission(issue))
  }
  bind_query_receipt(prepared, captured)
}

///|
/// Bind immutable supplied material without copying or repeating value admission.
/// This preserves exact preparation/input ownership and grants no source authority.
pub fn bind_query_receipt(
  prepared : QuerySequence,
  captured : @execution.CapturedRows,
) -> Result[QueryReceipt, QuerySequenceIssue] {
  if !physical_equal(
      query_sequence_owner(prepared),
      @execution.captured_owner(captured),
    ) ||
    @execution.captured_origin(captured) !=
    @execution.SuppliedInput(query_receipt_input_index(prepared)) {
    return Err(ForeignReceipt)
  }
  Ok({ owner: prepared, rows: captured, })
}

///|
/// Reuse admitted material with a fresh execution budget. The driver still
/// performs its normal input accounting and checks; admission is not a credit.
pub fn execute_query_receipt(
  prepared : QuerySequence,
  receipt : QueryReceipt,
  execution : @execution.SequenceExecutionLimits,
) -> Result[@execution.CompletedSequence, QuerySequenceIssue] {
  if !physical_equal(prepared, receipt.owner) {
    return Err(ForeignReceipt)
  }
  if !query_has_complete_synchronous_shape(prepared) {
    return Err(UnsupportedExecutionShape)
  }
  match
    @execution.execute_generated_sequence(
      prepared.generated,
      [receipt.rows],
      execution,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Execution(issue))
  }
}

///|
/// The legacy synchronous driver owns the whole checked pipeline. Prefixes
/// must use the existing bounded provider, never run their downstream steps.
fn query_has_complete_synchronous_shape(prepared : QuerySequence) -> Bool {
  let pipeline = @lower.pipeline(
    @lower.bound_preparation(query_sequence_owner(prepared)),
  )
  @pipeline.step_count(pipeline) == 2 && @pipeline.input_count(pipeline) == 1
}

///|
/// Original input ordinal, not the adapter's assumed first input.
pub fn query_receipt_input_index(prepared : QuerySequence) -> Int32 {
  match @acquisition.query_acquisition_input(prepared.query) {
    @pipeline.Input(index) => index
    @pipeline.Step(_) =>
      abort("admitted query acquisition must target an input")
  }
}

///|
/// Immutable, owned material for bounded access hashing by the Host. This does
/// not expose a completion handle or permit a caller to issue execution records.
pub fn query_receipt_rows(receipt : QueryReceipt) -> @execution.CapturedRows {
  receipt.rows
}

///|
/// Bind-time ownership only; source authority and liveness remain separate.
pub fn query_receipt_matches(
  receipt : QueryReceipt,
  prepared : QuerySequence,
) -> Bool {
  physical_equal(receipt.owner, prepared)
}

///|
pub fn query_sequence_requirement(
  prepared : QuerySequence,
) -> @acquisition.QueryAcquisition {
  prepared.query
}

///|
/// Exact preparation owner, never reconstructed from equal graph content.
pub fn query_sequence_owner(prepared : QuerySequence) -> @lower.BoundPrepared {
  @execution.generated_sequence_owner(prepared.generated)
}
