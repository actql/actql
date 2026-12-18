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
              file_work=file_work(),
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
