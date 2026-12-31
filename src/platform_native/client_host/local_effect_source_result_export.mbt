///|
// Advance the funded original export. Retain the stream and receipt on its
// existing Unit owner before advancing or passing them to another constructor.
fn finish_original_effect_source_result_export(
  exported : @strategy.CapturedEffectLocalResultExport,
  quantum : Int32,
  wire : @execution.RowWireLimits,
  work : Int32,
  fund : (@execution.ExecutionCapacity?) -> Bool,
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
  let before_metadata = capacity => {
    fund(
      @execution.execution_capacity(
        0L,
        @execution.execution_capacity_execution_bytes(capacity),
      ),
    )
  }
  while !@execution.advance_completed_result_relation_export(
          preparation,
          quantum,
          before_metadata=Some(before_metadata),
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
  let funding = native_local_effect_open_export_metadata(preparation, stream).require_native_local_effect_proposal(
    report,
  )
  let before_emit = capacity => fund(funding.writer_quote(capacity))
  let before_decode = (bytes, nodes, depth) => {
    fund(
      @local.installed_effect_capture_row_decode_workspace(bytes, nodes, depth)
      .bind(decode => {
        funding.workspace_with_row(
          @execution.execution_capacity_execution_bytes(decode),
        )
      })
      .bind(peak => @execution.execution_capacity(0L, peak)),
    )
  }
  let fund_references = (retained, scratch) => {
    fund(funding.reference_quote(retained, scratch))
  }
  while @execution.next_completed_output_export_canonical_row(
          stream,
          wire.max_nodes,
          wire.max_depth,
          work,
          before_decode=Some(before_decode),
          before_emit=Some(before_emit),
          before_measure=Some(before_emit),
          fund_references=Some(fund_references),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
        is Some(_) {
    ()
  }
  let (receipt, _) = @execution.finish_completed_relation_export(
      stream,
      before_finish=Some(before_emit),
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  retain_receipt(receipt)
  if !fund(
      @execution.completed_result_export_retained_metadata_capacity(
        preparation, receipt,
      ),
    ) {
    raise NativeLocalEffectProposalStop::ResultUnavailable
  }
  (stream, receipt)
}
