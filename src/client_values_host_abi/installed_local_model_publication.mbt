///|
priv struct InstalledLocalModelPublication {
  publisher : @installed_host.NativeLocalPublisherBinding
  reference : @installed_host.NativeClientSubmissionReference
  run : @installed_host.NativeLocalValuesRunDefinition
  result_policy_cid : String
  result_payload_bytes : Int64
  authoring : @publication.RunEvidenceValue
  intent : @local_publication.NativeRunPublicationIntent
  occurrence : @local_publication.NativeRunPublicationOccurrence
}

///|
fn InstalledLocalModelResumeOriginal::retain_model_publication(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  selected : @installed_host.NativeLocalCheckpointSelection,
  plan : @installed_host.NativeOriginalModelHttpRecoveryPlan,
  saved : @host.ClientModelResumePreparationOriginal,
  claimant : String,
  clock : () -> String,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  let (principal, connection) = self.policy.subjects()
  host
  .bind_original_run_publisher(
    self.operation,
    principal,
    connection,
    selected.request(),
    saved.definition,
    self.policy.run_installation_name(),
    self.store,
    sdk_policy=Some(self.policy),
  )
  .map_err(issue => Publisher(issue))
  .bind(publisher => {
    @host.prepared_client_authoring_context_evidence(
      plan.materials.prepared,
      plan.authoring,
      65536,
      8192,
      64,
    )
    .map_err(_ => PublicationUnavailable)
    .bind(authoring => {
      publisher
      .original_values_publication_intent(claimant, clock())
      .map_err(issue => Publisher(issue))
      .map(pair => {
        let (intent, occurrence) = pair
        self.submission.model.publication = Some({
          publisher,
          reference: selected.reference(),
          run: {
            compiled: plan.compiled,
            definition: saved.definition,
            retention: self.installation.retention,
          },
          result_policy_cid: @publication.captured_effect_dependency_body_cid(
            saved.result_policy,
          ),
          result_payload_bytes: self.installation.result_payload_bytes,
          authoring,
          intent,
          occurrence,
        })
      })
    })
  })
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
    submission.model.work is Some(model) &&
    submission.model.reads is Some(reads) &&
    submission.publication_store.operation is Some(operation) &&
    submission.model.publication is Some(publication) else {
    return Err(Submission(Configuration))
  }
  journal
  .with_original_read(_ => {
    journal.publish_completed_original_model(
      operation,
      publication.publisher,
      publication.reference,
      publication.run,
      work,
      model,
      reads.graphs(),
      publication.result_policy_cid,
      publication.result_payload_bytes,
      publication.authoring,
      publication.intent,
      publication.occurrence,
      stage => submission.retain_publication_stage(stage),
      issue => ModelWork(issue),
      issue => submission.publication_issue(issue),
    )
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value.map_err(issue => Submission(issue)))
  .map(_ => ())
}
