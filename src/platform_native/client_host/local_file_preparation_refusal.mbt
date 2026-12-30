///|
/// Only a decision on the checked inputs can close an awaiting Submission.
/// A missing original, read, authorization or return acknowledgement is not
/// a negative answer. Keep those failures on the caller's existing path.
pub fn NativeLocalFilePreparationIssue::submission_refusal(
  self : Self,
) -> (String, String)? {
  match self {
    AcquisitionDeferred => {
      let code = "ClientProgramRejected"
      Some((code, @host.client_submit_problem_classification(code)))
    }
    AcquisitionUnsupported | MissingQueryContracts => unsupported_source_plan()
    ResidentInstallationCapacity(issue) =>
      native_local_source_installation_problem(issue)
    Capacity => source_preparation_limit()
    Requirement(issue) => source_query_refusal(issue)
    DeclarationRow(issue) | AcquisitionRow(issue) | SelectionRow(issue) =>
      source_row_preparation_refusal(issue)
    WholeCapacity(issue) | Capture(_, Plan(issue)) =>
      managed_source_plan_refusal(issue)
    FileInputs(
      NativeFileSourceSelection(issue)
      | NativeFileWholeConstruction(issue)
      | NativeFileQueryContracts(issue),
    )
    | Capture(_, Limits(issue) | Module(issue)) =>
      source_program_plan_refusal(issue)
    OriginalUnavailable
    | InputOriginalUnavailable
    | Authority(_)
    | Selection
    | Installation
    | Layout
    | Environment
    | LocalIcebergUnsupported(_)
    | Publication(_)
    | Funding => None
  }
}

///|
/// Keep Model preparation's established retry and diagnostic decisions. A
/// checked input that this capture path cannot supply is a final refusal.
pub fn NativeLocalFileModelPreparationIssue::submission_refusal(
  self : Self,
) -> (String, String)? {
  match self {
    ModelFileSource(AcquisitionUnsupported as issue) =>
      issue.submission_refusal()
    ModelFileModule(issue) => issue.model_module_preparation_refusal()
    _ => None
  }
}

///|
/// The Request can also refuse the plan during its final handoff. A failed
/// body return does not certify the handoff, even if the plan was rejected.
pub fn NativeLocalComputationRequestIssue::submission_refusal(
  self : Self,
) -> (String, String)? {
  match self {
    ComputationCaptureRequest(Run(issue))
    | ComputationValuesRequest(Run(issue))
    | ComputationTerminalRequest(TerminalRequestRun(issue)) =>
      managed_source_plan_refusal(issue)
    ComputationValuesRequest(Limits(issue) | Plan(issue))
    | ComputationTerminalRequest(
      TerminalRequestLimits(issue)
      | TerminalRequestGraph(issue)
      | TerminalRequestCompilation(issue),
    ) => source_program_plan_refusal(issue)
    ComputationTerminalRequest(TerminalRequestCeiling) =>
      source_preparation_limit()
    ComputationCaptureRequest(BodyReturn(_))
    | ComputationTerminalRequest(
      TerminalRequestOriginal
      | TerminalRequestBodyReturn(_)
      | TerminalRequestBody(_)
      | TerminalRequestPlan
      | TerminalRequestComplete(_),
    ) => None
  }
}

///|
fn source_preparation_limit() -> (String, String)? {
  Some(("ACTQL_E_EXECUTION_LIMIT", "implementation_limit"))
}

///|
fn unsupported_source_plan() -> (String, String)? {
  let code = "ClientProgramUnsupported"
  Some((code, @host.client_submit_problem_classification(code)))
}

///|
fn source_program_plan_refusal(
  issue : @local.ClientRequestProgramPlanIssue,
) -> (String, String)? {
  match issue {
    Installed(cause) => managed_source_plan_refusal(cause)
    ModelQuery(cause) | ContentQuery(cause) => source_query_refusal(cause)
    ModelSource(cause) | ContentSource(cause) =>
      source_row_preparation_refusal(cause)
    CapacityExceeded(_) | Preparation(SnapshotCapacityExceeded(_, _)) =>
      source_preparation_limit()
    Preparation(Capacity(Resource(cause)) | Initial(Resource(cause))) =>
      native_local_source_installation_problem(cause)
    Construction(TaskGraph(UnsupportedGraph))
    | ModelGraph(UnsupportedProgram | Serialization(UnsupportedGraph)) =>
      unsupported_source_plan()
    TaskCompilation(Graph(issue)) =>
      checked_task_graph_preparation_refusal(issue)
    _ => None
  }
}

///|
fn checked_task_graph_preparation_refusal(
  issue : @host.ClientTaskPlanGraphIssue,
) -> (String, String)? {
  match issue {
    UnsupportedGraph => unsupported_source_plan()
    ContractMismatch => confirmed_compilation_failure()
    _ => None
  }
}

///|
fn confirmed_compilation_failure() -> (String, String)? {
  let code = "ACTQL_E_PREPARATION_FAILED"
  Some((code, @host.client_submit_problem_classification(code)))
}

///|
fn managed_source_plan_refusal(
  issue : @local.ClientInstalledManagedRunIssue,
) -> (String, String)? {
  if @local.ClientLocalRequirementsIssue::SequencePreparation(issue).initial_input_refusal()
    is Some(refusal) {
    return Some(refusal.problem())
  }
  match issue {
    SourceAcquisition(_)
    | SourceRoute(_)
    | SourceInputUnavailable(_, _)
    | Unsupported
    | Sequence(_) => unsupported_source_plan()
    InsufficientCapacity | MetadataCapacityUnavailable =>
      source_preparation_limit()
    Ledger(cause) | Resource(Resource(cause)) | Preparation(Resource(cause)) =>
      native_local_source_installation_problem(cause)
    RuntimeFragmentWorkLimit(_, _)
    | ForeignOriginal
    | AlreadyBound
    | Retired
    | CleanupPending
    | Resource(_)
    | Preparation(_)
    | ModelRead(_)
    | ModelLayout(_)
    | SerializationPrefix(_)
    | ComputeStartup(_)
    | DependencyInventory(_) => None
  }
}

///|
fn source_query_refusal(
  issue : @local.ClientLocalQueryIssue,
) -> (String, String)? {
  match issue {
    Requirement(
      Requirement(ForeignProgram)
      | Sequence(
        ForeignPipeline
        | ForeignParameters
        | ForeignReceipt
        | CaptureNotRetained
        | Execution(_)
        | ReceiptAdmission(_),
      ),
    ) => None
    Sequences | MissingStage | Requirement(_) => unsupported_source_plan()
  }
}

///|
fn source_row_preparation_refusal(
  issue : @rows.RowHostIssue,
) -> (String, String)? {
  match issue {
    Physical(cause) | PhysicalCapacity({ dimension: cause, .. }) =>
      native_local_source_installation_problem(cause)
    InvalidSpecification
    | Declaration(_)
    | InvalidContracts
    | Candidate
    | Selection
    | Source(
      UndeclaredSource
      | InvalidInputSchema
      | MissingField(_)
      | UnexpectedField(_),
    ) => unsupported_source_plan()
    _ => None
  }
}
