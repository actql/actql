///|
fn NativeClientMockModelWork::waiting_model_reviewer(
  self : Self,
) -> (String, () -> Bytes?)? {
  match self.provider_role {
    PortableHttp(
      { account_source: ResumedHttpsModelAccount(principal, account), .. },
    ) => Some((principal, account))
    _ => None
  }
}

///|
/// Save the Model's original Checkpoint while borrowing its entered Store Read.
/// The caller retains the confirmed wait and owns the surrounding cleanup.
fn NativeClientMockModelWork::save_scheduled_model_waiting(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  accepted : NativeClientSubmittedIntentRecord,
  connection : String,
  approval : NativeLocalModelApproval,
  source_captures : () -> Result[
    Array[@publication_store.NativeModelWaitingSourceCapture],
    @local.LocalValuesExecutionIssue,
  ],
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  confirmation_issue : (NativeLocalAdoptionIssue) -> @local.LocalValuesExecutionIssue,
  in_original_read~ : Bool = false,
  previous~ : NativeClaimedModelResume? = None,
) -> Result[NativeConfirmedModelWaiting, @local.LocalValuesExecutionIssue] {
  let save = () => {
    source_captures().bind(captures => {
      match
        self.save_original_model_waiting(
          accepted,
          store,
          connection,
          approval.authorities,
          approval.limits,
          approval.binding,
          captures,
          previous~,
        ) {
        Ok((waiting, returned)) => {
          if returned is Some(issue) {
            confirmation_issue(issue) |> ignore
          }
          Ok(waiting)
        }
        Err(WaitingWrite(issue)) => Err(model_issue(issue))
        Err(WaitingConfirmation(issue)) => Err(confirmation_issue(issue))
      }
    })
  }
  if in_original_read {
    // The File Effect returns its Request turn before this callback. Lend
    // the Read it already holds instead of returning a Business it never took.
    let receiver = operation.receiver
    guard self.owns_original_model_store(operation) else {
      return Err(operation_issue(StoreOperationForeignOriginal))
    }
    guard receiver.capture.read_operation.is_entered() &&
      receiver.originals(receiver.library, false) is Ok((_, original)) &&
      receiver.holds_original_work_read(original) else {
      return Err(operation_issue(StoreOperationUnavailable))
    }
    return receiver.capture
      .check_current_in_original_read()
      .map_err(issue => operation_issue(StoreOperationCapture(issue)))
      .bind(_ => save())
  }
  self.with_scheduled_model_original_read(operation, save, operation_issue)
}

///|
/// Advance the original Model and park it on the stored checkpoint when the
/// admitted decision requires approval.
fn NativeClientMockModelWork::original_model_wait_driver(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  store_record_bytes : Int64,
  accepted : NativeClientSubmittedIntentRecord,
  connection : String,
  approval : NativeLocalModelApproval,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  confirmation_issue : (NativeLocalAdoptionIssue) -> @local.LocalValuesExecutionIssue,
  observe_terminal : (NativeClientMockModelWork, Bool) -> Unit,
  reads : NativeLocalModelReadOwnership,
  previous~ : NativeClaimedModelResume? = None,
  settlement_publisher~ : () -> NativeLocalPublisherBinding?,
  file_settlement~ : Bool = false,
  host_decision~ : NativeLocalSourceDecision? = None,
  waiting_https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> @local.LocalScheduledModelDriver {
  let mut deferred = false
  let wait = () => {
    guard operation.receiver.run_stop_after_return is None &&
      settlement_publisher() is Some(publisher) else {
      return Err(confirmation_issue(OriginalResourceScopePending))
    }
    // Source rows belong to the entered Business scope. Snapshot them on
    // that owner before lending the original Read to the sleeping Store.
    let source_captures = match reads.file_work() {
      None => []
      Some(file) =>
        match file.capture_model_waiting_sources(self, previous) {
          Ok(value) => value
          Err(issue) => return Err(model_issue(issue))
        }
    }
    self
    .save_scheduled_model_waiting(
      operation,
      store,
      accepted,
      connection,
      approval,
      () => Ok(source_captures),
      model_issue,
      operation_issue,
      confirmation_issue,
      previous~,
    )
    .bind(waiting => {
      let reviewer = self.waiting_model_reviewer()
      operation.receiver.run_stop_after_return = Some(() => {
        self.capture.retain_waiting_checkpoint_stop_after_return(
          accepted.reference,
          {
            request: self.request,
            definition_cid: @publication.publication_contract_identity(
              publisher.definition,
            ),
            store_binding: publisher.store_binding,
            revision: waiting.revision,
            checkpoint_cid: waiting.projection.0,
            state_wire: waiting.projection.2.wire,
            kind: @checkpoint.ModelInvocation,
            prior_waiting_revision: waiting.prior_waiting_revision,
          },
          (self.principal, connection),
          waiting_https_write,
          [],
          configured_model_reviewer=reviewer,
        )
      })
      Err(@local.ModelApprovalPending(waiting.projection.2.wire))
    })
  }
  self.original_model_execution_driver(
    operation,
    store,
    store_record_bytes,
    () => {
      if deferred || host_decision is None {
        return wait()
      }
      guard host_decision is Some(owner) else { return Err(@local.Fenced) }
      Ok(
        @local.ModelAwaitIo(() => {
          self
          .answer_model_activation(
            operation, owner, accepted, approval, model_issue, operation_issue,
          )
          .map(waiting => deferred = waiting)
        }),
      )
    },
    issue => {
      let failure = model_issue(issue)
      if issue is Account(@authorization.Deny(_)) {
        @local.ModelActivationRefused
      } else {
        failure
      }
    },
    operation_issue,
    () => {
      self.observe_scheduled_model_terminal(
        reads.file_children_closed(),
        observe_terminal,
      )
    },
    initial_publication=() => {
      settlement_publisher().map(publisher => (accepted, publisher))
    },
    file_reads=if file_settlement { Some(reads) } else { None },
  )
}

///|
/// Arm the accepted Work slots on the same scheduler. Opening a later Model
/// port still requires that slot's own waiting/approval transition.
pub fn NativeLocalModelReadOwnership::original_model_group_wait_driver(
  self : Self,
  works : Array[NativeClientMockModelWork],
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  store_record_bytes : Int64,
  accepted : NativeClientSubmittedIntentRecord,
  connection : String,
  approval : NativeLocalModelApproval,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  confirmation_issue : (NativeLocalAdoptionIssue) -> @local.LocalValuesExecutionIssue,
  policy~ : NativeLocalRunPolicyBinding? = None,
  retain_cancellation~ : ((NativeOriginalModelCancellation) -> Unit)? = None,
) -> Result[@local.LocalScheduledModelDriver, NativeClientMockModelIssue] {
  guard works.length() == self.graphs().length() else {
    return Err(ForeignOriginal)
  }
  for work in works {
    if !work.enable_model_waiting() {
      return Err(ForeignOriginal)
    }
  }
  let bind = (
    work : NativeClientMockModelWork,
    settlement_publisher,
    file_settlement,
  ) => {
    work.original_model_wait_driver(
      operation,
      publisher.store,
      store_record_bytes,
      accepted,
      connection,
      approval,
      model_issue,
      operation_issue,
      confirmation_issue,
      (model, physical_stop_confirmed) => {
        model.retain_scheduled_http_terminal(
          operation,
          publisher,
          accepted.reference,
          connection,
          model_issue,
          operation_issue,
          physical_stop_confirmed,
        )
      },
      self,
      settlement_publisher~,
      file_settlement~,
      waiting_https_write=policy.bind(value => {
        value.configured_https_write().map(pair => pair.1)
      }),
      host_decision=policy.bind(policy => {
        policy.source_decision(work.capture, work.request)
      }),
    )
  }
  if works is [work] {
    if retain_cancellation is Some(retain) {
      retain({ work, publisher, reference: accepted.reference, })
    }
    let direct_file = @host.prepared_client_has_checked_sources(
      work.compiled.owner,
    )
    return Ok(bind(work, () => Some(publisher), direct_file))
  }
  let drivers = works.map(work => {
    // Every occurrence owns its input at its first settlement. The checked
    // File Work owns the single Source capture shared by those settlements.
    bind(
      work,
      () => Some(publisher),
      @host.prepared_client_has_checked_sources(work.compiled.owner),
    )
  })
  Ok(self.scheduled_driver(index => drivers.get(index)))
}

///|
fn NativeLocalJournalCapture::original_resumed_model_group_driver(
  self : Self,
  reads : NativeLocalModelReadOwnership,
  works : Array[NativeClientMockModelWork],
  active : Int32,
  driver : @local.LocalScheduledModelDriver,
  selected : NativeLocalCheckpointSelection,
  claim : NativeClaimedModelResume,
  approval : NativeLocalModelApproval,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  store_record_bytes : Int64,
  subjects : (String, String),
  clock : () -> String,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  observe_terminal : (NativeClientMockModelWork, Bool) -> Unit,
  settlement_publisher : () -> NativeLocalPublisherBinding?,
) -> Result[@local.LocalScheduledModelDriver, NativeClientMockModelIssue] {
  let (_, connection) = subjects
  let submitted = match
    self.submission_for_model_successor(
      selected,
      claim,
      subjects,
      clock,
      active + 1 < works.length(),
    ) {
    Ok(intent) => intent
    Err(issue) => return Err(issue)
  }
  let drivers = Array(capacity=works.length())
  for index, work in works {
    if index == active {
      drivers.push(driver)
    } else if index < active {
      drivers.push(
        work.original_scheduled_model_driver(
          step => {
            work.with_scheduled_model_original_read(
              operation,
              () => step().map_err(model_issue),
              operation_issue,
            )
          },
          () => Err(@local.Fenced),
          () => Err(@local.Fenced),
          () => Ok(@local.ModelYield),
          () => (),
          entry_issue=model_issue,
          initial_submission=() => None,
        ),
      )
    } else {
      guard submitted is Some(submitted) else { return Err(ForeignOriginal) }
      drivers.push(
        work.original_model_wait_driver(
          operation,
          store,
          store_record_bytes,
          submitted,
          connection,
          approval,
          model_issue,
          operation_issue,
          issue => model_issue(Original(issue)),
          observe_terminal,
          reads,
          previous=Some(claim),
          settlement_publisher~,
          file_settlement=@host.prepared_client_has_checked_sources(
            work.compiled.owner,
          ),
        ),
      )
    }
  }
  Ok(reads.scheduled_driver(index => drivers.get(index)))
}

///|
/// The original scheduler waits for the application with Business returned
/// from its Read loan. A permit enters the existing Model Entry on recheck.
async fn NativeClientMockModelWork::answer_model_activation(
  self : Self,
  operation : NativeLocalStoreOperation,
  owner : NativeLocalSourceDecision,
  accepted : NativeClientSubmittedIntentRecord,
  approval : NativeLocalModelApproval,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[Bool, @local.LocalValuesExecutionIssue] noraise {
  let denied = () => model_issue(Original(Journal(AuthorizationDenied)))
  let selected = self.with_scheduled_model_original_read(
    operation,
    () => {
      self
      .observe_model_step_in_original_read(
        physical=false,
        waiting_submission=Some(accepted),
      )
      .map_err(model_issue)
      .bind(_ => {
        defer self.release_observed_step()
        guard self.awaiting_model_approval() &&
          self.scope is Some(scope) &&
          self.account is Some(account) &&
          @host.prepare_model_activation_decision(
            scope,
            account,
            approval.authorities,
          )
          is Ok((decision, _)) &&
          owner.matches(self.request, decision) else {
          return Err(denied())
        }
        Ok(decision)
      })
    },
    operation_issue,
  )
  guard selected is Ok(decision) else { return selected.map(_ => false) }
  let answer = (owner.answer)(decision)
  self.with_scheduled_model_original_read(
    operation,
    () => {
      self
      .observe_model_step_in_original_read(
        physical=false,
        waiting_submission=Some(accepted),
      )
      .map_err(model_issue)
      .bind(_ => {
        defer self.release_observed_step()
        guard self.awaiting_model_approval() &&
          self.active is Some(active) &&
          self.prepared is Some(prepared) &&
          self.scope is Some(scope) &&
          self.account is Some(account) &&
          self.observation_time is Some(at) &&
          owner.matches(self.request, decision) else {
          return Err(denied())
        }
        match @authorization.admit_host_answer(decision, answer) {
          Ok(Checkpoint(_)) => Ok(true)
          Ok(AuthorizedForDispatch(_) as action) => {
            self.host_decision_current = Some(() => {
              owner.matches(self.request, decision)
            })
            self
            .bind_prepared_dispatch(
              active,
              prepared,
              scope,
              account,
              at,
              Some(action),
            )
            .map(_ => false)
            .map_err(model_issue)
          }
          _ => Err(@local.ModelActivationRefused)
        }
      })
    },
    operation_issue,
  )
}

///|
/// A typed local answer follows the same journaled Work turns without an
/// HTTP approval wait or a physical transport callback.
pub fn NativeLocalModelReadOwnership::original_mock_model_group_driver(
  self : Self,
  works : Array[NativeClientMockModelWork],
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  store_record_bytes : Int64,
  accepted : NativeClientSubmittedIntentRecord,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[@local.LocalScheduledModelDriver, NativeClientMockModelIssue] {
  guard works.length() == self.graphs().length() &&
    works.all(work => work.provider_role is Mock(_)) else {
    return Err(ForeignOriginal)
  }
  let direct = works.length() == 1
  let drivers = works.map(work => {
    work.original_model_execution_driver(
      operation,
      publisher.store,
      store_record_bytes,
      () => Err(model_issue(ForeignOriginal)),
      model_issue,
      operation_issue,
      () => (),
      initial_publication=() => {
        if direct {
          Some((accepted, publisher))
        } else {
          None
        }
      },
      file_reads=if direct &&
        @host.prepared_client_has_checked_sources(work.compiled.owner) {
        Some(self)
      } else {
        None
      },
    )
  })
  Ok(self.scheduled_driver(index => drivers.get(index)))
}

///|
/// A successor may only replace the waiting record of this claimed Run.
fn NativeLocalJournalCapture::submission_for_model_successor(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  claim : NativeClaimedModelResume,
  subjects : (String, String),
  clock : () -> String,
  has_successor : Bool,
) -> Result[NativeClientSubmittedIntentRecord?, NativeClientMockModelIssue] {
  let (principal, connection) = subjects
  if has_successor {
    match
      NativeModelCompletionOwner::CheckpointOwner(claim).with_recorded_model_run(
        self,
        principal,
        connection,
        clock,
        (_, queries, _, _) => {
          guard queries.write_host is Some(host) else {
            return Err(CustodyLost)
          }
          host.journal
          .retained_submission_with_run(
            selected.reference(),
            reads=Some(queries.access()),
          )
          .bind(original => {
            guard original is Some((intent, _)) else { return Err(CustodyLost) }
            Ok(intent)
          })
        },
      ) {
      Ok(intent) => Ok(Some(intent))
      Err(issue) => return Err(Original(issue))
    }
  } else {
    Ok(None)
  }
}
