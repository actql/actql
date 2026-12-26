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
    self.model_profile is Some(profile) else {
    stop("LocalOriginalModelUnavailable")
  }
  let models : Array[@local_host.NativeLocalEffectModelInput] = []
  for index, occurrence in occurrences {
    let mut selected : LocalProjectMockModelOriginal? = None
    for entry in self.models {
      if entry.execution is Some(execution) &&
        @run_host.client_infer_occurrence_model_task_cid(occurrence) ==
        Some(
          @compiler_environment.model_task_identity(
            @compiler_environment.model_execution_task(execution),
          ).2,
        ) {
        guard selected is None else { stop("LocalOriginalModelUnavailable") }
        selected = Some(entry)
      }
    }
    let selected = selected.unwrap_or_else(() => {
      stop("LocalOriginalModelUnavailable")
    })
    guard selected.execution is Some(execution) &&
      selected.normalized is Some(normalized) &&
      selected.installation is Some(_) &&
      @compiler_environment.model_mock_execution_matches(
        profile, normalized, execution,
      ) else {
      stop("LocalOriginalModelUnavailable")
    }
    let provider = self
      .model_provider(execution)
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
        MockModel(profile, provider),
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
