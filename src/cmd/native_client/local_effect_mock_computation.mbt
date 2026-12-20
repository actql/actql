///|
fn LocalCommandBusinessPreparation::prepare_mock_effect_computation(
  self : Self,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) else {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  let max_bytes = native_mock_effect_record_bytes(installation)
  self.original.with_business_request(self.capture, () => {
    guard state.first._retained_models is [model] else {
      stop("LocalOriginalEffectComputationUnavailable")
    }
    let limits = model._retained_limits
    let wire = limits.identity.wire
    let limits : @run_host.PublicationOutputExportLimits = {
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
    }
    state.build_mock_effect_computation(
      limits,
      max_bytes,
      issue => {
        self.original.retain_primary(CommandBusinessEffectProposals(issue))
      },
      managed_run=business.request_run,
    )
  })
}

///|
fn LocalNativeMockEffectPlan::build_mock_effect_computation(
  state : Self,
  limits : @run_host.PublicationOutputExportLimits,
  max_bytes : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
  managed_run~ : @local_values.ClientInstalledManagedRun? = None,
) -> Unit raise ClientStop {
  guard state.effect_capture is Some(captured) &&
    state.proposals is Some(proposals) &&
    state.preview is Some(preview) &&
    state.suffix is Some(execution) &&
    state.computation is None else {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  state.build_computation(
    captured,
    proposals,
    preview,
    execution,
    limits,
    max_bytes,
    report,
    direct_sources=state.direct_sources,
    managed_run~,
  ) catch {
    Unavailable => stop("LocalOriginalEffectComputationUnavailable")
    ResultUnavailable => stop("LocalOriginalEffectComputationResultUnavailable")
    ProposalUnavailable => stop("LocalOriginalEffectProposalsUnavailable")
  }
}
