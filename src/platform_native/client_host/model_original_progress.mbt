///|
/// The work between advances belongs to the original Model. An entry write
/// precedes the next advance, and an approval pause returns to the caller.
pub enum NativeOriginalModelProgress {
  ModelContinue
  ModelAwaitIo
  ModelSettling
  ModelWaiting
  ModelComplete
}

///|
fn native_original_model_managed_progress(
  progress : @local_driver.LocalManagedAdvance,
) -> NativeOriginalModelProgress {
  if progress.complete {
    ModelComplete
  } else if progress.waiting {
    ModelWaiting
  } else if progress.settlement is Some(_) {
    ModelSettling
  } else if progress.await_io {
    ModelAwaitIo
  } else {
    ModelContinue
  }
}

///|
/// Both managed drivers retain the original failure and observe its terminal
/// facts before returning it. Observation cannot turn a failure into success.
pub fn advance_original_managed_model(
  advance : (Int32) -> Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
  quantum : Int32,
  observe_terminal : () -> Unit,
) -> Result[NativeOriginalModelProgress, @local.LocalValuesExecutionIssue] {
  match advance(quantum) {
    Ok(progress) => Ok(native_original_model_managed_progress(progress))
    Err(issue) => {
      observe_terminal()
      Err(@local.Driver(issue))
    }
  }
}

///|
/// Advance the original Model once. A transport pause is returned only after
/// the Read returns. Native can poll its physical receiver, and an async
/// caller can wait for its receiver without another Journal or Request.
pub fn[Issue] NativeClientMockModelWork::advance_original_model_step(
  self : Self,
  with_read : (() -> Result[Unit, NativeClientMockModelIssue]) -> Result[
    Unit,
    Issue,
  ],
  advance : () -> Result[NativeOriginalModelProgress, Issue],
  settle : () -> Result[Unit, Issue],
) -> Result[NativeOriginalModelProgress, Issue] {
  with_read(() => self.observe_step_in_original_read())
  .bind(_ => advance())
  .bind(progress => {
    match progress {
      ModelComplete | ModelWaiting => return Ok(progress)
      ModelContinue | ModelSettling | ModelAwaitIo => ()
    }
    if self.needs_entry_persistence() {
      return with_read(() => self.persist_entry_in_original_read()).map(_ => {
        ModelContinue
      })
    }
    match progress {
      ModelSettling => settle().map(_ => ModelContinue)
      _ => Ok(progress)
    }
  })
}

///|
/// The synchronous receiver pumps the same bounded Model steps. Waiting and
/// physical I/O supply the original caller's existing facilities.
pub fn[Issue] NativeClientMockModelWork::drive_original_model_steps(
  self : Self,
  with_read : (() -> Result[Unit, NativeClientMockModelIssue]) -> Result[
    Unit,
    Issue,
  ],
  advance : () -> Result[NativeOriginalModelProgress, Issue],
  settle : () -> Result[Unit, Issue],
  drive_io : () -> Result[Unit, Issue],
  waiting : () -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  drive_original_model_progress(() => {
    self
    .advance_original_model_step(with_read, advance, settle)
    .bind(progress => {
      match progress {
        ModelComplete => Ok(true)
        ModelWaiting => waiting().map(_ => true)
        ModelAwaitIo => drive_io().map(_ => false)
        _ => Ok(false)
      }
    })
  })
}

///|
fn[Issue] drive_original_model_progress(
  advance : () -> Result[Bool, Issue],
) -> Result[Unit, Issue] {
  while true {
    match advance() {
      Ok(true) => return Ok(())
      Ok(false) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// Register the managed Model component against the original Host Work.
/// The installed owner supplies its existing slot, inputs and output holding.
pub fn native_original_managed_model_provider(
  graph : @host.ClientInferPlanGraph,
  limits : @infer.Limits,
  prefix : @execution.GeneratedSequence,
  current_work : () -> NativeClientMockModelWork?,
  open : (NativeClientMockModelWork, Array[@compute_local.ManagedProviderInput]) -> Result[
    @infer.Execution,
    @infer.Issue,
  ],
  retain_completed : (@infer.Execution) -> Bool,
  retain_issue : (NativeClientMockModelIssue) -> Unit,
) -> @compute_local.ManagedProvider {
  let compute_issue = issue => {
    retain_issue(issue)
    @connector.ComputeUnsupported
  }
  @infer.composed_local_provider(
    graph.occurrence,
    limits,
    inputs => {
      guard current_work() is Some(work) else {
        return Err(@infer.InvalidAdvance)
      }
      open(work, inputs)
    },
    _ => @connector.ComputeUnsupported,
    retain_completed~,
    allow_cleanup=_ => current_work() is None,
    input_prefix=Some(prefix),
    host_await_io=true,
    original_step=Some(
      (
        active => {
          guard current_work() is Some(work) else {
            return Err(@connector.ComputeUnsupported)
          }
          work.enter_managed_model_step(active).map_err(compute_issue)
        },
        (active, advanced) => {
          guard current_work() is Some(work) else {
            return Err(@connector.ComputeUnsupported)
          }
          work.leave_managed_model_step(active, advanced).map_err(compute_issue)
        },
      ),
    ),
  )
}

///|
/// Select the already prepared Model on its original managed task. The
/// scheduler can wait on that task's physical use only after the original
/// Host has advanced it, returned its Read and confirmed any pending Entry.
pub fn NativeClientMockModelWork::original_scheduled_model_driver(
  self : Self,
  with_read : (() -> Result[Unit, NativeClientMockModelIssue]) -> Result[
    Unit,
    @local.LocalValuesExecutionIssue,
  ],
  settle : () -> Result[Unit, @local.LocalValuesExecutionIssue],
  await_original_io : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  waiting : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  observe_terminal : () -> Unit,
) -> @local.LocalScheduledModelDriver {
  let task_index = @host.client_infer_occurrence_coordinates(
      self.graph.occurrence,
    ).0
  (task, operations) => {
    guard task == task_index else { return None }
    Some(quantum => {
      advance_original_model_task_turn(
        () => with_read(() => self.observe_step_in_original_read()),
        () => (operations.advance)(quantum),
        () => {
          if self.needs_entry_persistence() {
            Some(() => with_read(() => self.persist_entry_in_original_read()))
          } else {
            None
          }
        },
        settle,
        await_original_io,
        waiting,
        observe_terminal,
      ).map(step => {
        match step {
          @local.ModelAwaitIo(wait) =>
            @local.ModelAwaitIo(async fn() noraise {
              self.waiting_for_original_io = true
              defer {
                self.waiting_for_original_io = false
              }
              wait()
            })
          _ => step
        }
      })
    })
  }
}

///|
fn advance_original_model_task_turn(
  observe : () -> Result[Unit, @local.LocalValuesExecutionIssue],
  advance : () -> Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
  pending_entry : () -> (() -> Result[Unit, @local.LocalValuesExecutionIssue])?,
  settle : () -> Result[Unit, @local.LocalValuesExecutionIssue],
  await_original_io : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  waiting : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  observe_terminal : () -> Unit,
) -> Result[@local.LocalScheduledModelStep, @local.LocalValuesExecutionIssue] {
  observe().bind(_ => {
    let progress = match advance() {
      Ok(value) => value
      Err(issue) => {
        observe_terminal()
        return Err(@local.Driver(issue))
      }
    }
    if progress.complete {
      return Ok(@local.ModelComplete)
    }
    if progress.waiting {
      return waiting()
    }
    if pending_entry() is Some(persist) {
      return persist().map(_ => @local.ModelYield)
    }
    if progress.settlement is Some(_) {
      return settle().map(_ => @local.ModelYield)
    }
    if progress.await_io {
      return await_original_io()
    }
    Ok(@local.ModelYield)
  })
}

///|
/// Borrow the running Model's original Read while its transport is waiting.
/// The observer is synchronous. Restore the Business scope before exposing a
/// reply, and leave a failed phase exchange with its original owner.
pub fn[T, Issue] NativeClientMockModelWork::observe_while_waiting_in_original_read(
  self : Self,
  operation : NativeLocalStoreOperation,
  namespace_id : String,
  scope : String,
  definition_cid : String,
  observe : (NativeLocalJournalCapture) -> Result[T, Issue],
  map_issue : (NativeLocalStoreOperationIssue) -> Issue,
) -> Result[T, Issue] {
  guard self.waiting_on_original_model_store(operation) &&
    self.namespace_id == namespace_id &&
    @host.client_request_authority_scope_cid(self.request) == scope &&
    @publication.publication_contract_identity(self.definition) ==
    definition_cid else {
    return Err(map_issue(StoreOperationForeignOriginal))
  }
  operation.observe_original_model_status(observe, map_issue)
}

///|
fn NativeClientMockModelWork::waiting_on_original_model_store(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> Bool {
  self.waiting_for_original_io && self.owns_original_model_store(operation)
}

///|
fn NativeClientMockModelWork::owns_original_model_store(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> Bool {
  !self.closing &&
  !self.closed &&
  physical_equal(operation.receiver.capture, self.capture) &&
  self.provider_role is PortableHttp(http) &&
  operation.sqlite_original() is Ok(original) &&
  http.store.matches_original_operation(original)
}

///|
/// Loan the scheduled Model its original Read and restore the same Business
/// scope after the step. No second Journal, Store or claim is opened.
pub fn[T, Issue] NativeClientMockModelWork::with_scheduled_model_original_read(
  self : Self,
  operation : NativeLocalStoreOperation,
  step : () -> Result[T, Issue],
  map_issue : (NativeLocalStoreOperationIssue) -> Issue,
) -> Result[T, Issue] {
  guard self.owns_original_model_store(operation) else {
    return Err(map_issue(StoreOperationForeignOriginal))
  }
  operation.observe_original_model_status(_ => step(), map_issue)
}

///|
/// Convert the resumed Model's original step, bounded settlement, and physical
/// wait into the same scheduler driver. Only the physical wait is supplied by
/// the installed runtime.
pub fn NativeClientMockModelWork::original_model_resume_driver(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  limits : @model.ModelCaptureExportLimits,
  wait : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  observe_terminal : () -> Unit,
) -> @local.LocalScheduledModelDriver {
  self.original_scheduled_model_driver(
    step => {
      self.with_scheduled_model_original_read(
        operation,
        () => step().map_err(model_issue),
        operation_issue,
      )
    },
    () => {
      self.with_scheduled_model_original_read(
        operation,
        () => {
          self.settle_original_model_step(
            store,
            limits,
            step => {
              operation
              .enter_business_from_original_read()
              .map_err(operation_issue)
              .bind(_ => {
                operation.finish_original_business(step(), operation_issue)
              })
            },
            model_issue,
            model_issue,
          )
        },
        operation_issue,
      )
    },
    wait,
    () => Err(@local.Fenced),
    observe_terminal,
  )
}

///|
/// Advance the selected native HTTP use and preserve its original raw receipt.
pub fn[Issue] NativeClientMockModelWork::drive_native_model_http_step(
  self : Self,
  runtime : NativeLocalPackagedRuntime?,
  store : @publication_store.Store,
  transport_issue : (NativeClientMockModelIssue) -> Issue,
  raw_issue : (NativeClientMockModelIssue) -> Issue,
  save_issue : (NativeClientMockModelIssue) -> Issue,
  missing_call~ : (() -> Issue)? = None,
) -> Result[Unit, Issue] {
  self
  .entered_model_http_call(runtime)
  .map_err(transport_issue)
  .bind(entered => {
    guard entered is Some(call) else {
      return match missing_call {
        Some(issue) => Err(issue())
        None => Ok(())
      }
    }
    self
    .drive_http_in_original_read(call)
    .map_err(transport_issue)
    .bind(finished => {
      if !finished {
        return Ok(())
      }
      self
      .prepare_http_raw_in_original_read(call, store)
      .map_err(raw_issue)
      .bind(raw => {
        self.save_http_raw_in_original_read(call, raw).map_err(save_issue)
      })
    })
  })
}

///|
/// The original Model policy projects transport configuration for this use.
/// It does not give the receiver permission to open the credential.
pub(all) struct NativeModelCooperativeHttpPolicy {
  connect_timeout_ms : Int32
  operation_timeout_ms : Int32
}

///|
pub fn NativeClientMockModelWork::waiting_cooperative_model_http_policy(
  self : Self,
  operation : NativeLocalStoreOperation,
  physical : @model.ModelOriginalHttpUse,
) -> NativeModelCooperativeHttpPolicy? {
  guard self.waiting_on_original_model_store(operation) &&
    self.entry_recorded &&
    self.entry is Some(entry) &&
    physical.matches_entry(entry) &&
    self.provider_role is PortableHttp(http) else {
    return None
  }
  let policy = http.installation.run_policy
  Some({
    connect_timeout_ms: policy.connect_timeout_ms,
    operation_timeout_ms: policy.operation_timeout_ms,
  })
}

///|
/// Authorize the existing environment transport from the same Work's Read.
/// The physical port calls this after preparation and before invoking HTTP.
pub fn NativeClientMockModelWork::authorize_waiting_cooperative_model_http(
  self : Self,
  operation : NativeLocalStoreOperation,
  physical : @model.ModelOriginalHttpUse,
) -> Bool {
  self.with_waiting_cooperative_model_http(
    operation,
    physical,
    () => {
      guard self.provider_role is PortableHttp(http) else {
        return Err(ForeignOriginal)
      }
      physical
      .authorize_invoke(final_gate=() => {
        let at = (self.current_time)()
        !self.closing &&
        !self.closed &&
        self.entry is Some(current) &&
        physical.matches_entry(current) &&
        native_model_http_credential_current(
          http.installation.run_policy.credential_expires_at,
          at,
        )
      })
      .map_err(cooperative_model_dispatch_issue)
    },
    _ => (),
    _ => (),
  )
  is Ok(_)
}

///|
fn native_model_http_credential_current(
  expires_at_ms : Int64,
  at : String,
) -> Bool {
  expires_at_ms > 0L &&
  @values.timestamp_epoch_milliseconds(at) is Some(observed_ms) &&
  observed_ms < expires_at_ms
}

///|
fn cooperative_model_dispatch_issue(
  issue : @model.ModelPhysicalDispatchReadIssue,
) -> NativeClientMockModelIssue {
  match issue {
    @model.Dispatch(original) => Transport(Dispatch(original))
    @model.Raw(original) => Transport(RawPolicy(original))
  }
}

///|
/// A complete response uses the same funded Raw Store child and current Run
/// as the Native receiver. This does not acknowledge physical stop separately.
pub fn[Issue] NativeClientMockModelWork::save_waiting_cooperative_model_http_receipt(
  self : Self,
  operation : NativeLocalStoreOperation,
  physical : @model.ModelOriginalHttpUse,
  receipt : @connector_io.Receipt,
  transport_eof : Bool,
  retain : (NativeClientModelRawCapture) -> Unit,
  map_issue : (NativeClientMockModelIssue) -> Issue,
  map_operation : (NativeLocalStoreOperationIssue) -> Issue,
) -> Result[@model.ModelPhysicalCallPoll, Issue] {
  self.with_waiting_cooperative_model_http(
    operation,
    physical,
    () => {
      self.save_cooperative_model_http_receipt_in_original_read(
        physical, receipt, transport_eof, retain,
      )
    },
    map_issue,
    map_operation,
  )
}

///|
fn[T, Issue] NativeClientMockModelWork::with_waiting_cooperative_model_http(
  self : Self,
  operation : NativeLocalStoreOperation,
  physical : @model.ModelOriginalHttpUse,
  step : () -> Result[T, NativeClientMockModelIssue],
  map_issue : (NativeClientMockModelIssue) -> Issue,
  map_operation : (NativeLocalStoreOperationIssue) -> Issue,
) -> Result[T, Issue] {
  guard self.entry_recorded &&
    self.entry is Some(entry) &&
    physical.matches_entry(entry) else {
    return Err(map_issue(ForeignOriginal))
  }
  self.observe_while_waiting_in_original_read(
    operation,
    self.namespace_id,
    @host.client_request_authority_scope_cid(self.request),
    @publication.publication_contract_identity(self.definition),
    _ => {
      self
      .observe_model_step_in_original_read(physical=true)
      .bind(_ => {
        self.with_observed_step(_ => {
          if self.entry_recorded &&
            self.entry is Some(current) &&
            physical_equal(entry, current) &&
            physical.matches_entry(current) {
            step()
          } else {
            Err(ForeignOriginal)
          }
        })
      })
      .map_err(map_issue)
    },
    map_operation,
  )
}

///|
fn[T, Issue] NativeLocalStoreOperation::observe_original_model_status(
  self : Self,
  observe : (NativeLocalJournalCapture) -> Result[T, Issue],
  map_issue : (NativeLocalStoreOperationIssue) -> Issue,
) -> Result[T, Issue] {
  self
  .with_original_model_step_read(
    observe,
    capture => {
      let current = capture
        .suspend_original_read_for_preparation()
        .bind(_ => {
          guard capture.opening is JournalAcquired(host) &&
            capture.original_resources is Some(resources) else {
            return Err(OriginalResourceScopePending)
          }
          // A reopened SDK must verify current adopted originals before use.
          resources.check_journal_current(host)
        })
        .bind(_ => capture.resume_original_read_after_preparation())
      current.map_err(issue => {
        if capture.read_operation_issue is None {
          capture.read_operation_issue = Some(issue)
        }
        StoreOperationCapture(issue)
      })
    },
    () => (),
  )
  .map_err(map_issue)
  .bind(pair => {
    let (result, entered) = pair
    result.bind(value => entered.map(_ => value).map_err(map_issue))
  })
}

///|
/// Return the existing business scope to its original Read for one Model
/// step, then restore business. Keep a failed restoration separate from
/// the result so both public entries can retain their original diagnostics.
pub fn[T, Issue] NativeLocalStoreOperation::with_original_model_step_read(
  self : Self,
  step : (NativeLocalJournalCapture) -> Result[T, Issue],
  prepare_read : (NativeLocalJournalCapture) -> Result[
    Unit,
    NativeLocalStoreOperationIssue,
  ],
  reentering : () -> Unit,
) -> Result[
  (Result[T, Issue], Result[Unit, NativeLocalStoreOperationIssue]),
  NativeLocalStoreOperationIssue,
] {
  self
  .return_business_to_original_read()
  .bind(_ => {
    let capture = self.receiver.capture
    prepare_read(capture).map(_ => {
      let result = step(capture)
      reentering()
      (result, self.enter_business_from_original_read())
    })
  })
}

///|
/// Persist the same response and Journal settlement before acknowledging it
/// to Model. The caller supplies only the original Request scope and report.
pub fn[Issue] NativeClientMockModelWork::settle_original_model_step(
  self : Self,
  store : @publication_store.Store,
  limits : @model.ModelCaptureExportLimits,
  in_request : (() -> Result[Bool, Issue]) -> Result[Bool, Issue],
  issue : (NativeClientMockModelIssue) -> Issue,
  export_issue : (NativeClientMockModelIssue) -> Issue,
) -> Result[Unit, Issue] {
  self
  .fund_settlement_export_in_original_read()
  .map_err(issue)
  .bind(_ => {
    in_request(() => {
      self.prepare_settlement_export(limits).map(_ => true).map_err(issue)
    })
  })
  .bind(_ => {
    while true {
      match
        in_request(() => self.advance_settlement_export().map_err(export_issue)) {
        Ok(false) => ()
        Ok(true) => break
        Err(failure) => return Err(failure)
      }
    }
    self.persist_settlement_evidence_in_original_read(store).map_err(issue)
  })
  .bind(_ => self.commit_settlement_in_original_read().map_err(issue))
  .bind(_ => {
    in_request(() => {
      self.acknowledge_saved_settlement().map(_ => true).map_err(issue)
    }).map(_ => ())
  })
}
