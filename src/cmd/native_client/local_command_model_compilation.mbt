///|
// The ordinary Request owns the Graphs and Task compilation. The original
// Read owns the adopted Model material through dispatch or command cleanup.
priv struct LocalCommandModelCompilation {
  program : @run_host.PreparedClientProgram
  compilation : @run_host.ClientTaskCompilation
  occurrences : Array[@run_host.ClientInferOccurrence]
  graphs : Array[@run_host.ClientInferPlanGraph]
  bounds : Array[@infer.Limits]
  installations : Array[@local_host.NativeModelHttpInstallation]
}

///|
fn LocalCommandPreparationOriginal::read_model_http_configurations(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  installations : Array[LocalModelHttpInstallationSettings],
  limits : @compiler_environment.ModelTaskLimits,
) -> Array[@local_host.NativeModelHttpConfiguration] raise ClientStop {
  let slots = installations.length().to_int64()
  let retained = local_host_metadata_price(
    local_host_metadata_units(2L, slots + 1L, 3L, 0L),
  )
  local_host_metadata_prepare(retained, retained)
  installations.map(selected => {
    match
      capture.read_model_http_configuration_in_original_read(
        selected.files,
        selected.provider_id,
        selected.response_profile_cid,
        limits,
        execution_file=selected.execution_file,
        policy_file=selected.policy_file,
      ) {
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
  })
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
  let binding = @local_host.select_native_model_http_configuration(
    occurrence, configurations,
  ).unwrap_or_else(() => {
    self.retain_primary(CommandBusinessModelHttp(ForeignOriginal))
    stop("LocalModelHttpInstallationRefused")
  })
  let execution = match
    capture.prepare_model_http_execution_in_original_read(
      configurations[binding],
      occurrence,
      limits,
      original=original_executions[binding],
      saved~,
    ) {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      stop("LocalModelHttpExecutionRefused")
    }
  }
  if original_executions[binding] is None {
    original_executions[binding] = Some(execution)
  }
  execution
}

///|
fn LocalCommandPreparationOriginal::admit_configured_model_http_installation(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  execution : @local_host.NativeModelHttpExecution,
  occurrence : @run_host.ClientInferOccurrence,
  limits : @compiler_environment.Limits,
) -> @local_host.NativeModelHttpInstallation raise ClientStop {
  match
    capture.admit_model_http_installation_in_original_read(
      runtime,
      execution,
      occurrence,
      limits,
      self.profile.diagnostic_ceiling,
    ) {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      match issue {
        Egress(ClassificationDenied) =>
          stop("LocalModelHttpEgressClassificationDenied")
        Egress(UnknownClassification) =>
          stop("LocalModelHttpEgressUnknownClassification")
        _ => stop("LocalModelHttpInstallationRefused")
      }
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
    // Ordinary intake held the checked Program for normalization and authoring.
    // Switch to the SAME Request's funded Model Plan input before constructing
    // any occurrence/Graph inventory. Cleanup owns whichever borrow is live.
    match @local_host.return_native_client_submitted_request_body(body) {
      Err(_) => stop("LocalRequestBodyReturnPending")
      Ok(_) => business.request_body = None
    }
    let model_body = match
      @local_host.borrow_native_client_model_plan_input(parent, input) {
      Err(issue) => {
        self.retain_primary(CommandRequestPreparation(issue))
        stop("LocalRequestPreparationUnavailable")
      }
      Ok(value) => value
    }
    business.request_body = Some(model_body)
    guard model_body is @local_host.Program(model_input) &&
      @initial_resources.preparation_body_borrow_value(model_input)
      is Some(model_program) &&
      physical_equal(model_program, prepared) &&
      @run_host.prepared_client_composed_infer_occurrences(model_program)
      is Some(occurrences) &&
      occurrences.length() == count else {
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
  let mut selected = None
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
  for index, occurrence in occurrences {
    let execution = self.select_model_http_execution_in_original_read(
      capture, occurrence, configurations, original_executions, limits,
    )
    let installed = match
      capture.admit_model_http_installation_in_original_read(
        runtime.physical,
        execution,
        occurrence,
        limits.bodies,
        self.profile.diagnostic_ceiling,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.retain_primary(CommandBusinessModelHttp(issue))
        match issue {
          Egress(ClassificationDenied) =>
            stop("LocalModelHttpEgressClassificationDenied")
          Egress(UnknownClassification) =>
            stop("LocalModelHttpEgressUnknownClassification")
          _ => stop("LocalModelHttpInstallationRefused")
        }
      }
    }
    self.with_business_request(capture, () => {
      let (graph, limits) = match
        @local_host.prepare_native_model_request_graph(
          parent,
          input,
          occurrence,
          execution,
          contracts,
          if index == 0 {
            count
          } else {
            0
          },
          has_source,
        ) {
        Ok(value) => value
        Err(@local_host.GraphPlan(issue)) => {
          self.retain_primary(CommandBusinessModelGraph(issue))
          stop("LocalOriginalModelGraphUnavailable")
        }
        Err(@local_host.GraphBounds(issue)) => {
          self.retain_primary(CommandBusinessModel(@local_host.Model(issue)))
          stop("LocalOriginalModelBoundsUnavailable")
        }
        Err(@local_host.GraphCapacity) =>
          stop("LocalOriginalModelBoundsUnavailable")
      }
      if selected is None {
        selected = Some(
          (Array(capacity=count), Array(capacity=count), Array(capacity=count)),
        )
      }
      let (graphs, providers, bounds) = selected.unwrap()
      graphs.push(graph)
      providers.push(installed)
      bounds.push(limits)
    })
  }
  let (graphs, providers, bounds) = selected.unwrap()
  // Validate the installed originals while this command's Read is still
  // entered. The Request compiler suspends that Read for its original borrow.
  if !@local_host.native_model_http_output_policies_match(
      capture, providers, graphs,
    ) {
    self.retain_primary(CommandBusinessModelHttp(ForeignOriginal))
    stop("LocalModelHttpInstallationRefused")
  }
  self.with_business_request(capture, () => {
    let compilation = @local_host.compile_native_model_request(
      parent, input, graphs, contracts,
    ) catch {
      issue => {
        self.retain_primary(CommandBusinessModelGraph(issue))
        stop("LocalOriginalModelCompilationUnavailable")
      }
    }
    Some({
      program: prepared,
      compilation,
      occurrences,
      graphs,
      bounds,
      installations: providers,
    })
  })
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
