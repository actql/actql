///|
/// The canonical admission fields are data copied from an already checked
/// Entry. They do not carry the live admission or confer permission to send.
pub(all) enum ModelJournalEntryAdmissionIdentity {
  Immediate(Json)
  Deferred(Json)
}

///|
pub(all) struct ModelJournalEntryIdentityFacts {
  ordinal : Int32
  attempt_index : Int64
  attempt_cid : String
  dispatch_authority_cid : String
  admitted_at : String
  model_grant_expires_at : String
  admission : ModelJournalEntryAdmissionIdentity
}

///|
/// Seal the published Entry identity from the installed scope and admitted
/// original facts. Physical journals are responsible for their exact guards.
pub fn seal_model_journal_entry_identity(
  scope : BoundModelInvocationScope,
  facts : ModelJournalEntryIdentityFacts,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  guard model_invocation_scope_slot(scope, facts.ordinal)
    is Some((slot_cid, _, _)) else {
    return Err(RunEvidenceReferenceMismatch("model_journal_entry.slot_cid"))
  }
  let (run_id, definition_cid, _) = model_invocation_scope_run(scope)
  let boundary = model_invocation_scope_boundary(scope)
  let (provenance, immediate, deferred) = match facts.admission {
    Immediate(value) => ("immediate", value, Json::null())
    Deferred(value) => ("deferred", Json::null(), value)
  }
  seal_run_evidence_value(
    "model_journal_entry",
    Json::object({
      "version": Json::string("actql-model-journal-entry/0.1"),
      "run_id": Json::string(run_id),
      "run_definition_cid": Json::string(definition_cid),
      "prepared_invocation_cid": Json::string(
        model_invocation_scope_prepared_cid(scope),
      ),
      "scope_cid": Json::string(model_invocation_scope_cid(scope)),
      "provider_binding_cid": Json::string(
        model_invocation_scope_provider_cid(scope),
      ),
      "input_artifact_cid": Json::string(
        model_invocation_scope_input_cid(scope),
      ),
      "task_index": Json::number(boundary.task_index.to_double()),
      "strategy_revision": Json::number(boundary.strategy_revision.to_double()),
      "ordinal": Json::number(facts.ordinal.to_double()),
      "slot_cid": Json::string(slot_cid),
      "attempt_index": Json::number(facts.attempt_index.to_double()),
      "attempt_cid": Json::string(facts.attempt_cid),
      "dispatch_authority_cid": Json::string(facts.dispatch_authority_cid),
      "admitted_at": Json::string(facts.admitted_at),
      "model_grant_expires_at": Json::string(facts.model_grant_expires_at),
      "provenance": Json::string(provenance),
      "immediate": immediate,
      "deferred": deferred,
    }).stringify(),
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub(all) enum ModelJournalSettlementState {
  SavedSuccess
  SavedFailure
}

///|
pub(all) struct ModelJournalSettlementIdentityFacts {
  entry_identity_cid : String
  state : ModelJournalSettlementState
  retry_allowed : Bool
  settled_at : String
  evidence : Json
}

///|
/// Seal the published data identity of an already durable settlement.
pub fn seal_model_journal_settlement_identity(
  facts : ModelJournalSettlementIdentityFacts,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  let state = match facts.state {
    SavedSuccess => "SavedSuccess"
    SavedFailure => "SavedFailure"
  }
  seal_run_evidence_value(
    "model_journal_settlement",
    Json::object({
      "version": Json::string("actql-model-journal-settlement/0.1"),
      "entry_identity_cid": Json::string(facts.entry_identity_cid),
      "state": Json::string(state),
      "durable": Json::boolean(true),
      "retry_allowed": Json::boolean(facts.retry_allowed),
      "settled_at": Json::string(facts.settled_at),
      "evidence": facts.evidence,
    }).stringify(),
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub(all) enum ModelJournalCutSlot {
  CutUnsent
  CutEntered(Int64, String)
  CutSettled(Int64, String, ModelJournalSettlementState, String)
}

///|
/// Data projected from the checked continuation in the same Run as the cut.
/// This value does not represent a claim or extend its lifetime.
pub(all) struct ModelJournalCutContinuation {
  checkpoint_cid : String
  intent_id : String
  claimant : String
  generation : Int64
  resolution_cid : String
}

///|
fn ModelJournalCutContinuation::to_json(self : Self) -> Json {
  Json::object({
    "checkpoint_cid": Json::string(self.checkpoint_cid),
    "intent_id": Json::string(self.intent_id),
    "claimant": Json::string(self.claimant),
    "generation": Json::number(self.generation.to_double()),
    "resolution_cid": Json::string(self.resolution_cid),
  })
}

///|
/// Project just the slot in the registered cut. The complete cut still
/// requires an original scope, continuation and Run version.
fn model_journal_cut_slot_json(
  scope : BoundModelInvocationScope,
  ordinal : Int32,
  state : ModelJournalCutSlot,
) -> Json? {
  guard model_invocation_scope_slot(scope, ordinal) is Some((slot_cid, _, _)) else {
    return None
  }
  let (attempt, label, entry, settlement) = match state {
    CutUnsent => (0L, "Unsent", Json::null(), Json::null())
    CutEntered(attempt, entry) => {
      guard attempt > 0L && valid_contract_cid(entry) else { return None }
      (attempt, "EnteredUnknown", Json::string(entry), Json::null())
    }
    CutSettled(attempt, entry, state, settlement) => {
      guard attempt > 0L &&
        valid_contract_cid(entry) &&
        valid_contract_cid(settlement) else {
        return None
      }
      let label = match state {
        SavedSuccess => "SavedSuccess"
        SavedFailure => "SavedFailure"
      }
      (attempt, label, Json::string(entry), Json::string(settlement))
    }
  }
  Some(
    Json::object({
      "ordinal": Json::number(ordinal.to_double()),
      "slot_cid": Json::string(slot_cid),
      "attempt_index": Json::number(attempt.to_double()),
      "state": Json::string(label),
      "entry_identity_cid": entry,
      "settlement_identity_cid": settlement,
    }),
  )
}

///|
/// Encode only the registered data projection. The physical owner supplies
/// the version of the already observed Run and validates it on the Write.
/// In the combined Journal, run_version is the observed Run row revision + 1.
pub fn model_journal_cut_json(
  scope : BoundModelInvocationScope,
  fixed_input_receipt_cid : String,
  run_version : Int64,
  continuation : ModelJournalCutContinuation?,
  originals : FixedArray[ModelJournalCutSlot],
) -> Json? {
  guard valid_contract_cid(fixed_input_receipt_cid) &&
    run_version > 0L &&
    originals.length() == model_invocation_scope_slots(scope).length() else {
    return None
  }
  let slots = Array(capacity=originals.length())
  for ordinal, original in originals {
    guard model_journal_cut_slot_json(scope, ordinal, original) is Some(slot) else {
      return None
    }
    slots.push(slot)
  }
  Some(
    Json::object({
      "scope_cid": Json::string(model_invocation_scope_cid(scope)),
      "input_artifact_cid": Json::string(
        model_invocation_scope_input_cid(scope),
      ),
      "fixed_input_receipt_cid": Json::string(fixed_input_receipt_cid),
      "run_version": Json::number(run_version.to_double()),
      "continuation": continuation
      .map(value => value.to_json())
      .unwrap_or(Json::null()),
      "slots": Json::array(slots),
    }),
  )
}
