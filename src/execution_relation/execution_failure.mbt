///|
pub(all) enum RuntimeFragmentFailureStage {
  Material
  Candidate
  Admission
  Runtime
}

///|
pub fn runtime_fragment_failure_stage(
  issue : RuntimeFragmentIssue,
) -> RuntimeFragmentFailureStage {
  match issue {
    Material(_) => Material
    Candidate(_) => Candidate
    Admission(_) => Admission
    Runtime(_) => Runtime
  }
}

///|
pub(all) enum BoundedProviderFailure {
  InvalidExecution
  Completion(TrustedOutputIssue)
  Execution(@bounded.Issue)
}

///|
pub fn BoundedProviderFailure::diagnostic_name(self : Self) -> String {
  match self {
    InvalidExecution => "bounded.invalid_execution"
    Completion(InvalidLimits) => "bounded.completion.invalid_limits"
    Completion(Limit) => "bounded.completion.limit"
    Completion(InvalidTarget) => "bounded.completion.invalid_target"
    Completion(NotRetained) => "bounded.completion.not_retained"
    Completion(Unverified) => "bounded.completion.unverified"
    Completion(ForeignOutput) => "bounded.completion.foreign_output"
    Completion(ForeignInputs) => "bounded.completion.foreign_inputs"
    Execution(@bounded.InvalidQuantum) => "bounded.execution.invalid_quantum"
    Execution(@bounded.ForeignToken) => "bounded.execution.foreign_token"
    Execution(@bounded.ConcurrentResume) =>
      "bounded.execution.concurrent_resume"
    Execution(@bounded.Terminal) => "bounded.execution.terminal"
    Execution(@bounded.InvalidKernelReport) =>
      "bounded.execution.invalid_kernel_report"
    Execution(@bounded.CounterOverflow) => "bounded.execution.counter_overflow"
    Execution(@bounded.NotStopped) => "bounded.execution.not_stopped"
  }
}

///|
pub(all) enum ClientSerializationInputIssue {
  ForeignInput
  InputUnavailable
  RepresentationUnavailable
  InvalidRow
  RowLimit
  ProfileMismatch
  InputOrderUnfulfilled
  Encoding(@publication.ContentSerializationIssue)
}

///|
pub fn ClientSerializationInputIssue::diagnostic_name(self : Self) -> String {
  match self {
    ForeignInput => "serialization.input.foreign"
    InputUnavailable => "serialization.input.unavailable"
    RepresentationUnavailable =>
      "serialization.input.representation_unavailable"
    InvalidRow => "serialization.input.invalid_row"
    RowLimit => "serialization.row_limit"
    ProfileMismatch => "serialization.input.profile_mismatch"
    InputOrderUnfulfilled => "serialization.input.order_unfulfilled"
    Encoding(cause) => cause.diagnostic_name()
  }
}

///|
/// Convenience summary only. Input indexes and step indexes remain distinct;
/// callers can also match the full typed error tree without losing the cause.
pub(all) enum SequenceFailureKind {
  InvalidLimits
  InputOwnership
  InputSet
  InputEvidencePending(Int32)
  InputRepresentationRequired(Int32)
  InputLimit
  InputKey(Int32)
  InputScore(Int32)
  Wiring
  Capture(Int32)
  Rows(Int32)
  Store
  OrderedContext(Int32)
  FragmentContext(Int32)
  MissingFragmentContext(Int32)
  MixedExecutionConfiguration
  UnsupportedRowComparison(Int32)
  BoundedProvider(Int32)
}

///|
pub fn sequence_failure_kind(issue : SequenceRunIssue) -> SequenceFailureKind {
  match issue {
    InvalidLimits => InvalidLimits
    InputOwnership => InputOwnership
    InputSet => InputSet
    InputExecutionEvidencePending(i) => InputEvidencePending(i)
    InputRepresentationRequired(i) => InputRepresentationRequired(i)
    InputLimit => InputLimit
    InputKey(i, _) => InputKey(i)
    InputScore(i, _) => InputScore(i)
    Wiring(_) => Wiring
    Capture(i, _) => Capture(i)
    Rows(i, _) => Rows(i)
    Store(_) => Store
    OrderedContext(i, _) => OrderedContext(i)
    FragmentContext(i, _) => FragmentContext(i)
    MissingFragmentContext(i) => MissingFragmentContext(i)
    MixedExecutionConfiguration => MixedExecutionConfiguration
    UnsupportedRowComparison(i, _) => UnsupportedRowComparison(i)
    BoundedProvider(i, _) => BoundedProvider(i)
    SerializationInput(_) => InputSet
  }
}
