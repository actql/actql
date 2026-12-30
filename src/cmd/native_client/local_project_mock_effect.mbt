///|
/// Select the execution and provider already admitted in this Mock project.
fn LocalProjectMockDeclarations::select_request_mock_model(
  self : Self,
  occurrence : @run_host.ClientInferOccurrence,
  environment : @checked.CheckEnvironment,
  account : () -> Result[
    @authorization.AdmittedAccountConfiguration,
    @local_host.NativeLocalAdoptionIssue,
  ],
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
  self.select_request_mock_model_task(task, environment, account)
}

///|
fn LocalProjectMockDeclarations::select_request_mock_model_task(
  self : Self,
  task : @compiler_environment.ModelTaskContract,
  environment : @checked.CheckEnvironment,
  account : () -> Result[
    @authorization.AdmittedAccountConfiguration,
    @local_host.NativeLocalAdoptionIssue,
  ],
) -> Result[
  (
    @compiler_environment.ModelExecutionContract,
    @local_host.NativeLocalEffectModelProvider,
  ),
  String,
] {
  guard !self.closing &&
    !self.retired &&
    self.model_failure is None &&
    self.model_environment
    is Some((_, original_environment, Some(account_profile))) &&
    @checked.checking_environment_matches_retained_base(
      original_environment, environment,
    ) &&
    self.model_profile is Some(profile) else {
    return Err("LocalOriginalModelUnavailable")
  }
  @local_host.select_original_mock_model_task(
    task,
    profile,
    self.models,
    entry => (entry.declaration, entry.normalized),
    entry => {
      guard entry.installation is Some(installation) &&
        entry.execution is Some(execution) &&
        entry.admitted is Some(admitted) else {
        return None
      }
      Some((installation, execution, admitted))
    },
    account(),
    account_profile,
  ).map_err(_ => "LocalOriginalModelUnavailable")
}
