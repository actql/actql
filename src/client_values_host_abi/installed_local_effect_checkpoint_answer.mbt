///|
fn installed_saved_effect_answer_issue(
  issue : @installed_host.NativeLocalSavedEffectAnswerIssue,
) -> InstalledLocalRuntimeIssue {
  match issue {
    SavedEffectAnswerAdoption(cause) => Adoption(cause)
    SavedEffectAnswerRequestScope(cause) => Submission(RequestScope(cause))
    SavedEffectAnswerStoreOperation(cause) => Submission(StoreOperation(cause))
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
      ) {
      Ok(SavedEffectAnswered(wire)) => Ok({ wire, target: None, })
      Ok(SavedEffectReviewerRejected) =>
        Ok(
          refused_installed_model_checkpoint_answer(
            selected.checkpoint_cid(),
            "ResolutionAuthenticationFailed",
          ),
        )
      Err(issue) => Err(installed_saved_effect_answer_issue(issue))
    }
  })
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
  guard original.read.prepare_local_request_scope(()) is Some(scope) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let saved = @installed_host.NativeLocalSavedEffectAnswer::new(scope)
  self.effect = Some(saved)
  self.with_store(original, runtime, journal, installation, store => {
    guard self.publication_store.operation is Some(operation) else {
      return Err(Adoption(CustodyLost))
    }
    perform(saved, operation, store)
  })
}
