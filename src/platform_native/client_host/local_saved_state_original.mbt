///|
// Adapt the Native owners' already admitted row fields to Common. Native keeps
// the current physical Model operation, without interpreting its locator.
fn restore_native_saved_run_state(
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
  model~ : (
    (String, String) -> Result[
      @publication.BoundModelHttpFailure,
      NativeClientRunJournalIssue,
    ],
    (String, String) -> Result[Unit, NativeClientRunJournalIssue],
  )? = None,
) -> Result[(NativeClientSavedRunState?, Bool), NativeClientRunJournalIssue] {
  let checkpoint_locator = match
    submitted.stopped_waiting_exit_locator(run, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let checkpoint_control : @publication.RunControlFacts? = if run.revision >= 0L &&
    run.revision <= 2147483647L &&
    run.checkpoint is Some(_) {
    Some({
      revision: run.revision.to_int(),
      cancellation_requested: run.cancellation_requested(),
      physically_unstarted: !run.physical_start_claimed,
      pre_dispatch_failure_confirmed: false,
      physical_close_confirmed: false,
    })
  } else {
    None
  }
  match
    @host.restore_client_saved_run_state(
      run.definition,
      run.revision,
      run.checkpoint,
      submitted.run_state_original,
      submitted.run_state_observation,
      submitted.restored_state_original,
      checkpoint_control~,
      checkpoint_locator~,
      model~,
    ) {
    Ok(state) =>
      Ok(
        (
          state.map(value => {
            original: value.original,
            checkpoint_terminal: value.original is None &&
            run.checkpoint is Some(original) &&
            original.state.status
            is (@publication.Cancelled | @publication.Failed),
            state_wire: value.state_wire,
            owner_observation: Some(value.owner_observation),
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

///|
// Rejoin the original waiting locator in the same authorized snapshot for
// the terminal exits that can still carry the stopped producer.
fn NativeClientSubmittedIntentRecord::stopped_waiting_exit_locator(
  self : Self,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[@host.ClientCheckpointLocator?, NativeClientRunJournalIssue] {
  guard run.checkpoint is Some(checkpoint) &&
    self.restored_state_original is Some(saved) &&
    saved.stopped_waiting_exit_revision(checkpoint, run.revision) is Some(_) else {
    return Ok(None)
  }
  match self.waiting_producer_stop_row(run, reads) {
    Ok(row) =>
      @host.decode_client_checkpoint_locator(row)
      .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
      .map(location => Some(location))
    Err(Physical(@sqlite.NotFound)) => Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
// Both callers already hold the exact Journal snapshot. A terminal witness
// resolves its original Model locator without lending the public diagnostic.
fn NativeClientRunJournal::retained_unpublished_terminal_in_snapshot(
  self : Self,
  submission : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  binding : String,
  store_authority : String,
  max_snapshot_bytes : Int64,
  reads : NativeClientJournalReadAccess,
) -> Result[Bool, NativeClientRunJournalIssue] {
  guard physical_equal(self.database, reads.database) else {
    return Err(CustodyLost)
  }
  restore_native_saved_run_state(submission, run, reads).bind(state => {
    match state {
      (Some(original), _) => Ok(original.is_unpublished_terminal())
      (None, false) => Ok(false)
      (None, true) => {
        guard submission.restored_state_original is Some(original) &&
          run.publication_binding == Some(binding) else {
          return Err(CustodyLost)
        }
        original
        .model_terminal_for_cancellation(
          (attempt, raw) => {
            read_native_model_settlement_in_snapshot(
              run,
              binding,
              store_authority,
              SavedFailure(attempt, raw),
              max_snapshot_bytes,
              reads,
            ).map(_ => ())
          },
          (attempt, entry) => {
            read_native_dependent_model_entry_in_snapshot(
              attempt, entry, max_snapshot_bytes, reads,
            )
            .bind(body => {
              admit_native_saved_dependent_model_entry(
                reads, run, body, attempt,
              )
            })
            .map(_ => ())
          },
        )
        .map_err(issue => {
          match issue {
            SavedModelObservation(original) => original
            InvalidSavedState | SavedModelProofRequired => CustodyLost
          }
        })
      }
    }
  })
}
