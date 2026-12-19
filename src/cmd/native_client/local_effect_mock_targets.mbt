///|
fn LocalCommandBusinessPreparation::observe_mock_effect_targets(
  self : Self,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    state.proposals is Some(proposals) &&
    business.request_run is Some(run) &&
    business.model_work.length() <= 1 &&
    (business.model_work.length() == 1 || state.source_start is Some(_)) &&
    self.original.project is Some(project) &&
    project.mock_declarations is Some(mock) &&
    mock.write_installations is Some(installations) &&
    state.targets.is_empty() else {
    stop("LocalOriginalEffectTargetsUnavailable")
  }
  let work = business.model_work.get(0)
  state.observe_mock_effect_targets_in_original_request(
    run,
    proposals,
    installations,
    (connection, resource) => {
      self.require_mock_effect_source(
        state, run, work, connection, resource, "LocalEffectTargetObservationDenied",
      )
    },
    () => {
      self.require_mock_effect_read_progress(
        state, run, work, "LocalEffectTargetObservationDenied",
      )
    },
    task => self.original.with_business_request(self.capture, task),
    issue => self.original.retain_primary(issue),
  )
}

///|
fn LocalCommandBusinessPreparation::require_mock_effect_read_progress(
  self : Self,
  state : LocalNativeMockEffectPlan,
  run : @local_values.ClientInstalledManagedRun,
  work : @local_host.NativeClientMockModelWork?,
  reason : String,
) -> Unit raise ClientStop {
  let issue : LocalCommandPreparationIssue? = if work is Some(model) {
    match model.require_effect_read_progress_in_original_read() {
      Ok(_) => None
      Err(issue) => Some(CommandBusinessModel(issue))
    }
  } else {
    guard state.source_start is Some(first) else { stop(reason) }
    match
      self.capture.require_effect_work_progress_in_original_read(
        first,
        state.first.request,
        () => self.mock_effect_source_current(state, run),
      ) {
      Ok(Ok(_)) => None
      Ok(Err(issue)) => Some(CommandBusinessEffectStart(issue))
      Err(issue) => Some(CommandAdoption(issue))
    }
  }
  if issue is Some(issue) {
    self.original.retain_primary(issue)
    stop(reason)
  }
}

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
fn with_local_effect_target(
  work : () -> Unit raise,
  report : (LocalCommandPreparationIssue) -> Unit,
) -> Unit raise ClientStop {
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

///|
fn LocalNativeMockEffectPlan::observe_mock_effect_targets_in_original_request(
  state : Self,
  run : @local_values.ClientInstalledManagedRun,
  proposals : LocalNativeMockEffectProposals,
  installations : Array[LocalProjectMockWriteInstallation],
  require_target_read : (String, String) -> Unit raise ClientStop,
  require_progress : () -> Unit raise ClientStop,
  in_request : (() -> Unit raise ClientStop) -> Unit raise ClientStop,
  report : (LocalCommandPreparationIssue) -> Unit,
) -> Unit raise ClientStop {
  guard state.proposals is Some(original) && physical_equal(original, proposals) else {
    stop("LocalOriginalEffectTargetsUnavailable")
  }
  with_local_effect_target(
    () => {
      @local_host.observe_native_local_file_effect_targets(
        run,
        state._retained_prepared,
        state.first.request,
        state._retained_plan,
        proposals.inputs,
        proposals.members.length(),
        index => proposals.members[index].rows,
        installations,
        state.targets,
        fn(connection, resource) raise Error {
          require_target_read(connection, resource)
        },
        fn() raise Error { require_progress() },
        task => in_request(() => with_local_effect_target(task, report)),
        issue => report(local_effect_target_cause(issue)),
      )
    },
    report,
  )
}
