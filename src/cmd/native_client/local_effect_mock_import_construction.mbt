///|
type LocalNativeMockEffectImportConstruction = @local_host.NativeLocalEffectCaptureConstruction

///|
fn LocalCommandBusinessPreparation::prepare_mock_effect_local_result_export(
  self : Self,
  state : LocalNativeMockEffectPlan,
  held : LocalNativeMockEffectProposals,
  index : Int32,
  scoped_source_copy~ : Bool = false,
) -> @local_values.LocalValuesEffectResultExport raise ClientStop {
  guard state.suffix is Some(execution) &&
    state.effect_capture is Some(captured) &&
    held.construction is Some(construction) else {
    stop("LocalOriginalEffectImportsUnavailable")
  }
  let limits = state.first._retained_models[0]._retained_limits
  let wire = limits.identity.wire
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
    {
      max_result_fields: wire.max_columns,
      max_result_mapping_work: wire.max_order_work,
      max_result_order_work: wire.max_order_work,
      max_result_workspace_entries: limits.output_workspace,
      max_rows: limits.output_rows,
      values: limits.output_values,
      payload_wire: wire,
      logical_wire: limits.identity.logical_wire,
      schema: limits.identity.schema,
      max_batch_bytes: Int32::min(wire.max_bytes, 16384),
    },
    reserve_row_copy=Some((bytes, decoder) => {
      let result = if scoped_source_copy && started {
        construction.reserve_source_row_copy(bytes, decoder)
      } else {
        construction.reserve_row_copy(bytes, decoder)
      }
      started = true
      result.report_native_local_effect_proposal_issue(issue => {
        self.original.retain_primary(CommandBusinessEffectProposals(issue))
      })
    }),
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::ManagedExport(issue))
  .native_effect_proposal(self.original)
}

///|
// Cells and acquired Sources retain their own original completion. The SAME
// capture construction still backs the bounded export; it does not decode a
// second managed row stream or borrow an unrelated suffix operation.
fn LocalCommandBusinessPreparation::prepare_mock_effect_direct_result_export(
  self : Self,
  state : LocalNativeMockEffectPlan,
  held : LocalNativeMockEffectProposals,
  index : Int32,
) -> @strategy.CapturedEffectLocalResultExport raise ClientStop {
  guard state.suffix is Some(_) &&
    state.effect_capture is Some(_) &&
    held.construction is Some(_) else {
    stop("LocalOriginalEffectImportsUnavailable")
  }
  let limits = state.first._retained_models[0]._retained_limits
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
    LocalNativeMockEffectProposalIssue::ManagedExport(Binding(issue))
  })
  .native_effect_proposal(self.original)
}

///|
fn LocalCommandPreparationOriginal::report_file_effect_proposal(
  self : Self,
) -> (LocalNativeMockEffectProposalIssue) -> Unit {
  issue => self.retain_primary(CommandBusinessEffectProposals(issue))
}

///|
fn Result::report_native_local_effect_proposal_issue(
  self : Result[Unit, LocalNativeMockEffectProposalIssue],
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Bool {
  @local_host.report_native_local_effect_proposal_issue(self, report)
}
