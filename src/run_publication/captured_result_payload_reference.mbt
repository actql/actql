///|
/// The logical Relation identity and the identity of its exact encoded rows.
/// A reference describes the bytes but does not grant access to their Store.
#derive(Eq, Debug)
pub struct CapturedResultPayloadReference {
  logical_relation_cid : String
  physical_sha256 : String
  byte_length : Int64
  row_count : Int64
}

///|
pub fn captured_result_snapshot_reference(
  snapshot : CapturedResultSnapshot,
) -> CapturedResultPayloadReference? {
  guard snapshot.physical_sha256 is Some(digest) else { return None }
  captured_result_payload_reference(
    snapshot.artifact,
    digest,
    snapshot.row_wire_bytes.to_int64(),
    snapshot.row_count.to_int64(),
  )
}

///|
fn captured_result_payload_reference(
  artifact : PublicationContract,
  physical_sha256 : String,
  byte_length : Int64,
  row_count : Int64,
) -> CapturedResultPayloadReference? {
  guard artifact.name == "result_artifact" &&
    contract_string(artifact, "logical_result_cid")
    is Some(logical_relation_cid) &&
    valid_contract_cid(logical_relation_cid) &&
    valid_digest(physical_sha256) &&
    byte_length >= 2L &&
    byte_length <= 9007199254740991L &&
    row_count >= 0L &&
    contract_count(artifact, "actual_row_count") == Some(row_count) else {
    return None
  }
  Some({ logical_relation_cid, physical_sha256, byte_length, row_count, })
}

///|
fn captured_result_payload_reference_value(
  value : CapturedResultPayloadReference,
) -> @json.CanonicalValue raise @json.CanonicalFailure {
  @json.from_json(
    Json::object({
      "byte_length": Json::number(value.byte_length.to_double()),
      "logical_relation_cid": Json::string(value.logical_relation_cid),
      "physical_sha256": Json::string(value.physical_sha256),
      "row_count": Json::number(value.row_count.to_double()),
    }),
    5,
    1,
    256,
  )
}

///|
fn read_captured_result_payload_reference(
  value : @json.CanonicalValue,
  artifact : PublicationContract,
) -> CapturedResultPayloadReference? {
  guard @json.object_field_count(value) == Some(4) &&
    optional_string(@json.object_field(value, "logical_relation_cid"))
    is Some(logical_relation_cid) &&
    optional_string(@json.object_field(value, "physical_sha256"))
    is Some(physical_sha256) &&
    delivery_optional_count(@json.object_field(value, "byte_length"))
    is Some(byte_length) &&
    delivery_optional_count(@json.object_field(value, "row_count"))
    is Some(row_count) &&
    captured_result_payload_reference(
      artifact, physical_sha256, byte_length, row_count,
    )
    is Some(reference) &&
    reference.logical_relation_cid == logical_relation_cid else {
    return None
  }
  Some(reference)
}

///|
pub fn captured_run_payload_count(captured : PublicationContract) -> Int32? {
  guard captured.name == "captured_run" &&
    @json.object_field(captured.value, "effect_context") is Some(context) &&
    @json.object_field(context, "result_payloads") is Some(payloads) else {
    return None
  }
  @json.object_field_count(payloads)
}

///|
/// Identify the private Result generations from the authenticated capture's
/// complete payload inventory. An artifact CID alone identifies no payload.
pub fn captured_run_private_result_definitions(
  captured : PublicationContract,
) -> Array[String]? {
  guard captured.name == "captured_run" &&
    @json.object_field(captured.value, "effect_context") is Some(context) &&
    @json.object_field(context, "result_payloads") is Some(payloads) &&
    @json.object_field(context, "result_artifacts") is Some(artifacts) &&
    @json.object_fields(payloads) is Some(entries) else {
    return None
  }
  let definitions = Array(capacity=entries.length())
  for (name, _) in entries {
    guard @json.object_field(artifacts, name) is Some(artifact) &&
      optional_string(@json.object_field(artifact, "result_definition_cid"))
      is Some(definition) &&
      valid_contract_cid(definition) &&
      !definitions.contains(definition) else {
      return None
    }
    definitions.push(definition)
  }
  Some(definitions)
}

///|
pub fn captured_run_snapshot_reference_matches(
  captured : PublicationContract,
  snapshot : CapturedResultSnapshot,
) -> Bool {
  guard captured.name == "captured_run" &&
    @json.object_field(captured.value, "effect_context") is Some(context) &&
    @json.object_field(context, "result_payloads") is Some(payloads) &&
    @json.object_field(payloads, snapshot.name) is Some(payload) &&
    read_captured_result_payload_reference(payload, snapshot.artifact)
    is Some(reference) else {
    return false
  }
  captured_result_snapshot_reference(snapshot) == Some(reference)
}

///|
/// Rejoin a checked Result reference to actual canonical payload bytes. The
/// snapshot validates field names, ordering, count and the logical Relation.
pub fn admit_captured_result_payload(
  expected : CapturedResultSnapshot,
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[CapturedResultSnapshot, CapturedRunIssuanceIssue] {
  let snapshot = match
    admit_captured_result_snapshot(
      expected.definition,
      expected.artifact,
      wire,
      expected.fields,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if captured_result_snapshot_reference(snapshot) !=
    captured_result_snapshot_reference(expected) {
    return Err(CaptureIssuanceReferenceMismatch("captured_result_payload"))
  }
  Ok(snapshot)
}

///|
fn captured_result_payload_matches_binding(
  captured : PublicationContract,
  definition : PublicationContract,
  artifact : PublicationContract,
  binding : PublicationContract,
) -> Bool {
  guard captured.name == "captured_run" &&
    contract_string(definition, "result_name") is Some(name) &&
    @json.object_field(captured.value, "effect_context") is Some(context) &&
    @json.object_field(context, "result_payloads") is Some(payloads) &&
    @json.object_field(payloads, name) is Some(value) &&
    read_captured_result_payload_reference(value, artifact) is Some(reference) &&
    @json.object_field(context, "result_fields") is Some(fields) &&
    @json.object_field(fields, name) is Some(@json.Array(captured_fields)) &&
    @json.object_field(binding.value, "result_fields")
    is Some(@json.Array(bound_fields)) &&
    @json.array_count(captured_fields) == @json.array_count(bound_fields) else {
    return false
  }
  for index in 0..<@json.array_count(captured_fields) {
    if optional_string(@json.array_at(captured_fields, index)) !=
      optional_string(@json.array_at(bound_fields, index)) {
      return false
    }
  }
  contract_string(binding, "physical_sha256") == Some(reference.physical_sha256) &&
  contract_count(binding, "byte_count") == Some(reference.byte_length) &&
  contract_count(binding, "row_count") == Some(reference.row_count)
}
