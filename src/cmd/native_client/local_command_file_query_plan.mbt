///|
// The Model path uses the original admitted Whole inputs. Reject an
// unsupported Query before installing a module.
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
  managed_root : String?,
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
  site_readers~ : @local_host.NativeLocalRequestSourceReaders?,
) -> @local_values.ClientInstalledManagedCapturePlan raise ClientStop {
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
      managed_root~,
      site_readers~,
    ) {
    Ok(selected) => selected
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
  match issue {
    Installation => stop("InvalidLocalDeclaredFileSourceInstallation")
    Layout => stop("LocalCommandPreparationLayoutUnavailable")
    Funding => stop("LocalCommandPreparationLayoutUnavailable")
    OriginalUnavailable => stop("LocalDeclaredFileSourceOriginalUnavailable")
    InputOriginalUnavailable => stop("LocalBusinessOriginalUnavailable")
    Environment | Publication(_) => stop("InvalidProjectBindings")
    LocalIcebergUnsupported(_) =>
      stop(
        @run_host.client_project_local_files_issue_code(
          @run_host.LocalIcebergUnsupported,
        ),
      )
    Authority(issue) => stop(local_host_issue(issue))
    Selection => stop("LocalSourceInputSelectionUnavailable")
    MissingQueryContracts => stop("LocalQueryContractsNotInstalled")
    AcquisitionDeferred | AcquisitionUnsupported =>
      stop("LocalSourceAcquisitionUnavailable")
    Capacity | ResidentInstallationCapacity(_) =>
      stop("LocalSourceCapacityUnavailable")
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
