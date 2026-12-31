///|
// Shared read-only carrier. No Store mutation, prepared attempt or cleanup
// authority can be recovered from an observation of a committed index.
priv struct NativeEffectfulRunStateOriginal {
  service : NativeRunPublicationService
  evidence : NativeEffectfulPublicationEvidence
  intent : NativeRunPublicationIntent
  original_request : @publication.PublicationContract
  still_current : () -> Bool
}

///|
/// SAME candidate/current/release protocol; Host terminal authorization stays separate.
pub fn NativePreparedEffectfulRunPublication::prepare_run_state_candidate(
  self : NativePreparedEffectfulRunPublication,
  observed_at : String,
  max_workspace : Int32,
  quantum : Int32,
  max_rounds : Int32,
) -> Result[NativeRunStateCandidate, NativeRunStateCandidateIssue] {
  let original : NativeEffectfulRunStateOriginal = {
    service: self.service,
    evidence: self.evidence,
    intent: self.intent,
    original_request: self.preparation.request,
    still_current: () => !self.cancelled && !self.closing,
  }
  original.prepare_run_state_candidate(
    observed_at, max_workspace, quantum, max_rounds,
  )
}

///|
/// Inspect the already committed occurrence without issuing a request,
/// attempt, Result writer or Store mutation. The Host retains independent
/// Publisher/RunRead currentness and the actual original Store selection.
pub fn prepare_recovered_effectful_run_state_candidate(
  service : NativeRunPublicationService,
  evidence : NativeEffectfulPublicationEvidence,
  intent : NativeRunPublicationIntent,
  original_request : @publication.PublicationContract,
  observed_at : String,
  max_workspace : Int32,
  quantum : Int32,
  max_rounds : Int32,
) -> Result[NativeRunStateCandidate, NativeRunStateCandidateIssue] {
  let original : NativeEffectfulRunStateOriginal = {
    service,
    evidence,
    intent,
    original_request,
    still_current: () => service.store.retained_data_current() is Ok(_),
  }
  original.prepare_run_state_candidate(
    observed_at, max_workspace, quantum, max_rounds,
  )
}

///|
fn NativeEffectfulRunStateOriginal::prepare_run_state_candidate(
  self : Self,
  observed_at : String,
  max_workspace : Int32,
  quantum : Int32,
  max_rounds : Int32,
) -> Result[NativeRunStateCandidate, NativeRunStateCandidateIssue] {
  if max_workspace < 1 || quantum < 1 || max_rounds < 1 {
    return Err(InvalidLimits)
  }
  if !(self.still_current)() {
    return Err(Unavailable)
  }
  let original = NativeRunStateCandidateOriginal::Effectful(self)
  let (stored_request, stored_attempt, index) = match
    original.run_state_observation_inputs() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let service = self.service
  let evidence = self.evidence
  let validation = match
    @publication.prepare_retained_effectful_publication_commit_check(
      evidence.final_evidence,
      evidence.bindings,
      stored_request,
      stored_attempt,
      index,
      service.max_wire_bytes,
      service.max_nodes,
      service.max_depth,
      max_workspace,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(Publication(Store(@store.EffectfulPublication(issue))))
  }

  match advance_native_state_validation(validation, quantum, max_rounds) {
    Ok(_) => ()
    Err(issue) => {
      cancel_native_state_validation(validation, None)
      return Err(issue)
    }
  }
  original.candidate_from_validated_metadata(
    validation,
    None,
    stored_request,
    stored_attempt,
    index,
    observed_at,
    quantum,
    max_rounds,
  )
}
