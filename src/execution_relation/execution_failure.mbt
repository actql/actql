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
  }
}
