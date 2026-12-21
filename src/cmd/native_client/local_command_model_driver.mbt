///|
// Build only from the already selected installation, Run and Store. Each
// retained work slot is published to command cleanup before the next slot.
fn LocalCommandBusinessPreparation::prepare_configured_model_works(
  self : Self,
  business : LocalCommandBusinessOriginal,
  request : @run_host.ClientRequestIdentity,
  run : LocalRunInstallation,
  store : @local_store.Store,
) -> Unit raise ClientStop {
  guard !business.active &&
    business.operation is Some(operation) &&
    business.request_run is Some(_) &&
    business.model_run is Some(model) &&
    self.model_compilation is Some(selection) &&
    physical_equal(model.owner.graphs(), selection.plan.graphs) &&
    business.model_work.is_empty() else {
    stop("LocalOriginalModelWorkUnavailable")
  }
  match
    model.owner.prepare_model_works(
      operation,
      request,
      selection.plan.installations,
      selection.plan.bounds,
      store,
      self.principal,
      self.connection,
      run.namespace_id,
      local_utc_now,
      work => business.model_work.push(work),
    ) {
    Ok(_) => ()
    Err(issue) => {
      self.original.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalModelWorkUnavailable")
    }
  }
}

///|
// The existing Store receiver switches between the original Read and the
// same business execution. Restore the execution scope on a body refusal
// too, so the Local driver's failure cleanup sees the original owner.
fn[T] LocalCommandBusinessPreparation::with_model_driver_read(
  self : Self,
  business : LocalCommandBusinessOriginal,
  step : () -> T raise ClientStop,
  trace_dependency~ : Bool = false,
) -> T raise ClientStop {
  guard business.active && business.operation is Some(operation) else {
    if trace_dependency {
      native_model_dependency_read_failure(13, 1)
    }
    stop("LocalBusinessScopeUnavailable")
  }
  let observed = operation.with_original_work_read(
    _ => {
      let result = Ok(step()) catch { ClientStop(message) => Err(message) }
      if result is Err(message) {
        self.original.retain_primary(CommandApplication(message))
      }
      result
    },
    _ => {
      business.active = false
      Ok(())
    },
    () => business.active = true,
  )
  if trace_dependency && observed is Err(issue) {
    native_model_dependency_read_failure(
      13,
      10 + native_dependency_phase_reason(issue),
    )
  }
  let (result, entered) = command_preparation_result(
    observed.map_err(issue => CommandStoreOperation(issue)),
    stage=Some("model-step-read"),
  )
  if trace_dependency && entered is Err(issue) {
    native_model_dependency_read_failure(
      13,
      20 + native_dependency_phase_reason(issue),
    )
  }
  command_preparation_result(
    entered.map_err(issue => CommandStoreOperation(issue)),
    stage=Some("model-step-return"),
  )
  match result {
    Ok(value) => value
    Err(message) => stop(message)
  }
}

///|
// Acceptance stage 13 is the existing original Read/return boundary inside
// the receiving callback. Its original exception stays with the same owner.
extern "C" fn native_model_dependency_read_failure(
  stage : Int32,
  reason : Int32,
) -> Unit = "actql_native_model_dependency_failure"

///|
fn native_dependency_phase_reason(
  issue : @local_host.NativeLocalStoreOperationIssue,
) -> Int32 {
  match issue {
    StoreOperationUnavailable => 1
    StoreOperationForeignOriginal => 2
    StoreOperationCapture(_) => 3
    StoreOperationResources(_) => 4
    StoreOperationExecution(_) => 5
    StoreOperationSqlite(_) => 6
  }
}

///|
fn native_dependency_body_reason(
  issue : @local_host.NativeClientMockModelIssue,
) -> Int32 {
  match issue {
    ForeignOriginal => 30
    Original(ConfigurationLimit) => 31
    Original(Journal(CapacityExceeded)) => 32
    Original(Journal(CustodyLost)) => 33
    Original(Journal(ForeignRun)) => 34
    Original(Journal(PublicationObservation(_))) => 35
    Original(Journal(_)) => 36
    Original(_) => 37
    Transport(Original(OriginalResources(_))) => 38
    Transport(RawPolicy(_)) => 39
    Transport(_) => 40
    Egress(ForeignOwner) => 41
    Egress(_) => 42
    Store(_) => 43
    _ => 44
  }
}

///|
// A dependent task's actual Readers are already staged, and its own
// compute registration and Model Read have not yet opened.
fn LocalCommandBusinessPreparation::retain_model_output_dependencies(
  self : Self,
  business : LocalCommandBusinessOriginal,
  model : LocalCommandModelRun,
  task : Int32,
  inputs : @local_host.NativeWholeModelResultInputs,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> Bool {
  for index, graph in model.owner.graphs() {
    if @run_host.client_infer_occurrence_coordinates(graph.occurrence).0 != task {
      continue
    }
    guard business.model_work.get(index) is Some(work) else { return false }
    if !work.requires_model_output_dependencies() {
      return true
    }
    self.with_model_driver_read(
      business,
      () => {
        let retained = work.read_model_output_dependencies_in_original_read(
          business.model_work,
          model.owner.completions(),
          inputs,
        )
        if retained is Err(issue) {
          native_model_dependency_read_failure(
            13,
            native_dependency_body_reason(issue),
          )
        }
        self.original.require_model_step(retained)
      },
      trace_dependency=true,
    ) catch {
      ClientStop(message) => {
        native_model_dependency_read_failure(13, 0)
        self.original.retain_primary(CommandApplication(message))
        return false
      }
    }
    return try {
      self.original.require_model_step(
        work.finish_model_output_dependencies_after_original_read(
          business.model_work,
          model.owner.completions(),
          inputs,
          fund,
        ),
      )
      true
    } catch {
      ClientStop(message) => {
        self.original.retain_primary(CommandApplication(message))
        false
      }
    }
  }
  false
}

///|
// Supply only the selected Model's original Read and physical I/O. The DAG
// driver advances and resumes the task; other tasks use their own operations.
fn LocalCommandBusinessPreparation::configured_model_task_driver(
  self : Self,
  business : LocalCommandBusinessOriginal,
  model : LocalCommandModelRun,
  run : LocalRunInstallation,
  reference : @local_host.NativeClientSubmissionReference,
) -> @local_values.LocalScheduledModelDriver {
  let in_original_read = fn(
    step : () -> Unit raise ClientStop,
  ) -> Result[Unit, @local_values.LocalValuesExecutionIssue] {
    Ok(self.with_model_driver_read(business, step)) catch {
      ClientStop(message) => {
        self.original.retain_primary(CommandApplication(message))
        Err(Fenced)
      }
    }
  }
  model.owner.scheduled_driver(index => {
    guard business.model_work.get(index) is Some(work) &&
      business.store is Some(store) &&
      self.model_compilation is Some(selection) &&
      physical_equal(selection.plan.graphs, model.owner.graphs()) else {
      return None
    }
    Some(
      work.original_scheduled_model_driver(
        step => in_original_read(() => self.original.require_model_step(step())),
        () => {
          in_original_read(() => {
            self.settle_original_model_step(
              work,
              store,
              run,
              selection.plan.bounds[index].model.max_work,
            )
          })
        },
        () => {
          Ok(
            @local_values.ModelAwaitPhysical(() => {
              in_original_read(() => {
                self.drive_original_model_io(work, store, require_call=true)
              })
            }),
          )
        },
        () => {
          self.original.retain_primary(
            CommandApplication("LocalOriginalModelDecisionUnavailable"),
          )
          Err(Fenced)
        },
        () => self.observe_configured_model_terminal(business, work, reference),
      ),
    )
  })
}

///|
fn LocalCommandBusinessPreparation::observe_configured_model_terminal(
  self : Self,
  business : LocalCommandBusinessOriginal,
  work : @local_host.NativeClientMockModelWork,
  reference : @local_host.NativeClientSubmissionReference,
) -> Unit {
  let proof = work.observe_original_http_terminal(
    business.publication_publisher,
    reference,
    self.connection,
    local_utc_now,
    issue => self.original.retain_primary(CommandBusinessModel(issue)),
    observe => {
      self.with_model_driver_read(business, () => {
        observe().to_option().bind(value => value)
      }) catch {
        ClientStop(_) => None
      }
    },
  )
  if proof is Some(Some(verified)) {
    command_preparation_diagnostic.val = RuntimeModelTerminalFailure(verified)
  }
}

///|
fn LocalCommandPreparationOriginal::configured_model_wait_driver(
  self : Self,
  selection : LocalCommandBusinessPreparation,
  business : LocalCommandBusinessOriginal,
  operation : @local_host.NativeLocalStoreOperation,
  publisher : @local_host.NativeLocalPublisherBinding,
  accepted : @local_host.NativeClientSubmittedIntentRecord,
  store_record_bytes : Int64,
) -> @local_values.LocalScheduledModelDriver? raise ClientStop {
  let configuration = selection.configuration
  guard configuration.model_authorization is Some(authorization) else {
    return None
  }
  guard business.model_run is Some(model) else {
    stop("LocalOriginalModelDecisionUnavailable")
  }
  let approval = (match configuration.declared_file_source {
    Some(source) =>
      selection.capture.declared_file_model_approval_in_original_read(
        configuration.settings,
        authorization,
        selection.environment,
        source,
      )
    None if selection.resident_source is Some(_) =>
      selection.capture.adopted_sdk_model_submission_approval_in_original_read(
        selection.environment,
        true,
      )
    None =>
      selection.capture.source_free_model_approval_in_original_read(
        configuration.settings,
        authorization,
        selection.environment,
      )
  }).unwrap_or_else(() => stop("LocalModelAuthorizationOriginalNotSelected"))
  match
    model.owner.original_model_group_wait_driver(
      business.model_work,
      operation,
      publisher,
      store_record_bytes,
      accepted,
      selection.connection,
      approval,
      issue => {
        self.retain_primary(CommandBusinessModel(issue))
        @local_values.Fenced
      },
      issue => {
        self.retain_primary(CommandStoreOperation(issue))
        @local_values.Fenced
      },
      issue => {
        self.retain_primary(CommandAdoption(issue))
        @local_values.Fenced
      },
      waiting=selection.resident_source is None,
    ) {
    Ok(driver) => Some(driver)
    Err(issue) => {
      self.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalModelDecisionUnavailable")
    }
  }
}
