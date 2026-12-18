///|
// The ordinary Request owns the Graphs and Task compilation. The original
// Read owns the adopted Model material through dispatch or command cleanup.
priv struct LocalCommandModelCompilation {
  program : @run_host.PreparedClientProgram
  plan : @local_host.NativeLocalModelCompilationPlan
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
      stop("LocalModelHttpInstallationRefused")
    }
  }
}

///|
// Select the exact Task before the original Read binds its execution. A
// repeated occurrence borrows only its selected configuration's first
// execution, with the original owner and contract checked by the Read.
fn LocalCommandPreparationOriginal::select_model_http_execution_in_original_read(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  occurrence : @run_host.ClientInferOccurrence,
  configurations : Array[@local_host.NativeModelHttpConfiguration],
  original_executions : Array[@local_host.NativeModelHttpExecution?],
  limits : @compiler_environment.ModelTaskLimits,
  saved~ : @compiler_environment.ModelExecutionContract? = None,
) -> @local_host.NativeModelHttpExecution raise ClientStop {
  guard @run_host.client_infer_occurrence_model_task_cid(occurrence) is Some(_) else {
    stop("LocalOriginalModelUnavailable")
  }
  match
    capture.select_original_model_http_execution(
      occurrence,
      configurations,
      limits,
      originals=Some(original_executions),
      saved~,
    ) {
    Ok(value) => value
    Err(ModelHttpSelection) => {
      self.retain_primary(CommandBusinessModelHttp(ForeignOriginal))
      stop("LocalModelHttpInstallationRefused")
    }
    Err(ModelHttpBinding(issue)) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      stop("LocalModelHttpExecutionRefused")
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
) -> LocalCommandModelCompilation? raise ClientStop {
  let count = @run_host.prepared_client_composed_infer_count(prepared).unwrap_or_else(() => {
      stop("LocalOriginalModelUnavailable")
    },
  )
  if count == 0 {
    return None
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
  let limits = local_project_mock_task_limits()
  let configurations = match
    self.project.bind(project => project.portable_model) {
    Some(model) =>
      model.configurations.unwrap_or_else(() => {
        stop("LocalProjectBindingsUnavailable")
      })
    None => self.read_model_http_configurations(capture, installations, limits)
  }
  let has_source = @run_host.prepared_client_has_checked_sources(prepared)
  // Keep one first execution original per selected configuration. A
  // repeated occurrence can borrow only through that configuration's exact
  // same-Program and execution-contract check.
  let slots = configurations.length().to_int64()
  let retained = local_host_metadata_price(
    local_host_metadata_units(2L + slots, 2L * slots + 2L, 2L, 0L),
  )
  local_host_metadata_prepare(retained, retained)
  let original_executions : Array[@local_host.NativeModelHttpExecution?] = Array::make(
    configurations.length(),
    None,
  )
  let plan = capture.prepare_original_model_compilation_plan(
    parent,
    input,
    occurrences,
    contracts,
    has_source,
    step => {
      self.with_business_request(capture, () => step()) catch {
        ClientStop(message) => Err(message)
      }
    },
    occurrence => {
      let execution = self.select_model_http_execution_in_original_read(
        capture, occurrence, configurations, original_executions, limits,
      ) catch {
        ClientStop(message) => return Err(message)
      }
      capture
      .admit_model_http_installation_in_original_read(
        runtime.physical,
        execution,
        occurrence,
        limits.bodies,
        self.profile.diagnostic_ceiling,
      )
      .map_err(issue => self.model_compilation_transport_issue(issue))
      .map(installed => (execution.execution_contract(), installed))
    },
    issue => {
      match issue {
        @local_host.GraphPlan(original) => {
          self.retain_primary(CommandBusinessModelGraph(original))
          "LocalOriginalModelGraphUnavailable"
        }
        @local_host.GraphBounds(original) => {
          self.retain_primary(CommandBusinessModel(@local_host.Model(original)))
          "LocalOriginalModelBoundsUnavailable"
        }
        @local_host.GraphCapacity => "LocalOriginalModelBoundsUnavailable"
      }
    },
    issue => self.model_compilation_transport_issue(issue),
    issue => {
      self.retain_primary(CommandBusinessModelGraph(issue))
      "LocalOriginalModelCompilationUnavailable"
    },
  )
  match plan {
    Err(message) => stop(message)
    Ok(plan) => Some({ program: prepared, plan, })
  }
}

///|
fn LocalCommandPreparationOriginal::model_compilation_transport_issue(
  self : Self,
  issue : @local_host.NativeClientModelHttpIssue,
) -> String {
  self.retain_primary(CommandBusinessModelHttp(issue))
  match issue {
    Egress(ClassificationDenied) => "LocalModelHttpEgressClassificationDenied"
    Egress(UnknownClassification) => "LocalModelHttpEgressUnknownClassification"
    _ => "LocalModelHttpInstallationRefused"
  }
}

///|
fn LocalCommandBusinessPreparation::configured_model_compilation(
  self : Self,
  prepared : @run_host.PreparedClientProgram,
) -> LocalCommandModelCompilation? raise ClientStop {
  guard self.model_compilation is Some(model) else { return None }
  if !physical_equal(model.program, prepared) {
    stop("LocalBusinessOriginalUnavailable")
  }
  Some(model)
}
