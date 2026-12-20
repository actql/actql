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
fn LocalCommandBusinessPreparation::capture_mock_effect_sources(
  self : Self,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(run) &&
    self.original.host is Some(arena) &&
    business.execution is Some(execution) &&
    state.first._retained_models.length() == 1 &&
    state.source_started_at is None &&
    state.acquisition.sources.is_empty() else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  let first = state.first

  if first._retained_models
    is [{ provider: HttpModel(installed), .. } as selected] {
    guard business.operation is Some(operation) &&
      business.store is Some(store) &&
      first.model_compiled is Some(compiled) else {
      stop("LocalOriginalModelWorkUnavailable")
    }
    match
      @local_host.prepare_native_client_model_http_work(
        operation,
        first.request,
        compiled,
        first.definition,
        selected.graph,
        installed,
        store,
        selected._retained_limits,
        self.principal,
        self.connection,
        installation.namespace_id,
        local_utc_now,
      ) {
      Ok(work) => business.model_work.push(work)
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModel(issue))
        stop("LocalOriginalModelWorkUnavailable")
      }
    }
  }
  guard business.model_work.get(0) is Some(work) else {
    stop("LocalOriginalModelWorkUnavailable")
  }
  if work.claim_start_in_original_read(self.connection) is Err(issue) {
    self.original.retain_primary(CommandBusinessModel(issue))
    stop("LocalOriginalEffectStartUnavailable")
  }
  state.source_started_at = Some(local_utc_now())
  state.acquisition.capture_all(
    first,
    run,
    arena,
    execution,
    authorize=(connection, resource) => {
      self.require_mock_effect_source(
        work, connection, resource, "LocalSourceAuthorizationUnavailable",
      )
    },
    progress=() => {
      self.require_mock_effect_read_progress(
        work, "LocalSourceAuthorizationUnavailable",
      )
    },
    open_in_request=work => {
      self.original.with_business_request(self.capture, () => {
        self.report_file_effect_source_capture(work)
      })
    },
    with_request=work => {
      self.original.with_business_request(self.capture, () => {
        self.report_file_effect_source_capture(work)
      })
    },
  ) catch {
    ClientStop(message) => stop(message)
    issue => self.stop_direct_mock_file_effect(issue)
  }
  state.source_completed_at = Some(local_utc_now())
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
