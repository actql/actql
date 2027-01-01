///|
/// A saved observation is available without opening the publication Store.
pub(all) enum NativeOriginalModelResumeRead {
  ObserveOriginalModelResume(NativeClientSavedRunState)
  OpenOriginalModelResumeStore(NativeOriginalModelResumeStoreSelection)
}

///|
/// The existing writer revalidates this selection before any mutation.
struct NativeOriginalModelResumeStoreSelection {
  selected : NativeLocalCheckpointSelection
  intent : @host.ClientSubmittedIntent
  action : OriginalModelResumeStoreAction
}

///|
priv enum OriginalModelResumeStoreAction {
  ClaimOriginalModelWork
  ReadOriginalModelProof
}

///|
pub fn NativeOriginalModelResumeStoreSelection::intent(
  self : Self,
) -> @host.ClientSubmittedIntent {
  self.intent
}

///|
/// First inspect the exact original's saved state under current RunRead.
/// Only a possible claim or a Store-backed proof reaches the Store owner.
pub fn NativeLocalJournalCapture::select_original_model_resume_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  at : String,
) -> Result[NativeOriginalModelResumeRead, NativeLocalAdoptionIssue] {
  guard selected.kind == @checkpoint.ModelInvocation else {
    return Err(Journal(ForeignRun))
  }
  guard @values.timestamp_epoch_milliseconds(at) is Some(now) else {
    return Err(InvalidInput)
  }
  self.with_checkpoint_resume_submission(
    selected,
    principal,
    connection,
    namespace_id,
    (submission, checkpoint, run, reads) => {
      match checkpoint.state.status {
        @publication.Resuming => {
          guard checkpoint.recoverable_model_resume() is Some((definition, _)) &&
            definition == selected.run_definition_cid &&
            checkpoint.resume_intent is Some(intent) else {
            return Err(ForeignRun)
          }
          if !intent.resume_claim_live_at(now) {
            return Ok(
              OpenOriginalModelResumeStore({
                selected,
                intent: submission.intent,
                action: ClaimOriginalModelWork,
              }),
            )
          }
        }
        @publication.WaitingCheckpoint | @publication.NeedsReconciliation => ()
        status =>
          if !@checkpoint.run_outcome_terminal(status) {
            return Err(ForeignRun)
          }
      }
      restore_native_saved_run_state(submission, run, reads).bind(restored => {
        match restored {
          (Some(state), _) => Ok(ObserveOriginalModelResume(state))
          (None, true) =>
            Ok(
              OpenOriginalModelResumeStore({
                selected,
                intent: submission.intent,
                action: ReadOriginalModelProof,
              }),
            )
          (None, false) => Err(CustodyLost)
        }
      })
    },
  )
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
) -> Result[
  (NativeClientSubmittedIntentRecord, (Int64, Int64)?),
  NativeLocalAdoptionIssue,
] {
  guard selected.kind == @checkpoint.ReadAccess else {
    return Err(Journal(ForeignRun))
  }
  self
  .read_target_resume_submission(selected, principal, connection, namespace_id)
  .map(original => {
    let run = original.2
    let window = @publication.run_definition_lifetime(run.definition).bind(lifetime => {
      @values.timestamp_epoch_milliseconds(lifetime.1).map(expires => {
        (run.revision, expires)
      })
    })
    (original.0, window)
  })
}

///|
/// The signed ReadAccess selects the original Effect environment. This loan
/// supplies preparation metadata only; the physical reader still needs the
/// existing signed target permit and acknowledged resume claim.
struct NativeLocalTargetReadPreparation {
  capture : NativeLocalJournalCapture
  principal : String
  account_cid : String
  intent_cid : String
  environment_cid : String
}

///|
pub fn NativeLocalJournalCapture::read_target_resume_preparation_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
) -> Result[
  (NativeClientSubmittedIntentRecord, NativeLocalTargetReadPreparation),
  NativeLocalAdoptionIssue,
] {
  guard selected.kind == @checkpoint.ReadAccess else {
    return Err(Journal(ForeignRun))
  }
  self
  .read_target_resume_submission(selected, principal, connection, namespace_id)
  .bind(original => {
    let (submitted, checkpoint, _) = original
    self
    .configuration_in_original_read()
    .bind(account => {
      let account_cid = account.configuration_cid()
      guard checkpoint.resolution_cid is Some(_) &&
        checkpoint.effect_authorization is Some(gate) &&
        gate.configuration_cid == Some(account_cid) else {
        return Err(Journal(AuthorizationDenied))
      }
      Ok(
        (
          submitted,
          {
            capture: self,
            principal,
            account_cid,
            intent_cid: @host.client_submitted_intent_cid(submitted.intent),
            environment_cid: checkpoint.binding.environment_binding_cid,
          },
        ),
      )
    })
  })
}

///|
fn NativeLocalTargetReadPreparation::current_account(
  self : Self,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalAdoptionIssue,
] {
  self.capture
  .configuration_in_original_read()
  .bind(account => target_read_preparation_account(self.account_cid, account))
}

///|
fn target_read_preparation_account(
  expected : String,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalAdoptionIssue,
] {
  if account.configuration_cid() == expected {
    Ok(account)
  } else {
    Err(Journal(AuthorizationDenied))
  }
}

///|
pub fn NativeLocalTargetReadPreparation::effect_preparation_visibility(
  self : Self,
) -> Result[(String, String) -> Bool, NativeLocalAdoptionIssue] {
  self
  .current_account()
  .map(account => {
    original_read_resource_visibility(
      Some(self.capture.read_account_memo(account)),
      self.principal,
      preparing_effect=true,
    )
  })
}

///|
pub fn NativeLocalTargetReadPreparation::confirm_effect_preparation(
  self : Self,
  preparation : NativeClientSubmittedPreparation,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self
  .current_account()
  .bind(_ => {
    confirm_target_read_effect_preparation(
      self.intent_cid,
      self.environment_cid,
      preparation,
    )
  })
}

///|
fn confirm_target_read_effect_preparation(
  intent_cid : String,
  environment_cid : String,
  preparation : NativeClientSubmittedPreparation,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard preparation.intent_cid == intent_cid &&
    preparation.preparation is EffectComputation(effect) &&
    @host.prepared_client_effect_computation_environment_cid(effect) ==
    environment_cid else {
    return Err(Journal(ForeignRun))
  }
  Ok(())
}

///|
fn NativeLocalJournalCapture::read_target_resume_submission(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
) -> Result[
  (
    NativeClientSubmittedIntentRecord,
    @host.ClientCheckpointJournalRecord,
    NativeClientRunRecord,
  ),
  NativeLocalAdoptionIssue,
] {
  self.with_checkpoint_resume_submission(
    selected,
    principal,
    connection,
    namespace_id,
    (submission, checkpoint, run, _) => {
      guard selected.allows_resume(run, checkpoint) else {
        return Err(ForeignRun)
      }
      Ok((submission, checkpoint, run))
    },
  )
}

///|
fn[T] NativeLocalJournalCapture::with_checkpoint_resume_submission(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  project : (
    NativeClientSubmittedIntentRecord,
    @host.ClientCheckpointJournalRecord,
    NativeClientRunRecord,
    NativeClientJournalReadAccess,
  ) -> Result[T, NativeClientRunJournalIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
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
        .bind(pair => project(pair.0, pair.1, pair.2, reads))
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
) -> Result[
  (
    NativeClientSubmittedIntentRecord,
    @host.ClientCheckpointJournalRecord,
    NativeClientRunRecord,
  ),
  NativeClientRunJournalIssue,
] {
  let request = selected.request()
  let scope = @host.client_request_authority_scope_cid(request)
  let reference = selected.reference()
  self
  .read_exact_saved_run_locked(epoch, reference, request, scope, reads)
  .bind(original => {
    let (submission, run) = original
    guard @publication.run_definition_namespace(run.definition) ==
      Some(namespace_id) &&
      run.checkpoint is Some(checkpoint) &&
      selected.matches_resume_original(run, checkpoint, submission) else {
      return Err(ForeignRun)
    }
    Ok((submission, checkpoint, run))
  })
}

///|
fn NativeLocalCheckpointSelection::matches_resume(
  self : Self,
  run : NativeClientRunRecord,
  submission : NativeClientSubmittedIntentRecord,
) -> Bool {
  run.checkpoint is Some(checkpoint) &&
  self.matches_resume_original(run, checkpoint, submission) &&
  self.allows_resume(run, checkpoint)
}

///|
fn NativeLocalCheckpointSelection::matches_resume_original(
  self : Self,
  run : NativeClientRunRecord,
  checkpoint : @host.ClientCheckpointJournalRecord,
  submission : NativeClientSubmittedIntentRecord,
) -> Bool {
  submission.reference.wire == self.reference.wire &&
  submission.run_admission is Some(admission) &&
  admission.run_definition_cid == self.run_definition_cid &&
  @host.client_request_identity_relation(self.request, admission.request)
  is @host.SameRequest &&
  @host.client_request_identity_relation(self.request, run.request)
  is @host.SameRequest &&
  @publication.publication_contract_identity(run.definition) ==
  self.run_definition_cid &&
  checkpoint.artifact.checkpoint_cid == self.checkpoint_cid &&
  checkpoint.artifact.checkpoint.kind == self.kind &&
  checkpoint.artifact.checkpoint.checkpoint_id == self.checkpoint_id
}

///|
fn NativeLocalCheckpointSelection::allows_resume(
  self : Self,
  run : NativeClientRunRecord,
  checkpoint : @host.ClientCheckpointJournalRecord,
) -> Bool {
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
