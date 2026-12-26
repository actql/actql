///|
/// Read the original submitted intent for the resumed Work's request scope.
/// The same RunRead guards the Submission and Checkpoint in one snapshot.
/// Opening the Store, restoring inputs and claiming the Run happen later.
pub fn NativeLocalJournalCapture::read_original_model_resume_intent_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
) -> Result[@host.ClientSubmittedIntent, NativeLocalAdoptionIssue] {
  guard selected.kind == @checkpoint.ModelInvocation else {
    return Err(Journal(ForeignRun))
  }
  self
  .read_checkpoint_resume_submission(
    selected, principal, connection, namespace_id,
  )
  .map(record => record.intent)
}

///|
/// Recompile only the accepted original. The saved signed approval and its
/// claim are checked before the first Source, target or Model is opened.
pub fn NativeLocalJournalCapture::read_target_resume_input_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalAdoptionIssue] {
  guard selected.kind == @checkpoint.ReadAccess else {
    return Err(Journal(ForeignRun))
  }
  self.read_checkpoint_resume_submission(
    selected, principal, connection, namespace_id,
  )
}

///|
fn NativeLocalJournalCapture::read_checkpoint_resume_submission(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let scope = @host.client_request_authority_scope_cid(selected.request())
    let current = () => {
      self
      .original_run_operation_allowed(
        host, material, principal, connection, scope, "read",
      )
      .bind(allowed => {
        if allowed {
          Ok(())
        } else {
          Err(Journal(AuthorizationDenied))
        }
      })
    }
    let reads = queries.access()
    queries.with_original_journal_snapshot(reads, () => {
      current()
      .bind(_ => {
        host.journal
        .checkpoint_resume_submission_locked(
          host.epoch,
          selected,
          namespace_id,
          reads,
        )
        .map_err(issue => Journal(issue))
      })
      .bind(intent => current().map(_ => intent))
    })
  })
}

///|
fn NativeClientRunJournal::checkpoint_resume_submission_locked(
  self : Self,
  epoch : NativeClientEpochAuthority,
  selected : NativeLocalCheckpointSelection,
  namespace_id : String,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  let request = selected.request()
  let scope = @host.client_request_authority_scope_cid(request)
  let reference = selected.reference()
  self
  .verify_submission_locked(epoch, reference, scope, true, reads=Some(reads))
  .bind(_ => self.retained_submission_with_run(reference, reads=Some(reads)))
  .bind(original => {
    guard original is Some((submission, Some(run))) &&
      @publication.run_definition_namespace(run.definition) ==
      Some(namespace_id) &&
      selected.matches_resume(run, submission) else {
      return Err(ForeignRun)
    }
    Ok(submission)
  })
}

///|
fn NativeLocalCheckpointSelection::matches_resume(
  self : Self,
  run : NativeClientRunRecord,
  submission : NativeClientSubmittedIntentRecord,
) -> Bool {
  guard submission.reference.wire == self.reference.wire &&
    submission.run_admission is Some(admission) &&
    admission.run_definition_cid == self.run_definition_cid &&
    @host.client_request_identity_relation(self.request, admission.request)
    is @host.SameRequest &&
    @host.client_request_identity_relation(self.request, run.request)
    is @host.SameRequest &&
    @publication.publication_contract_identity(run.definition) ==
    self.run_definition_cid &&
    run.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint_cid == self.checkpoint_cid &&
    checkpoint.artifact.checkpoint.kind == self.kind &&
    checkpoint.artifact.checkpoint.checkpoint_id == self.checkpoint_id else {
    return false
  }
  match self.kind {
    @checkpoint.ModelInvocation =>
      checkpoint.recoverable_model_resume() is Some((definition_cid, _)) &&
      definition_cid == self.run_definition_cid
    @checkpoint.ReadAccess =>
      !run.cancellation_requested() &&
      @host.client_effect_run_checkpoint(checkpoint.artifact) &&
      !checkpoint.settlement_only &&
      checkpoint.source_read_entered_generation is None &&
      checkpoint.state.status == @publication.Resuming &&
      checkpoint.verified_wire is Some(_) &&
      checkpoint.resume_intent is Some(_)
    _ => false
  }
}
