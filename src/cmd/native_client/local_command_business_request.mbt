///|
let native_request_manifests : @run_host.ClientCompilationManifests = @local_host.native_local_request_compilation_manifests()

///|
priv enum LocalCommandRequestRead {
  CommandJournalRead(@local_host.NativeLocalJournalCapture)
  CommandConfigurationRead(@local_filesystem.Root)
}

///|
fn LocalCommandRequestRead::is_current(
  self : Self,
  command : LocalCommandPreparationOriginal,
) -> Bool {
  match self {
    CommandJournalRead(capture) =>
      command.journal is Some(original) &&
      physical_equal(original, capture) &&
      command.journal_read_open
    CommandConfigurationRead(root) =>
      command.selected_root is Some(original) &&
      physical_equal(original, root) &&
      command.journal is None &&
      command.phase_open
  }
}

///|
fn LocalCommandRequestRead::suspend(
  self : Self,
  command : LocalCommandPreparationOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  match self {
    CommandJournalRead(capture) =>
      capture
      .suspend_original_read_for_preparation()
      .map_err(issue => CommandAdoption(issue))
    CommandConfigurationRead(_) => command.leave()
  }
}

///|
fn LocalCommandRequestRead::resume_read(
  self : Self,
  command : LocalCommandPreparationOriginal,
) -> Result[Unit, LocalCommandPreparationIssue] {
  match self {
    CommandJournalRead(capture) =>
      capture
      .resume_original_read_after_preparation()
      .map_err(issue => CommandAdoption(issue))
    CommandConfigurationRead(_) => command.enter()
  }
}

///|
// Borrow only this retained execution while the original Journal Read is
// suspended. Keep the attempted entry before it can fail. A primary callback
// refusal never becomes success because the original scope return succeeded.
fn[T] LocalCommandPreparationOriginal::with_business_request(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  callback : () -> T raise ClientStop,
) -> T raise ClientStop {
  self.with_business_request_read(CommandJournalRead(capture), callback)
}

///|
fn[T] LocalCommandPreparationOriginal::with_business_request_read(
  self : LocalCommandPreparationOriginal,
  boundary : LocalCommandRequestRead,
  callback : () -> T raise ClientStop,
) -> T raise ClientStop {
  guard self.host is Some(host) &&
    self.business is Some(business) &&
    boundary.is_current(self) &&
    business.execution is Some(execution) &&
    !business.active &&
    !self.closing &&
    !self.closed else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let (prepared, returned) = match
    @local_host.with_original_request_execution(
      suspend=() => boundary.suspend(self),
      resume_read=() => boundary.resume_read(self),
      () => {
        business.active = true
        host.enter_domain_retained_execution(execution)
      },
      () => {
        // Keep only the parent's scalar history across its callback.
        let observation = if self.extent_diagnostics {
          business.request_parent.map(parent => {
            (parent, @local_values.request_preparation_work_calls(parent))
          })
        } else {
          None
        }
        let prepared = Ok(callback()) catch {
          ClientStop(message) => Err(message)
        }
        if observation is Some((parent, before)) {
          record_request_work_delta(
            before,
            @local_values.request_preparation_work_calls(parent),
          )
        }
        prepared
      },
      () => {
        host
        .leave_domain_retained_execution(execution)
        .map(_ => business.active = false)
      },
    ) {
    Ok(result) => result
    Err(issue) =>
      command_preparation_result(
        Err(local_command_request_scope_issue(issue, cause => cause)),
        stage=Some(local_request_scope_stage(issue)),
      )
  }
  let returned = returned.map_err(issue => {
    local_command_request_scope_issue(issue, cause => cause)
  })
  match prepared {
    Err(message) => {
      self.retain_primary(CommandApplication(message))
      if returned is Err(issue) {
        self.retain_primary(issue)
      }
      stop(message)
    }
    Ok(value) => {
      command_preparation_result(returned, stage=Some("request-return"))
      value
    }
  }
}

///|
fn[ReadIssue, ScopeIssue] local_request_scope_stage(
  issue : @local_host.NativeLocalRequestPreparationScopeIssue[
    ReadIssue,
    ScopeIssue,
  ],
) -> String {
  match issue {
    SuspendPreparation(_) => "request-suspend"
    EnterPreparation(_) => "request-enter"
    LeavePreparation(_) | ResumePreparation(_) => "request-return"
  }
}

///|
fn[ReadIssue] local_command_request_scope_issue(
  issue : @local_host.NativeLocalRequestPreparationScopeIssue[
    ReadIssue,
    @initial_arena.InstalledArenaRetainedExecutionIssue,
  ],
  read_issue : (ReadIssue) -> LocalCommandPreparationIssue,
) -> LocalCommandPreparationIssue {
  match issue {
    SuspendPreparation(cause) | ResumePreparation(cause) => read_issue(cause)
    EnterPreparation(cause) | LeavePreparation(cause) =>
      CommandRetainedExecution(cause)
  }
}

///|
fn LocalCommandPreparationOriginal::begin_business_request(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
) -> Unit raise ClientStop {
  self.begin_business_request_read(CommandJournalRead(capture))
}

///|
fn LocalCommandPreparationOriginal::begin_business_request_read(
  self : LocalCommandPreparationOriginal,
  boundary : LocalCommandRequestRead,
) -> Unit raise ClientStop {
  guard self.business is Some(business) &&
    business.request_input is Some(input) &&
    business.request_initial is Some(initial) &&
    business.selected_profile is Some(selected) &&
    business.request_parent is None &&
    business.execution is Some(_) &&
    !business.active &&
    boundary.is_current(self) &&
    !self.closing &&
    !self.closed else {
    stop("LocalBusinessOriginalUnavailable")
  }
  // The nominal Request/census controls outlive its payload frame. Construct
  // only this fixed entrance in the existing outer initialization lifetime,
  // while the SAME original Journal Read is suspended. No payload runs here.
  command_preparation_result(
    boundary.suspend(self),
    stage=Some("request-control-suspend"),
  )
  let prepared = @local_values.begin_backed_request_preparation(
    initial,
    input,
    @local_values.client_local_resource_policy(),
    memory=Some(
      (selected.limits.retained_bytes, selected.limits.execution_bytes),
    ),
  )
  if prepared is Ok(parent) {
    business.request_parent = Some(parent)
  }
  let resumed = boundary.resume_read(self)
  match prepared {
    Err(issue) => {
      self.retain_primary(CommandRequestPreparation(issue))
      if resumed is Err(issue) {
        self.retain_primary(issue)
      }
      stop("LocalRequestPreparationUnavailable")
    }
    Ok(_) =>
      command_preparation_result(resumed, stage=Some("request-control-return"))
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_business_request(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  intent : @run_host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  values_max_rows : Int32?,
  retain_refusal : Bool,
) -> Result[
  (
    @local_host.NativeClientSubmittedPreparation,
    @run_host.ClientLocalNormalization?,
    @run_host.ClientAuthoringContextPreparation?,
  ),
  @local_host.NativeClientSubmittedPreparationIssue,
] raise ClientStop {
  guard self.business is Some(business) &&
    business.request_input is Some(input) &&
    business.request_parent is Some(parent) &&
    business.request_intent is None else {
    stop("LocalBusinessOriginalUnavailable")
  }
  business.request_intent = Some(intent)
  self.with_business_request(capture, () => {
    if business.request_intake_units > 0L {
      // construct_business_intent returned before this entry. Keep the same
      // typed output and retire only its completed transport/construction peak.
      command_preparation_result(
        @local_values.finish_request_native_intake_wire(parent, input, intent).map_err(issue => {
            CommandRequestPreparation(issue)
          },
        ),
        stage=Some("request-intake-return"),
      )
    }
    match
      @local_host.prepare_native_client_authored_request_input(
        parent,
        input,
        intent,
        environment,
        publication,
        values_max_rows~,
        verify_request_value_policy=match self.file.declared_sources() {
          Some(sources) =>
            Some(subject => sources.verify_request_value_policy(subject))
          None =>
            self.project
            .bind(project => project.mock_declarations)
            .map(original => {
              subject => {
                original.verify_static_request_policy(environment, subject)
              }
            })
        },
      ) {
      Err(issue) if retain_refusal || issue.checked_plan_refusal() is Some(_) =>
        Err(issue)
      Err(issue) => local_stop_submitted_preparation(issue)
      Ok((preparation, holder, authoring)) => {
        business.request_body = Some(holder)
        Ok(
          (
            preparation,
            authoring.map(value => value.0),
            authoring.map(value => value.1),
          ),
        )
      }
    }
  })
}

///|
fn LocalCommandBusinessPreparation::request_compilation(
  self : LocalCommandBusinessPreparation,
  installation : LocalRunInstallation,
) -> @run_host.ClientRunCompilation raise ClientStop {
  guard self.original.business is Some(business) &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_intent is Some(original_intent) &&
    physical_equal(original_intent, self.intent) &&
    @local_host.native_client_submitted_preparation(self.preparation)
    is Computation(prepared) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let terminal_policy = installation.source_free.map(values => {
    (values.result_policy_cid, values.result_policy_wire)
  })
  self.original.with_business_request(self.capture, () => {
    match
      @local_host.compile_original_computation_request(
        parent,
        input,
        prepared,
        self.installed_contracts,
        business.request_body,
        body => business.request_body = body,
        terminal_policy~,
      ) {
      Ok(value) => value
      Err(TerminalResultPolicyRequired) =>
        stop("LocalValuesInstallationRequired")
      Err(TerminalCompilation(issue)) => local_terminal_request_issue(issue)
      Err(ValuesCompilation(Limits(_))) =>
        stop("LocalCompilerLimitsUnavailable")
      Err(ValuesCompilation(Plan(issue))) => {
        local_compilation_failure_tags(issue, native_timing_amount)
        stop("LocalCompilationNotReady")
      }
      Err(ValuesCompilation(Run(_))) => stop("LocalCompilationNotReady")
    }
  })
}

///|
fn[T] local_terminal_request_issue(
  issue : @local_host.NativeLocalTerminalRequestIssue,
) -> T raise ClientStop {
  match issue {
    TerminalRequestOriginal => stop("LocalBusinessOriginalUnavailable")
    TerminalRequestLimits(_) => stop("LocalCompilerLimitsUnavailable")
    TerminalRequestCeiling => stop("LocalSerializationLimitUnavailable")
    TerminalRequestBodyReturn(_) => stop("LocalRequestBodyReturnPending")
    TerminalRequestBody(original) =>
      command_preparation_result(
        Err(CommandRequestPreparation(original)),
        stage=Some("request-content-plan-input"),
      )
    TerminalRequestGraph(original) => {
      local_compilation_failure_tags(original, native_timing_amount)
      stop("LocalSerializationGraphNotReady")
    }
    TerminalRequestCompilation(original) => {
      local_compilation_failure_tags(original, native_timing_amount)
      stop("LocalCompilationNotReady")
    }
    TerminalRequestPlan => stop("LocalSerializationPlanUnavailable")
    TerminalRequestComplete(original) =>
      command_preparation_result(
        Err(CommandRequestPreparation(original)),
        stage=Some("request-content-plan-complete"),
      )
    TerminalRequestRun(_) => stop("LocalSerializationRunUnavailable")
  }
}

///|
fn LocalCommandBusinessPreparation::adopt_request_run(
  self : LocalCommandBusinessPreparation,
  request : @run_host.ClientRequestIdentity,
  selected : @local_host.NativeLocalValuesRunDefinition,
) -> Result[Unit, @local_host.NativeLocalRunAdoptionIssue[ClientStop]] raise ClientStop {
  guard self.original.business is Some(business) &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_intent is Some(original_intent) &&
    physical_equal(original_intent, self.intent) &&
    business.request_run is None else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let query_contracts = match self.original.runtime {
    Some(runtime) =>
      runtime
      .query_contract_assets()
      .unwrap_or_else(() => stop("PackagedLocalRuntimeChanged"))
    None => stop("PackagedLocalRuntimeChanged")
  }
  let readers = business.file.request_source_readers(
    Some((self.configuration.sources, self.capture)),
    self.site,
    declarations=self.file_source,
    compute_engine=self.run_installation.compute_engine,
  )
  self.original.with_business_request(self.capture, () => {
    guard @local_host.native_client_submitted_preparation(self.preparation)
      is Computation(prepared) else {
      stop("LocalBusinessOriginalUnavailable")
    }
    let captured = @run_host.prepared_client_has_checked_sources(prepared)
    if captured {
      match
        business.file.prepare_compiled_request(
          parent,
          input,
          prepared,
          request,
          selected,
          self.installed_contracts,
          readers,
          () => Ok(query_contracts),
          issue => issue,
        ) {
        Ok(_) => ()
        Err(issue) =>
          match issue.submission_refusal() {
            Some(problem) => return Err(AcquisitionRefused(problem))
            None => local_command_file_preparation_failure(self.original, issue)
          }
      }
    }
    let run = match
      selected.adopt_computation_request(
        parent,
        input,
        self.installed_contracts,
        request,
        captured,
        business.request_body,
        () => business.request_body = None,
        requirements=self.requirements,
        source_free_max_work=self.run_installation.source_free.bind(values => {
          values.max_work
        }),
      ) {
      Ok(run) => run
      Err(issue) if issue.submission_refusal() is Some(problem) =>
        return Err(AcquisitionRefused(problem))
      Err(ComputationCaptureRequest(BodyReturn(_))) =>
        stop("LocalRequestBodyReturnPending")
      Err(ComputationTerminalRequest(issue)) =>
        local_terminal_request_issue(issue)
      Err(ComputationValuesRequest(Limits(_))) =>
        stop("LocalCompilerLimitsUnavailable")
      Err(ComputationValuesRequest(Plan(_))) =>
        stop("LocalModulePreparationUnavailable")
      Err(ComputationValuesRequest(Run(_)) | ComputationCaptureRequest(Run(_))) =>
        stop("LocalRequestRunUnavailable")
    }
    // Retain the original Run before any scope/current return can fail.
    business.request_run = Some(run.managed)
    business.scheduled_terminal_content = run.content
    business.request_parent = None
    business.request_initial = None
    business.request_input = None
    business.request_intent = None
    Ok(())
  })
}

///|
fn[T] LocalCommandPreparationOriginal::effect_source_stop(
  self : Self,
  issue : @local_values.ClientInstalledManagedRunIssue,
) -> T raise ClientStop {
  self.retain_primary(CommandBusinessEffectProposals(Managed(issue)))
  stop("LocalOriginalSourceUnavailable")
}

///|
priv enum LocalCommandEffectModelPreparationIssue {
  RequestStop(String)
  EffectPreparation(@local_host.NativeLocalEffectPreparationIssue)
}

///|
fn LocalCommandPreparationOriginal::effect_model_plan_stop(
  self : Self,
  issue : @local_host.NativeLocalFileEffectModelPlanIssue,
) -> String {
  match issue {
    Configuration(Original(failure) as issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      local_host_issue(failure)
    }
    Configuration(issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      local_model_http_installation_refusal("Configuration", issue)
    }
    Selection(issue) => self.model_occurrence_issue(issue, show_egress=false)
    Graph(issue) => {
      self.retain_primary(CommandBusinessModelGraph(issue))
      "LocalOriginalModelGraphUnavailable"
    }
    Unsupported => "LocalOriginalModelHttpEffectUnavailable"
    Bounds => "LocalOriginalModelBoundsUnavailable"
  }
}

///|
// Consume the already checked Effect and its same Request borrow inside the
// original backed execution. This is the first sequence compiler, never a
// second input/check compiler or a durable admission/approval/write permit.
fn LocalCommandBusinessPreparation::prepare_effect_first(
  self : LocalCommandBusinessPreparation,
  configuration_cid : String,
  now : String,
  until : String,
  request : @run_host.ClientRequestIdentity,
  current_time : () -> String,
  http_installations : Array[LocalModelHttpInstallationSettings]?,
  registered_effect : @local_host.NativeRegisteredEffectPlan?,
  source_inputs : @local_host.NativeRegisteredEffectInputs,
  installation : LocalRunInstallation,
) -> Result[Unit, @local_host.NativeLocalEffectPreparationIssue] raise ClientStop {
  guard self.original.business is Some(business) &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_intent is Some(intent) &&
    physical_equal(intent, self.intent) &&
    business.request_body is Some(@local_host.Effect(borrow)) &&
    @local_host.native_client_submitted_preparation(self.preparation)
    is EffectComputation(_) &&
    business.request_run is None &&
    business.effect_model is None else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let project = self.original.project.bind(project => project.mock_declarations)
  let environment : @local_host.NativeLocalFileEffectEnvironment[
    LocalCommandEffectModelPreparationIssue,
  ] = {
    runtime: self.original.runtime,
    registrations: self.original.model_registrations(
      http_installations.unwrap_or([])[:],
    ),
    mock: project.map(mock => {
      occurrence => {
        mock
        .select_request_mock_model(occurrence, self.environment, () => {
          self.capture.configuration_in_original_read()
        })
        .map_err(message => RequestStop(message))
      }
    }),
    project_writes: project.bind(mock => {
      mock.write_installations.map(writes => {
        (writes, installation.store_record_bytes)
      })
    }),
    listings: self.original.file.model_listing_origins(
      project.bind(mock => mock.file_sources),
    ),
  }
  match
    self.capture.prepare_file_effect_in_original_read(
      parent,
      input,
      borrow,
      self.installed_contracts,
      {
        preparation: self.preparation,
        request,
        configuration_cid,
        namespace_id: installation.namespace_id,
        issued_at: now,
        valid_until: until,
        values: installation.source_free,
      },
      environment,
      registered_effect,
      source_inputs,
      {
        model_work: business.model_work,
        retain_work: state => business.effect_model = Some(state),
        return_body: () => business.request_body = None,
        retain_run: run => {
          business.request_run = Some(run)
          business.request_parent = None
          business.request_initial = None
          business.request_input = None
          business.request_intent = None
        },
        live: () => !self.original.closing && !self.original.closed,
      },
      self.principal,
      current_time,
      step => {
        self.original.with_business_request(self.capture, () => step()) catch {
          ClientStop(message) => Err(RequestStop(message))
        }
      },
      failure => {
        match failure {
          EffectPlanPreparation(issue) => EffectPreparation(issue)
          ProjectEffectRecordCodecUnavailable =>
            RequestStop("LocalOriginalStoreRecordCodecUnavailable")
          MockInstallationUnavailable
          | EffectModelPlanPreparation(MockRoute, Unsupported) =>
            RequestStop("LocalOriginalModelUnavailable")
          EffectModelPlanPreparation(_, issue) =>
            EffectPreparation(Compilation(EffectModelPreparation(issue)))
        }
      },
    ) {
    Ok(value) => Ok(value)
    Err(EffectPreparation(issue)) => Err(issue)
    Err(RequestStop(message)) => stop(message)
  }
}
