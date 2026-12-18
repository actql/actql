///|
// The File Model path uses the original admitted Whole inputs and exact
// Project locators. Reject an unsupported Query before installing a module.
fn[I] prepare_local_native_model_file_request_module(
  control : LocalCommandPreparationOriginal,
  parent : @local_values.ClientRequestPreparation[I],
  input : I,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @run_host.ClientTaskCompilation,
  sources : @local_host.NativeLocalDeclaredFileSources,
  contracts : @local_values.ClientInstalledSequenceContracts,
  providers : Int32,
  component_factory : ((
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local_compute.ManagedProvider)?,
  components_factory : ((
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local_compute.ManagedProvider)?,
) -> (@local_values.ClientInstalledManagedCapturePlan, LocalCommandFileSources) raise ClientStop {
  let source_inputs = Ok(
    @local_values.reserve_request_model_file_source_inputs(
      parent, input, request,
    ),
  ) catch {
    issue => Err(CommandBusinessQueryPlan(issue))
  }
  let (direct, originals) = local_command_query_preparation_result(
    control, source_inputs, "LocalSourceInputSelectionUnavailable",
  )
  if originals.is_empty() {
    stop("LocalModelHttpSourcePlanUnavailable")
  }
  let (sources, capacities, transport, executing) = match
    @local_host.collect_native_local_whole_file_inputs(
      prepared, sources, contracts, direct, originals,
    ) {
    Ok(value) => value
    Err(issue) => local_command_file_preparation_failure(control, issue)
  }
  let module_result = Ok(
    @local_values.prepare_request_model_capture_module(
      parent,
      input,
      request,
      compiled,
      definition,
      compilation,
      [],
      "",
      "",
      transport,
      executing,
      contracts,
      true,
      providers,
      native_request_provider_factory,
      whole_sources=capacities,
      component_factory~,
      components_factory~,
    ),
  ) catch {
    issue => Err(CommandBusinessModelGraph(issue))
  }
  let selected = local_command_query_preparation_result(
    control, module_result, "LocalOriginalModelModuleUnavailable",
  )
  (selected, WholeSet(sources))
}

///|
// Preserve the actual typed primary before its stable public stage projection.
// No Source body, credential, path or opaque original is stringified here.
fn[T] local_command_query_preparation_result(
  control : LocalCommandPreparationOriginal,
  result : Result[T, LocalCommandPreparationIssue],
  message : String,
) -> T raise ClientStop {
  match result {
    Ok(value) => value
    Err(issue) => {
      control.retain_primary(issue)
      stop(message)
    }
  }
}

///|
// Project common preparation failures into the original CLI diagnostics.
fn[T] local_command_file_preparation_failure(
  control : LocalCommandPreparationOriginal,
  issue : @local_host.NativeLocalFilePreparationIssue,
) -> T raise ClientStop {
  match issue {
    Installation => stop("InvalidLocalDeclaredFileSourceInstallation")
    Layout => stop("LocalCommandPreparationLayoutUnavailable")
    Funding => stop("LocalCommandPreparationLayoutUnavailable")
    OriginalUnavailable => stop("LocalDeclaredFileSourceOriginalUnavailable")
    InputOriginalUnavailable => stop("LocalBusinessOriginalUnavailable")
    Environment | Publication(_) => stop("InvalidProjectBindings")
    Authority(issue) => stop(local_host_issue(issue))
    Selection => stop("LocalSourceInputSelectionUnavailable")
    MissingQueryContracts => stop("LocalQueryContractsNotInstalled")
    Capacity => stop("LocalSourceCapacityUnavailable")
    Requirement(issue) => {
      control.retain_primary(CommandBusinessQueryRequirement(issue))
      stop("LocalSourceRequirementUnavailable")
    }
    DeclarationRow(issue) => {
      control.retain_primary(CommandBusinessQueryRow(issue))
      stop("InvalidLocalDeclaredFileSourceInstallation")
    }
    SelectionRow(issue) => {
      control.retain_primary(CommandBusinessQueryRow(issue))
      stop("LocalSourceInputSelectionUnavailable")
    }
    AcquisitionRow(issue) => {
      control.retain_primary(CommandBusinessQueryRow(issue))
      stop("LocalSourceAcquisitionUnavailable")
    }
    WholeCapacity(issue) => {
      control.retain_primary(CommandBusinessQueryCapture(issue))
      stop("LocalSourceWholeCapacityUnavailable")
    }
    FileInputs(issue) => {
      let (primary, message) = match issue {
        @local_values.NativeFileSourceSelection(primary) =>
          (primary, "LocalSourceInputSelectionUnavailable")
        @local_values.NativeFileWholeConstruction(primary) =>
          (primary, "LocalSourceWholeConstructionUnavailable")
        @local_values.NativeFileQueryContracts(primary) =>
          (primary, "LocalSourceContractsUnavailable")
      }
      control.retain_primary(CommandBusinessQueryPlan(primary))
      stop(message)
    }
    Capture(whole, issue) => {
      let (primary, message) = match issue {
        @local_values.Plan(issue) =>
          (
            CommandBusinessQueryCapture(issue),
            if whole {
              "LocalSourceWholePlanUnavailable"
            } else {
              "LocalSourcePlanUnavailable"
            },
          )
        @local_values.Limits(issue) =>
          (CommandBusinessQueryPlan(issue), "LocalCompilerLimitsUnavailable")
        @local_values.Module(issue) =>
          (CommandBusinessQueryPlan(issue), "LocalModulePreparationUnavailable")
      }
      control.retain_primary(primary)
      stop(message)
    }
  }
}
