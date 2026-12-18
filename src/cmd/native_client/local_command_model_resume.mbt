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
async fn LocalCommandPreparationOriginal::resume_original_model(
  self : Self,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  input_root : String,
  command : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  self.present_command((host, capture) => {
    let reply = self.run_original_model_resume(
      host, capture, configuration, selected, input_root, command, child,
    )
    PresentedCommand(reply)
  })
}

///|
async fn LocalCommandPreparationOriginal::run_original_model_resume(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  input_root : String,
  command : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  guard self.business is Some(business) &&
    self.host is Some(arena) &&
    self.pair is Some(pair) &&
    self.inner_library is Some(crypto) &&
    self.runtime is Some(runtime) &&
    configuration.settings.run_file is Some(run_file) &&
    configuration.model_authorization is Some(authorization) &&
    runtime.installed_assets() is Ok((assets, contracts)) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let settings = configuration.settings
  let (principal, connection) = (settings.principal, settings.connection)
  let bound = match configuration.adopted_sdk() {
    Some(adopted) =>
      local_host_result(
        capture.bind_adopted_sdk_runtime_in_original_read(
          runtime,
          adopted.policy,
        ),
      )
    None =>
      local_host_result(
        capture.bind_packaged_runtime_in_original_read(
          runtime,
          principal,
          connection,
          configuration.environment_name,
          run_file,
          "runtime.json",
        ),
      )
  }
  ignore(bound)
  let (installation, managed_path) = local_original_model_store_selection(
    capture, configuration,
  )
  guard installation.store_record_bytes > 0L &&
    installation.store_record_bytes <= 2147483647L else {
    stop("LocalOriginalModelPreparationUnavailable")
  }
  let intent = local_host_result(
    capture.read_original_model_resume_intent_in_original_read(
      selected,
      principal,
      connection,
      installation.namespace_id,
    ),
  )
  let input : LocalCommandBusinessInput = {
    root: input_root,
    operation: command,
    arguments: child,
    retained_intent: Some(intent),
  }
  command_preparation_result(
    self.prepare_business_request_capacity(capture, input, saved_model=true),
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
  let resumed = command_preparation_result(
    capture.prepare_original_model_resume_driver(
      runtime,
      selected,
      {
        parent,
        input,
        operation,
        store,
        claimant,
        contracts,
        namespace_id: installation.namespace_id,
        subjects: (principal, connection),
        store_record_bytes: installation.store_record_bytes,
        result_policy,
        installations: configured[:],
        clock: local_utc_now,
      },
      () => {
        let approval = if configuration.adopted_sdk() is Some(_) {
          capture.adopted_sdk_model_recovery_approval_in_original_read()
        } else {
          let environment = local_model_resume_environment(
            capture, configuration,
          ) catch {
            ClientStop(message) => return Err(CommandApplication(message))
          }
          match configuration.declared_file_source {
            Some(source) =>
              capture.declared_file_model_approval_in_original_read(
                settings, authorization, environment, source,
              )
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
      (plan, index, prefix, suffix) => {
        self.configured_native_model_provider(
          business,
          plan.materials.compilation.infers[index],
          plan.bounds[index],
          index,
          prefix,
          suffix,
        )
      },
      owner => business.model_run = Some({ owner, requirements: None, }),
      (managed, requirements) => {
        if business.model_run is Some(model) {
          business.model_run = Some({ ..model, requirements, })
        }
        business.request_run = Some(managed)
        business.request_parent = None
      },
      work => business.model_work.push(work),
      local_original_model_resume_issue,
      model_issue,
      operation_issue,
      file_admission=Some((request, recovery, claim) => {
        business.file
        .admit_installed_whole_model_resume(
          capture,
          request,
          recovery,
          claim,
          (prefix, suffix) => {
            self.configured_native_model_provider(
              business,
              recovery.plan.materials.compilation.infers[0],
              recovery.plan.bounds[0],
              0,
              prefix,
              suffix,
            )
          },
          owner => business.model_run = Some({ owner, requirements: None, }),
          managed => {
            business.request_run = Some(managed)
            business.request_parent = None
          },
          declared_source=configuration.declared_file_source,
        )
        .map_err(local_whole_model_resume_issue)
      }),
    ),
  )
  let execution = match resumed {
    @local_host.OriginalModelResumeReady(execution) => execution
    @local_host.OriginalModelResumeStopped(state) => return state
    @local_host.OriginalModelResumeNotClaimed(_) =>
      stop("LocalOriginalModelClaimUnavailable")
  }
  let plan = execution.recovery.plan
  let definition = execution.recovery.original.definition
  let publication = match
    execution.prepare_publication(
      host,
      capture,
      run_file,
      selected.reference(),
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
  let file = if business.file.model_recovery() is Some(_) {
    guard business.model_run is Some(model) else {
      stop("LocalOriginalModelPreparationUnavailable")
    }
    let (entry, generations) = self.prepare_selected_file_work_entry(
      host,
      capture,
      principal,
      connection,
      plan.materials.prepared,
      plan.compiled,
      definition,
      selected.request(),
      publication.publisher,
    )
    Some((entry, generations, model.owner))
  } else {
    None
  }
  let driven = operation.with_original_business_async(
    async fn() noraise {
      business.active = true
      if file is Some((entry, generations, reads)) {
        return execution
          .open_whole_file_work(
            host,
            business.file,
            entry,
            generations,
            claimant,
            reads,
            publication.run.retention,
            issue => self.retain_primary(CommandBusinessModel(issue)),
          )
          .map_err(local_file_open_failure_message)
      }
      match
        execution.open_values_work(host, assets, () => @env.now().to_double(), opened => {
          match opened {
            Ok(work) => business.values_work = Some(work)
            Err(failure) => business.values_failure = Some(failure)
          }
        }) {
        Some(Ok(work)) => Ok(work)
        Some(Err(failure)) => {
          local_values_command_diagnostic(
            @local_host.native_client_values_work_failure_issue(failure),
          )
          Err("LocalOriginalModelWorkUnavailable")
        }
        None => Err("LocalOriginalModelWorkUnavailable")
      }
    },
    issue => {
      self.retain_primary(CommandStoreOperation(issue))
      "LocalBusinessScopeUnavailable"
    },
  )
  let work = match driven {
    Ok(value) => value
    Err(message) => stop(message)
  }
  business.active = false
  if work is @local_host.WaitingOriginalModel(wire) {
    return wire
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
    Ok(saved) => saved.wire()
    Err(message) => stop(message)
  }
}

///|
fn local_whole_model_resume_issue(
  issue : @local_host.NativeInstalledWholeModelResumeIssue,
) -> LocalCommandPreparationIssue {
  match issue {
    WholeModelAdoption(cause) => CommandAdoption(cause)
    WholeModelStore(cause) => CommandStoreOperation(cause)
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
    ResumeRequest(@local_values.Preparation(cause)) =>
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
fn local_model_resume_environment(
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
  let environment = local_admitted_check_environment(wire, evidence).unwrap_or_else(() => {
      stop("InvalidLocalCheckEnvironment")
    },
  )
  local_command_project_environment(
    environment,
    Some(capture),
    configuration.settings,
  )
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
