///|
pub struct SavedModelCallEntry {
  attempt : @publication.RunEvidenceValue
  authority : @publication.RunEvidenceValue
  identity_cid : String
  priv identity_wire : String
}

///|
fn model_entry_field(fields : @decode.ObjectView, key : String) -> String? {
  @decode.lookup(fields, key).bind(value => @decode.text(value).to_option())
}

///|
/// The retained Entry formats share a version string. The complete set of
/// fields selects the reader, before any caller can recover a response.
#derive(Eq, Debug)
pub(all) enum ModelCallEntryWireShape {
  OriginalModelCallEntry
  DependentModelCallEntry
  IdentityModelCallEntry
}

///|
pub struct ModelCallEntryWireOriginal {
  fields : @decode.ObjectView
  shape : ModelCallEntryWireShape
}

///|
pub fn read_model_call_entry_wire_fields(
  cursor : @decode.Cursor,
) -> Result[ModelCallEntryWireOriginal, ModelCallEntryJournalIssue] {
  guard @decode.open_object(cursor) is Ok(fields) &&
    @decode.object_length(cursor) is Some(count) &&
    [
      "attempt", "authority", "call", "request_scope_cid", "run_definition_cid",
      "slot", "version",
    ].all(name => @decode.lookup(fields, name) is Some(_)) else {
    return Err(ForeignOriginal)
  }
  let id = @decode.lookup(fields, "entry_identity_cid")
  let wire = @decode.lookup(fields, "entry_identity_wire")
  let dependency = @decode.lookup(fields, "dependency")
  let version = model_entry_field(fields, "version")
  // Native producers may retain their selected private policy in the same
  // immutable Entry. The signed leaves and the identity format are unchanged.
  let count = match @decode.lookup(fields, "raw_capture_policy") {
    None => count
    Some(policy) => {
      guard id is None && wire is None && @decode.text(policy) is Ok(_) else {
        return Err(ForeignOriginal)
      }
      count - 1
    }
  }
  match (id, wire, dependency, count) {
    (None, None, None, 7) if version ==
      Some("actql-native-model-call-original/0.1") =>
      Ok({ fields, shape: OriginalModelCallEntry, })
    (None, None, Some(_), 8) if version ==
      Some("actql-native-dependent-model-call-original/0.1") =>
      Ok({ fields, shape: DependentModelCallEntry, })
    (Some(_), Some(_), None, 9) if version ==
      Some("actql-native-model-call-original/0.1") =>
      Ok({ fields, shape: IdentityModelCallEntry, })
    _ => Err(ForeignOriginal)
  }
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
    read_model_call_entry_wire_fields(cursor) is Ok(original) else {
    return Err(ForeignOriginal)
  }
  read_saved_model_call_entry_fields(
    scope,
    slot,
    request,
    row.key,
    original,
    fund,
  )
}

///|
/// Bind the identity-bearing Entry already selected by the shared closed
/// reader. The caller provides the expected ordinal and its original scope.
pub fn read_saved_model_call_entry_fields(
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  request : @publication_host.ClientRequestIdentity,
  attempt_cid : String,
  original : ModelCallEntryWireOriginal,
  fund : (Int64) -> Bool,
) -> Result[SavedModelCallEntry, ModelCallEntryJournalIssue] {
  guard original.shape == IdentityModelCallEntry else {
    return Err(ForeignOriginal)
  }
  let fields = original.fields
  let (_, definition_cid, _) = @publication.model_invocation_scope_run(scope)
  guard model_entry_field(fields, "request_scope_cid") ==
    Some(@publication_host.client_request_scope_cid(request)) &&
    model_entry_field(fields, "run_definition_cid") == Some(definition_cid) &&
    @decode.lookup(fields, "slot") is Some(ordinal) &&
    @decode.int32(ordinal) is Ok(saved_slot) &&
    saved_slot == slot &&
    model_entry_field(fields, "entry_identity_cid") is Some(identity_cid) &&
    @publication.valid_contract_cid(identity_cid) &&
    model_entry_field(fields, "entry_identity_wire") is Some(identity_wire) &&
    !identity_wire.is_empty() &&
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
    @publication.run_evidence_value_identity(attempt) == attempt_cid &&
    @publication.run_evidence_value_json(attempt) == attempt_wire &&
    @publication.run_evidence_value_json(authority) == authority_wire &&
    @publication.check_model_invocation_entry_original(
      scope, slot, call_wire, attempt, authority,
    )
    is Ok(_) else {
    return Err(ForeignOriginal)
  }
  Ok({ attempt, authority, identity_cid, identity_wire, })
}

///|
/// The original provider lookup identifies a deferred call by its historical
/// claim fields. These data never renew a claim or authorize transport.
pub(all) struct SavedModelResponseClaim {
  checkpoint_cid : String
  intent_id : String
  claimant : String
  generation : Double
  resolution_cid : String
}

///|
pub(all) enum SavedModelResponseAdmission {
  NoResponseLookup
  ImmediateResponseLookup
  DeferredResponseLookup(SavedModelResponseClaim)
}

///|
fn model_entry_identity_text(
  value : @canonical.CanonicalValue,
  field : String,
) -> String? {
  match @canonical.object_field(value, field) {
    Some(@canonical.String(text)) => Some(text)
    _ => None
  }
}

///|
/// Authenticate the stored Entry wire only when an unsettled response could
/// be recovered. Current dispatch and lease decisions stay with the Run owner.
pub fn read_saved_model_response_admission(
  entry : SavedModelCallEntry,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  fund : (Int64) -> Bool,
) -> Result[SavedModelResponseAdmission, ModelCallEntryJournalIssue] {
  let wire = entry.identity_wire
  guard quote_model_entry_leaf(
      @publication.run_evidence_value_json(entry.attempt),
    )
    is Some((attempt_retained, _)) &&
    quote_model_entry_leaf(
      @publication.run_evidence_value_json(entry.authority),
    )
    is Some((authority_retained, _)) &&
    @relation.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 1L,
      scalar_words: 1L,
      owned_utf16_units: wire.length().to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(wire_retained) else {
    return Err(Limit)
  }
  let retained = attempt_retained + authority_retained + wire_retained
  let controls = @source.json_source_preflight_control_extent()
  guard @relation.preparation_representation_cost({
      record_headers: controls.record_headers,
      reference_slots: controls.reference_slots,
      scalar_words: controls.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(preflight) &&
    fund(retained + preflight) else {
    return Err(Limit)
  }
  // The enclosing row is already bounded. Measure the actual sealed value
  // before funding its construction, including variable approval claims.
  guard @source.start_json_source_preflight(
      wire,
      {
        max_input_bytes: MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES,
        max_nodes: MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES,
        max_depth: 64,
      },
      data_keys=true,
    )
    is Ok(cursor) else {
    return Err(ForeignOriginal)
  }
  defer @source.cancel_json_source_preflight(cursor)
  guard @source.advance_json_source_preflight(cursor, wire.length() + 1)
    is Ok(@source.JsonSourceReady(geometry, ..)) else {
    return Err(ForeignOriginal)
  }
  let bytes = geometry.input_bytes
  let nodes = geometry.node_upper
  let depth = geometry.depth_upper
  guard @publication.model_capture_bundle_read_construction_inventory(
      bytes, nodes, depth,
    ).bind(quote_model_evidence_construction)
    is Some((_, working)) &&
    fund(retained + preflight + working) else {
    return Err(Limit)
  }
  guard @publication.admit_run_evidence_value(
      "model_journal_entry", wire, bytes, nodes, depth,
    )
    is Ok(identity) &&
    @publication.run_evidence_value_identity(identity) == entry.identity_cid &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((slot_cid, _, _)) else {
    return Err(ForeignOriginal)
  }
  let value = @publication.run_evidence_value_data(identity)
  let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
    scope,
  )
  for
    (field, expected) in [
      ("run_id", run_id),
      ("run_definition_cid", definition_cid),
      (
        "prepared_invocation_cid",
        @publication.model_invocation_scope_prepared_cid(scope),
      ),
      ("scope_cid", @publication.model_invocation_scope_cid(scope)),
      (
        "provider_binding_cid",
        @publication.model_invocation_scope_provider_cid(scope),
      ),
      (
        "input_artifact_cid",
        @publication.model_invocation_scope_input_cid(scope),
      ),
      ("slot_cid", slot_cid),
      ("attempt_cid", @publication.run_evidence_value_identity(entry.attempt)),
      (
        "dispatch_authority_cid",
        @publication.run_evidence_value_identity(entry.authority),
      ),
    ] {
    guard model_entry_identity_text(value, field) == Some(expected) else {
      return Err(ForeignOriginal)
    }
  }
  let boundary = @publication.model_invocation_scope_boundary(scope)
  for
    (field, expected) in [
      ("task_index", boundary.task_index.to_double()),
      ("strategy_revision", boundary.strategy_revision.to_double()),
      ("ordinal", slot.to_double()),
      ("attempt_index", 1.0),
    ] {
    guard @canonical.object_field(value, field)
      is Some(@canonical.Number(number)) &&
      number == expected else {
      return Err(ForeignOriginal)
    }
  }
  let authority = @publication.run_evidence_value_data(entry.authority)
  match
    (
      model_entry_identity_text(value, "provenance"),
      model_entry_identity_text(authority, "basis"),
    ) {
    (Some("immediate"), Some("account_allow")) => Ok(ImmediateResponseLookup)
    // Immediate Host permits never provided a resumable Checkpoint lookup.
    (Some("immediate"), Some("host_permit")) => Ok(NoResponseLookup)
    (Some("deferred"), Some("host_permit")) => {
      guard @canonical.object_field(value, "deferred") is Some(deferred) &&
        model_entry_identity_text(deferred, "required_artifact_cid") ==
        Some(@publication.model_invocation_scope_cid(scope)) &&
        model_entry_identity_text(deferred, "authority") ==
        model_entry_identity_text(authority, "answering_authority") &&
        model_entry_identity_text(deferred, "checkpoint_cid")
        is Some(checkpoint_cid) &&
        model_entry_identity_text(deferred, "intent_id") is Some(intent_id) &&
        model_entry_identity_text(deferred, "claimant") is Some(claimant) &&
        @canonical.object_field(deferred, "generation")
        is Some(@canonical.Number(generation)) &&
        model_entry_identity_text(deferred, "resolution_cid")
        is Some(resolution_cid) else {
        return Err(ForeignOriginal)
      }
      Ok(
        DeferredResponseLookup({
          checkpoint_cid,
          intent_id,
          claimant,
          generation,
          resolution_cid,
        }),
      )
    }
    _ => Err(ForeignOriginal)
  }
}
