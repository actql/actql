///|
fn LocalNativeMockEffectPlan::prepare_direct_mock_effect_proposals(
  self : Self,
  run : @local_values.ClientInstalledManagedRun,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Unit raise ClientStop {
  guard self.proposals is None &&
    self.direct_sources is Some(direct) &&
    self.effect_capture is Some(captured) &&
    self.effect_host is Some(host) &&
    self.suffix is Some(execution) else {
    stop("LocalOriginalEffectProposalsUnavailable")
  }
  @local_host.prepare_native_local_direct_effect_proposals(
    run,
    {
      first: self.first,
      prepared: self._retained_prepared,
      plan: self._retained_plan,
      capture_recipes: self._retained_import_recipes,
      direct,
      captured,
      host,
      execution,
      acquisition: self.acquisition,
    },
    retention,
    max_bytes,
    held => self.proposals = Some(held),
    report,
  ) catch {
    Unavailable => stop("LocalOriginalEffectProposalsUnavailable")
    ResultUnavailable => stop("LocalOriginalEffectResultUnavailable")
    ImportsUnavailable => stop("LocalOriginalEffectImportsUnavailable")
    InvocationUnavailable => stop("LocalOriginalEffectInvocationUnavailable")
  }
}
