///|
fn installed_saved_effect_answer_issue(
  issue : @installed_host.NativeLocalSavedEffectAnswerIssue,
) -> InstalledLocalRuntimeIssue {
  if issue.public_application_refusal() is Some(_) {
    return EffectCheckpointAnswer(issue)
  }
  match issue {
    SavedEffectAnswerAdoption(cause) => Adoption(cause)
    SavedEffectAnswerRequestScope(cause) => Submission(RequestScope(cause))
    SavedEffectAnswerStoreOperation(cause) => Submission(StoreOperation(cause))
    SavedEffectAnswerSigning(SavedResolutionOriginal(cause)) => Adoption(cause)
    SavedEffectAnswerSigning(
      SavedResolutionSigning(OriginalSigningJournal(AuthorizationDenied))
      | SavedResolutionReviewer(ReviewerJournal(AuthorizationDenied)),
    ) => Adoption(Journal(AuthorizationDenied))
    SavedEffectAnswerSigning(SavedResolutionAccount(HostSignDenied)) =>
      EffectCheckpointAnswer(issue)
    SavedEffectAnswerSigning(_) => Adoption(CustodyLost)
    SavedEffectAnswerEntry(_)
    | SavedEffectAnswerResume(_)
    | SavedEffectAnswerApplication(_)
    | SavedEffectAnswerPublication(_)
    | SavedEffectAnswerOutput(_)
    | SavedEffectAnswerCompletion(_) => EffectCheckpointAnswer(issue)
  }
}

///|
/// The original Local reviewer signs for this exact waiting checkpoint.
#export_name("clientInstalledLocalSignEffectCheckpoint")
pub fn client_installed_local_sign_effect_checkpoint(
  lease : InstalledLocalSdkLease,
  checkpoint_id : String,
  checkpoint_cid : String,
  approve : Bool,
  now : Double,
) -> Result[InstalledLocalSignedCheckpointItem, String] {
  lease.with_local_work(lease => {
    with_installed_local_checkpoint_work(lease, (
      original,
      work,
      journal,
      runtime,
    ) => {
      let (policy, installation) = match
        installed_local_adopted_run_policy(journal) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let (principal, connection) = policy.subjects()
      match
        journal.lookup_preparation_by_id_in_original_read(
          principal,
          connection,
          installation.namespace_id,
          checkpoint_id,
        ) {
        Err(issue) => return Err(Adoption(issue))
        Ok(None) => ()
        Ok(Some(selected)) => {
          if selected.checkpoint_cid() != checkpoint_cid {
            return Err(Adoption(CustodyLost))
          }
          return work.with_store(original, runtime, journal, installation, store => {
            journal
            .sign_preparation_checkpoint_in_original_read(
              policy, selected, store, approve,
            )
            .map(wires => {
              checkpointCid: checkpoint_cid,
              resolutionWire: wires.0,
              approvalEvidenceWire: wires.1,
            })
            .map_err(issue => {
              installed_saved_effect_answer_issue(
                SavedEffectAnswerSigning(issue),
              )
            })
          })
        }
      }
      let selected = journal
        .lookup_original_checkpoint_by_id_in_original_read(
          principal, connection, checkpoint_id, now,
        )
        .map_err(issue => Adoption(issue))
        .bind(value => value.map_err(issue => Adoption(Journal(issue))))
      match selected {
        Ok(Some(selected)) if selected.checkpoint_cid() == checkpoint_cid &&
          (
            selected.checkpoint_kind() == @checkpoint.EffectSet ||
            selected.checkpoint_kind() == @checkpoint.ReadAccess
          ) =>
          work.with_saved_effect_answer(
            original,
            journal,
            runtime,
            installation,
            (saved, operation, store) => {
              saved
              .sign(
                original.request_limits,
                journal,
                operation,
                store,
                runtime,
                policy,
                installation,
                selected,
                approve,
                now,
              )
              .map(wires => {
                let (resolutionWire, approvalEvidenceWire) = wires
                {
                  checkpointCid: checkpoint_cid,
                  resolutionWire,
                  approvalEvidenceWire,
                }
              })
              .map_err(installed_saved_effect_answer_issue)
            },
          )
        Ok(_) => Err(Adoption(CustodyLost))
        Err(issue) => Err(issue)
      }
    }).map_err(installed_checkpoint_signing_failure_code)
  })
}

///|
// Only the Local candidate request can observe this refusal before signing.
// A submitted signed answer still uses the resolution/unknown outcome path.
fn installed_checkpoint_signing_failure_code(
  issue : InstalledLocalRuntimeIssue,
) -> String {
  match issue {
    EffectCheckpointAnswer(
      SavedEffectAnswerSigning(SavedResolutionAccount(HostSignDenied)),
    ) => "CheckpointHostSignDenied"
    Adoption(Journal(AuthorizationDenied)) => "ExecutionAuthorizationDenied"
    _ => "CheckpointSignerUnavailable"
  }
}

///|
fn InstalledLocalCheckpointAnswerWork::resolve_saved_effect(
  self : Self,
  original : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  selected : @installed_host.NativeLocalCheckpointSelection,
  resolution_wire : String,
  approval_wire : String?,
  now : Double,
  may_have_answered : Ref[Bool],
  configured_reviewer~ : (String, () -> Bytes?)?,
  effect_current_account~ : ((String) -> Bytes?)?,
) -> Result[InstalledLocalCheckpointAnswer, InstalledLocalRuntimeIssue] {
  self.with_saved_effect_answer(original, journal, runtime, installation, (
    saved,
    operation,
    store,
  ) => {
    match
      saved.resolve(
        original.request_limits,
        journal,
        operation,
        store,
        runtime,
        policy,
        installation,
        selected,
        resolution_wire,
        approval_wire,
        now,
        may_have_answered,
        configured_reviewer~,
        effect_current_account~,
      ) {
      Ok(result) =>
        Ok(installed_saved_effect_reply(result, selected.checkpoint_cid()))
      Err(issue) => Err(installed_saved_effect_answer_issue(issue))
    }
  })
}

///|
fn installed_saved_effect_reply(
  result : @installed_host.NativeLocalSavedEffectAnswerResult,
  checkpoint_cid : String,
) -> InstalledLocalCheckpointAnswer {
  match result {
    SavedEffectAnswered(wire) => { wire, target: None, }
    SavedEffectApprovedForDispatch(wire, target) =>
      { wire, target: Some(AnsweredRun(target)), }
    SavedEffectReviewerRejected =>
      refused_installed_model_checkpoint_answer(
        checkpoint_cid, "ResolutionAuthenticationFailed",
      )
  }
}

///|
fn[T] InstalledLocalCheckpointAnswerWork::with_saved_effect_answer(
  self : Self,
  original : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  installation : @client.ClientLocalRunInstallationData,
  perform : (
    @installed_host.NativeLocalSavedEffectAnswer,
    @installed_host.NativeLocalStoreOperation,
    @local_store.Store,
  ) -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  self
  .open_saved_effect_answer(original, journal, runtime, installation)
  .bind(pair => {
    let (saved, operation, store) = pair
    perform(saved, operation, store)
  })
}

///|
fn InstalledLocalCheckpointAnswerWork::open_saved_effect_answer(
  self : Self,
  original : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  installation : @client.ClientLocalRunInstallationData,
) -> Result[
  (
    @installed_host.NativeLocalSavedEffectAnswer,
    @installed_host.NativeLocalStoreOperation,
    @local_store.Store,
  ),
  InstalledLocalRuntimeIssue,
] {
  guard original.read.prepare_local_request_scope(()) is Some(scope) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let saved = @installed_host.NativeLocalSavedEffectAnswer::new(scope)
  self.effect = Some(saved)
  self.with_store(original, runtime, journal, installation, store => {
    guard self.publication_store.operation is Some(operation) else {
      return Err(Adoption(CustodyLost))
    }
    Ok((saved, operation, store))
  })
}
