///|
/// Strict DATA classification before selecting a stored-content inverse. The
/// complete closed envelope, both self CIDs and canonical wire are rebuilt by
/// the same owner as candidate admission. This grants no Reference authority.
pub fn recovered_content_issuer_kind(
  original_wire : String,
  limits : @admitted.ReferenceLimits,
) -> Result[String, GeneratedContentReferenceIssue] {
  recovered_content_binding(original_wire, limits).bind(parts => {
    let (original, binding, kind) = parts
    stored_content_reference_parts_from_value(
      original, original_wire, binding, kind, limits,
    ).map(_ => kind)
  })
}

///|
/// Select the provenance of the already authenticated Command input. The sealed
/// holding and the current original Read still have to confirm the result.
pub fn prepare_recovered_captured_content_reference(
  original_wire : String,
  namespace_id : String,
  store : String,
  scope : String,
  expires : String,
  availability : String,
  issuer : String,
  limits : @admitted.ReferenceLimits,
) -> Result[(CapturedContentReference, String)?, GeneratedContentReferenceIssue] {
  recovered_content_binding(original_wire, limits).bind(parts => {
    let (original, binding, kind) = parts
    if kind == "content_derivation" {
      return Ok(None)
    }
    guard binding.content_store_id == namespace_id &&
      binding.content_store_cid == store &&
      binding.workspace_scope_cid == scope &&
      binding.storage_scope == "workspace" &&
      binding.retention_class == "local-content" &&
      binding.expires_at == Some(expires) &&
      binding.availability_evidence_cid == availability &&
      binding.issuer_contract_cid == issuer else {
      return Err(InvalidBinding("saved_reference"))
    }
    stored_content_reference_parts_from_value(
      original, original_wire, binding, kind, limits,
    ).map(parts => {
      let (body, media_type, content_cid, size_bytes) = parts
      Some(
        (
          { body, binding, media_type, content_cid, size_bytes, },
          binding.capture_authority_cid,
        ),
      )
    })
  })
}

///|
fn recovered_content_binding(
  original_wire : String,
  limits : @admitted.ReferenceLimits,
) -> Result[
  (@json.CanonicalValue, GeneratedContentBinding, String),
  GeneratedContentReferenceIssue,
] {
  let original = match
    parse_contract_wire(
      original_wire,
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
      data_keys=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  guard @json.object_field(original, "metadata") is Some(metadata) &&
    @json.object_field(metadata, "issuer_evidence") is Some(evidence) &&
    contract_string_from_value(evidence, "issuer_kind") is Some(kind) &&
    (kind == "connector_capture" || kind == "content_derivation") else {
    return Err(InvalidBinding("issuer_kind"))
  }
  let expires_at = match @json.object_field(metadata, "expires_at") {
    None => None
    Some(@json.String(time)) => Some(time)
    _ => return Err(InvalidBinding("expires_at"))
  }
  guard contract_string_from_value(metadata, "content_store_id")
    is Some(content_store_id) &&
    contract_string_from_value(evidence, "content_store_cid")
    is Some(content_store_cid) &&
    contract_string_from_value(evidence, "workspace_scope_cid")
    is Some(workspace_scope_cid) &&
    contract_string_from_value(metadata, "storage_scope") is Some(storage_scope) &&
    contract_string_from_value(metadata, "retention_class")
    is Some(retention_class) &&
    contract_string_from_value(metadata, "availability_evidence_cid")
    is Some(availability_evidence_cid) &&
    contract_string_from_value(metadata, "effective_data_policy_cid")
    is Some(effective_data_policy_cid) &&
    contract_string_from_value(metadata, "data_classification")
    is Some(data_classification) &&
    contract_string_from_value(evidence, "issuer_contract_cid")
    is Some(issuer_contract_cid) &&
    contract_string_from_value(evidence, "capture_authority_cid")
    is Some(capture_authority_cid) else {
    return Err(InvalidBinding("binding"))
  }
  let binding : GeneratedContentBinding = {
    content_store_id,
    content_store_cid,
    workspace_scope_cid,
    storage_scope,
    retention_class,
    expires_at,
    availability_evidence_cid,
    effective_data_policy_cid,
    data_classification,
    issuer_contract_cid,
    capture_authority_cid,
  }
  Ok((original, binding, kind))
}
