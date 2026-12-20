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
    let keyed_source = if kind == @local_values.Effect {
      @run_host.client_infer_occurrence_keyed_source_identity(occurrence)
    } else {
      None
    }
    let keyed_native_profile = match keyed_source {
      None => None
      Some((source_ref, view_cid)) => {
        guard self.file_sources is Some(files) else {
          stop("LocalOriginalModelKeyedPlanUnavailable")
        }
        let mut selected = None
        for file in files {
          for pair in file._retained_listings {
            let binding = pair.1
            if binding.content.source_ref == source_ref &&
              binding.content.view_cid == view_cid {
              guard selected is None else {
                stop("LocalOriginalModelKeyedPlanUnavailable")
              }
              selected = Some(binding._retained_read_profile.contract())
            }
          }
        }
        guard selected is Some(profile) else {
          stop("LocalOriginalModelKeyedPlanUnavailable")
        }
        Some(profile)
      }
    }
    let caller_material = native_mock_effect_model_selection_storage(
      if index == 0 {
        occurrences.length()
      } else {
        0
      },
    )
    let graph = @local_values.prepare_request_model_graph(
      parent,
      input,
      occurrence,
      execution,
      contracts,
      manifests=native_request_manifests,
      compilation_limits=@run_host.client_standard_pure_compilation_limits(),
      keyed_native_profile~,
      caller_material=Some(caller_material),
    ) catch {
      issue => return ModelPlanDeclined(issue)
    }
    let limits = @infer.prepared_composed_bounds(occurrence, graph).unwrap_or_else(() => {
        stop("LocalOriginalModelBoundsUnavailable")
      },
    )
    models.push({
      graph,
      provider: MockModel(profile, provider),
      _retained_limits: limits,
    })
  }
  ModelsPrepared(models)
}

///|
fn native_mock_effect_model_selection_storage(
  vector_count : Int32,
  mock_work~ : Bool = true,
) -> @execution.PreparationRepresentationUnits raise ClientStop {
  @local_host.native_local_effect_model_selection_storage(
    vector_count,
    mock_work~,
  ).unwrap_or_else(() => stop("LocalOriginalModelBoundsUnavailable"))
}
