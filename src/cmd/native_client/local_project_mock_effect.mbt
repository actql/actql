///|
/// Select the execution and provider already admitted in this Mock project.
fn LocalProjectMockDeclarations::select_request_mock_model(
  self : Self,
  occurrence : @run_host.ClientInferOccurrence,
  environment : @checked.CheckEnvironment,
) -> Result[
  (
    @compiler_environment.ModelExecutionContract,
    @local_host.NativeLocalEffectModelProvider,
  ),
  String,
] {
  guard @run_host.client_infer_occurrence_original_task(occurrence)
    is Some(task) else {
    return Err("LocalOriginalModelUnavailable")
  }
  self.select_request_mock_model_task(task, environment)
}

///|
fn LocalProjectMockDeclarations::select_request_mock_model_task(
  self : Self,
  task : @compiler_environment.ModelTaskContract,
  environment : @checked.CheckEnvironment,
) -> Result[
  (
    @compiler_environment.ModelExecutionContract,
    @local_host.NativeLocalEffectModelProvider,
  ),
  String,
] {
  guard !self.closing &&
    !self.retired &&
    self.model_environment is Some((_, original_environment)) &&
    physical_equal(original_environment, environment) &&
    self.model_profile is Some(profile) else {
    return Err("LocalOriginalModelUnavailable")
  }
  guard @compiler_environment.select_public_mock_model_task(
      task,
      profile,
      self.models,
      entry => (entry.declaration, entry.normalized),
    )
    is Some(original) &&
    original.execution is Some(execution) &&
    original.normalized is Some(normalized) &&
    original.installation is Some(_) &&
    @compiler_environment.model_mock_execution_matches(
      profile, normalized, execution,
    ) &&
    self.model_provider(execution) is Ok(provider) else {
    return Err("LocalOriginalModelUnavailable")
  }
  Ok((execution, MockModel(profile, provider)))
}
