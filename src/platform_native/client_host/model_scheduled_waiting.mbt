///|
/// Park the original Model task through the same stored checkpoint and Read
/// return on either Local frontend.
pub fn NativeClientMockModelWork::original_model_wait_driver(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  accepted : NativeClientSubmittedIntentRecord,
  connection : String,
  approval : NativeLocalModelApproval,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  confirmation_issue : (NativeLocalAdoptionIssue) -> @local.LocalValuesExecutionIssue,
  file_work~ : () -> NativeClientRelationFileWork? = () => None,
) -> @local.LocalScheduledModelDriver {
  self.original_scheduled_model_driver(
    step => {
      self.with_scheduled_model_original_read(
        operation,
        () => step().map_err(model_issue),
        operation_issue,
      )
    },
    () => Err(@local.Fenced),
    () => Err(@local.Fenced),
    () => {
      // Source rows belong to the entered Business scope. Snapshot them on
      // that owner before lending the original Read to the sleeping Store.
      let source_captures = match file_work() {
        None => []
        Some(file) =>
          match file.capture_model_waiting_sources(self) {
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
    () => (),
  )
}

///|
/// Arm the accepted Work slots on the same scheduler. Opening a later Model
/// port still requires that slot's own waiting/approval transition.
pub fn NativeLocalModelReadOwnership::original_model_group_wait_driver(
  self : Self,
  works : Array[NativeClientMockModelWork],
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  accepted : NativeClientSubmittedIntentRecord,
  connection : String,
  approval : NativeLocalModelApproval,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  confirmation_issue : (NativeLocalAdoptionIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[@local.LocalScheduledModelDriver, NativeClientMockModelIssue] {
  guard works.length() == self.graphs().length() else {
    return Err(ForeignOriginal)
  }
  for work in works {
    if !work.enable_model_waiting() {
      return Err(ForeignOriginal)
    }
  }
  let bind = (work : NativeClientMockModelWork) => {
    work.original_model_wait_driver(
      operation,
      store,
      accepted,
      connection,
      approval,
      model_issue,
      operation_issue,
      confirmation_issue,
      file_work=() => self.file_work(),
    )
  }
  if works is [work] {
    return Ok(bind(work))
  }
  let drivers = works.map(bind)
  Ok(self.scheduled_driver(index => drivers.get(index)))
}
