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
async fn LocalCommandBusinessPreparation::run_mock_file_effect(
  self : Self,
  installation : LocalRunInstallation,
  policy : @local_host.NativeLocalRunPolicyBinding,
  submission : @local_host.NativeLocalFileEffectSubmission,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(run) &&
    self.original.host is Some(arena) &&
    business.execution is Some(execution) &&
    self.original.project is Some({ mock_declarations: Some(mock), .. }) &&
    mock.write_installations is Some(installations) else {
    stop("LocalOriginalEffectContinuationUnavailable")
  }
  let project : (Error) -> Unit raise ClientStop = if state.first._retained_models.is_empty() {
    issue => self.stop_mock_file_effect(issue)
  } else {
    issue => self.stop_mock_model_effect_review(issue)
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
        files: mock.file_sources,
        adoption_cid: self.host.adoption_cid(),
        models: business.model_work,
        await_io: fn(work, _, store) raise Error {
          self.drive_original_model_io(work, store)
        },
      },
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
    @local_host.NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    | @local_host.NativeLocalFileEffectAcquisitionIssue::SiteRefused(_) =>
      stop("LocalOriginalSourceCaptureUnavailable")
  }
}

///|
fn LocalCommandBusinessPreparation::owns_file_effect_read(
  self : Self,
  state : LocalNativeMockEffectPlan,
  run : @local_values.ClientInstalledManagedRun,
) -> Bool {
  !self.original.closing &&
  !self.original.closed &&
  self.original.journal is Some(capture) &&
  physical_equal(capture, self.capture) &&
  self.original.business is Some(business) &&
  !business.request_retiring &&
  !business.active &&
  business.effect_model is Some(current) &&
  physical_equal(current, state) &&
  business.request_run is Some(active) &&
  physical_equal(active, run)
}
