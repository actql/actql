///|
// Lend the same Runtime's contracts to its original Model source module.
fn[I] prepare_local_native_model_file_request_module(
  control : LocalCommandPreparationOriginal,
  file : @local_host.NativeLocalFileRun,
  parent : @local_values.ClientRequestPreparation[I],
  input : I,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @run_host.ClientTaskCompilation,
  source : @local_host.NativeLocalModelSource,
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
  readers~ : @local_host.NativeLocalRequestSourceReaders?,
  query_contracts~ : (String, String)?,
) -> Result[
  @local_values.ClientInstalledManagedCapturePlan,
  @local_host.NativeLocalRunAdoptionIssue[ClientStop],
] raise ClientStop {
  match
    file.prepare_original_local_file_model_module(
      parent,
      input,
      prepared,
      request,
      compiled,
      definition,
      compilation,
      source,
      contracts,
      providers,
      component_factory,
      components_factory,
      readers~,
      query_contracts~,
    ) {
    Ok(selected) => Ok(selected)
    Err(issue) if issue.submission_refusal() is Some(problem) =>
      Err(AcquisitionRefused(problem))
    Err(ModelFileSourceSelection(issue)) => {
      control.retain_primary(CommandBusinessQueryPlan(issue))
      stop("LocalSourceInputSelectionUnavailable")
    }
    Err(ModelFileSourceMissing) => stop("LocalModelHttpSourcePlanUnavailable")
    Err(ModelFileSource(issue)) =>
      local_command_file_preparation_failure(control, issue)
    Err(ModelFileInstallationCapacity(_)) =>
      stop("LocalSourceCaptureCapacityUnavailable")
    Err(ModelFileModule(issue)) => {
      control.retain_primary(CommandBusinessModelGraph(issue))
      stop("LocalOriginalModelModuleUnavailable")
    }
  }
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
  let (primary, message) = local_file_issue_detail(issue)
  if primary is Some(cause) {
    control.retain_primary(cause)
  }
  stop(message)
}

///|
fn local_recovered_file_issue(
  issue : @local_host.NativeLocalFilePreparationIssue,
) -> LocalCommandPreparationIssue {
  let (primary, message) = local_file_issue_detail(issue)
  primary.unwrap_or(CommandApplication(message))
}

///|
fn local_file_issue_detail(
  issue : @local_host.NativeLocalFilePreparationIssue,
) -> (LocalCommandPreparationIssue?, String) {
  match issue {
    Installation => (None, "InvalidLocalDeclaredFileSourceInstallation")
    Layout => (None, "LocalCommandPreparationLayoutUnavailable")
    Funding => (None, "LocalCommandPreparationLayoutUnavailable")
    OriginalUnavailable => (None, "LocalDeclaredFileSourceOriginalUnavailable")
    InputOriginalUnavailable => (None, "LocalBusinessOriginalUnavailable")
    Environment => (None, "InvalidProjectBindings")
    Publication(issue) =>
      (Some(CommandProjectMock(Publication(issue))), "InvalidProjectBindings")
    LocalIcebergUnsupported(_) =>
      (
        None,
        @run_host.client_project_local_files_issue_code(
          @run_host.LocalIcebergUnsupported,
        ),
      )
    Authority(issue) => (None, local_host_issue(issue))
    Selection => (None, "LocalSourceInputSelectionUnavailable")
    MissingQueryContracts => (None, "LocalQueryContractsNotInstalled")
    AcquisitionDeferred | AcquisitionUnsupported =>
      (None, "LocalSourceAcquisitionUnavailable")
    Capacity | ResidentInstallationCapacity(_) =>
      (None, "LocalSourceCapacityUnavailable")
    Requirement(issue) =>
      (
        Some(CommandBusinessQueryRequirement(issue)),
        "LocalSourceRequirementUnavailable",
      )
    DeclarationRow(issue) =>
      (
        Some(CommandBusinessQueryRow(issue)),
        "InvalidLocalDeclaredFileSourceInstallation",
      )
    SelectionRow(issue) =>
      (
        Some(CommandBusinessQueryRow(issue)),
        "LocalSourceInputSelectionUnavailable",
      )
    AcquisitionRow(issue) =>
      (
        Some(CommandBusinessQueryRow(issue)),
        "LocalSourceAcquisitionUnavailable",
      )
    WholeCapacity(issue) =>
      (
        Some(CommandBusinessQueryCapture(issue)),
        "LocalSourceWholeCapacityUnavailable",
      )
    FileInputs(issue) => {
      let (primary, message) = match issue {
        @local_values.NativeFileSourceSelection(primary) =>
          (primary, "LocalSourceInputSelectionUnavailable")
        @local_values.NativeFileWholeConstruction(primary) =>
          (primary, "LocalSourceWholeConstructionUnavailable")
        @local_values.NativeFileQueryContracts(primary) =>
          (primary, "LocalSourceContractsUnavailable")
      }
      (Some(CommandBusinessQueryPlan(primary)), message)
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
      (Some(primary), message)
    }
  }
}
