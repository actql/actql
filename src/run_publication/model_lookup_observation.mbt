///|
/// Cross-check the five typed lookup references on a completed Native file
/// acquisition. The same closed contracts are required after a checkpoint.
/// This checks DATA only. It does not issue a read, an attempt or a grant.
pub fn admit_completed_model_lookup(
  evidence : PublicationContract,
  left : PublicationContract,
  right : PublicationContract,
  keys : PublicationContract,
  batch : PublicationContract,
  receipt : PublicationContract,
  accounting : PublicationContract,
  derivation : PublicationContract,
  ordering : PublicationContract,
  source : RunEvidenceValue,
  original_retention : PublicationContract,
  retention : PublicationContract,
  barrier : String,
  authority : String,
  started : String,
  completed : String,
) -> ResultOrderingEvidence? {
  guard evidence.name == "lookup_evidence" &&
    left.name == "acquisition_relation" &&
    right.name == "acquisition_relation" &&
    batch.name == "native_file_lookup_batch_plan" &&
    receipt.name == "acquisition_attempt_receipt" &&
    accounting.name == "lookup_accounting" &&
    retention.name == "result_retention_policy" &&
    lookup_request_key_set_tuple_count(keys) is Some(count) &&
    @json.object_field(batch.value, "batches") is Some(@json.Array(batches)) &&
    @json.array_count(batches) == count &&
    contract_string(evidence, "validated_lookup_relation_cid") ==
    Some(right.identity) &&
    contract_string(evidence, "attempt_receipt_cid") == Some(receipt.identity) &&
    contract_string(evidence, "lookup_for_requested_keys") == Some("complete") &&
    contract_string(receipt, "state") == Some("succeeded") &&
    contract_string(receipt, "started_at") == Some(started) &&
    contract_string(receipt, "recorded_at") == Some(completed) &&
    contract_string(accounting, "recorded_at") == Some(completed) &&
    contract_string(evidence, "observed_at") == Some(completed) &&
    valid_timestamp(started) &&
    valid_timestamp(completed) &&
    started <= completed &&
    contract_string(accounting, "authority_scope_cid") == Some(authority) &&
    contract_string(right, "effective_retention_policy_cid") ==
    Some(retention.identity) &&
    contract_string(right, "ordering_evidence_cid") == Some(ordering.identity) &&
    result_retention_bounds_equal(original_retention, retention) &&
    @json.object_field(right.value, "provenance_evidence")
    is Some(@json.Array(provenance)) &&
    @json.array_count(provenance) == 2 &&
    @json.array_at(provenance, 0) is Some(attempt) &&
    evidence_string(attempt, "kind") == Some("attempt_receipt") &&
    evidence_string(attempt, "cid") == Some(receipt.identity) &&
    @json.array_at(provenance, 1) is Some(observed) &&
    evidence_string(observed, "kind") == Some("source") &&
    evidence_string(observed, "cid") == Some(source.identity) &&
    source.name == "source_evidence" &&
    evidence_string(source.value, "authority_scope_cid") == Some(authority) &&
    contract_string(right, "actual_completeness") == Some("complete") &&
    contract_string(right, "producer_contract_cid") is Some(producer) &&
    contract_string(right, "logical_value_cid") is Some(logical) &&
    contract_string(right, "relation_schema_cid") is Some(schema) &&
    contract_string(right, "effective_data_policy_cid") is Some(policy) &&
    contract_string(evidence, "effective_output_data_policy_cid") ==
    Some(policy) else {
    return None
  }
  guard contract_string(derivation, "authority_scope_cid") == Some(authority) &&
    contract_string(derivation, "computation_contract_cid") == Some(barrier) &&
    contract_string(derivation, "scope_cid") ==
    contract_string(right, "observation_scope_cid") &&
    @json.object_field(derivation.value, "input_relation_cids")
    is Some(@json.Array(inputs)) &&
    @json.array_count(inputs) == 1 &&
    @json.array_at(inputs, 0) is Some(@json.String(original)) &&
    original == left.identity &&
    validate_result_occurrence_ordering_for_producer(
      producer, derivation, ordering, logical, schema, policy,
    )
    is Ok(admitted) else {
    return None
  }
  for item in [receipt, evidence, accounting] {
    if contract_string(item, "input_relation_artifact_cid") !=
      Some(left.identity) ||
      contract_string(item, "batch_plan_cid") != Some(batch.identity) ||
      contract_string(item, "barrier_cid") != Some(barrier) {
      return None
    }
  }
  for item in [batch, receipt, evidence] {
    if contract_string(item, "request_key_set_cid") != Some(keys.identity) {
      return None
    }
  }
  guard contract_string(batch, "barrier_cid") == Some(barrier) &&
    @json.object_field(receipt.value, "lifecycle_evidence")
    is Some(@json.Array(events)) &&
    @json.array_at(events, 0) is Some(event) &&
    evidence_string(event, "kind") == Some("accounting") &&
    evidence_string(event, "cid") == Some(accounting.identity) else {
    return None
  }
  if completed_lookup_attempts_match(evidence.value, receipt.value, count) {
    Some(admitted)
  } else {
    None
  }
}

///|
// One Native page and one network attempt per canonical key. Compare every
// closed field in place; do not reorder either array or build a second wire.
fn completed_lookup_attempts_match(
  evidence : @json.CanonicalValue,
  receipt : @json.CanonicalValue,
  count : Int32,
) -> Bool {
  guard @json.object_field(evidence, "attempts") is Some(@json.Array(items)) &&
    @json.object_field(receipt, "attempts") is Some(@json.Array(originals)) &&
    @json.array_count(items) == count &&
    @json.array_count(originals) == count else {
    return false
  }
  for index in 0..<count {
    guard @json.array_at(items, index) is Some(item) &&
      @json.array_at(originals, index) is Some(original) &&
      @json.object_field_count(item) == Some(7) &&
      @json.object_field_count(original) == Some(7) else {
      return false
    }
    for row in [original, item] {
      guard @json.object_field(row, "batch_index") is Some(@json.Number(batch)) &&
        batch == index.to_double() &&
        @json.object_field(row, "page_index") is Some(@json.Number(0.0)) &&
        @json.object_field(row, "network_attempt") is Some(@json.Number(1.0)) &&
        evidence_string(row, "outcome") == Some("captured") else {
        return false
      }
    }
    for
      key in [
        "call_slot_cid", "semantic_request_cid", "raw_response_artifact_cid",
      ] {
      guard evidence_string(original, key) is Some(cid) &&
        evidence_string(item, key) == Some(cid) else {
        return false
      }
    }
  }
  true
}

///|
/// Admit the exact stored response without granting any Source operation.
/// The relation value and schema use their own existing tagged identities.
pub fn admit_model_lookup_rows(
  relation : PublicationContract,
  rows : String,
  schema : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> (CapturedEffectDependencyBody, CapturedEffectDependencyBody)? {
  guard relation.name == "acquisition_relation" &&
    contract_string(relation, "logical_value_cid") is Some(logical) &&
    contract_string(relation, "relation_schema_cid") is Some(schema_cid) &&
    admit_hashed_effect_dependency_body(
      "relation_value", logical, rows, max_bytes, max_nodes, max_depth,
    )
    is Ok(value) &&
    admit_hashed_effect_dependency_body(
      "relation_schema", schema_cid, schema, max_bytes, max_nodes, max_depth,
    )
    is Ok(shape) &&
    captured_effect_dependency_relation_rows(
      value, logical, max_bytes, max_nodes, max_depth,
    )
    is Some(items) &&
    @json.object_field(relation.value, "actual_row_count")
    is Some(@json.Number(count)) &&
    count == @json.array_count(items).to_double() else {
    return None
  }
  Some((value, shape))
}

///|
/// Select the original journal slot in canonical batch order, after admitting
/// the receipt. This is not a dispatch authorization.
pub fn model_lookup_attempt_original(
  receipt : PublicationContract,
  index : Int32,
) -> (String, String, String)? {
  guard receipt.name == "acquisition_attempt_receipt" &&
    index >= 0 &&
    @json.object_field(receipt.value, "attempts") is Some(@json.Array(rows)) &&
    @json.array_at(rows, index) is Some(row) &&
    @json.object_field(row, "batch_index") is Some(@json.Number(batch)) &&
    batch == index.to_double() &&
    evidence_string(row, "call_slot_cid") is Some(slot) &&
    evidence_string(row, "semantic_request_cid") is Some(request) &&
    evidence_string(row, "raw_response_artifact_cid") is Some(response) else {
    return None
  }
  Some((slot, request, response))
}

///|
pub fn model_lookup_receipt_interval(
  receipt : PublicationContract,
) -> (String, String)? {
  guard receipt.name == "acquisition_attempt_receipt" &&
    contract_string(receipt, "started_at") is Some(started) &&
    contract_string(receipt, "recorded_at") is Some(completed) &&
    trusted_clock_not_before(Some(started), completed) else {
    return None
  }
  Some((started, completed))
}

///|
/// Borrow the actual Request values from an admitted Native semantic Request.
pub fn native_file_lookup_observed_request_values(
  request : PublicationContract,
) -> @json.CanonicalValue? {
  guard request.name == "native_file_lookup_request" else { return None }
  @json.object_field(request.value, "request_values")
}

///|
/// A durable page must close this activation, not just report a matching
/// logical row. The immutable receipt orders calls by batch, lifecycle by CID.
pub fn model_lookup_page_original(
  receipt : PublicationContract,
  index : Int32,
  request : PublicationContract,
  slot : PublicationContract,
  activation : PublicationContract,
  raw : PublicationContract,
  retention : PublicationContract,
  event : PublicationContract,
  adoption : PublicationContract,
) -> String? {
  guard model_lookup_attempt_original(receipt, index) is Some((s, q, r)) &&
    slot.identity == s &&
    request.identity == q &&
    raw.identity == r &&
    contract_string(raw, "effective_retention_policy_cid") ==
    Some(retention.identity) &&
    contract_string(adoption, "activation_cid") == Some(activation.identity) &&
    contract_string(adoption, "capture_event_cid") == Some(event.identity) &&
    contract_string(receipt, "batch_plan_cid") is Some(batch) else {
    return None
  }
  for item in [event, adoption] {
    guard contract_string(item, "batch_plan_cid") == Some(batch) &&
      contract_string(item, "call_slot_cid") == Some(s) &&
      contract_string(item, "raw_response_artifact_cid") == Some(r) else {
      return None
    }
  }
  contract_string(adoption, "page_value_cid")
}
