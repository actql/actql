///|
// Advance the funded original export. Retain the stream and receipt on its
// existing Unit owner before advancing or passing them to another constructor.
fn finish_original_effect_source_result_export(
  exported : @strategy.CapturedEffectLocalResultExport,
  quantum : Int32,
  wire : @execution.RowWireLimits,
  work : Int32,
  retain_stream : (@execution.CompletedOutputExport) -> Unit,
  retain_receipt : (@execution.CompletedRelationExportReceipt) -> Unit,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> (
  @execution.CompletedOutputExport,
  @execution.CompletedRelationExportReceipt,
) raise NativeLocalEffectProposalStop {
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    exported,
  )
  while !@execution.advance_completed_result_relation_export(
          preparation, quantum,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report).0 {
    ()
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
      preparation,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  retain_stream(stream)
  while @execution.next_completed_output_export_canonical_row(
          stream,
          wire.max_nodes,
          wire.max_depth,
          work,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
        is Some(_) {
    ()
  }
  let (receipt, _) = @execution.finish_completed_relation_export(stream)
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  retain_receipt(receipt)
  (stream, receipt)
}
