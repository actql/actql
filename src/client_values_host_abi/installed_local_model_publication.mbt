///|
fn InstalledLocalModelResumeOriginal::retain_model_publication(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  reference : @installed_host.NativeClientSubmissionReference,
  execution : @installed_host.NativeOriginalModelResumeExecution,
  claimant : String,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  execution
  .prepare_publication(
    host,
    journal,
    self.policy.run_installation_name(),
    reference,
    self.installation.retention,
    self.installation.result_payload_bytes,
    claimant,
    _ => (),
    sdk_policy=Some(self.policy),
  )
  .map_err(issue => {
    match issue {
      ResumePublisher(cause) | ResumePublicationOccurrence(cause) =>
        Publisher(cause)
      ResumePublicationAuthoring => PublicationUnavailable
    }
  })
  .map(publication => self.submission.model.publication = Some(publication))
}

///|
async fn InstalledLocalSdkLease::publish_original_model_work(
  self : Self,
  submission : InstalledLocalSubmission,
  work : @installed_host.NativeCompletedOriginalModelWork,
) -> Result[Unit, InstalledLocalRuntimeIssue] noraise {
  guard self.original.journal is Some(journal) &&
    self.original.submission_slot(submission) is Some(_) &&
    physical_equal(submission.connection, self.connection) else {
    return Err(Submission(Configuration))
  }
  if work is @installed_host.CompletedOriginalEffectModel(_) {
    return Ok(())
  }
  guard submission.model.publication is Some(publication) &&
    submission.model.resume_reference is Some(reference) &&
    submission.publication_store.operation is Some(operation) else {
    return Err(Submission(Configuration))
  }
  if work is @installed_host.WaitingOriginalModel(_) {
    return Ok(())
  }
  journal
  .with_original_read_async(_ => {
    submission.publish_resumed_model(work, publication, operation, reference)
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value.map_err(issue => Submission(issue)))
  .map(_ => ())
}

///|
async fn InstalledLocalSubmission::publish_resumed_model(
  submission : Self,
  work : @installed_host.NativeCompletedOriginalModelWork,
  publication : @installed_host.NativeResumedModelPublication,
  operation : @installed_host.NativeLocalStoreOperation,
  reference : InstalledLocalRunRef,
) -> Result[
  @installed_host.NativeClientSavedRunState,
  InstalledLocalSubmissionIssue,
] noraise {
  let result = publication.publish(
    work,
    stage => submission.retain_publication_stage(stage),
    issue => ModelWork(issue),
    issue => submission.publication_issue(issue),
  )
  if result is Ok(state) && state.has_published_manifest() {
    submission.model.evaluation_published = true
    // Capture and record can yield after commit. Keep the publication's
    // original Read available to the same authenticated control path.
    ignore(
      operation.with_original_run_control(
        reference.namespace_id,
        reference.scope,
        reference.definition_cid,
        () => submission.model.publish_evaluation(),
      ),
    )
  }
  result
}
