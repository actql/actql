///|
// The actual command crosses Journal/Account boundaries in its captured Read,
// and physical file/Core boundaries in its SAME adopted Request execution.
// Each partial capture is retained before its first advance or scope return.
fn LocalCommandBusinessPreparation::capture_mock_effect_sources(
  self : LocalCommandBusinessPreparation,
  reference : @local_host.NativeClientSubmissionReference,
  policy : @local_host.NativeLocalRunPolicyBinding,
  issued_at : String,
  now : Double,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(run) &&
    self.original.host is Some(arena) &&
    business.execution is Some(execution) &&
    state.first.matches_model_work_before_store(business.model_work) &&
    state.source_started_at is None &&
    state.source_start is None &&
    state.acquisition.sources.is_empty() else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  let first = state.first
  let values_create = first.is_mock_values_create()
  match
    first.accept_in_original_read(
      self.capture,
      policy,
      reference,
      self.preparation,
      installation.retention,
      issued_at,
      now,
    ) {
    Err(issue) => {
      self.original.retain_primary(CommandAdoption(issue))
      stop("LocalEffectOriginalAcceptanceUnavailable")
    }
    Ok(Err(issue)) => {
      self.original.retain_primary(CommandBusinessEffectAcceptance(issue))
      stop("LocalEffectOriginalAcceptanceUnavailable")
    }
    Ok(Ok(_)) => ()
  }
  self.prepare_mock_effect_store(installation)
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
  if business.model_work.get(0) is Some(work) {
    match work.claim_start_in_original_read(self.connection) {
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModel(issue))
        stop("LocalOriginalEffectStartUnavailable")
      }
      Ok(_) => ()
    }
  } else {
    match
      self.capture.claim_effect_start_in_original_read(
        first.request,
        self.principal,
        self.connection,
        () => self.mock_effect_source_current(state, run),
        token => state.source_start = Some(token),
      ) {
      Err(issue) => {
        self.original.retain_primary(CommandAdoption(issue))
        stop("LocalOriginalEffectStartUnavailable")
      }
      Ok(Err(issue)) => {
        self.original.retain_primary(CommandBusinessEffectStart(issue))
        stop("LocalOriginalEffectStartUnavailable")
      }
      Ok(Ok(_)) => ()
    }
  }
  state.source_started_at = Some(local_utc_now())
  state.acquisition.capture_all(
    first,
    run,
    arena,
    execution,
    authorize=(connection, resource) => {
      self.require_mock_effect_source(
        state,
        run,
        business.model_work.get(0),
        connection,
        resource,
        "LocalSourceAuthorizationUnavailable",
      )
    },
    progress=() => {
      self.require_mock_effect_read_progress(
        state,
        run,
        business.model_work.get(0),
        "LocalSourceAuthorizationUnavailable",
      )
    },
    with_request=work => {
      self.original.with_business_request(self.capture, () => {
        self.report_file_effect_source_capture(work)
      })
    },
  ) catch {
    ClientStop(message) => stop(message)
    @local_host.NativeLocalFileEffectAcquisitionIssue::SourceUnavailable =>
      stop("LocalOriginalSourceUnavailable")
    _ => stop("LocalOriginalSourceCaptureUnavailable")
  }
  state.source_completed_at = Some(local_utc_now())
  if state.source_start is Some(_) {
    self.original.with_business_request(self.capture, () => {
      match state.open_mock_effect_source_host(run, first.bound) {
        Ok(_) => ()
        Err(issue) => {
          self.original.retain_primary(
            CommandBusinessEffectProposals(Managed(issue)),
          )
          stop("LocalOriginalEffectHostUnavailable")
        }
      }
      let issue = if values_create {
        state.issue_mock_effect_values_publication(
          run,
          first.bound,
          installation,
        )
      } else {
        state.issue_mock_effect_direct_sources(run, first.bound)
      }
      match issue {
        Ok(_) => ()
        Err(issue) => {
          self.original.retain_primary(CommandBusinessSourceIdentity(issue))
          stop("LocalOriginalEffectSourceEvidenceUnavailable")
        }
      }
    })
  }
}

///|
fn LocalCommandBusinessPreparation::report_file_effect_source_capture(
  self : Self,
  work : () -> Unit raise,
) -> Unit raise ClientStop {
  work() catch {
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
    _ => stop("LocalOriginalSourceCaptureUnavailable")
  }
}

///|
fn LocalNativeMockEffectPlan::open_mock_effect_source_host(
  self : Self,
  run : @local_values.ClientInstalledManagedRun,
  bound : @run_host.PreparedClientEffectRun,
) -> Result[Unit, @local_values.ClientInstalledManagedRunIssue] {
  guard self.effect_host is None && self.effect_capture is None else {
    return Err(ForeignOriginal)
  }
  self.first
  .open_file_effect_source_host(run, bound, self.acquisition.captured_inputs)
  .map(opened => {
    self.effect_host = Some(opened.0)
    self.effect_capture = Some(opened.1)
  })
}

///|
fn LocalCommandBusinessPreparation::mock_effect_source_current(
  self : Self,
  state : LocalNativeMockEffectPlan,
  run : @local_values.ClientInstalledManagedRun,
) -> Bool {
  state.read_lifetime.is_live() &&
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
  physical_equal(active, run) &&
  @run_host.client_effect_run_start_current(
    state.first.allowed,
    state.first.definition,
    local_utc_now(),
  )
}

///|
fn LocalCommandBusinessPreparation::require_mock_effect_source(
  self : Self,
  state : LocalNativeMockEffectPlan,
  run : @local_values.ClientInstalledManagedRun,
  model : @local_host.NativeClientMockModelWork?,
  connection : String,
  resource : String,
  reason : String,
) -> Unit raise ClientStop {
  if model is Some(work) {
    match
      work.require_source_in_original_read(
        self.connection,
        connection,
        resource,
      ) {
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModel(issue))
        stop(reason)
      }
      Ok(_) => ()
    }
  } else {
    guard state.source_start is Some(first) else { stop(reason) }
    match
      self.capture.require_effect_source_in_original_read(
        first,
        state.first.request,
        self.principal,
        self.connection,
        connection,
        resource,
        () => self.mock_effect_source_current(state, run),
      ) {
      Err(issue) => {
        self.original.retain_primary(CommandAdoption(issue))
        stop(reason)
      }
      Ok(Err(issue)) => {
        self.original.retain_primary(CommandBusinessEffectStart(issue))
        stop(reason)
      }
      Ok(Ok(_)) => ()
    }
  }
}
