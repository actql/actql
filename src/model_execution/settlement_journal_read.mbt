///|
pub const MODEL_CALL_SETTLEMENT_INDEX_BYTES : Int32 = 4096

///|
pub struct ModelCallSettlementEvidenceLocation {
  role : String
  cid : String
  holding_cid : String
}

///|
pub struct ModelCallSettlementJournalOriginal {
  settled_at : String
  locations : FixedArray[ModelCallSettlementEvidenceLocation]
}

///|
/// Project the identity after the installed reader has verified the Entry and
/// authenticated the referenced evidence. The one-attempt journal never
/// authorizes a retry from this projection.
pub fn ModelCallSettlementJournalOriginal::identity_facts(
  self : Self,
  entry : SavedModelCallEntry,
  verified_outcome : ModelCallSettlementOutcome?,
) -> @publication.ModelJournalSettlementIdentityFacts? {
  let evidence : Map[String, Json] = Map([])
  for location in self.locations {
    // The verified observation is part of the capture bundle in the public
    // settlement schema. The combined journal also retains it as a leaf.
    if location.role == "model_invocation_evidence" {
      continue
    }
    guard !evidence.contains(location.role) else { return None }
    evidence[location.role] = Json::object({
      "cid": Json::string(location.cid),
      "holding_cid": Json::string(location.holding_cid),
    })
  }
  for role in ["model_slot_capture", "model_capture_bundle"] {
    if !evidence.contains(role) {
      evidence[role] = Json::null()
    }
  }
  let (state, terminal_failure) : (
    @publication.ModelJournalSettlementState,
    Json,
  ) = match verified_outcome {
    Some(Succeeded) => (SavedSuccess, Json::null())
    Some(Failed) => (SavedFailure, Json::null())
    None => (SavedFailure, Json::boolean(true))
  }
  evidence["terminal_failure"] = terminal_failure
  Some({
    entry_identity_cid: entry.identity_cid,
    state,
    retry_allowed: false,
    settled_at: self.settled_at,
    evidence: Json::object(evidence),
  })
}

///|
pub(all) enum ModelCallSettlementOutcome {
  Succeeded
  Failed
}

///|
pub struct SavedModelCallSettlement {
  outcome : ModelCallSettlementOutcome
  capture : @publication.RunEvidenceValue
  records : ModelAttemptRecords
  attachment : @publication.RunEvidenceValue?
}

///|
/// The index selects holdings bound to this Entry and its original Publisher.
/// The caller authenticates the referenced bodies before using them.
pub fn read_model_call_settlement_original(
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  entry : @publication_host.ClientJournalPhysicalRow,
  row : @publication_host.ClientJournalPhysicalRow,
  fund : (Int64) -> Bool,
) -> Result[ModelCallSettlementJournalOriginal, ModelCallEntryJournalIssue] {
  let bytes = row.body.length()
  guard row.key == entry.key &&
    row.revision == 0L &&
    bytes > 0 &&
    bytes <= MODEL_CALL_SETTLEMENT_INDEX_BYTES &&
    @publication_host.client_local_node_values_publication_binding_originals(
      publisher, definition,
    )
    is Some((authority, binding)) &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((slot_cid, _, _)) else {
    return Err(ForeignOriginal)
  }
  guard @decode.preserving_json_admission_construction_inventory(bytes, 48, 4)
    is Some(inventory) &&
    @relation.preparation_representation_cost({
      record_headers: inventory.record_headers,
      reference_slots: inventory.reference_slots,
      scalar_words: inventory.scalar_words,
      owned_utf16_units: inventory.owned_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(working) &&
    fund(working) else {
    return Err(Limit)
  }
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  guard @source.parse_json_bytes_preserving(row.body, {
      max_input_bytes: bytes,
      max_nodes: 48,
      max_depth: 4,
    })
    is Ok(value) &&
    @decode.admit(value, {
      max_nodes: 48,
      max_depth: 4,
      max_string_bytes: bytes,
      max_total_string_bytes: bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "attempt_cid", "entry_digest", "evidence", "request_scope_cid", "run_definition_cid",
      "scope_cid", "settled_at", "slot", "store_binding", "version",
    ])
    is Ok(fields) &&
    model_entry_field(fields, "settled_at") is Some(settled_at) &&
    @admitted.timestamp_epoch_milliseconds(settled_at) is Some(_) &&
    @decode.lookup(fields, "slot") is Some(ordinal) &&
    @decode.int32(ordinal) == Ok(slot) &&
    @decode.lookup(fields, "evidence") is Some(evidence) &&
    @decode.array_length(evidence) is Some(count) &&
    count >= 4 &&
    count <= 8 else {
    return Err(ForeignOriginal)
  }
  for
    (field, expected) in [
      ("version", "actql-native-model-call-settlement-original/0.1"),
      ("attempt_cid", entry.key),
      ("entry_digest", "sha256:" + @sha.hex(entry.body)),
      ("request_scope_cid", @publication_host.client_request_scope_cid(request)),
      (
        "run_definition_cid",
        @publication.publication_contract_identity(definition),
      ),
      ("scope_cid", scope_cid),
      ("store_binding", binding),
    ] {
    if model_entry_field(fields, field) != Some(expected) {
      return Err(ForeignOriginal)
    }
  }
  let locations = Array(capacity=count)
  for index in 0..<count {
    guard @decode.element_at(evidence, index) is Some(item) &&
      @decode.closed_object(item, ["cid", "holding_cid", "role"])
      is Ok(location) &&
      model_entry_field(location, "role") is Some(role) &&
      model_entry_field(location, "cid") is Some(cid) &&
      @publication.valid_contract_cid(cid) &&
      @publication.model_scoped_private_holding_cid(
        definition,
        authority,
        scope_cid,
        slot_cid,
        entry.key,
        1,
        "settled",
        role,
      )
      is Some(holding_cid) &&
      model_entry_field(location, "holding_cid") == Some(holding_cid) else {
      return Err(ForeignOriginal)
    }
    locations.push({ role, cid, holding_cid, })
  }
  Ok({ settled_at, locations: FixedArray::from_array(locations), })
}

///|
/// Check the retained response against the original attempt before offering it
/// to the bounded replay owner.
pub fn verify_saved_model_call_settlement(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  scope : @publication.BoundModelInvocationScope,
  entry : SavedModelCallEntry,
  call : @publication.RunEvidenceValue,
  leaves : Array[@publication.RunEvidenceValue],
  bundle : @publication.ModelCaptureBundleRead,
  raw : @publication.RunEvidenceValue?,
) -> Result[SavedModelCallSettlement, ModelCallEntryJournalIssue] {
  guard leaves.length() >= 5 else { return Err(ForeignOriginal) }
  let attempt = leaves[0]
  let accounting = leaves[1]
  let outcome = leaves[2]
  let authority = leaves[3]
  let capture = leaves[4]
  guard @publication.run_evidence_value_json(attempt) ==
    @publication.run_evidence_value_json(entry.attempt) &&
    @publication.run_evidence_value_json(authority) ==
    @publication.run_evidence_value_json(entry.authority) &&
    @publication.bind_model_slot_capture(call, capture) is Ok(bound_capture) &&
    @publication.bind_model_slot_attempt_evidence(
      bound_capture,
      attempt,
      accounting,
      outcome,
      authority,
      compiled.admission,
      definition,
    )
    is Ok(bound_attempt) &&
    @publication.verify_model_attempt_reported_raw(bound_attempt, scope, raw)
    is Ok(_) &&
    @publication.verify_model_slot_capture_bundle([bound_capture], bundle)
    is Ok(_) &&
    @publication.bound_model_slot_capture_outcome(bound_capture) is Some(result) else {
    return Err(ForeignOriginal)
  }
  let (classification, after_observation) : (ModelCallSettlementOutcome, Int32) = if result ==
    "ok" {
    guard leaves.length() >= 6 &&
      @publication.model_capture_bundle_record(bundle, 0) is Ok(record) &&
      @publication.run_evidence_value_identity(record.evidence) ==
      @publication.run_evidence_value_identity(leaves[5]) else {
      return Err(ForeignOriginal)
    }
    (Succeeded, 6)
  } else {
    guard @publication.verify_model_slot_no_response_failure(
        bound_capture, result,
      )
      is Ok(_) else {
      return Err(ForeignOriginal)
    }
    (Failed, 5)
  }
  let attachment = if leaves.length() == after_observation {
    None
  } else if leaves.length() == after_observation + 1 {
    Some(leaves[after_observation])
  } else {
    return Err(ForeignOriginal)
  }
  guard @publication.verify_model_slot_attachment_admission(
      capture, authority, attachment,
    )
    is Ok(_) else {
    return Err(ForeignOriginal)
  }
  Ok({
    outcome: classification,
    capture,
    records: { attempt, accounting, outcome, authority, },
    attachment,
  })
}
