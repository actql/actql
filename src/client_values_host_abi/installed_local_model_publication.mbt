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
fn InstalledLocalSdkLease::publish_original_model_work(
  self : Self,
  submission : InstalledLocalSubmission,
  work : @installed_host.NativeCompletedOriginalModelWork,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard self.original.journal is Some(journal) &&
    self.original.submission is Some(current) &&
    physical_equal(current, submission) &&
    physical_equal(submission.connection, self.connection) &&
    submission.model.publication is Some(publication) else {
    return Err(Submission(Configuration))
  }
  if work is @installed_host.WaitingOriginalModel(_) {
    return Ok(())
  }
  journal
  .with_original_read(_ => {
    publication.publish(
      work,
      stage => submission.retain_publication_stage(stage),
      issue => ModelWork(issue),
      issue => submission.publication_issue(issue),
    )
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value.map_err(issue => Submission(issue)))
  .map(_ => ())
}
