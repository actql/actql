///|
fn[T] stop_native_effect_preview(
  stage : @local_host.NativeLocalEffectPreviewStage,
  managed_reason~ : Int32 = 0,
) -> T raise ClientStop {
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
  stop("LocalOriginalEffectPreviewUnavailable")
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

///|
fn[T] project_local_file_effect_preview(
  work : () -> T raise Error,
) -> T raise ClientStop {
  work() catch {
    ClientStop(message) => stop(message)
    @local_host.NativeLocalEffectPreviewIssue::Stage(stage, cause) =>
      stop_native_effect_preview(
        stage,
        managed_reason=cause
          .map(native_effect_preview_managed_reason)
          .unwrap_or(0),
      )
    @local_host.NativeLocalEffectPreviewIssue::ProposalUnavailable =>
      stop("LocalOriginalEffectProposalsUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::EncodingUnavailable =>
      stop("LocalOriginalEffectPreviewEncodingUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::InstallationUnavailable =>
      stop("LocalOriginalEffectPreviewInstallationUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::LookupUnavailable =>
      stop("LocalOriginalEffectPreviewLookupUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::ModelProvenanceUnavailable =>
      stop("LocalOriginalEffectPreviewModelProvenanceUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::PlanUnavailable =>
      stop("LocalOriginalEffectPreviewPlanUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::SnapshotUnavailable =>
      stop("LocalOriginalEffectPreviewSnapshotUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::TargetUnavailable =>
      stop("LocalOriginalEffectPreviewTargetUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable =>
      stop("LocalOriginalEffectDependencyInventoryUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::DependencyInventoryPreparation(
      issue,
    ) =>
      stop(@local_host.native_local_effect_dependency_inventory_detail(issue))
    @local_host.NativeLocalEffectPreviewIssue::DependencyReservationUnavailable =>
      stop("LocalOriginalEffectDependencyReservationUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::DependencyWorkspaceUnavailable =>
      stop("LocalOriginalEffectDependencyWorkspaceUnavailable")
    @local_host.NativeLocalEffectPreviewIssue::SourceDependenciesUnavailable =>
      stop("LocalOriginalEffectSourceDependenciesUnavailable")
    _ => stop("LocalOriginalEffectPreviewUnavailable")
  }
}
