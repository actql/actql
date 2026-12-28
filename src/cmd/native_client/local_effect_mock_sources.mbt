///|
fn[T] LocalCommandBusinessPreparation::stop_mock_file_effect_acceptance(
  self : Self,
  issue : Error,
) -> T raise ClientStop {
  match issue {
    ClientStop(message) => stop(message)
    @local_host.NativeLocalFileEffectAcceptanceIssue::Journal(cause) => {
      self.original.retain_primary(CommandAdoption(cause))
      stop("LocalEffectOriginalAcceptanceUnavailable")
    }
    @local_host.NativeLocalFileEffectAcceptanceIssue::Materials(cause) => {
      self.original.retain_primary(CommandBusinessEffectAcceptance(cause))
      stop("LocalEffectOriginalAcceptanceUnavailable")
    }
    @local_host.NativeLocalFileEffectAcceptanceIssue::Publication(cause) => {
      self.original.retain_primary(
        match cause {
          Installation(issue) =>
            CommandBusinessEffectAcceptance(@local_host.Journal(issue))
          Binding(issue) => CommandAdoption(issue)
        },
      )
      stop("LocalPublicationBindingUnavailable")
    }
    _ => stop("LocalEffectOriginalAcceptanceUnavailable")
  }
}

///|
async fn LocalCommandBusinessPreparation::run_file_effect(
  self : Self,
  installation : LocalRunInstallation,
  policy : @local_host.NativeLocalRunPolicyBinding,
  submission : @local_host.NativeLocalFileEffectSubmission,
  registered_effect~ : @local_host.NativeRegisteredEffectPlan? = None,
  target_recovery~ : @local_host.NativeLocalTargetReadRecovery? = None,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(run) &&
    self.original.host is Some(arena) &&
    business.execution is Some(execution) else {
    stop("LocalOriginalEffectContinuationUnavailable")
  }
  let mock = self.original.project.bind(project => project.mock_declarations)
  let registered : @local_host.NativeLocalRegisteredEffectPorts? = match
    registered_effect {
    None => None
    Some(plan) => {
      guard self.original.runtime is Some(runtime) &&
        business.operation is Some(operation) else {
        stop("LocalOriginalEffectContinuationUnavailable")
      }
      let close_key = @local_host.NativeLocalHttpSourceCleanup::new()
      self.original.http_sources.retain(() => close_key.close())
      let target = if plan.uses_http() {
        plan.bind_transport(
          runtime,
          self.original
          .registered_create_transport(self.capture, runtime, operation)
          .capture_transport(),
          close_key,
          self.original.profile.diagnostic_ceiling,
        )
      } else {
        guard plan.bind_project_file_store(close_key) is Some(target) else {
          stop("LocalOriginalEffectContinuationUnavailable")
        }
        target
      }
      Some({ target, stop: () => (), })
    }
  }
  let installations = match
    (registered, mock.bind(mock => mock.write_installations)) {
    (Some(_), _) => []
    (None, Some(installations)) => installations
    (None, None) => stop("LocalOriginalEffectContinuationUnavailable")
  }
  let project : (Error) -> Unit raise ClientStop = if state.first._retained_models.is_empty() {
    issue => self.stop_mock_file_effect(issue)
  } else {
    issue => self.stop_mock_model_effect_review(issue)
  }
  let approval = if mock is None &&
    state.first._retained_models.length() == 1 &&
    target_recovery is None &&
    self.resident_source is Some(_) {
    self.capture
    .selected_sdk_model_submission_approval_in_original_read(
      self.environment,
      true,
    )
    .unwrap_or_else(() => stop("LocalModelAuthorizationOriginalNotSelected"))
  } else {
    None
  }
  let outcome = state.run_in_original_read(
    self.capture,
    policy,
    installation,
    submission,
    run,
    installations,
    native_mock_effect_record_bytes(installation),
    self.file_effect_ports(
      state,
      run,
      installation,
      business,
      arena,
      execution,
      project_body_error=Some(project),
    ),
    model={
      files: mock.bind(mock => mock.file_sources),
      adoption_cid: self.host.adoption_cid(),
      models: business.model_work,
      approval,
      select_evaluation: None,
      await_io: fn(work, _, store) raise Error {
        self.drive_original_model_io(work, store)
      },
    },
    registered~,
    target_recovery~,
  ) catch {
    @local_host.NativeLocalFileEffectUnrecordedFailure(failure, _) => {
      project(failure) catch {
        ClientStop(message) =>
          stop(message + " (the Run failure could not be recorded)")
      }
      return
    }
    issue => {
      project(issue)
      return
    }
  }
  if outcome.failure is Some(issue) {
    project(issue)
  }
}

///|
fn[T] LocalCommandBusinessPreparation::report_file_effect_source_capture(
  self : Self,
  work : () -> T raise @local_host.NativeLocalFileEffectAcquisitionIssue,
) -> T raise ClientStop {
  work() catch {
    @local_host.NativeLocalFileEffectAcquisitionIssue::SourceUnavailable =>
      stop("LocalOriginalSourceUnavailable")
    @local_host.NativeLocalFileEffectAcquisitionIssue::Open(Route) =>
      stop("LocalOriginalSourceRouteUnavailable")
    @local_host.NativeLocalFileEffectAcquisitionIssue::Open(Read(cause)) => {
      self.original.retain_primary(
        CommandBusinessEffectProposals(Managed(cause)),
      )
      stop("LocalOriginalSourceReadUnavailable")
    }
    @local_host.NativeLocalFileEffectAcquisitionIssue::Open(Physical(cause)) => {
      self.original.retain_primary(CommandBusinessSource(cause.issue()))
      stop("LocalOriginalSourceCaptureUnavailable")
    }
    @local_host.NativeLocalFileEffectAcquisitionIssue::Advance(issue) => {
      self.original.retain_primary(CommandBusinessSource(issue))
      stop("LocalOriginalSourceAdvanceUnavailable")
    }
    @local_host.NativeLocalFileEffectAcquisitionIssue::KeyedSource(issue) => {
      self.original.retain_primary(CommandBusinessEffectStart(issue))
      stop("LocalOriginalSourceCaptureUnavailable")
    }
    @local_host.NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    | @local_host.NativeLocalFileEffectAcquisitionIssue::SiteRefused(_)
    | @local_host.NativeLocalFileEffectAcquisitionIssue::CatalogRefused(_) =>
      stop("LocalOriginalSourceCaptureUnavailable")
  }
}

///|
fn LocalCommandBusinessPreparation::owns_file_effect_read(
  self : Self,
  state : LocalNativeMockEffectPlan,
  run : @local_values.ClientInstalledManagedRun,
) -> Bool {
  // The shared recorder may lend this Work's Compute scope back to its
  // original Read. The physical receiver checks the scope for that loan.
  !self.original.closing &&
  !self.original.closed &&
  self.original.journal is Some(capture) &&
  physical_equal(capture, self.capture) &&
  self.original.business is Some(business) &&
  !business.request_retiring &&
  business.effect_model is Some(current) &&
  physical_equal(current, state) &&
  business.request_run is Some(active) &&
  physical_equal(active, run)
}
