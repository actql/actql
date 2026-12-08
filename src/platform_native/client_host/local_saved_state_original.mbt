///|
// Adapt the Native owners' already admitted row fields to Common. Native keeps
// the current physical Model operation, without interpreting its locator.
fn restore_native_saved_run_state(
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  model~ : (
    (String, String) -> Result[
      @publication.BoundModelHttpFailure,
      NativeClientRunJournalIssue,
    ],
    (String, String) -> Result[Unit, NativeClientRunJournalIssue],
  )? = None,
) -> Result[(NativeClientSavedRunState?, Bool), NativeClientRunJournalIssue] {
  match
    @host.restore_client_saved_run_state(
      run.definition,
      run.revision,
      run.checkpoint,
      submitted.run_state_original,
      submitted.run_state_observation,
      submitted.restored_state_original,
      model~,
    ) {
    Ok(state) =>
      Ok(
        (
          state.map(value => {
            original: value.original,
            state_wire: value.state_wire,
            control_revision: value.control_revision,
            cancellation_requested: run.cancellation_requested(),
          }),
          false,
        ),
      )
    Err(@host.SavedModelProofRequired) => Ok((None, true))
    Err(@host.SavedModelObservation(issue)) => Err(issue)
    Err(@host.InvalidSavedState) => Err(CustodyLost)
  }
}
