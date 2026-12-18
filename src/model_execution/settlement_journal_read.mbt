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
/// A bounded index tied to one original Entry, Request, and Store.
pub struct ModelCallSettlementIndexOriginal {
  slot : Int32
  scope_cid : String
  settled_at : String?
  priv entry_cid : String
  priv definition : @publication.PublicationContract
  priv evidence : @decode.Cursor
}

///|
/// Admit the complete settlement envelope, including the original time
/// observed by current writers. Previously saved Native envelopes may omit it.
fn read_model_call_settlement_wire_fields(
  cursor : @decode.Cursor,
) -> Result[(@decode.ObjectView, String?), ModelCallEntryJournalIssue] {
  guard @decode.open_object(cursor) is Ok(fields) &&
    @decode.object_length(cursor) is Some(count) &&
    [
      "attempt_cid", "entry_digest", "evidence", "request_scope_cid", "run_definition_cid",
      "scope_cid", "slot", "store_binding", "version",
    ].all(name => @decode.lookup(fields, name) is Some(_)) else {
    return Err(ForeignOriginal)
  }
  match (count, @decode.lookup(fields, "settled_at")) {
    (9, None) => Ok((fields, None))
    (10, Some(time)) if @decode.text(time) is Ok(at) &&
      @admitted.timestamp_epoch_milliseconds(at) is Some(_) =>
      Ok((fields, Some(at)))
    _ => Err(ForeignOriginal)
  }
}

///|
/// Bind the admitted index to the exact Entry, Request and Store before a
/// caller uses any of its holding locations. Each installed reader admits
/// its closed record before passing its fields here.
fn model_call_settlement_index_matches_entry(
  fields : @decode.ObjectView,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  attempt_cid : String,
  entry : Bytes,
) -> Bool {
  model_entry_field(fields, "version") ==
  Some("actql-native-model-call-settlement-original/0.1") &&
  model_entry_field(fields, "request_scope_cid") ==
  Some(@publication_host.client_request_scope_cid(request)) &&
  model_entry_field(fields, "run_definition_cid") ==
  Some(@publication.publication_contract_identity(definition)) &&
  model_entry_field(fields, "store_binding") == Some(binding) &&
  model_entry_field(fields, "attempt_cid") == Some(attempt_cid) &&
  model_entry_field(fields, "entry_digest") == Some("sha256:" + @sha.hex(entry))
}

///|
/// Select the slot and evidence only after the same stored Entry, Request,
/// and Store binding match. Both index formats use this original lookup.
pub fn read_model_call_settlement_index(
  cursor : @decode.Cursor,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  store_binding : String,
  attempt_cid : String,
  entry : Bytes,
) -> Result[ModelCallSettlementIndexOriginal, ModelCallEntryJournalIssue] {
  guard read_model_call_settlement_wire_fields(cursor)
    is Ok((fields, settled_at)) &&
    @decode.lookup(fields, "slot") is Some(ordinal) &&
    @decode.int32(ordinal) is Ok(slot) &&
    slot >= 0 &&
    model_entry_field(fields, "scope_cid") is Some(scope_cid) &&
    @publication.valid_contract_cid(scope_cid) &&
    @decode.lookup(fields, "evidence") is Some(evidence) &&
    model_call_settlement_index_matches_entry(
      fields, request, definition, store_binding, attempt_cid, entry,
    ) else {
    return Err(ForeignOriginal)
  }
  Ok({
    slot,
    scope_cid,
    settled_at,
    entry_cid: attempt_cid,
    definition,
    evidence,
  })
}

///|
pub fn ModelCallSettlementIndexOriginal::location_count(self : Self) -> Int32? {
  @decode.array_length(self.evidence)
}

///|
/// Derive one exact holding after the caller admits the original slot.
pub fn ModelCallSettlementIndexOriginal::read_location(
  self : Self,
  index : Int32,
  authority : String,
  slot_cid : String,
) -> ModelCallSettlementEvidenceLocation? {
  read_model_call_settlement_evidence_location(
    self.evidence,
    index,
    self.definition,
    authority,
    self.scope_cid,
    slot_cid,
    self.entry_cid,
  ).map(location => {
    let (role, cid, holding_cid) = location
    { role, cid, holding_cid, }
  })
}

///|
/// Derive the exact locations after the caller admits the original slot.
pub fn ModelCallSettlementIndexOriginal::read_locations(
  self : Self,
  authority : String,
  slot_cid : String,
  minimum : Int32,
  maximum : Int32,
) -> Result[
  FixedArray[ModelCallSettlementEvidenceLocation],
  ModelCallEntryJournalIssue,
] {
  guard self.location_count() is Some(count) &&
    count >= minimum &&
    count <= maximum else {
    return Err(ForeignOriginal)
  }
  let locations = Array(capacity=count)
  for index in 0..<count {
    guard self.read_location(index, authority, slot_cid) is Some(location) else {
      return Err(ForeignOriginal)
    }
    locations.push(location)
  }
  Ok(FixedArray::from_array(locations))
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
/// Read one retained evidence location under the original Store, Scope and
/// attempt. This identifies a holding; the Store still authenticates its
/// bytes before the response can be reused.
fn read_model_call_settlement_evidence_location(
  evidence : @decode.Cursor,
  index : Int32,
  definition : @publication.PublicationContract,
  store_authority : String,
  scope_cid : String,
  slot_cid : String,
  attempt_cid : String,
) -> (String, String, String)? {
  guard @decode.element_at(evidence, index) is Some(item) &&
    @decode.closed_object(item, ["cid", "holding_cid", "role"]) is Ok(location) &&
    model_entry_field(location, "role") is Some(role) &&
    model_entry_field(location, "cid") is Some(cid) &&
    @publication.valid_contract_cid(cid) &&
    @publication.model_scoped_private_holding_cid(
      definition, store_authority, scope_cid, slot_cid, attempt_cid, 1, "settled",
      role,
    )
    is Some(holding_cid) &&
    model_entry_field(location, "holding_cid") == Some(holding_cid) else {
    return None
  }
  Some((role, cid, holding_cid))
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
    read_model_call_settlement_index(
      cursor,
      request,
      definition,
      binding,
      entry.key,
      entry.body,
    )
    is Ok(original) &&
    original.settled_at is Some(settled_at) &&
    original.slot == slot &&
    original.scope_cid == scope_cid else {
    return Err(ForeignOriginal)
  }
  original
  .read_locations(authority, slot_cid, 4, 8)
  .map(locations => { settled_at, locations, })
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
