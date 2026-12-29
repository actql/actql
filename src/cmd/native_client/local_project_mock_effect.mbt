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
  let mut selected = None
  for entry in self.models {
    if entry.execution is Some(execution) &&
      @compiler_environment.model_task_identity(task).2 ==
      @compiler_environment.model_task_identity(
        @compiler_environment.model_execution_task(execution),
      ).2 {
      guard selected is None else {
        return Err("LocalOriginalModelUnavailable")
      }
      selected = Some(entry)
    }
  }
  guard selected is Some(original) &&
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
