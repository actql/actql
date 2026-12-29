///|
priv enum LocalProjectModelPreparation {
  ModelsPrepared(Array[@local_host.NativeLocalEffectModelInput])
  ModelPlanDeclined(@local_values.ClientRequestProgramPlanIssue)
}

///|
// The metadata Read retains the selected original execution contract. The
// SAME Request funds and retains every measured Graph before the first Task
// compiler consumes it. No Model call, resource grant or new input is issued.
fn[I] LocalProjectMockDeclarations::prepare_request_models(
  self : Self,
  parent : @local_values.ClientRequestPreparation[I],
  input : I,
  kind~ : @local_values.ClientRequestComputationKind,
  occurrences : Array[@run_host.ClientInferOccurrence],
  environment : @checked.CheckEnvironment,
  contracts : @local_values.ClientInstalledSequenceContracts,
) -> LocalProjectModelPreparation raise ClientStop {
  guard !self.closing &&
    !self.retired &&
    self.model_environment is Some((_, original_environment)) &&
    physical_equal(original_environment, environment) &&
    self.model_profile is Some(_) else {
    stop("LocalOriginalModelUnavailable")
  }
  let models : Array[@local_host.NativeLocalEffectModelInput] = []
  for index, occurrence in occurrences {
    let (execution, provider) = self
      .select_request_mock_model(occurrence, environment)
      .unwrap_or_else(() => stop("LocalOriginalModelUnavailable"))
    // Native file acquisition is an Effect-only graph input. A checked Pure
    // program uses the existing composed Model graph and its structural
    // policy. Both constructors still require the exact Request/occurrence.
    let keyed_native_profile = if kind == @local_values.Effect {
      @local_host.native_local_effect_keyed_model_profile(
        occurrence,
        self.file_sources,
      ).unwrap_or_else(() => stop("LocalOriginalModelKeyedPlanUnavailable"))
    } else {
      None
    }
    match
      @local_host.prepare_file_effect_model_graph(
        parent,
        input,
        occurrence,
        execution,
        provider,
        contracts,
        vector_count=if index == 0 { occurrences.length() } else { 0 },
        keyed_native_profile~,
      ) {
      Ok(model) => models.push(model)
      Err(Graph(issue)) => return ModelPlanDeclined(issue)
      Err(_) => stop("LocalOriginalModelBoundsUnavailable")
    }
  }
  ModelsPrepared(models)
}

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
