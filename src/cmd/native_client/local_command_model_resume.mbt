///|
priv struct LocalInitialModelReplay {
  admission : @local_host.NativeClientSubmittedRunAdmission
  intent : @run_host.ClientSubmittedIntent
}

///|
priv enum LocalOriginalModelReplay[Checkpoint] {
  CheckpointModelReplay(Checkpoint)
  InitialModelReplay(
    @local_host.NativeClientOriginalRunSelection,
    LocalInitialModelReplay,
  )
}

///|
// A status command may complete an original with all replies retained, but
// cannot take the Store from a producer or admit a new Model invocation.
async fn LocalCommandPreparationOriginal::complete_observed_model(
  self : Self,
  configuration : LocalCommandConfiguration,
  selected : LocalCommonStatusSelection,
  input_root : String,
  command : String,
  child : @argparse.Matches,
) -> LocalCommonStatusSelection raise ClientStop {
  guard selected.original.may_need_model_completion() &&
    self.business is Some(business) &&
    !business.request_retiring &&
    (self.publication_entrance is None || self.run_observation is None) else {
    return selected
  }
  let failure : Ref[String?] = Ref(None)
  let completed : Result[LocalCommonStatusSelection, LocalCommonStatusIssue] = self.with_command_preparation_read(
    (host, capture) => {
      guard local_host_result(
          capture.observed_model_resolution_in_original_read(
            selected.authority,
            selected.original,
            @local_host.LocalSubmission,
          ),
        )
        is @local_host.ResolveSavedModel(admission, intent) else {
        return Ok(selected)
      }
      let managed = local_host_result(
        capture.managed_root_path_in_original_read(),
      ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
      guard self.publication_entrance is Some(_) ||
        self.reserve_publication_entrance_in_read(
          managed,
          allow_journal_status=true,
        ) else {
        return Ok(selected)
      }
      let result = self.run_original_model_resume(
        host,
        capture,
        configuration,
        InitialModelReplay(selected.original, { admission, intent, }),
        input_root,
        command,
        child,
        settled_only=true,
      )
      @local_host.reobserve_after_model_completion(
        Ok(selected),
        Ok(result is Some(_)),
        () => {
          // Reauthorize the admitted reference before returning its writer.
          // Do not reopen the caller's file to select the new revision.
          select_common_status_in_original_read(
            capture,
            configuration,
            input_root,
            command,
            child,
            failure,
            admitted_reference=Some(selected.reference),
          )
        },
      )
    },
    (_, completed) => completed,
  )
  // Return the writer before the observer projects result availability or
  // waits for another revision. A partial inventory must never block replay.
  if self.publication_entrance is Some(_) {
    command_preparation_result(self.close_business_children(None))
    self.return_model_writer_before_observation()
    command_preparation_result(self.close_publication_entrance())
  }
  match completed {
    Ok(value) => value
    Err(issue) => stop(local_common_status_failure(issue, failure.val))
  }
}

///|
fn local_original_model_store_selection(
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
) -> (LocalRunInstallation, String) raise ClientStop {
  let run_file = configuration.settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
  let run = configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  let managed = local_host_result(capture.managed_root_path_in_original_read()).unwrap_or_else(() => {
      stop("LocalManagedRootRequired")
    },
  )
  (run, managed)
}

///|
fn LocalCommandConfiguration::bind_original_model_operator_runtime(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  run_file : String,
) -> Unit raise ClientStop {
  let settings = self.settings
  local_host_result(
    capture.bind_packaged_runtime_in_original_read(
      runtime,
      settings.principal,
      settings.connection,
      self.environment_name,
      run_file,
      "runtime.json",
    ),
  )
  |> ignore
}

///|
async fn LocalCommandPreparationOriginal::resume_original_model(
  self : Self,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  input_root : String,
  command : String,
  child : @argparse.Matches,
  observe_after_return~ : Bool,
) -> (String, @local_host.NativeLocalCheckpointSelection?) raise ClientStop {
  self.run_reply = Some(RunJson)
  let (wire, observe) = self.with_command_preparation_read(
    (host, capture) => {
      Ok(
        self.run_original_model_resume(
          host,
          capture,
          configuration,
          CheckpointModelReplay(selected),
          input_root,
          command,
          child,
        ),
      ) catch {
        ClientStop(message) => Err(message)
      }
    },
    (_, reply) => {
      if !observe_after_return &&
        reply is Ok(Some(value)) &&
        @local_host.native_model_resume_observation(Some(value), None)
        is Some((wire, _)) {
        return (wire, false)
      }
      let store_failure = self.business.bind(business => business.store_failure)
      let writer_busy = reply is Err(_) &&
        store_failure is Some(failure) &&
        @local_host.native_model_resume_after_store_open_refusal(
          failure.issue(),
        )
        is Some(_)
      let stopped = Ref(None)
      let returned = self.close_business_children(
        Some(run => stopped.val = Some(run)),
      )
      if returned is Err(_) && reply is Err(_) && store_failure is Some(failure) {
        self.retain_primary(CommandBusinessStore(failure.issue()))
      }
      command_preparation_result(returned)
      if writer_busy && observe_after_return && stopped.val is None {
        return ("", true)
      }
      let wire = match reply {
        Ok(original) => original
        Err(message) => {
          guard stopped.val.bind(run => run.returned_unpublished()) is Some(_) else {
            stop(message)
          }
          None
        }
      }
      @local_host.native_model_resume_observation(wire, stopped.val).unwrap_or_else(() => {
          stop("LocalOriginalModelClaimUnavailable")
        },
      )
    },
  )
  self.reply_outcome = Some(Ok(wire))
  guard observe_after_return && observe else { return (wire, None) }
  self.return_model_writer_before_observation()
  (wire, Some(selected))
}

///|
// Only after the Work and Store children have acknowledged their return may
// status borrow the same Journal without the producer's execution frame.
fn LocalCommandPreparationOriginal::return_model_writer_before_observation(
  self : Self,
) -> Unit raise ClientStop {
  command_preparation_result(
    self.close_business_operation(operation => {
      operation.return_captured_observation_store()
    }),
  )
  command_preparation_result(self.close_business_execution())
}

///|
async fn LocalCommandPreparationOriginal::run_original_model_resume(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : LocalOriginalModelReplay[
    @local_host.NativeLocalCheckpointSelection,
  ],
  input_root : String,
  command : String,
  child : @argparse.Matches,
  settled_only~ : Bool = false,
) -> @local_host.NativeModelResumeReply? raise ClientStop {
  guard self.business is Some(business) &&
    self.host is Some(arena) &&
    self.pair is Some(pair) &&
    self.inner_library is Some(crypto) &&
    self.runtime is Some(runtime) &&
    configuration.settings.run_file is Some(run_file) &&
    runtime.installed_assets() is Ok((assets, contracts)) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let settings = configuration.settings
  let (principal, connection) = (settings.principal, settings.connection)
  match configuration.adopted_sdk() {
    Some(adopted) =>
      local_host_result(
        capture.bind_adopted_sdk_runtime_in_original_read(
          runtime,
          adopted.policy,
        ),
      )
      |> ignore
    None =>
      configuration.bind_original_model_operator_runtime(
        capture, runtime, run_file,
      )
  }
  let (installation, managed_path) = local_original_model_store_selection(
    capture, configuration,
  )
  let (reference, intent, continuation) = match selected {
    CheckpointModelReplay(checkpoint) =>
      match
        local_host_result(
          capture.select_original_model_resume_in_original_read(
            checkpoint,
            principal,
            connection,
            installation.namespace_id,
            local_utc_now(),
          ),
        ) {
        @local_host.ObserveOriginalModelResume(saved) =>
          return Some(ResumeObserved(saved))
        @local_host.OpenOriginalModelResumeStore(work) =>
          (checkpoint.reference(), work.intent(), CheckpointModelReplay(work))
      }
    InitialModelReplay(original, replay) =>
      (
        original.reference(),
        replay.intent,
        InitialModelReplay(original, replay),
      )
  }
  guard installation.store_record_bytes > 0L &&
    installation.store_record_bytes <= 2147483647L else {
    stop("LocalOriginalModelPreparationUnavailable")
  }
  let input : LocalCommandBusinessInput = {
    root: input_root,
    operation: command,
    arguments: child,
    retained_intent: Some(intent),
  }
  command_preparation_result(
    self.prepare_business_request_capacity(
      capture,
      input,
      installation=Some(installation),
      saved_computation=selected is CheckpointModelReplay(_),
    ),
  )
  self.begin_business_request(capture)
  guard business.request_parent is Some(parent) &&
    business.operation is Some(operation) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let library = arena
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalCheckpointReadUnavailable"))
  command_preparation_result(
    operation.activate().map_err(issue => CommandStoreOperation(issue)),
  )
  let store = self.open_business_store(
    library,
    managed_path,
    installation,
    self.expected_publication_root(),
  )
  let claimant = local_generation_cid(crypto)
  let result_policy = "sha256:" + @sha.hex(@utf8.encode(assets.result_policy))
  let configured = settings.model_http_installations.unwrap_or([])
  let model_issue = issue => {
    self.retain_primary(CommandBusinessModel(issue))
    @local_values.Fenced
  }
  let operation_issue = issue => {
    self.retain_primary(CommandStoreOperation(issue))
    @local_values.Fenced
  }
  let request : @local_host.NativeOriginalModelResumeRequest[
    LocalCommandBusinessInput,
  ] = {
    parent,
    input,
    operation,
    store,
    claimant,
    contracts,
    namespace_id: installation.namespace_id,
    subjects: (principal, connection),
    account_source: @local_host.LocalModelAccount,
    store_record_bytes: installation.store_record_bytes,
    result_policy,
    registrations: self.model_registrations(configured[:]),
    clock: local_utc_now,
  }
  let provider = fn(
    plan : @local_host.NativeOriginalModelHttpRecoveryPlan,
    index : Int32,
    prefix : @execution.GeneratedSequence,
    suffix : @execution.GeneratedSequence?,
  ) {
    self.configured_native_model_provider(
      business,
      plan.graphs[index],
      plan.bounds[index],
      index,
      prefix,
      suffix,
    )
  }
  let retain_reads = fn(owner : @local_host.NativeLocalModelReadOwnership) {
    business.model_run = Some({ owner, requirements: None, })
  }
  let retain_managed = fn(
    managed : @local_values.ClientInstalledManagedRun,
    requirements : @local_values.ClientLocalRequirements?,
  ) {
    if business.model_run is Some(model) {
      business.model_run = Some({ ..model, requirements, })
    }
    business.request_run = Some(managed)
    business.request_parent = None
  }
  let retain_work = fn(work : @local_host.NativeClientMockModelWork) {
    business.model_work.push(work)
  }
  let file_admission = fn(
    request : @local_host.NativeOriginalModelResumeRequest[
      LocalCommandBusinessInput,
    ],
    recovery : @local_host.NativeWholeModelRecovery,
    retain_reads : (@local_host.NativeLocalModelReadOwnership) -> Unit,
    retain_managed : (@local_values.ClientInstalledManagedRun) -> Unit,
  ) {
    let site = if configuration.sources.https_site() is Some(_) {
      let environment = local_resume_environment(capture, configuration) catch {
        ClientStop(message) => return Err(CommandApplication(message))
      }
      let registered = local_command_registered_effect_check(
        capture,
        runtime,
        settings,
        environment,
        preparing=configuration.adopted_sdk().map(value => value.policy),
      ) catch {
        ClientStop(message) => return Err(CommandApplication(message))
      }
      match
        capture
        .adopted_operator_https_source_in_original_read(
          configuration.sources,
          principal,
          environment,
        )
        .bind(original => {
          capture.recovery_site_originals_in_original_read(original, registered)
        })
        .bind(sources => {
          self.prepare_http_source_ports(capture, runtime, sources)
        }) {
        Ok(ports) => ports
        Err(issue) => return Err(CommandAdoption(issue))
      }
    } else {
      None
    }
    let query_contracts = match runtime.query_contract_assets() {
      Ok(value) => value
      Err(issue) => return Err(CommandRuntime(issue))
    }
    business.file
    .admit_installed_whole_model_resume(
      capture,
      request,
      recovery,
      (index, prefix, suffix) => {
        self.configured_native_model_provider(
          business,
          recovery.plan.graphs[index],
          recovery.plan.bounds[index],
          index,
          prefix,
          suffix,
        )
      },
      retain_reads,
      retain_managed,
      publication_original=(
        run_file,
        configuration.adopted_sdk().map(adopted => adopted.policy),
      ),
      site~,
      query_contracts~,
      project_files=Some(open_native_project_directory),
      project_workspace=native_project_directory_workspace(),
    )
    .map_err(local_original_model_resume_issue)
  }
  let effect : Ref[
    (async () -> @local_host.NativeModelResumeReply? raise ClientStop)?,
  ] = Ref(None)
  let adopt_effect = (saved, materials, model) => {
    try {
      effect.val = Some(
        self.prepare_original_model_effect_resume(
          capture, runtime, configuration, installation, reference, request, saved,
          materials, model,
        ),
      )
      Ok(())
    } catch {
      ClientStop(message) => Err(CommandApplication(message))
    }
  }
  let execution = match continuation {
    CheckpointModelReplay(work) => {
      let resumed = command_preparation_result(
        capture.prepare_original_model_resume_driver(
          runtime,
          work,
          request,
          (saved, compiled) => {
            let policy = local_registered_checkpoint_policy(
              capture, configuration,
            ) catch {
              ClientStop(message) => return Err(CommandApplication(message))
            }
            capture
            .adopted_sdk_model_recovery_approval_in_original_read(
              runtime,
              policy,
              saved,
              compiled.owner,
              business.file,
            )
            .map_err(_ => {
              CommandApplication("LocalModelAuthorizationOriginalNotSelected")
            })
          },
          provider,
          retain_reads,
          retain_managed,
          retain_work,
          local_original_model_resume_issue,
          model_issue,
          operation_issue,
          file_admission=Some(file_admission),
          adopt_effect=Some(adopt_effect),
        ),
      )
      match resumed {
        @local_host.OriginalModelResumeReady(execution) => execution
        @local_host.OriginalEffectModelResumeReady => {
          guard effect.val is Some(run) else {
            stop("LocalOriginalModelExecutionUnavailable")
          }
          return run()
        }
        @local_host.OriginalModelResumeObserved(state) =>
          return Some(ResumeObserved(state))
        @local_host.OriginalModelResumeNotClaimed(_) =>
          stop("LocalOriginalModelClaimUnavailable")
      }
    }
    InitialModelReplay(original, replay) => {
      let resumed = command_preparation_result(
        capture.prepare_settled_model_completion_in_original_read(
          runtime,
          replay.admission,
          reference,
          request,
          provider,
          retain_reads,
          retain_managed,
          retain_work,
          local_original_model_resume_issue,
          model_issue,
          operation_issue,
          definition => {
            host
            .bind_original_run_publisher(
              operation,
              principal,
              connection,
              original.request(),
              definition,
              run_file,
              store,
              sdk_policy=configuration
                .adopted_sdk()
                .map(adopted => adopted.policy),
            )
            .map_err(_ => {
              CommandApplication("LocalPublicationAuthorityUnavailable")
            })
          },
          adopt_effect~,
          settled_only~,
          file_admission=Some(file_admission),
        ),
      )
      match resumed {
        @local_host.ModelUnchanged => return None
        @local_host.ModelCancellationCommitted(saved) =>
          return Some(ResumeState(saved.wire()))
        @local_host.ContinueModelWork(execution) => execution
        @local_host.ContinueEffectModelWork => {
          guard effect.val is Some(run) else {
            stop("LocalOriginalModelExecutionUnavailable")
          }
          return run()
        }
      }
    }
  }
  let plan = execution.plan
  let definition = execution.original.definition
  let publication = match
    execution.prepare_publication(
      host,
      capture,
      run_file,
      reference,
      installation.retention,
      installation.result_payload_bytes,
      claimant,
      publisher => business.publication_publisher = Some(publisher),
      sdk_policy=configuration.adopted_sdk().map(adopted => adopted.policy),
    ) {
    Ok(value) => value
    Err(ResumePublisher(_)) => stop("LocalPublicationAuthorityUnavailable")
    Err(ResumePublicationAuthoring) =>
      stop("LocalValuesPublicationEvidenceUnavailable")
    Err(ResumePublicationOccurrence(_)) => stop("LocalGenerationUnavailable")
  }
  let file : @local_host.NativeOriginalModelFileResumeWork? = if business.file.model_recovery()
    is Some(_) {
    guard business.model_run is Some(model) else {
      stop("LocalOriginalModelPreparationUnavailable")
    }
    let (entry, generations) = self.prepare_selected_file_work_entry(
      host,
      capture,
      principal,
      connection,
      plan.compiled.owner,
      plan.compiled,
      definition,
      execution.request_identity(),
      publication.publisher,
    )
    Some({
      file: business.file,
      entry,
      generations,
      attempt: claimant,
      reads: model.owner,
      retention: publication.run.retention,
    })
  } else {
    None
  }
  let work = match
    execution.drive_work_in_original_read(
      host,
      assets,
      file,
      () => @env.now().to_double(),
      opened => {
        match opened {
          Ok(work) => business.values_work = Some(work)
          Err(failure) => business.values_failure = Some(failure)
        }
      },
      issue => self.retain_primary(CommandBusinessModel(issue)),
      active => business.active = active,
      original_model_issue=() => {
        match self.primary {
          Some(CommandBusinessModel(cause)) => Some(cause)
          _ => None
        }
      },
      retain_publication=stage => {
        business.retain_original_values_publication_stage(stage, () => ())
      },
    ) {
    Ok(value) => value
    Err(ModelBusiness(issue)) => {
      self.retain_primary(CommandStoreOperation(issue))
      stop("LocalBusinessScopeUnavailable")
    }
    Err(ModelFileWork(issue)) => stop(local_file_open_failure_message(issue))
    Err(ModelValuesWork(issue)) => {
      local_values_command_diagnostic(
        @local_host.native_client_values_work_failure_issue(issue),
      )
      stop("LocalOriginalModelWorkUnavailable")
    }
    Err(ModelValuesUnavailable) => stop("LocalOriginalModelWorkUnavailable")
  }
  if work is @local_host.WaitingOriginalModel(wire) {
    return Some(ResumeWaiting(wire))
  }
  let published = publication.publish(
    work,
    stage => business.retain_original_values_publication_stage(stage, () => ()),
    issue => {
      self.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelWorkUnavailable"
    },
    issue => local_original_model_publication_refusal(business, issue),
  )
  match published {
    Ok(saved) => Some(ResumeState(saved.wire()))
    Err(message) => stop(message)
  }
}

///|
/// The command retains its original Work and lends the same Native transport
/// and Request turns used by a fresh registered Effect.
fn LocalCommandPreparationOriginal::prepare_original_model_effect_resume(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  configuration : LocalCommandConfiguration,
  installation : LocalRunInstallation,
  reference : @local_host.NativeClientSubmissionReference,
  request : @local_host.NativeOriginalModelResumeRequest[
    LocalCommandBusinessInput,
  ],
  saved : @run_host.ClientModelResumePreparationOriginal,
  materials : @run_host.ClientEffectRunMaterials,
  model : @local_host.NativeEffectModelResume,
) -> (async () -> @local_host.NativeModelResumeReply? raise ClientStop) raise ClientStop {
  guard self.business is Some(business) &&
    self.host is Some(arena) &&
    business.execution is Some(execution) &&
    business.effect_model is None &&
    business.request_run is None else {
    stop("LocalOriginalEffectContinuationUnavailable")
  }
  let policy = local_registered_checkpoint_policy(capture, configuration)
  let selection = command_preparation_result(
    capture
    .select_model_effect_in_original_read(
      runtime,
      policy,
      installation,
      business.file,
      saved,
      materials,
      Some(native_registered_create_sizing()),
      request.contracts,
      model,
      project_files=Some(open_native_project_directory),
      project_workspace=native_project_directory_workspace(),
    )
    .map_err(issue => {
      match issue {
        ResumeEffectConfiguration =>
          CommandApplication("LocalOriginalModelPreparationUnavailable")
        ResumeEffectUnsupported =>
          CommandApplication("LocalExecutionProfileUnsupported")
        ResumeEffectJournal(cause) => CommandAdoption(cause)
        ResumeEffectFile(cause) => local_recovered_file_issue(cause)
        ResumeEffectSelection(cause) =>
          CommandBusinessEffectProposals(Managed(cause))
      }
    }),
  )
  let (work, managed) = self.with_business_request(capture, () => {
    let adopted = selection.adopt_resumed_model_work(
      saved,
      materials,
      model,
      request.parent,
      request.input,
      request.contracts,
      work => business.effect_model = Some(work),
    )
    let (work, managed) = match adopted {
      Ok(value) => value
      Err(ProjectPlan(issue)) => {
        self.effect_preparation_stop(Construction(issue))
        stop("LocalOriginalEffectPlanUnavailable")
      }
      Err(_) => stop("LocalOriginalEffectPlanUnavailable")
    }
    business.request_run = Some(managed)
    business.request_parent = None
    (work, managed)
  })
  let selected_writers = selection.bind_resumed_writers(plan => {
    let target = self.bind_file_effect_target(
      plan,
      capture,
      runtime,
      request.operation,
    ) catch {
      ClientStop(message) => return Err(message)
    }
    Ok({ target, stop: () => (), })
  })
  let writers = match selected_writers {
    Ok(writers) => writers
    Err(message) => stop(message)
  }
  let ports = self.borrow_file_effect_ports(
    capture,
    work,
    managed,
    business,
    arena,
    execution,
    () => (request.operation, request.store),
    _ => (),
  )
  let original_installation = selection.installation
  async fn() raise ClientStop {
    work.run_resumed_model_in_original_read(
      capture,
      managed,
      policy,
      request.operation,
      request.store,
      original_installation,
      saved,
      model,
      Some(@local_host.AdoptedLocalCheckpointAnswer),
      ports,
      writers,
      reference,
      original_installation.store_record_bytes.to_int(),
      fn(work, _, store) raise Error {
        self.drive_original_model_io(work, store)
      },
    ) catch {
      issue =>
        project_file_effect_failure(issue, failure => {
          self.stop_file_effect(failure)
        })
    }
  }
}

///|
fn local_original_model_resume_issue(
  issue : @local_host.NativeOriginalModelResumeIssue,
) -> LocalCommandPreparationIssue {
  match issue {
    ResumeJournal(cause) => CommandAdoption(cause)
    ResumeObservation(cause) =>
      CommandApplication(local_saved_state_issue(cause))
    ResumeStore(cause) => CommandStoreOperation(cause)
    ResumeHttp(cause) => CommandBusinessModelHttp(cause)
    ResumeRequest(
      @local_host.SavedTaskRecovery(@local_values.Preparation(cause)),
    )
    | ResumeRequest(@local_host.SavedEffectPreparation(cause)) =>
      CommandRequestPreparation(cause)
    ResumeAdmission(@local_host.RecoveredModelScopes(cause)) =>
      CommandBusinessModelPlan(cause)
    ResumeAdmission(@local_host.RecoveredModelModule(cause)) =>
      CommandBusinessModelGraph(cause)
    ResumeAdmission(@local_host.RecoveredModelQuantities) =>
      CommandBusinessChildren
    ResumeWork(cause) => CommandBusinessModel(cause)
    ResumeRecoveredFilePreparation(cause) => local_recovered_file_issue(cause)
    ResumeRecoveredFileCaptureCapacity(cause) =>
      CommandApplication(local_file_open_failure_message(cause))
    ResumeRecoveredFileSelection
    | ResumeRecoveredFileCapture(_)
    | ResumeRecoveredFileQuantities =>
      CommandApplication("LocalOriginalModelFilePreparationUnavailable")
    ResumeRequest(_)
    | ResumePlan(_)
    | ResumeStoreRecordLimit
    | ResumeFileUnavailable =>
      CommandApplication("LocalOriginalModelPreparationUnavailable")
  }
}

///|
fn local_resume_environment(
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
) -> @checked.CheckEnvironment raise ClientStop {
  let environment = local_command_project_source_environment(
    local_resume_base_environment(capture, configuration),
    Some(capture),
    configuration.settings,
  )
  guard command_preparation_invocation.val is Some(owner) &&
    owner.project.bind(project => project.mock_declarations) is Some(mock) else {
    return environment
  }
  match
    mock.bind_checked_request_mock_environment(
      environment,
      capture,
      configuration.settings.principal,
    ) {
    Ok(value) => value
    Err(issue) => {
      owner.retain_primary(CommandProjectMock(issue))
      stop("InvalidProjectBindings")
    }
  }
}

///|
fn local_resume_base_environment(
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
) -> @checked.CheckEnvironment raise ClientStop {
  let configuration_text = @utf8.decode(configuration.configuration_body) catch {
    _ => stop("LocalConfigurationChanged")
  }
  let (name, evidence) = local_configuration(configuration_text)
  let body = local_host_result(
    capture.selected_configuration_in_original_read(name),
  )
  if name != configuration.environment_name ||
    body != configuration.environment_body {
    stop("LocalConfigurationChanged")
  }
  let wire = @utf8.decode(body) catch {
    _ => stop("InvalidLocalCheckEnvironment")
  }
  local_admitted_check_environment(wire, evidence).unwrap_or_else(() => {
    stop("InvalidLocalCheckEnvironment")
  })
}

///|
fn local_original_model_publication_refusal(
  business : LocalCommandBusinessOriginal,
  issue : @local_host.NativeLocalValuesExecutionPublicationIssue,
) -> String {
  match issue {
    Preparation(Service(cause)) => {
      business.publication_failure = Some(cause)
      "LocalPublicationAuthorityUnavailable"
    }
    Preparation(Prepare(cause)) => {
      business.publication_failure = Some(cause)
      local_values_publication_failure_message(cause)
    }
    SourceWork(cause) if cause.is_restored_execution_capacity_refusal() =>
      local_file_open_failure_message(cause)
    Commit(cause) if cause.confirmed_storage_capacity_refusal() =>
      local_confirmed_publication_capacity_message()
    _ => "LocalResultPublicationNotReady"
  }
}
