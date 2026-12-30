///|
// The ordinary Request owns the Graphs and Task compilation. The original
// Read owns the adopted Model material through dispatch or command cleanup.
priv struct LocalCommandModelCompilation {
  program : @run_host.PreparedClientProgram
  plan : @local_host.NativeLocalModelCompilationPlan
}

///|
// Keep the closed reason from the selected preparation stage. Provider
// diagnostics, credentials and filesystem paths are never part of this reply.
fn local_model_http_installation_refusal(
  stage : String,
  issue : @local_host.NativeClientModelHttpIssue,
) -> String {
  let reason = match issue {
    Original(original) =>
      "Original:" + local_publisher_adoption_issue_code(original, 0)
    other => command_preparation_cleanup_cause(CommandBusinessModelHttp(other))
  }
  "LocalModelHttpInstallationRefused:" + stage + ":" + reason
}

///|
fn LocalCommandPreparationOriginal::read_model_http_configurations(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  installations : Array[LocalModelHttpInstallationSettings],
  limits : @compiler_environment.ModelTaskLimits,
) -> Array[@local_host.NativeModelHttpConfiguration] raise ClientStop {
  match
    capture.read_original_model_http_configurations(installations[:], limits) {
    Ok(value) => value
    Err(Original(failure) as issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      stop(local_host_issue(failure))
    }
    Err(issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      stop(local_model_http_installation_refusal("Configuration", issue))
    }
  }
}

///|
fn LocalCommandPreparationOriginal::model_occurrence_issue(
  self : Self,
  issue : @local_host.NativeOriginalModelHttpExecutionIssue,
  show_egress~ : Bool = true,
) -> String {
  match issue {
    ModelHttpOccurrence => "LocalOriginalModelUnavailable"
    ModelHttpSelection => {
      self.retain_primary(CommandBusinessModelHttp(ForeignOriginal))
      "LocalModelHttpInstallationRefused:TaskSelection"
    }
    ModelHttpBinding(issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      "LocalModelHttpExecutionRefused"
    }
    ModelHttpInstallation(issue) if show_egress =>
      self.model_compilation_transport_issue(issue)
    ModelHttpInstallation(issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      local_model_http_installation_refusal("Installation", issue)
    }
  }
}

///|
priv enum LocalCommandModelPreparationIssue {
  ModelPreparationStop(String)
  ModelPreparationOccurrence(@local_host.NativeOriginalModelHttpExecutionIssue)
  ModelPreparationPlan(@local_host.NativeLocalModelPlanningIssue)
}

///|
fn LocalCommandModelPreparationIssue::transport_issue(
  self : Self,
) -> @local_host.NativeClientModelHttpIssue? {
  match self {
    ModelPreparationOccurrence(issue) => issue.transport_issue()
    ModelPreparationPlan(PlanTransport(issue)) => Some(issue)
    ModelPreparationPlan(_) | ModelPreparationStop(_) => None
  }
}

///|
fn LocalCommandModelPreparationIssue::confirmed_problem(
  self : Self,
) -> (String, String)? {
  match self {
    ModelPreparationPlan(issue) => issue.submission_refusal()
    _ =>
      self
      .transport_issue()
      .bind(@local_host.NativeClientModelHttpIssue::preparation_refusal_problem)
  }
}

///|
fn[T] LocalCommandPreparationOriginal::stop_model_preparation(
  self : Self,
  failure : LocalCommandModelPreparationIssue,
) -> T raise ClientStop {
  match failure {
    ModelPreparationStop(message) => stop(message)
    ModelPreparationOccurrence(issue) =>
      stop(self.model_occurrence_issue(issue))
    ModelPreparationPlan(PlanTransport(issue)) =>
      stop(self.model_compilation_transport_issue(issue))
    ModelPreparationPlan(PlanGraph(GraphPlan(original))) => {
      self.retain_primary(CommandBusinessModelGraph(original))
      stop("LocalOriginalModelGraphUnavailable")
    }
    ModelPreparationPlan(PlanGraph(GraphBounds(original))) => {
      self.retain_primary(CommandBusinessModel(@local_host.Model(original)))
      stop("LocalOriginalModelBoundsUnavailable")
    }
    ModelPreparationPlan(PlanGraph(GraphCapacity)) =>
      stop("LocalOriginalModelBoundsUnavailable")
    ModelPreparationPlan(PlanCompilation(issue)) => {
      self.retain_primary(CommandBusinessModelGraph(issue))
      stop("LocalOriginalModelCompilationUnavailable")
    }
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_model_compilation(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  prepared : @run_host.PreparedClientProgram,
  installations : Array[LocalModelHttpInstallationSettings],
  runtime : LocalPackagedRuntime,
  route : @local_host.NativeLocalModelRoute,
  environment : @checked.CheckEnvironment,
) -> Result[LocalCommandModelCompilation, LocalCommandModelPreparationIssue] raise ClientStop {
  guard @run_host.prepared_client_composed_infer_count(prepared) is Some(count) &&
    count > 0 else {
    stop("LocalOriginalModelUnavailable")
  }
  guard self.business is Some(business) &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_body is Some(@local_host.Program(borrow) as body) &&
    @initial_resources.preparation_body_borrow_value(borrow) is Some(original) &&
    physical_equal(original, prepared) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let occurrences = self.with_business_request(capture, () => {
    let occurrences = match
      @local_host.borrow_original_local_model_plan(
        parent,
        input,
        body,
        prepared,
        original => business.request_body = original,
      ) {
      Ok(value) => value
      Err(@local_host.ModelPlanBodyReturn(_)) =>
        stop("LocalRequestBodyReturnPending")
      Err(@local_host.ModelPlanRequest(issue)) => {
        self.retain_primary(CommandRequestPreparation(issue))
        stop("LocalRequestPreparationUnavailable")
      }
      Err(@local_host.ModelPlanUnavailable) =>
        stop("LocalOriginalModelUnavailable")
    }
    guard occurrences.length() == count else {
      stop("LocalOriginalModelUnavailable")
    }
    occurrences
  })
  let contracts = runtime.installed_contracts
  let limits = @run_host.client_local_model_task_limits()
  let select = match route {
    MockRoute => {
      guard self.project.bind(project => project.mock_declarations)
        is Some(mock) else {
        stop("LocalOriginalModelUnavailable")
      }
      occurrence => {
        mock
        .select_request_mock_model(occurrence, environment, () => {
          capture.configuration_in_original_read()
        })
        .map_err(message => ModelPreparationStop(message))
      }
    }
    OperatorRoute =>
      self.original_http_model_preparation(
        capture, installations, runtime, limits,
      )
    ConflictingRegistrations => stop("LocalOriginalModelUnavailable")
  }
  let has_source = @run_host.prepared_client_has_checked_sources(prepared)
  let plan = capture.prepare_original_model_compilation_plan(
    parent,
    input,
    occurrences,
    contracts,
    runtime.assets.result_policy,
    has_source,
    step => {
      self.with_business_request(capture, () => step()) catch {
        ClientStop(message) => Err(ModelPreparationStop(message))
      }
    },
    select,
    issue => ModelPreparationPlan(issue),
  )
  plan.map(plan => { program: prepared, plan, })
}

///|
fn LocalCommandPreparationOriginal::original_http_model_preparation(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  installations : Array[LocalModelHttpInstallationSettings],
  runtime : LocalPackagedRuntime,
  limits : @compiler_environment.ModelTaskLimits,
) -> ((@run_host.ClientInferOccurrence) -> Result[
  (
    @compiler_environment.ModelExecutionContract,
    @local_host.NativeLocalEffectModelProvider,
  ),
  LocalCommandModelPreparationIssue,
]) raise ClientStop {
  let configurations = match
    self.project.bind(project => project.portable_model) {
    Some(model) =>
      model.configurations.unwrap_or_else(() => {
        stop("LocalProjectBindingsUnavailable")
      })
    None => self.read_model_http_configurations(capture, installations, limits)
  }
  // A repeated checked occurrence can borrow only the execution selected
  // from its exact configuration and by the same Program.
  let slots = configurations.length().to_int64()
  let retained = local_host_metadata_price(
    local_host_metadata_units(2L + slots, 2L * slots + 2L, 2L, 0L),
  )
  local_host_metadata_prepare(retained, retained)
  let original_executions : Array[@local_host.NativeModelHttpExecution?] = Array::make(
    configurations.length(),
    None,
  )
  occurrence => {
    capture
    .prepare_native_model_occurrence_in_original_read(
      runtime.physical,
      configurations,
      occurrence,
      limits,
      originals=Some(original_executions),
      diagnostic_ceiling=Some(self.profile.diagnostic_ceiling),
    )
    .map_err(issue => ModelPreparationOccurrence(issue))
    .map(pair => (pair.0.execution_contract(), @local_host.HttpModel(pair.1)))
  }
}

///|
fn LocalCommandPreparationOriginal::model_compilation_transport_issue(
  self : Self,
  issue : @local_host.NativeClientModelHttpIssue,
) -> String {
  self.retain_primary(CommandBusinessModelHttp(issue))
  issue
  .egress_refusal_code()
  .unwrap_or_else(() => {
    local_model_http_installation_refusal("Installation", issue)
  })
}

///|
fn LocalCommandBusinessPreparation::configured_model_compilation(
  self : Self,
  prepared : @run_host.PreparedClientProgram,
) -> LocalCommandModelCompilation? raise ClientStop {
  guard self.model_compilation is Ok(Some(model)) else { return None }
  if !physical_equal(model.program, prepared) {
    stop("LocalBusinessOriginalUnavailable")
  }
  Some(model)
}
