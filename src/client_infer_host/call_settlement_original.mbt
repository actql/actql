///|
/// The original settled slot and its closed evidence inventory. The caller
/// borrows these originals for persistence; this record does not acknowledge it.
pub struct ModelCallSettlementOriginal {
  settlement : @model.ModelCallSettlement?
  prepared : @model.ModelPreparedCallSet
  slot : Int32
  count : Int32
  scope_cid : String
  slot_cid : String
  attempt_cid : String
  outcome : @model.ModelCallSettlementOutcome
  call : @publication.RunEvidenceValue
  leaves : Array[@publication.RunEvidenceValue]
}

///|
pub(all) enum ModelCallSettlementOriginalIssue {
  ForeignOriginal
  Capture(@model.ModelExecutionIssue)
  Evidence(@publication.RunEvidenceValueIssue)
}

///|
/// Derive the slot, attempt and evidence from the same retained INFER.
/// Caller-side storage capacity must already cover the evidence writers.
/// The capture bundle is exported separately by the existing bounded cursor.
pub fn prepare_call_settlement_original(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  scope : @publication.BoundModelInvocationScope,
) -> Result[ModelCallSettlementOriginal, ModelCallSettlementOriginalIssue] {
  guard active.run_binding is Some(run) &&
    active.model is Some(model) &&
    @model.prepared_model_matches(prepared, model) &&
    @model.prepared_model_scope(prepared) is Some(bound) &&
    physical_equal(bound, scope) &&
    call_settlement(active) is Some(settlement) &&
    @model.model_call_settlement_slot(settlement) is Some(slot) &&
    @model.prepared_model_call_count(prepared) is Some(count) &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((slot_cid, _, _)) &&
    @model.prepared_model_call_at(prepared, slot) is Some(call) &&
    @publication.run_evidence_value_identity(call) == slot_cid else {
    return Err(ForeignOriginal)
  }
  let proof = match attempt_evidence(active, slot) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  let attempt = @model.model_attempt_identity(proof)
  let accounting = @model.model_attempt_accounting(proof)
  let outcome = @model.model_attempt_outcome(proof)
  let authority = @model.model_attempt_authority(proof)
  match
    @publication.check_model_invocation_attempt(
      scope, slot, attempt, authority, 1L,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Evidence(issue))
  }
  let capture = match issued_slot_capture(active, slot) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  let binding = match @publication.bind_model_slot_capture(call, capture) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  match
    @publication.bind_model_slot_attempt_evidence(
      binding,
      attempt,
      accounting,
      outcome,
      authority,
      run.compiled.admission,
      run.definition,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Evidence(issue))
  }
  let leaves = [attempt, accounting, outcome, authority, capture]
  guard @publication.bound_model_slot_capture_outcome(binding) is Some(result) else {
    return Err(ForeignOriginal)
  }
  let outcome : @model.ModelCallSettlementOutcome = if result == "ok" {
    guard invocation_evidence(active, slot) is Some(observation) else {
      return Err(ForeignOriginal)
    }
    match
      @publication.verify_model_slot_success_observation(binding, observation) {
      Ok(_) => leaves.push(observation)
      Err(issue) => return Err(Evidence(issue))
    }
    Succeeded
  } else {
    match @publication.verify_model_slot_no_response_failure(binding, result) {
      Ok(_) => ()
      Err(issue) => return Err(Evidence(issue))
    }
    Failed
  }
  match issued_attachment_admission(active, slot) {
    Ok(Some(value)) => leaves.push(value)
    Ok(None) => ()
    Err(issue) => return Err(Capture(issue))
  }
  Ok({
    settlement: Some(settlement),
    prepared,
    slot,
    count,
    scope_cid: @publication.model_invocation_scope_cid(scope),
    slot_cid,
    attempt_cid: @publication.run_evidence_value_identity(attempt),
    outcome,
    call,
    leaves,
  })
}

///|
pub fn prepare_stopped_call_settlement_original(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
) -> Result[ModelCallSettlementOriginal, ModelCallSettlementOriginalIssue] {
  guard active.model is Some(model) &&
    @model.prepared_model_matches(prepared, model) &&
    @model.prepared_model_scope(prepared) is Some(bound) &&
    physical_equal(bound, scope) &&
    stopped_attempt_count(active) is Some(_) &&
    @model.prepared_model_call_count(prepared) is Some(count) &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((slot_cid, _, _)) &&
    @model.prepared_model_call_at(prepared, slot) is Some(call) &&
    @publication.run_evidence_value_identity(call) == slot_cid else {
    return Err(ForeignOriginal)
  }
  let proof = match attempt_evidence(active, slot) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  let attempt = @model.model_attempt_identity(proof)
  let accounting = @model.model_attempt_accounting(proof)
  let outcome = @model.model_attempt_outcome(proof)
  let authority = @model.model_attempt_authority(proof)
  let attachment = match issued_attachment_admission(active, slot) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  guard @publication.check_stopped_model_attempt(
      scope,
      slot,
      attempt,
      accounting,
      outcome,
      authority,
      attachment~,
    )
    is Ok(_) else {
    return Err(ForeignOriginal)
  }
  let leaves = [attempt, accounting, outcome, authority]
  if attachment is Some(leaf) {
    leaves.push(leaf)
  }
  Ok({
    settlement: None,
    prepared,
    slot,
    count,
    scope_cid: @publication.model_invocation_scope_cid(scope),
    slot_cid,
    attempt_cid: @publication.run_evidence_value_identity(attempt),
    outcome: Failed,
    call,
    leaves,
  })
}

///|
struct StoppedUnknownModelOriginal {
  entry : @model.ModelCallEntryJournalWrite
  scope_cid : String
  slot_cid : String
  attempt_cid : String
  leaves : Array[@publication.RunEvidenceValue]
}

///|
/// A stopped original can retain its evidence even after cancellation made
/// the prepared inventory unavailable for dispatch.
pub fn prepare_stopped_unknown_model_original(
  active : Execution,
  entry : @model.ModelCallEntryJournalWrite,
) -> Result[StoppedUnknownModelOriginal, ModelCallSettlementOriginalIssue] {
  let slot = entry.ordinal()
  guard active.model is Some(model) &&
    stopped_attempt_count(active) is Some(_) &&
    @model.stopped_model_call_entry_scope(model, entry) is Some(scope) &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((slot_cid, _, _)) else {
    return Err(ForeignOriginal)
  }
  let proof = match attempt_evidence(active, slot) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  let attempt = @model.model_attempt_identity(proof)
  let accounting = @model.model_attempt_accounting(proof)
  let outcome = @model.model_attempt_outcome(proof)
  let authority = @model.model_attempt_authority(proof)
  let attachment = match issued_attachment_admission(active, slot) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  guard @publication.check_stopped_unknown_model_attempt(
      scope, slot, attempt, accounting, outcome, authority, attachment,
    )
    is Ok(_) else {
    return Err(ForeignOriginal)
  }
  let leaves = [attempt, accounting, outcome, authority]
  if attachment is Some(leaf) {
    leaves.push(leaf)
  }
  Ok({
    entry,
    scope_cid: @publication.model_invocation_scope_cid(scope),
    slot_cid,
    attempt_cid: @publication.run_evidence_value_identity(attempt),
    leaves,
  })
}
