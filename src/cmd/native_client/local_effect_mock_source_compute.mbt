///|
fn LocalCommandBusinessPreparation::run_direct_mock_file_effect(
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
  ignore(
    state.run_direct_in_original_read(
      self.capture,
      policy,
      installation,
      submission,
      run,
      installations,
      native_mock_effect_record_bytes(installation),
      self.file_effect_ports(
        state, run, installation, business, arena, execution,
      ),
    ),
  ) catch {
    issue => self.stop_mock_file_effect(issue)
  }
}

///|
fn LocalCommandBusinessPreparation::file_effect_ports(
  self : Self,
  state : LocalNativeMockEffectPlan,
  run : @local_values.ClientInstalledManagedRun,
  installation : LocalRunInstallation,
  business : LocalCommandBusinessOriginal,
  arena : @initial_arena.InstalledArenaHost,
  execution : @initial_arena.InstalledArenaRetainedExecution,
  project_body_error~ : ((Error) -> Unit raise ClientStop)? = None,
) -> @local_host.NativeLocalFileEffectPorts[
  @initial_arena.InstalledArenaRetainedExecutionIssue,
] {
  {
    arena,
    execution,
    root_primitives: None,
    open_store: () => self.open_mock_effect_store(installation),
    owner_current: () => self.owns_file_effect_read(state, run),
    execution_current: () => {
      !self.original.closing &&
      !self.original.closed &&
      !business.request_retiring
    },
    clock: local_utc_now,
    enter_request: () => {
      business.active = true
      arena.enter_domain_retained_execution(execution)
    },
    leave_request: () => {
      arena
      .leave_domain_retained_execution(execution)
      .map(_ => business.active = false)
    },
    request_scope_error: issue => {
      let stage = match issue {
        SuspendPreparation(_) => "request-suspend"
        EnterPreparation(_) => "request-enter"
        LeavePreparation(_) | ResumePreparation(_) => "request-return"
      }
      command_preparation_result(
        Err(local_original_request_preparation_issue(issue)),
        stage=Some(stage),
      ) catch {
        ClientStop(_) as error => error
      }
    },
    request_body_error: (issue, returned) => {
      try {
        match project_body_error {
          Some(project) => project(issue)
          None => self.stop_mock_file_effect(issue)
        }
        issue
      } catch {
        ClientStop(message) as error => {
          self.original.retain_primary(CommandApplication(message))
          if returned is Err(failure) {
            self.original.retain_primary(
              local_original_request_preparation_issue(failure),
            )
          }
          error
        }
      }
    },
    report_proposal: issue => {
      self.original.retain_primary(CommandBusinessEffectProposals(issue))
    },
    report_target: issue => {
      self.original.retain_primary(local_effect_target_cause(issue))
    },
  }
}

///|
fn[T] LocalCommandBusinessPreparation::stop_mock_file_effect(
  self : Self,
  issue : Error,
) -> T raise ClientStop {
  match issue {
    ClientStop(message) => stop(message)
    @local_host.NativeLocalFileEffectAcceptanceIssue::_ =>
      self.stop_mock_file_effect_acceptance(issue)
    @local_host.NativeLocalFileEffectModelIssue::PlanUnavailable =>
      stop("LocalOriginalEffectPlanUnavailable")
    @local_host.NativeLocalFileEffectModelIssue::WorkUnavailable =>
      stop("LocalOriginalModelWorkUnavailable")
    @local_host.NativeLocalFileEffectModelIssue::Work(cause) => {
      self.original.retain_primary(CommandBusinessModel(cause))
      stop("LocalOriginalModelWorkUnavailable")
    }
    @local_host.NativeLocalFileEffectModelIssue::Start(cause) => {
      self.original.retain_primary(CommandBusinessModel(cause))
      stop("LocalOriginalEffectStartUnavailable")
    }
    @local_host.NativeLocalFileEffectModelIssue::Authority(cause) => {
      self.original.retain_primary(CommandBusinessModel(cause))
      stop("LocalSourceAuthorizationUnavailable")
    }
    @local_host.NativeLocalFileEffectModelIssue::Input(code) => stop(code)
    @local_host.NativeLocalFileEffectModelIssue::SourceIdentity(cause) => {
      self.original.retain_primary(CommandBusinessSourceIdentity(cause))
      stop("LocalOriginalModelSourceIdentityUnavailable")
    }
    @local_host.NativeLocalFileEffectModelIssue::Step(code, cause) => {
      self.original.retain_primary(CommandBusinessModel(cause))
      stop(code)
    }
    @local_host.NativeLocalFileEffectContentIssue::Preparation(code) =>
      stop(code)
    @local_host.NativeLocalFileEffectContentIssue::Source(code, cause) => {
      self.original.retain_primary(CommandBusinessSource(cause))
      stop(code)
    }
    @local_host.NativeLocalFileEffectContentIssue::Model(code, cause) => {
      self.original.retain_primary(CommandBusinessModel(cause))
      stop(code)
    }
    @local_host.NativeLocalDirectFileEffectIssue::Journal(cause) => {
      self.original.retain_primary(CommandAdoption(cause))
      stop("LocalOriginalEffectStartUnavailable")
    }
    @local_host.NativeLocalDirectFileEffectIssue::Authority(cause) => {
      self.original.retain_primary(CommandBusinessEffectStart(cause))
      stop("LocalSourceAuthorizationUnavailable")
    }
    @local_host.NativeLocalDirectFileEffectIssue::Host(cause) => {
      self.original.retain_primary(
        CommandBusinessEffectProposals(Managed(cause)),
      )
      stop("LocalOriginalEffectHostUnavailable")
    }
    @local_host.NativeLocalDirectFileEffectIssue::Execution(cause) => {
      self.original.retain_primary(
        CommandBusinessEffectProposals(HostExecution(cause)),
      )
      stop("LocalOriginalEffectProposalsUnavailable")
    }
    @local_host.NativeLocalDirectFileEffectIssue::Evidence(cause) => {
      self.original.retain_primary(CommandBusinessSourceIdentity(cause))
      stop("LocalOriginalEffectSourceEvidenceUnavailable")
    }
    @local_host.NativeLocalDirectFileEffectIssue::Review(Persistence(cause)) => {
      self.original.retain_primary(CommandBusinessModel(cause))
      stop("LocalOriginalEffectReviewPersistenceUnavailable")
    }
    @local_host.NativeLocalDirectFileEffectIssue::Review(Unavailable) =>
      stop("LocalOriginalEffectReviewUnavailable")
    @local_host.NativeLocalFileEffectAcquisitionIssue::_ as source =>
      self.report_file_effect_source_capture(() => raise source)
    @local_host.NativeLocalFileEffectTargetIssue::_ =>
      with_local_effect_target(() => raise issue, cause => {
        self.original.retain_primary(cause)
      })
    @local_host.NativeLocalEffectPreviewIssue::Stage(stage, cause) =>
      stop_native_effect_preview(
        stage,
        managed_reason=cause
          .map(native_effect_preview_managed_reason)
          .unwrap_or(0),
      )
    @local_host.NativeLocalEffectComputationIssue::Unavailable =>
      stop("LocalOriginalEffectComputationUnavailable")
    @local_host.NativeLocalEffectComputationIssue::ResultUnavailable
    | @local_host.NativeLocalEffectProposalStop::ResultUnavailable =>
      stop("LocalOriginalEffectResultUnavailable")
    @local_host.NativeLocalEffectProposalStop::ImportsUnavailable =>
      stop("LocalOriginalEffectImportsUnavailable")
    @local_host.NativeLocalEffectProposalStop::InvocationUnavailable =>
      stop("LocalOriginalEffectInvocationUnavailable")
    _ => stop("LocalOriginalEffectProposalsUnavailable")
  }
}
