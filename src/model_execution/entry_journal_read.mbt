///|
pub struct SavedModelCallEntry {
  attempt : @publication.RunEvidenceValue
  authority : @publication.RunEvidenceValue
  identity_cid : String
}

///|
fn model_entry_field(fields : @decode.ObjectView, key : String) -> String? {
  @decode.lookup(fields, key).bind(value => @decode.text(value).to_option())
}

///|
fn quote_model_entry_leaf(wire : String) -> (Int64, Int64)? {
  @scalar.utf8_length_within(wire, 16384).bind(bytes => {
    quote_model_journal_evidence(bytes, 256, 8)
  })
}

///|
pub fn quote_model_journal_evidence(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> (Int64, Int64)? {
  @publication.run_evidence_admission_construction_inventory(
    bytes, nodes, depth,
  ).bind(quote_model_evidence_construction)
}

///|
pub fn quote_model_journal_capture_bundle(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> (Int64, Int64)? {
  @publication.model_capture_bundle_read_construction_inventory(
    bytes, nodes, depth,
  ).bind(quote_model_evidence_construction)
}

///|
fn quote_model_evidence_construction(
  quote : @publication.RunEvidenceAdmissionConstruction,
) -> (Int64, Int64)? {
  guard @relation.preparation_representation_cost({
      record_headers: quote.retained.record_headers,
      reference_slots: quote.retained.reference_slots,
      scalar_words: quote.retained.scalar_words,
      owned_utf16_units: quote.retained_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @relation.preparation_representation_cost({
      record_headers: quote.record_headers,
      reference_slots: quote.reference_slots,
      scalar_words: quote.scalar_words,
      owned_utf16_units: quote.owned_utf16_units,
      owned_wire_bytes: quote.owned_wire_bytes,
    })
    is Some(working) else {
    return None
  }
  Some((retained, working))
}

///|
/// Read only the selected Entry from its installed Journal. Reconstructing
/// these original facts provides no save acknowledgement or permission.
pub fn read_saved_model_call_entry(
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  request : @publication_host.ClientRequestIdentity,
  row : @publication_host.ClientJournalPhysicalRow,
  fund : (Int64) -> Bool,
) -> Result[SavedModelCallEntry, ModelCallEntryJournalIssue] {
  let bytes = row.body.length()
  guard row.revision == 0L &&
    bytes > 0 &&
    bytes <= MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES &&
    @publication.valid_contract_cid(row.key) else {
    return Err(ForeignOriginal)
  }
  guard @decode.preserving_json_admission_construction_inventory(bytes, 16, 2)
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
  let (_, definition_cid, _) = @publication.model_invocation_scope_run(scope)
  guard @source.parse_json_bytes_preserving(row.body, {
      max_input_bytes: bytes,
      max_nodes: 16,
      max_depth: 2,
    })
    is Ok(value) &&
    @decode.admit(value, {
      max_nodes: 16,
      max_depth: 2,
      max_string_bytes: bytes,
      max_total_string_bytes: bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "attempt", "authority", "call", "entry_identity_cid", "request_scope_cid",
      "run_definition_cid", "slot", "version",
    ])
    is Ok(fields) &&
    model_entry_field(fields, "version") ==
    Some("actql-native-model-call-original/0.1") &&
    model_entry_field(fields, "request_scope_cid") ==
    Some(@publication_host.client_request_scope_cid(request)) &&
    model_entry_field(fields, "run_definition_cid") == Some(definition_cid) &&
    @decode.lookup(fields, "slot") is Some(ordinal) &&
    @decode.int32(ordinal) is Ok(saved_slot) &&
    saved_slot == slot &&
    model_entry_field(fields, "entry_identity_cid") is Some(identity_cid) &&
    @publication.valid_contract_cid(identity_cid) &&
    model_entry_field(fields, "call") is Some(call_wire) &&
    model_entry_field(fields, "attempt") is Some(attempt_wire) &&
    model_entry_field(fields, "authority") is Some(authority_wire) else {
    return Err(ForeignOriginal)
  }
  guard quote_model_entry_leaf(attempt_wire)
    is Some((retained_attempt, parse_attempt)) &&
    quote_model_entry_leaf(authority_wire) is Some((_, parse_authority)) &&
    fund(parse_attempt.max(retained_attempt + parse_authority)) else {
    return Err(Limit)
  }
  guard @publication.admit_run_evidence_value(
      "model_call_attempt", attempt_wire, 16384, 256, 8,
    )
    is Ok(attempt) &&
    @publication.admit_run_evidence_value(
      "model_dispatch_authority", authority_wire, 16384, 256, 8,
    )
    is Ok(authority) &&
    @publication.run_evidence_value_identity(attempt) == row.key &&
    @publication.run_evidence_value_json(attempt) == attempt_wire &&
    @publication.run_evidence_value_json(authority) == authority_wire &&
    @publication.check_model_invocation_entry_original(
      scope, slot, call_wire, attempt, authority,
    )
    is Ok(_) else {
    return Err(ForeignOriginal)
  }
  Ok({ attempt, authority, identity_cid, })
}
