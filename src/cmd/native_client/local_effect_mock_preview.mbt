///|
fn observe_native_effect_preview(
  stage : @local_host.NativeLocalEffectPreviewStage,
  managed_reason : Int32,
) -> Unit {
  let stage = match stage {
    Selection => 1
    DirectOwner => 2
    DirectLimits => 3
    ModelWork => 4
    ModelObservation => 5
    CaptureTuple => 6
    Construction => 7
    Growth => 8
    InvocationScope => 9
    CapturedInput => 10
    CheckedHeader => 11
    MemberDescriptor => 12
    TargetMapping => 13
  }
  native_model_preview_failure(stage, managed_reason)
}

///|
fn native_effect_preview_managed_reason(
  issue : LocalNativeMockEffectProposalIssue,
) -> Int32 {
  match issue {
    Managed(InsufficientCapacity) => 1
    Managed(Ledger(RetentionLimit)) => 2
    Managed(Ledger(ExecutionLimit)) => 3
    Managed(Ledger(ResourceParked)) => 4
    Managed(Ledger(ClosedReservation)) => 5
    Managed(Ledger(_)) => 6
    Managed(AlreadyBound) => 7
    Managed(Retired) => 8
    Managed(ForeignOriginal) => 9
    Managed(Unsupported) => 10
    Managed(_) => 11
    _ => 12
  }
}
