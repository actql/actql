///|
fn local_effect_target_cause(
  issue : @local_host.NativeLocalFileEffectTargetIssue,
) -> LocalCommandPreparationIssue {
  match issue {
    Managed(issue) => CommandBusinessEffectProposals(Managed(issue))
    Physical(issue) => CommandBusinessSource(issue)
    _ => CommandBusinessChildren
  }
}

///|
fn[T] with_local_effect_target(
  work : () -> T raise,
  report : (LocalCommandPreparationIssue) -> Unit,
) -> T raise ClientStop {
  work() catch {
    ClientStop(message) => stop(message)
    @local_host.NativeLocalFileEffectTargetIssue::Unavailable =>
      stop("LocalOriginalEffectTargetsUnavailable")
    @local_host.NativeLocalFileEffectTargetIssue::SelectorUnavailable =>
      stop("LocalOriginalEffectSelectorUnavailable")
    @local_host.NativeLocalFileEffectTargetIssue::ObservationUnavailable =>
      stop("LocalOriginalEffectTargetUnavailable")
    @local_host.NativeLocalFileEffectTargetIssue::RequestUnavailable =>
      stop("LocalOriginalEffectRequestUnavailable")
    @local_host.NativeLocalFileEffectTargetIssue::ChangesUnavailable =>
      stop("LocalOriginalEffectChangesUnavailable")
    @local_host.NativeLocalFileEffectTargetIssue::CleanupPending =>
      stop("LocalOriginalEffectTargetCleanupPending")
    @local_host.NativeLocalFileEffectTargetIssue::Managed(issue) => {
      report(CommandBusinessEffectProposals(Managed(issue)))
      stop("LocalOriginalEffectProposalsUnavailable")
    }
    @local_host.NativeLocalFileEffectTargetIssue::Physical(issue) => {
      report(CommandBusinessSource(issue))
      stop("LocalOriginalEffectTargetUnavailable")
    }
    _ => stop("LocalOriginalEffectTargetUnavailable")
  }
}
