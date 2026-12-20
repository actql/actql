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
async fn LocalCommandBusinessPreparation::run_mock_effect_model(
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
    business.operation is Some(operation) &&
    self.original.project is Some({ mock_declarations: Some(mock), .. }) else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  ignore(
    state.run_model_in_original_read(
      self.capture,
      operation,
      run,
      policy,
      submission,
      installation,
      native_mock_effect_record_bytes(installation),
      mock.file_sources,
      self.host.adoption_cid(),
      business.model_work,
      self.file_effect_ports(
        state, run, installation, business, arena, execution,
      ),
      fn(work, store) raise Error { self.drive_original_model_io(work, store) },
    ),
  ) catch {
    issue => self.stop_mock_file_effect(issue)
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
    @local_host.NativeLocalFileEffectAcquisitionIssue::InputUnavailable =>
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

///|
fn LocalCommandBusinessPreparation::require_mock_effect_source(
  self : Self,
  model : @local_host.NativeClientMockModelWork,
  connection : String,
  resource : String,
  reason : String,
) -> Unit raise ClientStop {
  if model.require_source_in_original_read(
      self.connection,
      connection,
      resource,
    )
    is Err(issue) {
    self.original.retain_primary(CommandBusinessModel(issue))
    stop(reason)
  }
}
