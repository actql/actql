///|
#export_name("clientProgramEffectInputExportNextOriginalRow")
pub fn client_program_effect_input_export_next_original_row(
  stream : @execution.CompletedOutputExport,
  max_nodes : Int32,
  max_depth : Int32,
  max_utf16_units : Int32,
) -> Result[
  (Int32, String, @execution.CompletedOutputExportOriginalRow)?,
  @execution.CompletedExportIssue,
] {
  @execution.next_completed_output_export_original_row(
    stream, max_nodes, max_depth, max_utf16_units,
  ).map(row => {
    row.map(pair => {
      (
        @execution.completed_output_export_original_row_index(pair.1),
        pair.0,
        pair.1,
      )
    })
  })
}

///|
#export_name("clientProgramEffectOriginalRowRetire")
pub fn client_program_effect_original_row_retire(
  row : @execution.CompletedOutputExportOriginalRow,
) -> Unit {
  @execution.retire_completed_output_export_original_row(row)
}

///|
#export_name("clientProgramEffectOriginalRowAvailable")
pub fn client_program_effect_original_row_available(
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  row : @execution.CompletedOutputExportOriginalRow,
) -> Bool {
  @strategy.captured_effect_local_result_original_row_available(
    inputs, exported, row,
  )
}

///|
#export_name("clientProgramInstalledEffectMemberReceiptConstruction")
pub fn client_program_installed_effect_member_receipt_construction(
  rows : Int32,
  row_bytes : Int32,
  row_nodes : Int32,
  row_depth : Int32,
) -> (@execution.ExecutionCapacity, Int32, Int32, Int32) raise NodeHostFailure {
  match
    @client_local_host.installed_effect_member_receipt_construction(
      rows, row_bytes, row_nodes, row_depth,
    ) {
    Some(value) => value
    None => raise InvalidCommand
  }
}
