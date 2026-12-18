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
  let (recovery, continuation) = capture.claim_original_model_work(
      selected,
      principal,
      connection,
      installation.namespace_id,
      store,
      local_utc_now,
      saved => {
        capture.prepare_registered_model_resume_in_original_read(
          saved,
          selected,
          result_policy,
          configured[:],
          claimant,
          () => {
            let approval = if configuration.adopted_sdk() is Some(_) {
              capture.adopted_sdk_model_recovery_approval_in_original_read()
            } else {
              let environment = local_model_resume_environment(
                capture, configuration,
              ) catch {
                ClientStop(message) => return Err(CommandApplication(message))
              }
              capture.source_free_model_approval_in_original_read(
                settings, authorization, environment,
              )
            }
            approval.map_err(_ => {
              CommandApplication("LocalModelAuthorizationOriginalNotSelected")
            })
          },
          () => {
            Ok(
              self.with_business_request(capture, () => {
                @local_host.prepare_native_saved_model_request(
                  parent, input, selected, saved,
                ) catch {
                  @local_values.Preparation(issue) => {
                    self.retain_primary(CommandRequestPreparation(issue))
                    stop("LocalOriginalModelPreparationUnavailable")
                  }
                  _ => stop("LocalOriginalModelPreparationUnavailable")
                }
              }),
            ) catch {
              ClientStop(message) => Err(CommandApplication(message))
            }
          },
          issue => CommandBusinessModelHttp(issue),
          _ => CommandApplication("LocalOriginalModelPreparationUnavailable"),
        )
      },
      issue => CommandAdoption(issue),
    )
    |> command_preparation_result
  let claim = match continuation {
    @local_host.RunOriginalModel(claim) => claim
    @local_host.StoppedOriginalModel(state) => return state
    @local_host.OriginalModelNotClaimed(_) =>
      stop("LocalOriginalModelClaimUnavailable")
  }
  let plan = recovery.plan
  let definition = recovery.original.definition
  let component = (prefix, suffix) => {
    self.configured_native_model_provider(
      business,
      plan.graph,
      plan.bounds,
      0,
      prefix,
      suffix,
    )
  }
  let requirements = self.with_business_request(capture, () => {
    let (managed, requirements) = command_preparation_result(
      @local_host.admit_original_recovered_model_work(
        parent,
        input,
        selected.request(),
        definition,
        plan,
        contracts,
        component,
        owner => business.model_run = Some({ owner, requirements: None, }),
      ).map_err(issue => {
        match issue {
          @local_host.RecoveredModelScopes(cause) =>
            CommandBusinessModelPlan(cause)
          @local_host.RecoveredModelModule(cause) =>
            CommandBusinessModelGraph(cause)
          @local_host.RecoveredModelQuantities => CommandBusinessChildren
        }
      }),
    )
    if business.model_run is Some(model) {
      business.model_run = Some({ ..model, requirements: Some(requirements), })
    }
    business.request_run = Some(managed)
    business.request_parent = None
    requirements
  })
  let model = self.require_model_step(
    capture.attach_original_model_http_resume_in_original_read(
      runtime,
      plan,
      definition,
      claim,
      operation,
      store,
      principal,
      connection,
      installation.namespace_id,
      local_utc_now,
    ),
  )
  business.model_work.push(model)
  let model_issue = issue => {
    self.retain_primary(CommandBusinessModel(issue))
    @local_values.Fenced
  }
  let operation_issue = issue => {
    self.retain_primary(CommandStoreOperation(issue))
    @local_values.Fenced
  }
  let driver = model.original_model_resume_driver(
    operation,
    store,
    @model.model_call_settlement_export_limits(
      installation.store_record_bytes.to_int(),
      plan.bounds.model.max_work,
    ),
    () => {
      Ok(
        @local_values.ModelAwaitPhysical(() => {
          model.with_scheduled_model_original_read(
            operation,
            () => {
              model.drive_native_model_http_step(
                Some(runtime),
                store,
                model_issue,
                model_issue,
                model_issue,
                missing_call=Some(() => model_issue(@local_host.ForeignOriginal)),
              )
            },
            operation_issue,
          )
        }),
      )
    },
    model_issue,
    operation_issue,
  )
  let publisher = host
    .bind_original_run_publisher(
      operation,
      principal,
      connection,
      selected.request(),
      definition,
      run_file,
      store,
      sdk_policy=configuration.adopted_sdk().map(adopted => adopted.policy),
    )
    .unwrap_or_else(() => stop("LocalPublicationAuthorityUnavailable"))
  business.publication_publisher = Some(publisher)
  let authoring = @run_host.prepared_client_authoring_context_evidence(
    plan.materials.prepared,
    plan.authoring,
    65536,
    8192,
    64,
  ).unwrap_or_else(() => stop("LocalValuesPublicationEvidenceUnavailable"))
  let (publication_intent, occurrence) = publisher
    .original_values_publication_intent(claimant, local_utc_now())
    .unwrap_or_else(() => stop("LocalGenerationUnavailable"))

  let driven = operation.with_original_business_async(
    async fn() noraise {
      business.active = true
      match
        host.open_original_values_work(
          operation,
          principal,
          connection,
          selected.request(),
          plan.materials.prepared,
          plan.compiled,
          definition,
          contracts,
          assets.values,
          Some(assets.fragment),
          assets.ordered,
          requirements,
          managed=business.request_run,
          decision_store=Some(store),
          scheduled_model=Some(driver),
          resumed_model=Some((claim, claimant, local_utc_now)),
          schedule_clock=() => @env.now().to_double(),
          retain_opened=Some(opened => {
            match opened {
              Ok(work) => business.values_work = Some(work)
              Err(failure) => business.values_failure = Some(failure)
            }
          }),
        ) {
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
  let published = capture.publish_completed_original_model_values(
    operation,
    publisher,
    selected.reference(),
    { compiled: plan.compiled, definition, retention: installation.retention, },
    work,
    model,
    plan.materials.compilation.infers,
    result_policy,
    installation.result_payload_bytes,
    authoring,
    publication_intent,
    occurrence,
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
