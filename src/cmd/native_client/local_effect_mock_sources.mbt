///|
// The actual command crosses Journal/Account boundaries in its captured Read,
// and physical file/Core boundaries in its SAME adopted Request execution.
// Each partial capture is retained before its first advance or scope return.
fn LocalCommandBusinessPreparation::accept_mock_file_effect(
  self : Self,
  installation : LocalRunInstallation,
  policy : @local_host.NativeLocalRunPolicyBinding,
  submission : @local_host.NativeLocalFileEffectSubmission,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(_) &&
    state.first.matches_model_work_before_store(business.model_work) else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  let max_bytes = native_mock_effect_record_bytes(installation)
  ignore(
    state.first.accept_file_work_in_original_read(
      self.capture,
      policy,
      installation,
      submission,
      max_bytes,
      () => self.open_mock_effect_store(installation),
    ),
  ) catch {
    issue => self.stop_mock_file_effect_acceptance(issue)
  }
}

///|
fn LocalCommandBusinessPreparation::stop_mock_file_effect_acceptance(
  self : Self,
  issue : Error,
) -> Unit raise ClientStop {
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
fn LocalCommandBusinessPreparation::capture_mock_model_inputs(
  self : Self,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(run) &&
    self.original.host is Some(arena) &&
    business.execution is Some(execution) &&
    business.operation is Some(operation) &&
    business.store is Some(store) &&
    self.original.project is Some({ mock_declarations: Some(mock), .. }) else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  ignore(
    state.capture_model_inputs_in_original_read(
      self.capture,
      operation,
      store,
      run,
      (self.principal, self.connection),
      installation,
      mock.file_sources,
      self.host.adoption_cid(),
      business.model_work,
      self.file_effect_ports(
        state, run, installation, business, arena, execution,
      ),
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
