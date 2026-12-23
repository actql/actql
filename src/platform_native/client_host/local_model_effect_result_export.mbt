///|
fn NativeLocalFileEffectWork::prepare_model_effect_local_result_export(
  self : Self,
  held : NativeLocalEffectProposals,
  index : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  scoped_source_copy~ : Bool = false,
) -> @local.LocalValuesEffectResultExport raise Error {
  guard self.suffix is Some(execution) &&
    self.effect_capture is Some(captured) &&
    held.construction is Some(construction) else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  let limits = self.first._retained_models[0]._retained_limits
  let bridge = held.bridge_limits
  let row = bridge.row
  // The synchronous bridge first reserves its startup controls, then offers
  // copied prefixes. Startup stays on the retained lane for every export.
  let mut started = false
  execution
  .prepare_effect_result_export(
    captured,
    held.inputs,
    index,
    row,
    bridge.entries,
    bridge.name_bytes,
    model_effect_publication_limits(limits),
    reserve_row_copy=Some((bytes, decoder) => {
      let result = if scoped_source_copy && started {
        construction.reserve_source_row_copy(bytes, decoder)
      } else {
        construction.reserve_row_copy(bytes, decoder)
      }
      started = true
      report_native_local_effect_proposal_issue(result, report)
    }),
  )
  .map_err(issue => NativeLocalEffectProposalIssue::ManagedExport(issue))
  .require_native_local_effect_proposal(report)
}

///|
// Cells and acquired Sources retain their own original completion. The SAME
// capture construction still backs the bounded export; it does not decode a
// second managed row stream or borrow an unrelated suffix operation.
fn NativeLocalFileEffectWork::prepare_model_effect_direct_result_export(
  self : Self,
  held : NativeLocalEffectProposals,
  index : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> @strategy.CapturedEffectLocalResultExport raise Error {
  guard self.effect_capture is Some(captured) &&
    @strategy.captured_effect_inputs_match_captured_run(
      held.inputs,
      @strategy.captured_effect_run_dag(captured),
    ) &&
    held.construction is Some(_) else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  let limits = self.first._retained_models[0]._retained_limits
  let wire = limits.identity.wire
  @strategy.start_captured_effect_local_result_export(
    held.inputs,
    index,
    {
      max_fields: wire.max_columns,
      max_mapping_work: wire.max_order_work,
      max_order_work: wire.max_order_work,
      max_workspace_entries: limits.output_workspace,
    },
    limits.output_rows,
    limits.output_values,
    wire,
    limits.identity.logical_wire,
    limits.identity.schema,
    Int32::min(wire.max_bytes, 16384),
  )
  .map_err(issue => {
    NativeLocalEffectProposalIssue::ManagedExport(Binding(issue))
  })
  .require_native_local_effect_proposal(report)
}
