///|
pub(all) enum ResidentEffectProducerCaptureIssue {
  WorkLimit
  Read(@execution.CompletedExportIssue)
}

///|
/// Original producer evidence for the finite one-Source/two-task handoff.
/// Receiver admission must still check its actual Transfer and current borrow.
pub(all) struct ResidentEffectProducerCapture {
  acquired : @host.ClientEffectAcquiredEvidence
  acquired_bodies : (String, String)
  observation : @publication.RunEvidenceValue
  invocation : @publication.PublicationContract
  artifact : @host.ClientEffectLocalResultArtifact
  manifest : @host.ClientEffectLocalManifest
  token : @host.ClientEffectProducerArtifact
}

///|
/// Bound both preparation and streaming passes. This computes identities from
/// existing retained output only; it never acquires or executes a Source.
fn finish_effect_dependency_export(
  exported : @strategy.CapturedEffectLocalResultExport,
  max_steps : Int32,
) -> Result[
  @execution.CompletedRelationExportReceipt,
  ResidentEffectProducerCaptureIssue,
] {
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    exported,
  )
  let mut steps = 0
  while true {
    if steps >= max_steps {
      return Err(WorkLimit)
    }
    steps += 1
    match @execution.advance_completed_result_relation_export(preparation, 16) {
      Ok((true, _)) => break
      Ok(_) => ()
      Err(issue) => return Err(Read(issue))
    }
  }
  let stream = match
    @execution.finish_completed_result_relation_export_preparation(preparation) {
    Ok(value) => value
    Err(issue) => return Err(Read(issue))
  }
  while true {
    if steps >= max_steps {
      return Err(WorkLimit)
    }
    steps += 1
    match @execution.next_completed_output_export(stream) {
      Ok(None) => break
      Ok(Some(_)) => ()
      Err(issue) => return Err(Read(issue))
    }
  }
  @execution.finish_completed_relation_export(stream)
  .map(value => value.0)
  .map_err(issue => Read(issue))
}
