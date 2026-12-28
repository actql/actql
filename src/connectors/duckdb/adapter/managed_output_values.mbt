///|
/// Typed chunk adapter for new-profile value evidence. This does not issue a
/// native execution receipt, Acquisition observation or common completion.
struct ManagedPhysicalOutput {
  physical : PhysicalResult
  values : @execution.ManagedOutputValues
  mut open : Bool
  mut finishing : Bool
}

///|
pub(all) enum ManagedPhysicalOutputIssue {
  Physical(PhysicalResultIssue)
  Values(@execution.ManagedOutputValueIssue)
  Closed
}

///|
pub fn prepare_managed_physical_output(
  values : @execution.ManagedOutputValues,
  fields : Array[(String, PhysicalType)],
  limits : PhysicalResultLimits,
  max_metadata_work : Int32,
) -> Result[ManagedPhysicalOutput, ManagedPhysicalOutputIssue] {
  prepare_physical_result(
    @execution.managed_output_values_schema(values),
    fields,
    limits,
    max_metadata_work,
  )
  .map(physical => { physical, values, open: true, finishing: false, })
  .map_err(issue => Physical(issue))
}

///|
/// Admit physical names owned by the compiled query while preserving the
/// checked logical output schema. Only query compilation may supply names.
pub fn prepare_managed_physical_output_named(
  values : @execution.ManagedOutputValues,
  expected_names : Array[String],
  fields : Array[(String, PhysicalType)],
  limits : PhysicalResultLimits,
  max_metadata_work : Int32,
  signed_sum_columns~ : Array[Bool] = [],
) -> Result[ManagedPhysicalOutput, ManagedPhysicalOutputIssue] {
  prepare_physical_result_named(
    @execution.managed_output_values_schema(values),
    expected_names,
    fields,
    limits,
    max_metadata_work,
    signed_sum_columns~,
  )
  .map(physical => { physical, values, open: true, finishing: false, })
  .map_err(issue => Physical(issue))
}

///|
/// Establish the physical-to-logical storage order without reading values or
/// claiming the one-use output stream. A positional writer must use this order.
pub fn prepare_managed_output_storage_order(
  values : @execution.ManagedOutputValues,
  fields : Array[(String, PhysicalType)],
  limits : PhysicalResultLimits,
  max_metadata_work : Int32,
) -> Result[FixedArray[Int32], ManagedPhysicalOutputIssue] {
  prepare_physical_result(
    @execution.managed_output_values_schema(values),
    fields,
    limits,
    max_metadata_work,
  )
  .map(physical_result_source_columns)
  .map_err(issue => Physical(issue))
}

///|
/// Establish storage order for compiler-owned physical result names.
pub fn prepare_managed_output_storage_order_named(
  values : @execution.ManagedOutputValues,
  expected_names : Array[String],
  fields : Array[(String, PhysicalType)],
  limits : PhysicalResultLimits,
  max_metadata_work : Int32,
  signed_sum_columns~ : Array[Bool] = [],
) -> Result[FixedArray[Int32], ManagedPhysicalOutputIssue] {
  prepare_physical_result_named(
    @execution.managed_output_values_schema(values),
    expected_names,
    fields,
    limits,
    max_metadata_work,
    signed_sum_columns~,
  )
  .map(physical_result_source_columns)
  .map_err(issue => Physical(issue))
}

///|
pub fn managed_physical_output_storage_order(
  output : ManagedPhysicalOutput,
) -> FixedArray[Int32] {
  physical_result_source_columns(output.physical)
}

///|
pub fn cancel_managed_physical_output(output : ManagedPhysicalOutput) -> Bool {
  if !output.open {
    return false
  }
  output.open = false
  output.physical.terminal = true
  @execution.cancel_managed_output_values(output.values) |> ignore
  true
}

///|
pub fn append_managed_physical_output(
  output : ManagedPhysicalOutput,
  rows : Int32,
  columns : Array[@decode.Cursor],
) -> Result[Unit, ManagedPhysicalOutputIssue] {
  if !output.open || output.finishing {
    return Err(Closed)
  }
  let batch = match admit_physical_chunk(output.physical, rows, columns) {
    Ok(batch) => batch
    Err(issue) => {
      cancel_managed_physical_output(output) |> ignore
      return Err(Physical(issue))
    }
  }
  for row in 0..<rows {
    match
      @execution.append_managed_output_values(
        output.values,
        output.physical.mappings.length(),
        column => physical_batch_cell(batch, row, column),
      ) {
      Ok(_) => ()
      Err(issue) => {
        cancel_managed_physical_output(output) |> ignore
        return Err(Values(issue))
      }
    }
  }
  Ok(())
}

///|
pub fn finish_managed_physical_output(
  output : ManagedPhysicalOutput,
) -> Result[@execution.ManagedOutputValueReceipt, ManagedPhysicalOutputIssue] {
  if !output.open || output.finishing {
    return Err(Closed)
  }
  output.open = false
  output.physical.terminal = true
  @execution.finish_managed_output_values(output.values).map_err(issue => {
    Values(issue)
  })
}

///|
/// Seal receiving before the first receipt poll. The common admission owner
/// retains partial copies; this adapter never reconstructs or authorizes them.
pub fn advance_managed_physical_output_finish(
  output : ManagedPhysicalOutput,
  quantum : Int32,
) -> Result[@execution.ManagedOutputFinishAdvance, ManagedPhysicalOutputIssue] {
  if !output.open || quantum <= 0 {
    return Err(Closed)
  }
  output.finishing = true
  output.physical.terminal = true
  match
    @execution.advance_managed_output_values_finish(output.values, quantum) {
    Ok(poll) => {
      if poll.receipt is Some(_) {
        output.open = false
      }
      Ok(poll)
    }
    Err(issue) => {
      cancel_managed_physical_output(output) |> ignore
      Err(Values(issue))
    }
  }
}
