///|
fn model_call_set(
  request_wire : String,
) -> (
  @publication.BoundModelInvocationScope,
  @checkpoint.ModelCheckpointBinding,
) raise @checkpoint.ModelOriginalFailure {
  let request = @checkpoint.parse_model_original(request_wire)
  let bound = @checkpoint.read_model_scope_originals(request)
  let review = @checkpoint.admit_model_original_evidence(
    "run_review_projection",
    @checkpoint.model_original_text(request, "reviewWire"),
  )
  let checkpoint = match
    @checkpoint.admit_checkpoint_wire(
      @checkpoint.model_original_text(request, "checkpointWire"),
      limits(),
    ) {
    Ok(value) => value
    Err(issue) => raise @checkpoint.ModelOriginalFailed(@debug.to_string(issue))
  }
  let binding = match
    @checkpoint.bind_model_checkpoint(checkpoint, bound, review) {
    Ok(value) => value
    Err(issue) => raise @checkpoint.ModelOriginalFailed(@debug.to_string(issue))
  }
  (bound, binding)
}

///|
/// Pure canonical-original linkage; never a current authority or custody fact.
#export_name("modelOriginalRunAdmit")
pub fn model_original_run_admit(original_run_wire : String) -> String {
  try {
    let (admission, definition) = @checkpoint.read_model_original_run(
      original_run_wire,
    )
    let wire = @checkpoint.parse_model_original(
      @publication.publication_contract_json(definition),
    )
    ok({
      "runId": Json::string(@checkpoint.model_original_text(wire, "run_id")),
      "runDefinitionCid": Json::string(
        @publication.publication_contract_identity(definition),
      ),
      "preparedInvocationCid": Json::string(
        @publication.run_evidence_value_identity(
          @publication.run_publication_prepared(admission),
        ),
      ),
    })
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelOriginal", issue)
  }
}

///|
/// Returns bounded checked identities only. The Host must combine these with
/// the execution owner's opaque complete-input/call custody and retry facts.
#export_name("modelCallSetAdmit")
pub fn model_call_set_admit(request_wire : String) -> String {
  try {
    let (scope, _) = model_call_set(request_wire)
    let fields = @checkpoint.model_scope_fields(scope)
    let request = @checkpoint.parse_model_original(request_wire)
    let checkpoint = @checkpoint.admit_checkpoint_wire(
      @checkpoint.model_original_text(request, "checkpointWire"),
      limits(),
    ).unwrap()
    fields["checkpointCid"] = Json::string(checkpoint.checkpoint_cid)
    ok(fields)
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelCallSet", issue)
  }
}

///|
#export_name("modelCallAttemptAdmit")
pub fn model_call_attempt_admit(
  request_wire : String,
  ordinal : Int32,
  attempt_wire : String,
  authority_wire : String,
  attempt_index : Double,
) -> String {
  try {
    let (scope, _) = model_call_set(request_wire)
    guard safe_integer(attempt_index) is Some(index) else {
      raise @checkpoint.ModelOriginalFailed("InvalidModelAttemptIndex")
    }
    let attempt = @checkpoint.admit_model_original_evidence(
      "model_call_attempt", attempt_wire,
    )
    let authority = @checkpoint.admit_model_original_evidence(
      "model_dispatch_authority", authority_wire,
    )
    match
      @publication.check_model_invocation_attempt(
        scope, ordinal, attempt, authority, index,
      ) {
      Ok(_) =>
        ok({
          "attemptIndex": Json::number(index.to_double()),
          "attemptCid": Json::string(
            @publication.run_evidence_value_identity(attempt),
          ),
        })
      Err(issue) => fail_detail("InvalidModelAttempt", @debug.to_string(issue))
    }
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelAttempt", issue)
  }
}

///|
#export_name("modelResolutionAdmit")
pub fn model_resolution_admit(
  request_wire : String,
  checkpoint_wire : String,
  resolution_wire : String,
  evidence_wire : String,
  authentication_json : String,
  authorities_json : String,
  verified_at : String,
) -> String {
  try {
    let (_, binding) = model_call_set(request_wire)
    match
      admit_resolution(
        checkpoint_wire,
        resolution_wire,
        evidence_wire,
        authentication_json,
        authorities_json,
        verified_at,
        model_binding=binding,
      ) {
      Ok((_, admitted)) =>
        ok({
          "resolution_id": Json::string(admitted.resolution_id),
          "resolution_cid": Json::string(admitted.resolution_cid),
          "decision": Json::string(decision_token(admitted.decision)),
          "attestation_preimage": Json::string(admitted.attestation_preimage),
        })
      Err(issue) => fail_detail(issue.code, issue.detail)
    }
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelCallSet", issue)
  }
}

///|
#export_name("modelResolutionDecide")
pub fn model_resolution_decide(
  request_wire : String,
  checkpoint_wire : String,
  resolution_wire : String,
  evidence_wire : String,
  authentication_json : String,
  authorities_json : String,
  verified_at : String,
  host_key_id : String,
  signature : String,
  closure_state : String,
  closure_resolution_cid : String,
  unknown_effects_json : String,
) -> String {
  try {
    let (_, binding) = model_call_set(request_wire)
    let unknown = match text_list(unknown_effects_json) {
      Some(values) => values
      None => return fail("InvalidUnknownEffects")
    }
    let (checkpoint, admitted) = match
      admit_resolution(
        checkpoint_wire,
        resolution_wire,
        evidence_wire,
        authentication_json,
        authorities_json,
        verified_at,
        model_binding=binding,
      ) {
      Ok(value) => value
      Err(issue) => return fail_detail(issue.code, issue.detail)
    }
    let verified = match
      @checkpoint.seal_verified_resolution(
        admitted,
        host_key_id,
        signature,
        limits(),
      ) {
      Ok(value) => value
      Err(issue) => return fail_resolution(issue)
    }
    let current = match closure(closure_state, closure_resolution_cid) {
      Some(value) => value
      None => return fail("InvalidClosure")
    }
    let action = @checkpoint.decide_resolution_commit(
      checkpoint, current, verified,
    )
    let (effect, run_status) = match
      @checkpoint.resolution_effect(
        checkpoint,
        verified.decision,
        unknown_effects=unknown,
      ) {
      MoveRun(status) =>
        ("move_run", Json::string(@checkpoint.run_status_token(status)))
      ContinuePreparation => ("continue_preparation", Json::null())
      EndPreparation => ("end_preparation", Json::null())
    }
    ok({
      "action": Json::string(commit_action(action)),
      "decision": Json::string(decision_token(verified.decision)),
      "effect": Json::string(effect),
      "run_status": run_status,
      "resolution_id": Json::string(verified.resolution_id),
      "resolution_cid": Json::string(verified.resolution_cid),
      "verified_resolution_cid": Json::string(verified.verified_resolution_cid),
      "verified_resolution_wire": Json::string(verified.wire),
      "resume_intent_id": optional_text(verified.resume_intent_id),
    })
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelCallSet", issue)
  }
}

///|
#export_name("modelResolutionAdmitImmediate")
pub fn model_resolution_admit_immediate(
  request_wire : String,
  body_wire : String,
  resolution_wire : String,
  evidence_wire : String,
  authentication_json : String,
  authorities_json : String,
  verified_at : String,
) -> String {
  try {
    let (_, binding) = model_call_set(request_wire)
    match
      admit_immediate(
        body_wire,
        resolution_wire,
        evidence_wire,
        authentication_json,
        authorities_json,
        verified_at,
        model_binding=binding,
      ) {
      Ok(admitted) =>
        ok({
          "checkpoint_cid": Json::string(admitted.checkpoint_cid()),
          "resolution_cid": Json::string(admitted.resolution_cid()),
          "decision": Json::string(decision_token(admitted.decision())),
          "attestation_preimage": Json::string(admitted.attestation_preimage()),
        })
      Err(issue) => fail_detail(issue.code, issue.detail)
    }
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelCallSet", issue)
  }
}

///|
#export_name("modelResolutionSealImmediate")
pub fn model_resolution_seal_immediate(
  request_wire : String,
  body_wire : String,
  resolution_wire : String,
  evidence_wire : String,
  authentication_json : String,
  authorities_json : String,
  verified_at : String,
  host_key_id : String,
  signature : String,
) -> String {
  try {
    let (_, binding) = model_call_set(request_wire)
    let admitted = match
      admit_immediate(
        body_wire,
        resolution_wire,
        evidence_wire,
        authentication_json,
        authorities_json,
        verified_at,
        model_binding=binding,
      ) {
      Ok(value) => value
      Err(issue) => return fail_detail(issue.code, issue.detail)
    }
    match
      @checkpoint.seal_immediate_resolution(
        admitted,
        host_key_id,
        signature,
        limits(),
      ) {
      Ok(immediate) =>
        ok({
          "checkpoint_cid": Json::string(immediate.checkpoint_cid),
          "decision": Json::string(decision_token(immediate.decision)),
          "resolution_cid": Json::string(immediate.resolution_cid),
          "verified_resolution_cid": Json::string(
            immediate.verified_resolution_cid,
          ),
          "verified_resolution_wire": Json::string(immediate.wire),
        })
      Err(issue) => fail_resolution(issue)
    }
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelCallSet", issue)
  }
}

///|
fn model_invocation_grant_at_impl(
  request_wire : String,
  checkpoint_wire : String,
  verified_wire : String,
  at : String,
  immediate : Bool,
) -> String {
  try {
    let (_, binding) = model_call_set(request_wire)
    let request = @checkpoint.parse_model_original(request_wire)
    if @checkpoint.model_original_text(request, "checkpointWire") !=
      checkpoint_wire {
      raise @checkpoint.ModelOriginalFailed("ModelCheckpointReadbackMismatch")
    }
    let grant = if immediate {
      @checkpoint.confirm_immediate_model_invocation_grant_wire(
        binding,
        verified_wire,
        at,
        limits(),
      )
    } else {
      let checkpoint = match
        @checkpoint.admit_checkpoint_wire(checkpoint_wire, limits()) {
        Ok(value) => value
        Err(issue) => return fail_checkpoint(issue)
      }
      let persisted = match
        @checkpoint.confirm_checkpoint_persisted(checkpoint, checkpoint_wire) {
        Ok(value) => value
        Err(issue) => return fail_checkpoint(issue)
      }
      @checkpoint.confirm_model_invocation_grant_wire(
        binding,
        persisted,
        verified_wire,
        at,
        limits(),
      )
    }
    match grant {
      Ok(grant) => {
        let fields = @checkpoint.model_scope_fields(
          @checkpoint.model_invocation_grant_scope(grant),
        )
        fields["checkpointCid"] = Json::string(
          @checkpoint.model_invocation_grant_checkpoint_cid(grant),
        )
        fields["resolutionCid"] = Json::string(
          @checkpoint.model_invocation_grant_resolution_cid(grant),
        )
        fields["verifiedResolutionCid"] = Json::string(
          @checkpoint.model_invocation_grant_verified_resolution_cid(grant),
        )
        fields["expiresAt"] = Json::string(
          @checkpoint.model_invocation_grant_expires_at(grant),
        )
        fields["current"] = Json::boolean(
          @checkpoint.model_invocation_grant_current(grant, at),
        )
        ok(fields)
      }
      Err(issue) => fail_resolution(issue)
    }
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelGrant", issue)
  }
}

///|
/// Live approval-scope check at Host-trusted time. Inputs must be the journal's
/// exact originals and wrapper from its trusted authenticated atomic commit.
/// Canonical reconstruction is linkage validation, not signature verification.
/// Arbitrary imported or rewritten database bytes are outside that trust. Current
/// per-send authority, owner custody, retry policy and journal entry remain
/// separate requirements; this result is not a physical dispatch permit.
#export_name("modelInvocationGrantAt")
pub fn model_invocation_grant_at(
  request_wire : String,
  checkpoint_wire : String,
  committed_verified_wire : String,
  at : String,
) -> String {
  model_invocation_grant_at_impl(
    request_wire, checkpoint_wire, committed_verified_wire, at, false,
  )
}

///|
/// Same live binding for an authenticated immediate answer; creates no waiting
/// Checkpoint, committed Resolution or resume intent.
#export_name("modelImmediateInvocationGrantAt")
pub fn model_immediate_invocation_grant_at(
  request_wire : String,
  checkpoint_wire : String,
  sealed_verified_wire : String,
  at : String,
) -> String {
  model_invocation_grant_at_impl(
    request_wire, checkpoint_wire, sealed_verified_wire, at, true,
  )
}

///|
#export_name("modelImmediateCallSetAdmit")
pub fn model_immediate_call_set_admit(request_wire : String) -> String {
  try {
    let scope = @checkpoint.read_model_scope_originals(
      @checkpoint.parse_model_original(request_wire),
    )
    let fields = @checkpoint.model_scope_fields(scope)
    fields["runValidUntil"] = Json::string(
      @publication.model_invocation_scope_valid_until(scope),
    )
    ok(fields)
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelCallSet", issue)
  }
}

///|
#export_name("modelImmediateCallAttemptAdmit")
pub fn model_immediate_call_attempt_admit(
  request_wire : String,
  ordinal : Int32,
  attempt_wire : String,
  authority_wire : String,
  attempt_index : Double,
) -> String {
  try {
    let scope = @checkpoint.read_model_scope_originals(
      @checkpoint.parse_model_original(request_wire),
    )
    guard safe_integer(attempt_index) is Some(index) else {
      raise @checkpoint.ModelOriginalFailed("InvalidModelAttemptIndex")
    }
    let attempt = @checkpoint.admit_model_original_evidence(
      "model_call_attempt", attempt_wire,
    )
    let authority = @checkpoint.admit_model_original_evidence(
      "model_dispatch_authority", authority_wire,
    )
    match
      @publication.check_model_invocation_attempt(
        scope, ordinal, attempt, authority, index,
      ) {
      Ok(_) =>
        ok({
          "attemptIndex": Json::number(index.to_double()),
          "attemptCid": Json::string(
            @publication.run_evidence_value_identity(attempt),
          ),
        })
      Err(issue) => fail_detail("InvalidModelAttempt", @debug.to_string(issue))
    }
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelAttempt", issue)
  }
}

///|
/// Historical exact proof linkage only. Store custody and full response bytes
/// must be verified by the installed reader before it calls this boundary.
#export_name("modelSavedCallAdmit")
pub fn model_saved_call_admit(
  request_wire : String,
  ordinal : Int32,
  attempt_wire : String,
  authority_wire : String,
  accounting_wire : String,
  outcome_wire : String,
  capture_wire : String,
  observation_wire : String?,
  raw_descriptor_wire : String?,
) -> String {
  try {
    let scope = @checkpoint.read_model_scope_originals(
      @checkpoint.parse_model_original(request_wire),
    )
    let request = @checkpoint.parse_model_original(request_wire)
    let (admission, definition) = @checkpoint.read_model_original_run(
      @checkpoint.model_original_text(request, "originalRunWire"),
    )
    guard @checkpoint.model_original_field(request, "slotWires") is Array(wires) &&
      wires.get(ordinal) is Some(String(call_wire)) else {
      raise @checkpoint.ModelOriginalFailed("InvalidModelSlot")
    }
    let call = @checkpoint.admit_model_original_evidence(
      "model_call_slot", call_wire,
    )
    let capture = @checkpoint.admit_model_original_evidence(
      "model_slot_capture", capture_wire,
    )
    let attempt = @checkpoint.admit_model_original_evidence(
      "model_call_attempt", attempt_wire,
    )
    let authority = @checkpoint.admit_model_original_evidence(
      "model_dispatch_authority", authority_wire,
    )
    let accounting = @checkpoint.admit_model_original_evidence(
      "model_attempt_accounting", accounting_wire,
    )
    let outcome = @checkpoint.admit_model_original_evidence(
      "model_attempt_outcome", outcome_wire,
    )
    if @publication.check_model_invocation_attempt(
        scope, ordinal, attempt, authority, 1L,
      )
      is Err(_) {
      raise @checkpoint.ModelOriginalFailed("InvalidModelAttempt")
    }
    let binding = match @publication.bind_model_slot_capture(call, capture) {
      Ok(value) => value
      Err(issue) =>
        raise @checkpoint.ModelOriginalFailed(@debug.to_string(issue))
    }
    let proof = match
      @publication.bind_model_slot_attempt_evidence(
        binding, attempt, accounting, outcome, authority, admission, definition,
      ) {
      Ok(value) => value
      Err(_) => raise @checkpoint.ModelOriginalFailed("InvalidModelSavedProof")
    }
    let raw = match raw_descriptor_wire {
      Some(wire) =>
        Some(
          @checkpoint.admit_model_original_evidence("model_raw_response", wire),
        )
      None => None
    }
    if @publication.verify_model_attempt_reported_raw(proof, scope, raw)
      is Err(_) {
      raise @checkpoint.ModelOriginalFailed("InvalidModelSavedRawObservation")
    }
    guard @publication.bound_model_slot_capture_outcome(binding) is Some(result) else {
      raise @checkpoint.ModelOriginalFailed("InvalidModelSavedOutcome")
    }
    if result == "ok" {
      guard observation_wire is Some(wire) else {
        raise @checkpoint.ModelOriginalFailed("MissingModelResponse")
      }
      if @publication.verify_model_slot_success_observation(
          binding,
          @checkpoint.admit_model_original_evidence(
            "model_invocation_evidence", wire,
          ),
        )
        is Err(_) {
        raise @checkpoint.ModelOriginalFailed("InvalidModelResponse")
      }
    } else if @publication.verify_model_slot_no_response_failure(
        binding, result,
      )
      is Err(_) {
      raise @checkpoint.ModelOriginalFailed("InvalidModelFailure")
    }
    ok({
      "state": Json::string(
        if result == "ok" {
          "SavedSuccess"
        } else {
          "SavedFailure"
        },
      ),
      "slotCid": Json::string(@publication.run_evidence_value_identity(call)),
      "captureCid": Json::string(
        @publication.run_evidence_value_identity(capture),
      ),
      "attemptCid": Json::string(
        @publication.run_evidence_value_identity(attempt),
      ),
    })
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelSavedCall", issue)
  }
}

///|
/// An authenticated terminal contract violation is not a fabricated provider
/// failure or a completed slot. It only proves that this Run cannot continue.
#export_name("modelStoppedCallAdmit")
pub fn model_stopped_call_admit(
  request_wire : String,
  ordinal : Int32,
  attempt_wire : String,
  authority_wire : String,
  accounting_wire : String,
  outcome_wire : String,
) -> String {
  try {
    let scope = @checkpoint.read_model_scope_originals(
      @checkpoint.parse_model_original(request_wire),
    )
    let attempt = @checkpoint.admit_model_original_evidence(
      "model_call_attempt", attempt_wire,
    )
    let authority = @checkpoint.admit_model_original_evidence(
      "model_dispatch_authority", authority_wire,
    )
    let accounting = @checkpoint.admit_model_original_evidence(
      "model_attempt_accounting", accounting_wire,
    )
    let outcome = @checkpoint.admit_model_original_evidence(
      "model_attempt_outcome", outcome_wire,
    )
    if @publication.check_model_invocation_attempt(
        scope, ordinal, attempt, authority, 1L,
      )
      is Err(_) {
      raise @checkpoint.ModelOriginalFailed("InvalidModelAttempt")
    }
    let attempt_cid = @publication.run_evidence_value_identity(attempt)
    let call = @checkpoint.parse_model_original(attempt_wire)
    let slot_cid = @checkpoint.model_original_text(call, "slot_cid")
    for wire in [accounting_wire, outcome_wire] {
      let body = @checkpoint.parse_model_original(wire)
      if @checkpoint.model_original_text(body, "attempt_cid") != attempt_cid ||
        @checkpoint.model_original_text(body, "slot_cid") != slot_cid {
        raise @checkpoint.ModelOriginalFailed("InvalidModelStoppedProof")
      }
    }
    let body = @checkpoint.parse_model_original(outcome_wire)
    if @checkpoint.model_original_text(body, "category") != "contract_violation" ||
      !["budget_exceeded", "output_identity", "output_value"].contains(
        @checkpoint.model_original_text(body, "failure"),
      ) {
      raise @checkpoint.ModelOriginalFailed("ModelAttemptStillUnknown")
    }
    ok({
      "state": Json::string("SavedFailure"),
      "attemptCid": Json::string(attempt_cid),
      "slotCid": Json::string(slot_cid),
      "accountingCid": Json::string(
        @publication.run_evidence_value_identity(accounting),
      ),
      "outcomeCid": Json::string(
        @publication.run_evidence_value_identity(outcome),
      ),
    })
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelStoppedProof", issue)
  }
}
