///|
/// A read of outcomes issued by the accepted model owner. This opaque
/// handle is not constructible from a slot CID or a ModelCaptureBundle. It
/// retains private execution custody, not durable Store or egress authority.
pub struct VerifiedModelCapture {
  owner : ModelExecution
  mut released : Bool
}

///|
pub fn acquire_verified_model_capture(
  execution : ModelExecution,
) -> VerifiedModelCapture? {
  let state = execution.state
  if check_model_original_resources_mutable(state) is Err(_) {
    return None
  }
  if !state.accepted ||
    state.reclaimed ||
    state.call_scope is None ||
    state.output_uses == 2147483647 ||
    state.requests.length() != @relation.prepared_infer_rows_count(state.rows) ||
    state.requests.length() != state.outcomes.length() ||
    state.captures.length() != state.invocation_evidence.length() ||
    state.captures.length() != state.responses.length() {
    return None
  }
  state.output_uses += 1
  Some({ owner: execution, released: false, })
}

///|
/// Complete call inventory from the accepted execution's canonical typed-key
/// order. This is not a caller-provided count or a successful-bundle subset.
/// Strict failed barriers have no accepted capture; their private outcome owner must
/// retain responsibility separately rather than inventing unattempted slots.
pub fn verified_model_capture_call_count(
  capture : VerifiedModelCapture,
) -> Int32? {
  let state = capture.owner.state
  if capture.released || !state.accepted || state.reclaimed {
    None
  } else {
    Some(state.requests.length())
  }
}

///|
/// Retain the exact pre-dispatch call body so the adopting capture owner can
/// bind its record without reconstructing a call from response metadata.
/// Reading one call does not hash a key or traverse an input again.
pub fn verified_model_capture_call_at(
  capture : VerifiedModelCapture,
  slot : Int32,
) -> @publication.RunEvidenceValue? {
  let state = capture.owner.state
  guard !capture.released &&
    state.accepted &&
    !state.reclaimed &&
    state.requests.get(slot) is Some(prepared) &&
    prepared.call is Some(call) &&
    prepared.request.slot == slot &&
    prepared.request.slot_cid == @publication.run_evidence_value_identity(call) &&
    model_outcome_at(state, slot) is Some(_) else {
    return None
  }
  Some(call)
}

///|
/// Bind against the actual accepted execution, not a supplied call list or
/// successful-response bundle. This does not adopt attempts or verify external
/// policy/accounting/authority references; the formal capture owner owns those.
pub fn bind_verified_model_slot_capture(
  capture : VerifiedModelCapture,
  slot : Int32,
  record : @publication.RunEvidenceValue,
) -> Result[@publication.BoundModelSlotCapture, ModelExecutionIssue] {
  guard verified_model_capture_call_at(capture, slot) is Some(call) &&
    model_outcome_at(capture.owner.state, slot) is Some(outcome) else {
    return Err(OutputIdentity)
  }
  let binding = match @publication.bind_model_slot_capture(call, record) {
    Ok(value) => value
    Err(issue) => return Err(InvocationEvidence(issue))
  }
  if capture.owner.state.restored_calls.get(slot) is Some(saved) &&
    @publication.run_evidence_value_identity(saved.record) !=
    @publication.run_evidence_value_identity(record) {
    return Err(OutputIdentity)
  }
  if capture.owner.state.dispatch_admission is Some(_) {
    let issued = match
      model_execution_issued_slot_capture(capture.owner, slot) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if @publication.run_evidence_value_identity(issued) !=
      @publication.run_evidence_value_identity(record) {
      return Err(OutputIdentity)
    }
  }
  let verified = match outcome {
    Success(index) => {
      guard capture.owner.state.invocation_evidence.get(index)
        is Some(observation) else {
        return Err(OutputIdentity)
      }
      @publication.verify_model_slot_success_observation(binding, observation)
    }
    UnresolvedUnknown => return Err(OutputIdentity)
    NoResponseFailure(_) =>
      @publication.verify_model_slot_no_response_failure(
        binding,
        adopted_model_slot_outcome(outcome),
      )
  }
  verified.map(_ => binding).map_err(issue => InvocationEvidence(issue))
}

///|
pub fn release_verified_model_capture(capture : VerifiedModelCapture) -> Bool {
  if capture.released {
    return false
  }
  if check_model_original_resources_mutable(capture.owner.state) is Err(_) {
    return false
  }
  capture.released = true
  capture.owner.state.output_uses -= 1
  true
}

///|
pub fn retain_verified_model_capture(
  capture : VerifiedModelCapture,
) -> VerifiedModelCapture? {
  if capture.released {
    None
  } else {
    acquire_verified_model_capture(capture.owner)
  }
}

///|
/// Obtain the actual adopted proof record for physical execution or verified
/// saved replay. Legacy structural reads cannot become publication evidence.
pub fn verified_model_capture_owned_slot(
  capture : VerifiedModelCapture,
  slot : Int32,
) -> Result[@publication.RunEvidenceValue, ModelExecutionIssue] {
  guard verified_model_capture_call_at(capture, slot) is Some(_) else {
    return Err(OutputIdentity)
  }
  let state = capture.owner.state
  if state.dispatch_admission is Some(_) {
    return model_execution_issued_slot_capture(capture.owner, slot)
  }
  if state.restored_calls.get(slot) is Some(saved) {
    return bind_verified_model_slot_capture(capture, slot, saved.record).map(_ => {
      saved.record
    })
  }
  Err(OutputIdentity)
}

///|
/// Zero-key publication needs the same checked source mode as nonempty input;
/// it cannot promote a legacy structural replay merely by visiting no slots.
pub fn model_execution_has_adopted_evidence(execution : ModelExecution) -> Bool {
  let state = execution.state
  if !state.accepted || state.reclaimed {
    return false
  }
  if state.dispatch_admission is Some(_) {
    return true
  }
  // Each restored slot already carries the original attempt proof.
  state.durable_calls &&
  state.prepared_call_set is Some(prepared) &&
  prepared.scope is Some(_) &&
  state.unknown_calls.is_empty() &&
  state.restored_calls.length() == state.requests.length()
}
