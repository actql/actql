///|
// Reuse the opt-in recorder before the original Work's failure projection.
// Stage 15 is scheduled work; stage 16 is the completed Work's Effect handoff.
fn observe_native_model_effect_resume_failure(
  stage : Int32,
  failure : Error,
) -> Unit {
  if failure is NativeLocalEffectPreviewIssue::Stage(_, Some(issue)) {
    observe_native_effect_proposal_failure(issue)
    return
  }
  let reason = match failure {
    NativeLocalFileEffectModelIssue::WorkUnavailable => 1
    NativeLocalFileEffectModelIssue::PlanUnavailable => 2
    NativeLocalFileEffectModelIssue::Input(_) => 3
    NativeLocalFileEffectModelIssue::SourceUnit(_) => 4
    NativeLocalFileEffectModelIssue::UnitInvocation(issue) =>
      32 + native_whole_model_invocation_reason(issue)
    NativeLocalFileEffectModelIssue::Step(_, ForeignOriginal) => 6
    NativeLocalFileEffectModelIssue::Step(_, Encoding) => 7
    NativeLocalFileEffectModelIssue::Step(_, Model(Model(OutputIdentity))) => 8
    NativeLocalFileEffectModelIssue::Step(_, Model(Model(Ledger(_)))) => 9
    NativeLocalFileEffectModelIssue::Step(_, _) => 10
    NativeLocalDirectFileEffectIssue::Evidence(Content(TerminalContentCurrent)) =>
      11
    NativeLocalDirectFileEffectIssue::Evidence(Content(TerminalContentStore(_))) =>
      12
    NativeLocalDirectFileEffectIssue::Evidence(
      Content(TerminalContentGeneration(ForeignInput)),
    ) => 13
    NativeLocalDirectFileEffectIssue::Evidence(
      Content(TerminalContentGeneration(PolicyMismatch)),
    ) => 14
    NativeLocalDirectFileEffectIssue::Evidence(
      Content(TerminalContentGeneration(_)),
    ) => 15
    NativeLocalDirectFileEffectIssue::Evidence(Content(_)) => 16
    NativeLocalDirectFileEffectIssue::Evidence(Installed(_)) => 17
    NativeLocalDirectFileEffectIssue::Evidence(_) => 18
    NativeLocalDirectFileEffectIssue::Review(Unavailable) => 19
    NativeLocalDirectFileEffectIssue::Review(Persistence(_)) => 20
    NativeLocalEffectPreviewIssue::_ => 21
    NativeLocalEffectProposalStop::Unavailable => 22
    NativeLocalEffectProposalStop::ResultUnavailable => 23
    NativeLocalEffectProposalStop::ImportsUnavailable => 24
    NativeLocalEffectProposalStop::InvocationUnavailable => 25
    NativeLocalDirectFileEffectIssue::Execution(_) => 26
    NativeLocalDirectFileEffectIssue::Target(_) => 27
    NativeLocalFileEffectModelIssue::Work(_) => 28
    _ => 63
  }
  native_model_dependency_failure(stage, reason)
}

///|
// The generic proposal stops discard these constructors. Record the first
// one before projection, without passing any of its payload to the recorder.
fn observe_native_effect_proposal_failure(
  issue : NativeLocalEffectProposalIssue,
) -> Unit {
  let reason = match issue {
    Managed(_) => 1
    Capture(_) => 2
    Proposal(_) => 3
    ManagedExport(_) => 4
    ManagedPublicExport(_) => 5
    Completed(_) => 6
    Keyed(_) => 7
    Source(_) => 8
    Definition(_) => 9
    Artifact(_) => 10
    UnitPublication(_) => 11
    Dependency(_) => 12
    Manifest(_) => 13
    PreviewSource(_) => 14
    PreviewIdentity(_) => 15
    PreviewBody(_) => 16
    PreviewBinding(_) => 17
    PreviewDispatch(_) => 18
    PreviewKeys(_) => 19
    PreviewPlan(_) => 20
    CapturedSource(_) => 21
    LocalSource(_) => 22
    Inventory(_) => 23
    PublicExport(_) => 24
    PublicManifest(_) => 25
    PublicReceipt(_) => 26
    PublicBindings(_) => 27
    PublicNormalization(_) => 28
    PublicCapture(_) => 29
    HostExecution(_) => 30
    ImportObservation(_) => 31
    Imports(_) => 32
    PolicyDependency(_) => 33
    Preview(_) => 34
  }
  native_model_dependency_failure(17, reason)
}

///|
fn observe_native_model_unit_observation_failure(
  issue : @host.ClientEffectAcquiredEvidenceIssue,
) -> Unit {
  if issue is Invocation(cause) {
    native_model_dependency_failure(
      18,
      native_whole_model_invocation_reason(cause),
    )
  }
}

///|
// The Unit observation and acquisition can both report Source. Keep the
// closed constructor and its origin before the common public projection.
fn observe_native_model_unit_acquisition_failure(
  issue : @host.ClientEffectAcquiredEvidenceIssue,
) -> Unit {
  let reason = match issue {
    Invocation(cause) => 8 + native_whole_model_invocation_reason(cause)
    Relation(WrongEvidence) => 17
    Relation(WrongScope) => 18
    Relation(WrongRetention) => 19
    Relation(KeySetRole(_, _)) => 20
    Relation(KeySetArity(_)) => 21
    Relation(KeySetContract(_, _)) => 22
    Relation(KeySetOrder(_, _, _)) => 23
    Relation(Encoding) => 24
    Relation(Contract(_)) => 25
    Dependency(MissingUnit) => 26
    Dependency(MissingDependency) => 27
    Dependency(Encoding(_)) => 28
    Dependency(ForeignBody) => 29
    Dependency(BudgetExceeded) => 30
  }
  native_model_dependency_failure(18, reason)
}

///|
fn observe_native_model_unit_funding_failure(
  issue : NativeLocalEffectProposalIssue,
) -> Unit {
  let reason = match issue {
    Managed(Preparation(Resource(RetentionLimit))) => 31
    Managed(Preparation(Resource(ExecutionLimit))) => 32
    Managed(InsufficientCapacity) => 33
    Managed(_) => 34
    _ => return
  }
  native_model_dependency_failure(18, reason)
}

///|
// Stage 19 is the first Lookup left loan, before activation. Read the original
// rejection before the Native Effect path projects it to the public refusal.
fn observe_native_model_keyed_left_preparation_failure(
  issue : @host.ClientModelKeyedLeftPreparationIssue,
) -> Unit {
  let reason = match issue {
    LeftRunInputs(ForeignRun) => 1
    LeftProducer => 2
    LeftInstalledOwner => 3
    LeftRunInputs(Resource(_)) => 4
    LeftRunInputs(InvalidBootstrap) => 5
  }
  native_model_dependency_failure(19, reason)
}
