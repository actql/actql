///|
priv struct LocalInitialModelReplay {
  admission : @local_host.NativeClientSubmittedRunAdmission
  intent : @run_host.ClientSubmittedIntent
}

///|
priv enum LocalOriginalModelReplay {
  CheckpointModelReplay(@local_host.NativeLocalCheckpointSelection)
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
  let settings = configuration.settings
  guard settings.model_http_installations is Some(_) &&
    selected.original.may_need_model_completion() &&
    self.business is Some(business) &&
    !business.request_retiring &&
    self.publication_entrance is None else {
    return selected
  }
  let failure : Ref[String?] = Ref(None)
  let completed : Result[LocalCommonStatusSelection, LocalCommonStatusIssue] = self.with_command_preparation_read(
    (host, capture) => {
      guard local_host_result(
          capture.observed_model_completion_in_original_read(
            selected.authority,
            selected.original,
          ),
        )
        is Some((admission, intent)) &&
        capture.local_submission_current_in_original_read(
          settings.principal,
          settings.connection,
          selected.authority.run_read_scope(),
        ) else {
        return Ok(selected)
      }
      let managed = local_host_result(
        capture.managed_root_path_in_original_read(),
      ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
      guard self.reserve_publication_entrance_in_read(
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
      guard command == "attach" && result is Some(_) else {
        return Ok(selected)
      }
      // Reauthorize the admitted reference before returning this Read and
      // its writer. Never reopen the caller's file to select the new revision.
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
    (_, completed) => completed,
  )
  // Return the writer before the observer projects result availability or
  // waits for another revision. A partial inventory must never block replay.
  if self.publication_entrance is Some(_) {
    command_preparation_result(self.close_business_children(None))
    command_preparation_result(self.close_business_operation())
    command_preparation_result(self.close_business_execution())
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
) -> String raise ClientStop {
  self.run_reply = Some(RunJson)
  self.with_saved_result_preparation(
    (host, capture) => {
      self.run_original_model_resume(
        host,
        capture,
        configuration,
        CheckpointModelReplay(selected),
        input_root,
        command,
        child,
      )
    },
    (_, reply) => {
      guard reply is None else { return reply.unwrap() }
      let stopped = Ref(None)
      command_preparation_result(
        self.close_business_children(Some(run => stopped.val = Some(run))),
      )
      guard stopped.val is Some(run) else {
        stop("LocalOriginalModelClaimUnavailable")
      }
      run.state.state_wire()
    },
  )
}

///|
async fn LocalCommandPreparationOriginal::run_original_model_resume(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : LocalOriginalModelReplay,
  input_root : String,
  command : String,
  child : @argparse.Matches,
  settled_only~ : Bool = false,
) -> String? raise ClientStop {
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
  guard installation.store_record_bytes > 0L &&
    installation.store_record_bytes <= 2147483647L else {
    stop("LocalOriginalModelPreparationUnavailable")
  }
  let (reference, intent) = match selected {
    CheckpointModelReplay(checkpoint) =>
      (
        checkpoint.reference(),
        local_host_result(
          capture.read_original_model_resume_intent_in_original_read(
            checkpoint,
            principal,
            connection,
            installation.namespace_id,
          ),
        ),
      )
    InitialModelReplay(original, replay) =>
      (original.reference(), replay.intent)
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
  let configured = settings.model_http_installations.unwrap_or_else(() => {
    stop("LocalModelHttpInstallationRefused")
  })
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
    installations: configured[:],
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
    let site = if configuration.sources.https_site() is Some(_) &&
      @run_host.client_compiled_run_serialization(recovery.plan.compiled)
      is Some(_) {
      let environment = local_resume_environment(capture, configuration) catch {
        ClientStop(message) => return Err(CommandApplication(message))
      }
      let context = match
        capture.adopted_operator_https_source_in_original_read(
          configuration.sources,
          principal,
          environment,
        ) {
        Ok(value) => value
        Err(issue) => return Err(CommandAdoption(issue))
      }
      match context {
        None => None
        Some(original) => {
          let registered = local_command_registered_effect_check(
            Some(capture),
            settings,
            environment,
            preparing=configuration.adopted_sdk().map(value => value.policy),
            runtime=Some(runtime),
          ) catch {
            ClientStop(message) => return Err(CommandApplication(message))
          }
          let sources = match
            capture.prepare_shared_http_sources_in_original_read(
              original,
              Checked(registered),
            ) {
            Ok(value) => value
            Err(issue) => return Err(CommandAdoption(issue))
          }
          match self.prepare_http_source_ports(capture, runtime, sources) {
            Ok(value) => value
            Err(issue) => return Err(CommandAdoption(issue))
          }
        }
      }
    } else {
      None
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
      declared_source=configuration.sources.declared_file(),
      site~,
      project_files=if configuration.sources.allows_project_directory() {
        Some(open_native_project_directory)
      } else {
        None
      },
      project_workspace=native_project_directory_workspace(),
    )
    .map_err(local_whole_model_resume_issue)
  }
  let execution = match selected {
    CheckpointModelReplay(checkpoint) => {
      let effect : Ref[(async () -> String? raise ClientStop)?] = Ref(None)
      let resumed = command_preparation_result(
        capture.prepare_original_model_resume_driver(
          runtime,
          checkpoint,
          request,
          saved => {
            let project_selection = saved.project_source_selection
            let approval = if configuration.adopted_sdk() is Some(adopted) {
              capture.adopted_sdk_model_recovery_approval_in_original_read(
                adopted.policy,
                saved,
              )
            } else if saved.effect is Some(_) &&
              configuration.sources.resident() is Some(_) {
              // A registered Effect resumes with the same adopted resident
              // Source even when the CLI opened it with explicit settings.
              let policy = local_registered_checkpoint_policy(
                capture, configuration,
              ) catch {
                ClientStop(message) => return Err(CommandApplication(message))
              }
              capture.adopted_sdk_model_recovery_approval_in_original_read(
                policy, saved,
              )
            } else {
              guard configuration.model_authorization is Some(authorization) else {
                return Err(
                  CommandApplication(
                    "LocalModelAuthorizationOriginalNotSelected",
                  ),
                )
              }
              let prepare_environment = environment => {
                local_command_registered_effect_check_in_original_read(
                  capture,
                  settings,
                  environment,
                  runtime=Some(runtime),
                )
                .map(check => check.environment)
                .map_err(issue => @local_host.ModelAuthorizationAdoption(issue))
              }
              if project_selection is Some(cid) {
                return capture
                  .project_file_model_recovery_approval_in_original_read(
                    settings,
                    authorization,
                    cid,
                    () => {
                      let base = local_resume_base_environment(
                        capture, configuration,
                      ) catch {
                        ClientStop(_) =>
                          return Err(
                            @local_host.ModelAuthorizationBindingUnavailable,
                          )
                      }
                      Ok((base, configuration.sources.declared_file()))
                    },
                    prepare_environment~,
                  )
                  .map_err(_ => {
                    CommandApplication(
                      "LocalModelAuthorizationOriginalNotSelected",
                    )
                  })
              }
              let environment = local_resume_environment(capture, configuration) catch {
                ClientStop(message) => return Err(CommandApplication(message))
              }
              let prepare_declared_environment = environment => {
                self.prepare_model_resume_file_environment(
                  capture, configuration, environment, prepare_environment,
                )
              }
              match configuration.sources.declared_file() {
                Some(source) if self.file.declared_sources() is None &&
                  self.project is None =>
                  capture.declared_file_model_recovery_approval_in_original_read(
                    settings,
                    authorization,
                    environment,
                    source,
                    prepare_environment=prepare_declared_environment,
                  )
                Some(source) =>
                  prepare_declared_environment(environment).bind(environment => {
                    capture.declared_file_model_approval_in_original_read(
                      settings, authorization, environment, source,
                    )
                  })
                None if configuration.sources.https_site() is Some(_) &&
                  configuration.sources.resident() is None =>
                  prepare_environment(environment).bind(environment => {
                    capture.selected_source_model_approval_in_original_read(
                      settings, authorization, environment,
                    )
                  })
                None if settings.source_file is None =>
                  self
                  .prepare_model_resume_file_environment(
                    capture,
                    configuration,
                    environment,
                    prepare_environment,
                    include_project_files=true,
                  )
                  .bind(environment => {
                    capture
                    .prepare_project_http_sources_in_original_read(
                      environment, principal,
                    )
                    .map_err(issue => {
                      @local_host.ModelAuthorizationAdoption(issue)
                    })
                    .map(project => {
                      project
                      .map(value => value.check.environment)
                      .unwrap_or(environment)
                    })
                  })
                  .bind(environment => {
                    capture.source_free_model_approval_in_original_read(
                      settings, authorization, environment,
                    )
                  })
                None =>
                  capture.source_free_model_approval_in_original_read(
                    settings, authorization, environment,
                  )
              }
            }
            approval.map_err(_ => {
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
          native_http_diagnostic_ceiling=Some(self.profile.diagnostic_ceiling),
          file_admission=Some(file_admission),
          adopt_effect=Some((saved, materials, model) => {
            try {
              effect.val = Some(
                self.prepare_original_model_effect_resume(
                  capture, runtime, configuration, installation, reference, request,
                  assets, saved, materials, model,
                ),
              )
              Ok(())
            } catch {
              ClientStop(message) => Err(CommandApplication(message))
            }
          }),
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
        @local_host.OriginalModelResumeStopped(state) => return Some(state)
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
          settled_only~,
          file_admission=Some(file_admission),
        ),
      )
      match resumed {
        @local_host.ModelUnchanged => return None
        @local_host.ModelCancellationCommitted(saved) =>
          return Some(saved.wire())
        @local_host.ContinueModelWork(execution) => execution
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
      retain_publication=Some(stage => {
        business.retain_original_values_publication_stage(stage, () => ())
      }),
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
    return Some(wire)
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
    Ok(saved) => Some(saved.wire())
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
  assets : @run_host.ClientLocalProductAssets,
  saved : @run_host.ClientModelResumePreparationOriginal,
  materials : @run_host.ClientEffectRunMaterials,
  model : @local_host.NativeClientMockModelWork,
) -> (async () -> String? raise ClientStop) raise ClientStop {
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
    .select_registered_model_effect_in_original_read(
      runtime,
      policy,
      installation,
      business.file,
      saved,
      materials,
      Some(native_registered_create_sizing()),
    )
    .map_err(issue => {
      match issue {
        ResumeEffectConfiguration | ResumeEffectUnsupported =>
          CommandApplication("LocalOriginalEffectContinuationUnavailable")
        ResumeEffectJournal(cause) => CommandAdoption(cause)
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
      assets,
      work => business.effect_model = Some(work),
    )
    guard adopted is Ok((work, managed)) else {
      stop("LocalOriginalEffectPlanUnavailable")
    }
    business.request_run = Some(managed)
    business.request_parent = None
    (work, managed)
  })
  let close_key = @local_host.NativeLocalHttpSourceCleanup::new()
  self.http_sources.retain(() => close_key.close())
  guard selection.plan.bind_original_target(
      runtime,
      close_key,
      self.profile.diagnostic_ceiling,
      () => {
        self
        .registered_create_transport(capture, runtime, request.operation)
        .capture_transport()
      },
    )
    is Some(target) else {
    stop("LocalOriginalEffectContinuationUnavailable")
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
      ports,
      { target, stop: () => (), },
      reference,
      original_installation.store_record_bytes.to_int(),
      fn(work, _, store) raise Error {
        self.drive_original_model_io(work, store)
      },
    ) catch {
      _ => stop("LocalOriginalEffectContinuationUnavailable")
    }
  }
}

///|
fn local_whole_model_resume_issue(
  issue : @local_host.NativeInstalledWholeModelResumeIssue,
) -> LocalCommandPreparationIssue {
  match issue {
    WholeModelAdoption(cause) | WholeModelFile(RecoveredFileRead(cause)) =>
      CommandAdoption(cause)
    WholeModelStore(cause) | WholeModelFile(RecoveredFileStore(cause)) =>
      CommandStoreOperation(cause)
    WholeModelFile(RecoveredFileModel(RecoveredModelScopes(cause))) =>
      CommandBusinessModelPlan(cause)
    WholeModelFile(RecoveredFileModel(RecoveredModelModule(cause))) =>
      CommandBusinessModelGraph(cause)
    WholeModelFile(_) =>
      CommandApplication("LocalOriginalModelFilePreparationUnavailable")
  }
}

///|
fn local_original_model_resume_issue(
  issue : @local_host.NativeOriginalModelResumeIssue,
) -> LocalCommandPreparationIssue {
  match issue {
    ResumeJournal(cause) => CommandAdoption(cause)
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
    ResumeRequest(_)
    | ResumePlan(_)
    | ResumeStoreRecordLimit
    | ResumeFileUnavailable =>
      CommandApplication("LocalOriginalModelPreparationUnavailable")
  }
}

///|
/// Check the Project on the same registered base as submission.
/// A declared File's own approval still uses the pre-Project Environment.
fn LocalCommandPreparationOriginal::prepare_model_resume_file_environment(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  environment : @checked.CheckEnvironment,
  prepare_registered : (@checked.CheckEnvironment) -> Result[
    @checked.CheckEnvironment,
    @local_host.NativeLocalModelApprovalIssue,
  ],
  include_project_files~ : Bool = false,
) -> Result[
  @checked.CheckEnvironment,
  @local_host.NativeLocalModelApprovalIssue,
] {
  let environment = match prepare_registered(environment) {
    Ok(registered) => registered
    Err(issue) => return Err(issue)
  }
  guard configuration.sources.allows_project_directory() &&
    self.project.bind(project => project.mock_declarations) is None else {
    return Ok(environment)
  }
  if include_project_files {
    return capture
      .prepare_current_project_file_environment_in_original_read(
        environment,
        configuration.settings.principal,
      )
      .map_err(_ => @local_host.ModelAuthorizationBindingUnavailable)
  }
  capture
  .project_source_selection_in_original_read()
  .map_err(issue => @local_host.ModelAuthorizationAdoption(issue))
  .bind(project => {
    guard project is Some(selection) else { return Ok(environment) }
    capture
    .prepare_selected_project_file_check(
      selection,
      environment,
      configuration.settings.principal,
    )
    .map_err(_ => @local_host.ModelAuthorizationBindingUnavailable)
    .map(_ => environment)
  })
}

///|
fn local_resume_environment(
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
) -> @checked.CheckEnvironment raise ClientStop {
  local_command_project_environment(
    local_resume_base_environment(capture, configuration),
    Some(capture),
    configuration.settings,
  )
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
    _ => "LocalResultPublicationNotReady"
  }
}
