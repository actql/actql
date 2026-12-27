///|
// Adapt the Native owners' already admitted row fields to Common. Native keeps
// the current physical Model operation, without interpreting its locator.
fn restore_native_saved_run_state(
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  checkpoint_locator~ : @host.ClientCheckpointLocator? = None,
  model~ : (
    (String, String) -> Result[
      @publication.BoundModelHttpFailure,
      NativeClientRunJournalIssue,
    ],
    (String, String) -> Result[Unit, NativeClientRunJournalIssue],
  )? = None,
) -> Result[(NativeClientSavedRunState?, Bool), NativeClientRunJournalIssue] {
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
// The read of a signed, unsent Target rejection rejoins its original waiting
// locator in the same authorized snapshot. No other checkpoint reads it.
fn NativeClientRunJournal::stopped_target_rejection_locator(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[@host.ClientCheckpointLocator?, NativeClientRunJournalIssue] {
  guard !run.cancellation_requested() &&
    run.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    checkpoint.is_unsent_cancelled_effect() &&
    checkpoint.resolution_cid is Some(_) &&
    checkpoint.verified_wire is Some(_) &&
    submitted.restored_state_original is Some(saved) &&
    saved.checkpoint_producer_stopped_revision(checkpoint) ==
    Some(run.revision - 1L) else {
    return Ok(None)
  }
  self
  .checkpoint_locator_by_id_locked(
    @host.client_request_authority_scope_cid(run.request),
    checkpoint.artifact.checkpoint.checkpoint_id,
    reads=Some(reads),
  )
  .bind(location => {
    match location {
      Some(value) if @host.client_request_identity_relation(
          value.request,
          run.request,
        )
        is @host.SameRequest => Ok(location)
      Some(_) => Err(ForeignRun)
      None => Ok(None)
    }
  })
}
