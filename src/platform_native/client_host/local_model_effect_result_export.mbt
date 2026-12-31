///|
priv enum NativeEffectResultCopyLifetime {
  RetainedResultCopy
  SourceImportCopy
}

///|
fn NativeLocalFileEffectWork::prepare_model_effect_original_result_export(
  self : Self,
  held : NativeLocalEffectProposals,
  index : Int32,
  copy : NativeEffectResultCopyLifetime,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> @local.LocalValuesEffectResultExport raise Error {
  guard self.effect_capture is Some(captured) &&
    held.construction is Some(construction) else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  let limits = self.first._retained_models[0]._retained_limits
  let bridge = held.bridge_limits
  let producers = match self.suffix {
    Some(execution) => execution.original_result_loans()
    None => @local.no_local_result_producer()
  }
  // The first bridge charge retains its controls. Only bytes copied after
  // that point return with a private Source import.
  let mut started = false
  @local.open_effect_input_result_export(
    captured,
    held.inputs,
    index,
    producers,
    bridge.row,
    bridge.entries,
    bridge.name_bytes,
    model_effect_publication_limits(limits),
    before_row=None,
    reserve_row_copy=Some((bytes, decoder) => {
      let result = match copy {
        SourceImportCopy if started =>
          construction.reserve_source_row_copy(bytes, decoder)
        SourceImportCopy => {
          construction.begin_source_copy()
          construction.reserve_row_copy(bytes, decoder)
        }
        RetainedResultCopy => construction.reserve_row_copy(bytes, decoder)
      }
      started = true
      report_native_local_effect_proposal_issue(result, report)
    }),
  )
  .map_err(issue => NativeLocalEffectProposalIssue::ManagedExport(issue))
  .require_native_local_effect_proposal(report)
}
