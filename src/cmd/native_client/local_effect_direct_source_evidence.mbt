///|
fn LocalNativeMockEffectPlan::issue_mock_effect_direct_sources(
  self : Self,
  run : @local_values.ClientInstalledManagedRun,
  bound : @run_host.PreparedClientEffectRun,
) -> Result[Unit, LocalNativeMockSourceIdentityIssue] {
  guard self.direct_sources is None &&
    self.effect_capture is Some(captured) &&
    self.source_started_at is Some(started) &&
    self.source_completed_at is Some(completed) else {
    return Err(Coverage)
  }
  self.first.issue_file_effect_source_evidence(
    run,
    self._retained_plan,
    bound,
    captured,
    self.acquisition.captured_inputs,
    self.acquisition.sources,
    self.acquisition.input_originals,
    started,
    completed,
    held => self.direct_sources = Some(held),
  )
}

///|
fn LocalNativeMockEffectPlan::issue_mock_effect_values_publication(
  self : Self,
  run : @local_values.ClientInstalledManagedRun,
  bound : @run_host.PreparedClientEffectRun,
  installation : LocalRunInstallation,
) -> Result[Unit, LocalNativeMockSourceIdentityIssue] {
  guard self.direct_sources is None &&
    self.source_start is Some(_) &&
    self.acquisition.captured_inputs.is_empty() &&
    self.effect_capture is Some(captured) &&
    installation.source_free is Some(values) else {
    return Err(Coverage)
  }
  self.first.issue_file_effect_values_evidence(
    run,
    self._retained_plan,
    bound,
    captured,
    values.result_policy_cid,
    held => self.direct_sources = Some(held),
  )
}

///|
fn LocalNativeMockEffectPlan::stop_mock_effect_direct_source_scan(
  self : Self,
) -> Bool {
  self.direct_sources.map(held => held.stop_scan()).unwrap_or(true)
}

///|
fn LocalNativeMockEffectPlan::retire_mock_effect_direct_sources(
  self : Self,
) -> Result[Unit, LocalNativeMockSourceIdentityIssue] {
  guard self.direct_sources is Some(held) else { return Ok(()) }
  held.close().map(_ => self.direct_sources = None)
}
