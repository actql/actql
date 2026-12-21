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
  direct_publisher~ : NativeLocalPublisherBinding? = None,
) -> @local.LocalScheduledModelDriver {
  self.original_model_execution_driver(
    operation,
    store,
    store_record_bytes,
    () => {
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
      .with_scheduled_model_original_read(
        operation,
        () => {
          match
            self.save_original_model_waiting(
              accepted,
              store,
              connection,
              approval.authorities,
              approval.limits,
              approval.binding,
              source_captures,
              previous~,
            ) {
            Ok((projection, returned)) => {
              if returned is Some(issue) {
                confirmation_issue(issue) |> ignore
              }
              Ok(projection.2.wire)
            }
            Err(WaitingWrite(issue)) => Err(model_issue(issue))
            Err(WaitingConfirmation(issue)) => Err(confirmation_issue(issue))
          }
        },
        operation_issue,
      )
      .bind(wire => Err(@local.ModelApprovalPending(wire)))
    },
    model_issue,
    operation_issue,
    () => {
      self.observe_scheduled_model_terminal(
        reads.file_children_closed(),
        observe_terminal,
      )
    },
    initial_publication=direct_publisher.map(publisher => (accepted, publisher)),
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
  waiting~ : Bool = true,
  retain_cancellation~ : ((NativeSourceFreeModelCancellation) -> Unit)? = None,
) -> Result[@local.LocalScheduledModelDriver, NativeClientMockModelIssue] {
  guard works.length() == self.graphs().length() else {
    return Err(ForeignOriginal)
  }
  // Catalog restoration has no current checkpoint reader. The live Model
  // still checks the original infer authorization before any dispatch.
  if waiting {
    for work in works {
      if !work.enable_model_waiting() {
        return Err(ForeignOriginal)
      }
    }
  }
  let bind = (work : NativeClientMockModelWork, direct_publisher) => {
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
      direct_publisher~,
    )
  }
  if works is [work] {
    let direct_publisher = if !@host.prepared_client_has_checked_sources(
        work.compiled.owner,
      ) {
      if retain_cancellation is Some(retain) {
        retain({ work, publisher, reference: accepted.reference, })
      }
      Some(publisher)
    } else {
      None
    }
    return Ok(bind(work, direct_publisher))
  }
  let drivers = works.map(work => bind(work, None))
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
) -> Result[@local.LocalScheduledModelDriver, NativeClientMockModelIssue] {
  let (principal, connection) = subjects
  let submitted = if active + 1 < works.length() {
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
      Ok(intent) => Some(intent)
      Err(issue) => return Err(Original(issue))
    }
  } else {
    None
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
        ),
      )
    }
  }
  Ok(reads.scheduled_driver(index => drivers.get(index)))
}
