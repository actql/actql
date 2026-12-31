///|
fn valid_bounded_binary_limits(
  max_rows : Int32,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Bool {
  max_rows >= 0 &&
  max_work >= 0 &&
  max_frames >= 0 &&
  max_entries >= 0 &&
  max_name_bytes >= 0
}

///|
fn read_bounded_binary_inputs(
  left : TrustedOutputInput,
  right : TrustedOutputInput,
) -> (FixedRelationRead, FixedRelationRead)? {
  guard fixed_relation_read_from_trusted(left) is Some(left) &&
    fixed_relation_read_from_trusted(right) is Some(right) else {
    return None
  }
  Some((left, right))
}

///|
fn bind_binary_output_preparation(
  completion : CompletionPreparation,
  step : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  left : TrustedOutputInput,
  right : TrustedOutputInput,
  output : AdmittedOutput,
) -> Result[TrustedOutputPreparation, TrustedOutputIssue] {
  start_trusted_output_preparation(
    completion,
    @pipeline.Step(step),
    max_entries,
    max_name_bytes,
    Some([left, right]),
  ).map_err(issue => {
    cancel_admitted_output(output) |> ignore
    issue
  })
}

///|
fn prepare_binary_row_scan(
  left : ProducerRead,
  right : ProducerRead,
  input_values : ValueLimits,
  max_entries : Int32,
  max_work : Int32,
  max_frames : Int32,
) -> (RowWorkspace, ControlBudget, BoundedBinaryInputScan)? {
  let workspace = row_workspace(max_entries)
  let control : ControlBudget = { remaining: max_work, max_frames, }
  binary_input_scan(left, right, input_values, control, workspace).map(scan => {
    (workspace, control, scan)
  })
}
