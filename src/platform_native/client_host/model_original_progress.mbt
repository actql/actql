///|
/// The work between advances belongs to the original Model. An entry write
/// precedes the next advance, and an approval pause returns to the caller.
priv enum NativeOriginalModelProgress {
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
fn[Issue] advance_original_model_turn(
  observe : () -> Result[Unit, Issue],
  advance : () -> Result[NativeOriginalModelProgress, Issue],
  pending_entry : () -> (() -> Result[Unit, Issue])?,
  settle : () -> Result[Unit, Issue],
) -> Result[NativeOriginalModelProgress, Issue] {
  observe()
  .bind(_ => advance())
  .bind(progress => {
    match progress {
      ModelComplete | ModelWaiting => return Ok(progress)
      ModelContinue | ModelSettling | ModelAwaitIo => ()
    }
    if pending_entry() is Some(persist) {
      return persist().map(_ => ModelContinue)
    }
    match progress {
      ModelSettling => settle().map(_ => ModelContinue)
      _ => Ok(progress)
    }
  })
}

///|
fn model_fixed_compute_issue(
  issue : @infer.Issue,
) -> @connector.FixedComputeIssue {
  match issue {
    Input(@local.Local(original)) => original
    Input(@local.Mapping(@execution.ItemLimit)) | Model(@model.ItemLimit) =>
      @connector.ModelItemLimit
    Model(@model.Ledger(@resources.RetentionLimit)) =>
      @connector.ModelRetentionLimit
    Model(@model.Ledger(@resources.ExecutionLimit)) =>
      @connector.ModelExecutionLimit
    _ => @connector.ComputeUnsupported
  }
}

///|
fn original_managed_model_open_issue(
  issue : NativeClientMockModelIssue,
) -> @infer.Issue {
  match issue {
    Model(original) => original
    Egress(egress) => {
      guard native_model_egress_refusal(egress) is Some(refusal) else {
        return @infer.InvalidAdvance
      }
      @infer.Input(@local.Local(@connector.ModelInputEgressRejected(refusal)))
    }
    _ => @infer.InvalidAdvance
  }
}

///|
/// Register the managed Model component against the original Host Work.
/// The installed owner supplies its existing slot, inputs and output holding.
pub fn native_original_managed_model_provider(
  graph : @host.ClientInferPlanGraph,
  limits : @infer.Limits,
  index : Int32,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
  current_work : () -> NativeClientMockModelWork?,
  current_reads : () -> NativeLocalModelReadOwnership?,
  retain_issue : (NativeClientMockModelIssue) -> Unit,
  group~ : (() -> Array[NativeClientMockModelWork])? = None,
) -> @compute_local.ManagedProvider {
  let compute_issue = issue => {
    retain_issue(issue)
    match issue {
      Account(@authorization.Deny(_)) => @connector.ComputeAuthorizationDenied
      Model(@infer.Model(@model.AdditionalRequestRefused)) =>
        @connector.ModelAdditionalRequestRefused
      Model(issue) => model_fixed_compute_issue(issue)
      _ => @connector.ComputeUnsupported
    }
  }
  let (enter, leave) = native_original_model_step_ports(
    current_work, compute_issue,
  )
  @infer.composed_local_provider(
    graph.occurrence,
    limits,
    (task_sequence, inputs) => {
      guard current_work() is Some(work) &&
        current_reads() is Some(reads) &&
        reads.graphs.get(index) is Some(original) &&
        physical_equal(original, graph) else {
        return Err(@infer.InvalidAdvance)
      }
      reads
      .open(
        index,
        work,
        task_sequence,
        prefix,
        suffix,
        inputs,
        works=group.map(get => get()),
      )
      .map_err(issue => {
        retain_issue(issue)
        original_managed_model_open_issue(issue)
      })
    },
    issue => compute_issue(Model(issue)),
    OriginalRunModel(enter, leave),
    retain_completed=active => {
      current_work() is Some(work) &&
      current_reads() is Some(reads) &&
      reads.graphs.get(index) is Some(original) &&
      physical_equal(original, graph) &&
      work.retain_managed_task_output(active)
    },
    allow_cleanup=_ => current_work() is None,
    input_prefix=Some(prefix),
  )
}

///|
fn native_original_model_step_ports(
  current_work : () -> NativeClientMockModelWork?,
  compute_issue : (NativeClientMockModelIssue) -> @connector.FixedComputeIssue,
) -> (
  (@infer.Execution) -> Result[Unit, @connector.FixedComputeIssue],
  (@infer.Execution, Bool) -> Result[Unit, @connector.FixedComputeIssue],
) {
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
  )
}

///|
// The Read must return successfully before an unentered attempt can stop.
// A failed or ambiguous Entry write never produces RawDenied.
fn NativeClientMockModelWork::pending_scheduled_model_entry(
  self : Self,
  with_read : (() -> Result[Unit, NativeClientMockModelIssue]) -> Result[
    Unit,
    @local.LocalValuesExecutionIssue,
  ],
  observe_terminal : () -> Unit,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  submitted : NativeClientSubmittedIntentRecord?,
) -> (() -> Result[Unit, @local.LocalValuesExecutionIssue])? {
  guard self.needs_entry_persistence() && self.entry is Some(entry) else {
    return None
  }
  Some(() => {
    persist_scheduled_model_entry(
      with_read,
      () => {
        self
        .retain_initial_model_input_before_entry(submitted)
        .bind(_ => self.persist_entry_in_original_read())
      },
      () => {
        if self.entry is Some(original) && physical_equal(original, entry) {
          self.entry_refusal
        } else {
          None
        }
      },
      () => {
        self.stop_unsent_model_execution(observe_terminal).map_err(model_issue)
      },
    )
  })
}

///|
fn persist_scheduled_model_entry(
  with_read : (() -> Result[Unit, NativeClientMockModelIssue]) -> Result[
    Unit,
    @local.LocalValuesExecutionIssue,
  ],
  persist : () -> Result[Unit, NativeClientMockModelIssue],
  refusal : () -> ModelEntryRefusal?,
  stop : () -> Result[Unit, @local.LocalValuesExecutionIssue],
) -> Result[Unit, @local.LocalValuesExecutionIssue] {
  let mut denied = None
  with_read(() => {
    match persist() {
      Err(Transport(RawPolicy(Authorization(@authorization.Denied)))) if refusal()
        is Some(RawDenied(attempt)) => {
        denied = Some(attempt)
        Ok(())
      }
      result => result
    }
  }).bind(_ => {
    guard denied is Some(attempt) else { return Ok(()) }
    guard refusal() is Some(RawDenied(current)) && attempt == current else {
      return Err(@local.Fenced)
    }
    stop().bind(_ => Err(@local.ModelDispatchRefused(AuthorizationRefused)))
  })
}

///|
priv enum NativeUnsentModelDispatch {
  UnsentNative(NativeClientModelHttpCall, @local.LocalModelDispatchRefusal)
  UnsentCooperative(@local.LocalModelDispatchRefusal)
}

///|
// Start refusal alone does not prove that the selected Entry was unsent.
// A started call or a transport without its stop acknowledgement never
// supplies dispatch-refusal evidence.
fn NativeClientMockModelWork::original_unsent_model_dispatch(
  self : Self,
) -> NativeUnsentModelDispatch? {
  guard self.entry_recorded &&
    self.entry is Some(entry) &&
    self.provider_role is PortableHttp(http) else {
    return None
  }
  if http.installation.cooperative is Some(_) {
    for saved in http.cooperative_calls {
      if saved is Some(call) &&
        call.entry is Some(original) &&
        physical_equal(entry, original) &&
        call.io is Stopped &&
        call.dispatch_refusal is Some(reason) {
        return Some(UnsentCooperative(reason))
      }
    }
    return None
  }
  guard self.original_model_http_call(Some(http.installation.runtime))
    is Ok(call) &&
    !call.started &&
    !call.stop_scope_pending &&
    call.start_refusal is Some(cause) &&
    NativeClientMockModelIssue::Transport(cause).native_http_dispatch_refusal()
    is Some(reason) else {
    return None
  }
  Some(UnsentNative(call, reason))
}

///|
// Finish the same physical refusal for first and resumed Work before
// classifying it. A returned cooperative call needs no additional stop.
pub fn NativeClientMockModelWork::finish_returned_model_dispatch(
  self : Self,
  refusal : @local.LocalModelDispatchRefusal?,
  observe_terminal : () -> Unit,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[Unit, @local.LocalValuesExecutionIssue] {
  guard refusal is Some(_) else { return Ok(()) }
  match self.original_unsent_model_dispatch() {
    Some(UnsentNative(call, _)) => {
      guard call.close_in_original_cleanup() is Ok(_) else {
        return Err(@local.Fenced)
      }
    }
    Some(UnsentCooperative(_)) => ()
    None => return Err(@local.Fenced)
  }
  self
  .stop_unsent_model_execution(observe_terminal)
  .map_err(model_issue)
  .bind(_ => {
    match self.closed_http_dispatch_refusal() {
      Some(reason) => Err(@local.ModelDispatchRefused(reason))
      None => Err(@local.Fenced)
    }
  })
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
  entry_issue~ : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  initial_submission~ : () -> NativeClientSubmittedIntentRecord?,
  before_entry~ : () -> Result[
    @local.LocalScheduledModelStep?,
    @local.LocalValuesExecutionIssue,
  ] = () => Ok(None),
) -> @local.LocalScheduledModelDriver {
  let (task_index, stage, step) = @host.client_infer_occurrence_coordinates(
    self.graph.occurrence,
  )
  (task, operations) => {
    guard task == task_index else { return None }
    Some(quantum => {
      advance_original_model_task_turn(
        () => with_read(() => self.observe_step_in_original_read()),
        () => {
          self.advance_with_original_model_input(
            operations.advance,
            quantum,
            initial_submission(),
            entry_issue,
          )
        },
        () => {
          self.pending_scheduled_model_entry(
            with_read,
            observe_terminal,
            entry_issue,
            initial_submission(),
          )
        },
        settle,
        await_original_io,
        waiting,
        observe_terminal,
        before_entry~,
        stage~,
        step~,
      )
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
  before_entry~ : () -> Result[
    @local.LocalScheduledModelStep?,
    @local.LocalValuesExecutionIssue,
  ] = () => Ok(None),
  stage~ : Int32,
  step~ : Int32,
) -> Result[@local.LocalScheduledModelStep, @local.LocalValuesExecutionIssue] {
  let mut preparation = None
  advance_original_model_turn(
    observe,
    () => {
      match advance() {
        Ok(progress) => Ok(native_original_model_managed_progress(progress))
        Err(Configuration(ComputeAuthorizationDenied)) =>
          Err(@local.ModelActivationRefused)
        Err(Configuration(ModelAdditionalRequestRefused)) =>
          Err(@local.ModelDispatchRefused(AdditionalRequestRefused))
        Err(Configuration(ModelInputEgressRejected(reason))) =>
          Err(
            @local.ModelDispatchRefused(
              InputEgressRejected(reason, stage~, step~),
            ),
          )
        Err(issue) => {
          observe_terminal()
          Err(@local.Driver(issue))
        }
      }
    },
    () => {
      pending_entry().map(persist => {
        () => {
          before_entry().bind(step => {
            match step {
              None => persist()
              Some(wait) => {
                preparation = Some(wait)
                Ok(())
              }
            }
          })
        }
      })
    },
    settle,
  ).bind(progress => {
    if preparation is Some(wait) {
      return Ok(wait)
    }
    match progress {
      ModelComplete => Ok(@local.ModelComplete)
      ModelWaiting => waiting()
      ModelAwaitIo => await_original_io()
      ModelContinue | ModelSettling => Ok(@local.ModelYield)
    }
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
  self.waiting_for_original_io &&
  self.provider_role is PortableHttp(_) &&
  self.owns_original_model_store(operation)
}

///|
fn NativeClientMockModelWork::owns_original_model_store(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> Bool {
  guard !self.closing &&
    !self.closed &&
    physical_equal(operation.receiver.capture, self.capture) &&
    operation.sqlite_original() is Ok(original) else {
    return false
  }
  self.original_model_store() is Some(store) &&
  store.matches_original_operation(original)
}

///|
fn NativeClientMockModelWork::original_model_store(
  self : Self,
) -> @publication_store.Store? {
  match self.provider_role {
    PortableHttp(http) => Some(http.store)
    Mock(_) => self.scheduled_mock_store
  }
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
/// Advance the original Model with the same Store settlement and transport
/// before and after a checkpoint.
fn NativeClientMockModelWork::original_model_execution_driver(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  store_record_bytes : Int64,
  waiting : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  observe_terminal : () -> Unit,
  initial_publication~ : () -> (
    NativeClientSubmittedIntentRecord,
    NativeLocalPublisherBinding,
  )? = () => None,
  file_reads~ : NativeLocalModelReadOwnership? = None,
) -> @local.LocalScheduledModelDriver {
  let limits = @model.model_call_settlement_export_limits(
    store_record_bytes.to_int(),
    self._retained_limits.model.max_work,
  )
  let driver = self.original_scheduled_model_driver(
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
          self.settle_original_model_step_with_input(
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
            initial_publication().map(pair => {
              submitted: pair.0,
              authority: ModelPublisher(pair.1),
            }),
            file_reads,
          )
        },
        operation_issue,
      )
    },
    () => {
      guard self.provider_role is PortableHttp(http) else {
        return Err(model_issue(ForeignOriginal))
      }
      if http.installation.cooperative is Some(_) {
        self.wait_cooperative_model_http(
          operation,
          model_issue,
          operation_issue,
          observe_terminal~,
        )
      } else {
        Ok(
          @local.ModelAwaitPhysical(() => {
            let driven = self.with_scheduled_model_original_read(
              operation,
              () => {
                self.drive_native_model_http_step(
                  Some(http.installation.runtime),
                  store,
                  model_issue,
                  model_issue,
                  model_issue,
                  missing_call=Some(() => model_issue(ForeignOriginal)),
                )
              },
              operation_issue,
            )
            driven
            .map_err(issue => {
              self.finish_cancelled_native_model_turn(
                operation,
                initial_publication(),
                observe_terminal,
                issue,
              )
            })
            .bind(refusal => {
              self.finish_returned_model_dispatch(
                refusal, observe_terminal, model_issue,
              )
            })
          }),
        )
      }
    },
    waiting,
    observe_terminal,
    entry_issue=model_issue,
    initial_submission=() => initial_publication().map(pair => pair.0),
    before_entry=() => {
      self.prepare_evaluation_before_entry(
        operation,
        store,
        initial_publication(),
        model_issue,
        operation_issue,
      )
    },
  )
  (task, ports) => {
    driver(task, ports).map(advance => {
      quantum => {
        advance(quantum)
        .map_err(issue => {
          self.finish_cancelled_native_model_turn(
            operation,
            initial_publication(),
            observe_terminal,
            issue,
          )
        })
        .bind(progress => {
          if progress is @local.ModelComplete &&
            (
              self.resumption is None ||
              self.resumption
              is Some({ owner: CheckpointOwner(_), mode: WaitingSuccessor, .. })
            ) &&
            file_reads is Some(reads) {
            guard self.scope is Some(scope) else {
              return Err(model_issue(ForeignOriginal))
            }
            if @publication.model_invocation_scope_slot_count(scope) != 0 {
              return Ok(progress)
            }
            guard reads.model_index_for_task(task) is Ok(Some(index)) &&
              index + 1 < reads.graphs.length() else {
              return Ok(progress)
            }
            guard reads.graphs.get(index) is Some(graph) &&
              physical_equal(graph, self.graph) &&
              self.managed_task_output is Some(held) &&
              @infer.output(held) is Some(output) &&
              @execution.completed_row_count(output) == 0 &&
              initial_publication() is Some((submitted, publisher)) else {
              return Err(model_issue(ForeignOriginal))
            }
            return self
              .with_scheduled_model_original_read(
                operation,
                () => {
                  self
                  .retain_empty_model_input_in_original_read(
                    store, submitted, publisher,
                  )
                  .map_err(model_issue)
                },
                operation_issue,
              )
              .map(_ => progress)
          }
          Ok(progress)
        })
      }
    })
  }
}

///|
fn NativeClientMockModelWork::stop_unsent_model_execution(
  self : Self,
  observe_terminal : () -> Unit,
) -> Result[Unit, NativeClientMockModelIssue] {
  if self.active is Some(active) && @infer.execution_stopped(active) {
    return Ok(())
  }
  self.observe_returned_model_stop(observe_terminal)
}

///|
/// Let Core observe the stop after its original transport returns. The
/// terminal writer still checks the same Run, evidence and Store.
fn NativeClientMockModelWork::observe_returned_model_stop(
  self : Self,
  observe_terminal : () -> Unit,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.active is Some(active) else { return Err(ForeignOriginal) }
  if @infer.execution_stopped(active) {
    observe_terminal()
    return Ok(())
  }
  @infer.cancel(active) |> ignore
  @infer.advance_cancelled(active, NATIVE_MODEL_TURN_STEPS)
  .map(_ => if @infer.execution_stopped(active) { observe_terminal() })
  .map_err(issue => Model(issue))
}

///|
/// A cancellation may fence the next Native poll before the Client reports
/// a response. Return that entered Client while its Work still owns the
/// evidence, then use the same Model stop as the cooperative transport.
fn NativeClientMockModelWork::finish_cancelled_native_model_turn(
  self : Self,
  operation : NativeLocalStoreOperation,
  initial : (NativeClientSubmittedIntentRecord, NativeLocalPublisherBinding)?,
  observe_terminal : () -> Unit,
  primary : @local.LocalValuesExecutionIssue,
) -> @local.LocalValuesExecutionIssue {
  guard self.provider_role is PortableHttp(http) &&
    http.installation.cooperative is None else {
    return primary
  }
  let owner = match self.resumption {
    Some({ mode: ClaimedModel, owner: CheckpointOwner(claim), connection, }) =>
      NativeModelCancellationTurnOwner::Claimed(claim, connection)
    None =>
      if initial is Some((accepted, publisher)) &&
        self.matches_model_publisher(publisher) {
        NativeModelCancellationTurnOwner::Initial(accepted, publisher)
      } else {
        return primary
      }
    _ => return primary
  }
  let mut confirmed = false
  let returned : Result[Bool, NativeModelCancellationReturnIssue] = self.with_scheduled_model_original_read(
    operation,
    () => {
      let at = (self.current_time)()
      guard !(self.host_decision_current is Some(current) && !current()) &&
        self.active is Some(active) &&
        !@infer.execution_stopped(active) &&
        self.original_model_http_call(Some(http.installation.runtime))
        is Ok(call) &&
        call.started &&
        !call.advancing &&
        !call.stop_scope_pending &&
        call.response is None &&
        call.raw is None &&
        call.raw_store is None &&
        call.outcome is (None | Some(@model.PhysicalUnknown(_))) else {
        return Ok(false)
      }
      let original = self.capture.with_current_adoption_material_in_original_read((
          host,
          material,
          operations,
        ) => {
          let journal = host.journal
          guard self.capture.operation_scope(
              host,
              material,
              self.principal,
              owner.connection(),
            )
            is Ok(scope) &&
            scope == @host.client_request_authority_scope_cid(self.request) &&
            self.current_model_execution_account(host, material) is Ok(_) else {
            return Err(Journal(AuthorizationDenied))
          }
          match
            journal.lookup_with_reads(
              self.request,
              true,
              reads=Some(operations.reads),
              observe_fresh_run=true,
            ) {
            Ok(Retained(run)) if run.cancellation_requested() &&
              self.matches_model_call_journal_run(run) &&
              owner.owns(run, at) =>
              journal
              .confirmed_save_cancellation(
                run,
                self.namespace_id,
                operations.reads,
              )
              .map(_ => true)
              .map_err(issue => Journal(issue))
            Ok(_) => Ok(false)
            Err(issue) => Err(Journal(issue))
          }
        },
      )
      original
      .map_err(issue => CancellationReturnAdoption(issue))
      .bind(cancelled => {
        if !cancelled {
          return Ok(false)
        }
        confirmed = true
        call.cancelled = true
        if call.outcome is None {
          call.observe_unknown()
        }
        call
        .retire_client_in_original_cleanup_read()
        .map(_ => true)
        .map_err(issue => CancellationReturnTransport(issue))
      })
    },
    issue => CancellationReturnRead(issue),
  )
  match returned {
    Err(issue) if confirmed => cancelled_model_stop_result(primary, Err(issue))
    Ok(true) =>
      cancelled_model_stop_result(
        primary,
        self
        .observe_returned_model_stop(observe_terminal)
        .map_err(issue => ObserveStop(issue)),
      )
    _ => primary
  }
}

///|
fn cancelled_model_stop_result(
  primary : @local.LocalValuesExecutionIssue,
  returned : Result[Unit, NativeModelCancellationReturnIssue],
) -> @local.LocalValuesExecutionIssue {
  match returned {
    Ok(_) => primary
    Err(issue) => @local.ReturnAfterFailure(primary, issue)
  }
}

///|
priv suberror NativeModelCancellationReturnIssue {
  CancellationReturnAdoption(NativeLocalAdoptionIssue)
  CancellationReturnTransport(NativeClientModelHttpIssue)
  CancellationReturnRead(NativeLocalStoreOperationIssue)
  ObserveStop(NativeClientMockModelIssue)
}

///|
priv enum NativeModelCancellationTurnOwner {
  Initial(NativeClientSubmittedIntentRecord, NativeLocalPublisherBinding)
  Claimed(NativeClaimedModelResume, String)
}

///|
fn NativeModelCancellationTurnOwner::connection(self : Self) -> String {
  match self {
    Initial(_, publisher) => publisher.authority.connection
    Claimed(_, connection) => connection
  }
}

///|
fn NativeModelCancellationTurnOwner::owns(
  self : Self,
  run : NativeClientRunRecord,
  at : String,
) -> Bool {
  match self {
    Initial(accepted, publisher) =>
      accepted.owns_model_run(run) &&
      run.publication_binding == Some(publisher.store_binding)
    Claimed(claim, _) => claim.owns_recorded_model_response(run, at)
  }
}

///|
/// Only these Native physical issues are reported before libcurl is driven.
fn NativeClientMockModelIssue::native_http_dispatch_refusal(
  self : Self,
) -> @local.LocalModelDispatchRefusal? {
  match self {
    Transport(Http(@http.CredentialUnavailable)) => Some(CredentialUnavailable)
    Transport(Dispatch(Authorization(_) | Egress(_) | CallEntryRefused)) =>
      Some(AuthorizationRefused)
    _ => None
  }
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
) -> Result[@local.LocalModelDispatchRefusal?, Issue] {
  self
  .entered_model_http_call(runtime)
  .map_err(transport_issue)
  .bind(entered => {
    guard entered is Some(call) else {
      return match missing_call {
        Some(issue) => Err(issue())
        None => Ok(None)
      }
    }
    let driven = self.drive_http_in_original_read(call)
    if driven is Err(issue) &&
      issue.native_http_dispatch_refusal() is Some(reason) &&
      !call.started &&
      call.start_refusal is Some(_) &&
      !call.stop_scope_pending {
      // Return the unsent Client before leaving the Read that attempted it.
      // Cleanup retains its own duty and the Run keeps the dispatch refusal.
      ignore(call.retire_client_in_original_cleanup_read())
      return Ok(Some(reason))
    }
    driven
    .map_err(transport_issue)
    .bind(finished => {
      if !finished {
        return Ok(None)
      }
      self
      .prepare_http_raw_in_original_read(call, store)
      .map_err(raw_issue)
      .bind(raw => {
        self
        .save_http_raw_in_original_read(call, raw)
        .map_err(save_issue)
        .map(_ => None)
      })
    })
  })
}

///|
/// The original Model policy projects transport configuration for this use.
/// It does not give the receiver permission to open the credential.
pub(all) struct NativeModelCooperativeHttpPolicy {
  connect_timeout_ms : Int32?
  operation_timeout_ms : Int32
}

///|
fn NativeClientMockModelWork::waiting_cooperative_model_dispatch_policy(
  self : Self,
  operation : NativeLocalStoreOperation,
  physical : @model.ModelOriginalHttpDispatch,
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
    connect_timeout_ms: match policy.authority {
      ConfiguredCa(_, timeout) => Some(timeout)
      SystemCa => None
    },
    operation_timeout_ms: policy.operation_timeout_ms,
  })
}

///|
/// Authorize the existing environment transport from the same Work's Read.
/// The physical port calls this after preparation and before invoking HTTP.
fn NativeClientMockModelWork::authorize_waiting_cooperative_model_dispatch(
  self : Self,
  operation : NativeLocalStoreOperation,
  physical : @model.ModelOriginalHttpDispatch,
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
fn[T, Issue] NativeClientMockModelWork::with_waiting_cooperative_model_http(
  self : Self,
  operation : NativeLocalStoreOperation,
  physical : @model.ModelOriginalHttpDispatch,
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
  let check_current = fn(capture : NativeLocalJournalCapture) {
    capture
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
    .map_err(issue => {
      if capture.read_operation_issue is None {
        capture.read_operation_issue = Some(issue)
      }
      StoreOperationCapture(issue)
    })
  }
  let receiver = self.receiver
  let capture = receiver.capture
  // Settled recovery can read its saved Source evidence before entering the
  // business scope. Its Store must still be bound to this exact Read.
  if receiver.original is Some(original) &&
    receiver.holds_original_work_read(original) {
    let available = receiver
      .originals(receiver.library, false)
      .bind(_ => self.sqlite_original())
      .bind(_ => {
        guard capture.read_operation.is_entered() &&
          self.journal_route_is_bound() &&
          receiver.primary is None else {
          return Err(StoreOperationUnavailable)
        }
        self
        .pending_scope()
        .bind(pending => {
          if pending {
            Err(StoreOperationUnavailable)
          } else {
            Ok(())
          }
        })
      })
    return available
      .bind(_ => check_current(capture))
      .map_err(map_issue)
      .bind(_ => observe(capture))
  }
  self
  .with_original_work_read(observe, check_current, () => ())
  .map_err(map_issue)
  .bind(pair => {
    let (result, entered) = pair
    result.bind(value => entered.map(_ => value).map_err(map_issue))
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
  self.settle_original_model_step_with_input(
    store,
    limits,
    in_request,
    issue,
    export_issue,
    None,
    None,
  )
}

///|
fn[Issue] NativeClientMockModelWork::settle_original_model_step_with_input(
  self : Self,
  store : @publication_store.Store,
  limits : @model.ModelCaptureExportLimits,
  in_request : (() -> Result[Bool, Issue]) -> Result[Bool, Issue],
  issue : (NativeClientMockModelIssue) -> Issue,
  export_issue : (NativeClientMockModelIssue) -> Issue,
  initial_input : NativeInitialModelSettlementInput?,
  file_reads : NativeLocalModelReadOwnership?,
) -> Result[Unit, Issue] {
  let mut first_source = None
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
  .bind(_ => {
    let mut sources = NoSourceReceipt
    let previous = self.model_source_after_empty_predecessors()
    let initial_file = initial_input
      is Some({ authority: ModelPublisher(_), .. }) &&
      self.resumption is None
    let file_owner = if initial_file || previous is Some(_) {
      file_reads
    } else {
      None
    }
    if self.settlement is Some(saved) && saved.slot == 0 {
      if file_owner is None && previous is Some(_) {
        return Err(issue(ForeignOriginal))
      }
      if file_owner is Some(reads) {
        guard reads.whole_inputs is Some(inputs) &&
          !(initial_input is Some({ authority: ModelPublisher(publisher), .. }) &&
          !physical_equal(store, publisher.store)) else {
          return Err(issue(ForeignOriginal))
        }
        if in_request(() => {
            reads
            .settlement_sources(self, store, previous)
            .map_err(issue)
            .map(captured => {
              sources = captured
              if captured is FirstSourceReceipt(_) {
                first_source = Some(inputs.source_settlement)
              }
              true
            })
          })
          is Err(failure) {
          return Err(failure)
        }
      }
      if initial_input is Some({ authority: EffectFirstStart(original), .. }) {
        // The Effect Source receipts are still owned by this entered Read.
        // The Business turn for exporting the response has already returned.
        match original.settlement_sources(self, store) {
          Ok(captured) => {
            sources = captured
            if captured is FirstSourceReceipt(_) {
              first_source = Some(original.source_settlement)
            }
          }
          Err(cause) => return Err(issue(cause))
        }
      }
    }
    self.commit_original_model_settlement(initial_input, sources).map_err(issue)
  })
  .bind(input_retained => {
    in_request(() => {
      self.acknowledge_saved_settlement().map(_ => true).map_err(issue)
    }).bind(_ => {
      if input_retained &&
        first_source is Some(inputs) &&
        !acknowledge_model_source_settlement(inputs, store) {
        return Err(issue(ForeignOriginal))
      }
      Ok(())
    })
  })
}

///|
/// A resumed checked Source has only the Checkpoint's holding when every
/// preceding Work completed without a call. Its first real settlement can
/// retain the Run-level receipt from that already authenticated snapshot.
fn NativeClientMockModelWork::model_source_after_empty_predecessors(
  self : Self,
) -> NativeClaimedModelResume? {
  guard self.resumption
    is Some({ mode: ClaimedModel, owner: CheckpointOwner(claim), .. }) &&
    @host.prepared_client_has_checked_sources(self.compiled.owner) &&
    !claim.original.preceding.is_empty() &&
    claim.original.preceding
    .iter()
    .all(scope => {
      @publication.model_invocation_scope_slot_count(scope.input.scope) == 0
    }) else {
    return None
  }
  Some(claim)
}
