///|
/// Check the exact selected Store's three-field serialization separately from
/// the outer canonical evidence preimage. This validates facts, not physical
/// custody, resource restoration or Model dispatch permission.
fn model_original_storage_binding_shape(value : @json.CanonicalValue) -> Bool {
  guard contract_string_from_value(value, "store_authority_cid")
    is Some(authority) else {
    return false
  }
  guard contract_string_from_value(value, "store_contract_wire") is Some(wire) else {
    return false
  }
  if model_original_storage_contract_wire(authority) != Some(wire) {
    return false
  }
  guard @sha.text_hex(wire) is Ok(digest) else { return false }
  contract_string_from_value(value, "store_contract_cid") ==
  Some("sha256:" + digest)
}

///|
/// The exact logical Store contract already used by original Model state.
pub fn model_original_storage_contract_wire(authority : String) -> String? {
  guard valid_contract_cid(authority) else { return None }
  Some(
    "{\"version\":\"actql-local-publication-store/0.1\",\"isolation\":\"execution-namespace\",\"store_authority_cid\":\"" +
    authority +
    "\"}",
  )
}

///|
/// Issue the same evidence from the observed Store contract and key generation.
/// The physical Store loan remains with the caller.
pub fn seal_model_original_storage_binding(
  store_authority_cid : String,
  store_contract_wire : String,
  key_generation_cid : String,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  guard model_original_storage_contract_wire(store_authority_cid) ==
    Some(store_contract_wire) &&
    valid_contract_cid(key_generation_cid) &&
    @sha.text_hex(store_contract_wire) is Ok(digest) else {
    return Err(RunEvidenceInvalidWire)
  }
  seal_run_evidence_value(
    "model_original_storage_binding",
    Json::object({
      "version": Json::string("actql-model-original-storage-binding/0.1"),
      "store_contract_wire": Json::string(store_contract_wire),
      "store_contract_cid": Json::string("sha256:" + digest),
      "store_authority_cid": Json::string(store_authority_cid),
      "key_generation_cid": Json::string(key_generation_cid),
      "private_namespace": Json::string("local-continuation-private"),
    }).stringify(),
    2048,
    32,
    2,
  )
}

///|
/// Keep the continuation Store's holding preimage for this original Run.
pub fn original_model_state_holding_cid(
  run_id : String,
  semantic_cid : String,
) -> String? {
  continuation_run_holding_cid(
    run_id, semantic_cid, "model-", "original_model_state",
  )
}

///|
/// A Source capture uses its original holding name under the Effect Run.
pub fn source_capture_holding_cid(
  run_id : String,
  semantic_cid : String,
) -> String? {
  continuation_run_holding_cid(
    run_id, semantic_cid, "effect-", "source_capture",
  )
}

///|
fn continuation_run_holding_cid(
  run_id : String,
  semantic_cid : String,
  attempt_prefix : String,
  role : String,
) -> String? {
  guard run_id.length() > 0 &&
    run_id.length() <= 128 - attempt_prefix.length() &&
    run_id
    .iter()
    .all(ch => {
      ('a' <= ch && ch <= 'z') ||
      ('A' <= ch && ch <= 'Z') ||
      ('0' <= ch && ch <= '9') ||
      ch == '.' ||
      ch == '_' ||
      ch == ':' ||
      ch == '-'
    }) &&
    valid_contract_cid(semantic_cid) else {
    return None
  }
  let wire = "{\"version\":\"actql-local-continuation-holding/0.1\",\"prepare_attempt_id\":\"" +
    attempt_prefix +
    run_id +
    "\",\"name\":\"" +
    role +
    "\",\"semantic_cid\":\"" +
    semantic_cid +
    "\"}"
  @sha.text_hex(wire).to_option().map(digest => "sha256:" + digest)
}
