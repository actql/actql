///|
#export_name("clientSubmittedIntentRequestsDebug")
pub fn client_submitted_intent_requests_debug(
  value : @publication_host.ClientSubmittedIntent,
) -> Bool {
  @publication_host.client_submitted_intent_execution_profile(value) == Debug
}

///|
#export_name("clientProgramSupportsDebugEntry")
pub fn client_program_supports_debug_entry(
  value : @publication_host.PreparedClientProgram,
) -> Bool {
  @publication_host.prepared_client_acquisition_count(value) == 0 &&
  @publication_host.prepared_client_serialization_occurrences(value).is_empty() &&
  @publication_host.prepared_client_composed_infer_occurrences(value)
  is Some(occurrences) &&
  occurrences.is_empty()
}

///|
#export_name("clientSubmittedIntentRequestsReadOnly")
pub fn client_submitted_intent_requests_read_only(
  value : @publication_host.ClientSubmittedIntent,
) -> Bool {
  @publication_host.client_submitted_intent_requests_read_only(value)
}

///|
#export_name("clientSubmittedIntentEffectCompatible")
pub fn client_submitted_intent_effect_compatible(
  intent : @publication_host.ClientSubmittedIntent,
  prepared : @publication_host.PreparedClientEffectComputation,
) -> Bool {
  @publication_host.client_submitted_intent_effect_compatible(intent, prepared)
}

///|
#export_name("clientSubmittedIntentRequestsCommitStop")
pub fn client_submitted_intent_requests_commit_stop(
  value : @publication_host.ClientSubmittedIntent,
) -> Bool {
  @publication_host.client_submitted_intent_requests_commit_stop(value)
}

///|
/// Physical authentication is performed by the installed Host. This bridge
/// transfers the checked interval and exact submission identity to its journal.
#export_name("clientSubmissionEpoch")
pub fn client_submission_epoch(
  authority_scope_cid : String,
  epoch_nonce : String,
  not_before : Double,
  expires_at : Double,
) -> @publication_host.SubmissionEpoch? {
  match
    @publication_host.prepare_submission_epoch(
      authority_scope_cid, epoch_nonce, not_before, expires_at,
    ) {
    Ok(epoch) => Some(epoch)
    Err(_) => None
  }
}

///|
#export_name("clientSubmissionEpochWire")
pub fn client_submission_epoch_wire(
  epoch : @publication_host.SubmissionEpoch,
) -> String {
  @publication_host.submission_epoch_wire(epoch)
}

///|
#export_name("clientSubmissionEpochCid")
pub fn client_submission_epoch_cid(
  epoch : @publication_host.SubmissionEpoch,
) -> String {
  @publication_host.submission_epoch_cid(epoch)
}

///|
#export_name("clientSubmissionEpochValidity")
pub fn client_submission_epoch_validity(
  epoch : @publication_host.SubmissionEpoch,
  now : Double,
) -> String? {
  match @publication_host.submission_epoch_validity(epoch, now) {
    Ok(Admissible) => Some("admissible")
    Ok(NotYetValid) => Some("not_yet_valid")
    Ok(Expired) => Some("expired")
    Err(_) => None
  }
}

///|
#export_name("clientSubmissionRequestId")
pub fn client_submission_request_id(
  epoch : @publication_host.SubmissionEpoch,
  caller_nonce : String,
) -> String? {
  match @publication_host.submission_request_id(epoch, caller_nonce) {
    Ok(identity) => Some(identity)
    Err(_) => None
  }
}

///|
#export_name("clientSubmittedIntent")
pub fn client_submitted_intent(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @publication_host.ClientSubmittedIntent? {
  match
    @publication_host.prepare_client_submitted_intent(
      wire, max_bytes, max_nodes, max_depth,
    ) {
    Ok(intent) => Some(intent)
    Err(_) => None
  }
}

///|
#export_name("clientSubmittedIntentWire")
pub fn client_submitted_intent_wire(
  value : @publication_host.ClientSubmittedIntent,
) -> String {
  @publication_host.client_submitted_intent_wire(value)
}

///|
#export_name("clientSubmittedIntentCid")
pub fn client_submitted_intent_cid(
  value : @publication_host.ClientSubmittedIntent,
) -> String {
  @publication_host.client_submitted_intent_cid(value)
}

///|
#export_name("clientSubmittedIntentTransition")
pub fn client_submitted_intent_transition(
  before : String,
  after : String,
) -> Bool {
  @publication_host.client_submitted_intent_transition(before, after)
}

///|
/// The Host supplies its already authenticated original journal observation.
/// This private action projection does not authenticate a row or grant retry.
#export_name("clientSubmittedIntentObservation")
pub fn client_submitted_intent_observation(
  expected : @publication_host.ClientSubmittedIntent,
  retained : @publication_host.ClientSubmittedIntent?,
  phase : String?,
  inserted : Bool,
) -> String? {
  let original = match (retained, phase) {
    (None, None) => None
    (Some(original), Some(phase)) => Some((original, phase))
    _ => return None
  }
  match @publication_host.observe_client_submitted_intent(expected, original) {
    Err(_) => None
    Ok(observation) =>
      Some(
        @publication_host.client_submitted_intent_observation_action(
          observation, inserted,
        ),
      )
  }
}
