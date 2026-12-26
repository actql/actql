// Re-admit retained request material after the existing capture/Store Owner
// authenticates it. DATA/CIDs alone are not acquisition custody, read/write
// permission, apply-current proof, a dispatch claim, or a provider receipt.

///|
// Ordinary Effect changes use the existing Value wire; no JSON-envelope guess
// or new marker is permitted here. Raw observation bytes and their separately
// retained guard are both mandatory: the request CID does not include that raw
// response hash, so equal parsed fields/versions cannot replace these bytes.
pub fn restore_object_mutation_value_wire(
  binding : ObjectMutationBinding,
  expected_name : String,
  response_status : Int32,
  response_headers : Array[(String, String)],
  response_bytes : Bytes,
  response_sha256 : String,
  changes : Bytes,
  body : String,
  request_cid : String,
) -> Result[ObjectMutationRequest, ObjectRequestIssue] {
  let limits = binding.limits
  if response_bytes.length() > limits.metadata.max_bytes ||
    changes.length() > limits.metadata.max_bytes ||
    @scalar.admit_utf8_length(body, limits.max_body_bytes) is Err(_) {
    return Err(CapacityExceeded)
  }
  if expected_name.is_empty() ||
    @scalar.admit_utf8_length(expected_name, limits.metadata.max_bytes)
    is Err(_) ||
    !mutation_cid(request_cid) ||
    response_sha256.length() != 64 ||
    !mutation_cid("sha256:" + response_sha256) {
    return Err(InvalidBinding)
  }
  if @sha.hex(response_bytes) != response_sha256 {
    return Err(StaleObservation)
  }
  let original = match
    admit_object_mutation_target_observation(
      binding, expected_name, response_status, response_bytes, response_headers,
    ) {
    Ok(value) => value
    Err(CapacityExceeded) | Err(Metadata(BudgetExceeded)) =>
      return Err(CapacityExceeded)
    Err(InvalidName) | Err(Metadata(ObjectMismatch)) =>
      return Err(ForeignBinding)
    Err(_) => return Err(InvalidChanges)
  }
  if original.response_sha256 != response_sha256 {
    return Err(StaleObservation)
  }
  let request = match binding.kind {
    PatchMetadata => {
      guard mutation_body_marker(binding, body) is Some(marker) else {
        return Err(InvalidChanges)
      }
      match
        prepare_object_metadata_patch_value_wire(
          binding, original, changes, marker,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    }
    DeleteObject => {
      if changes != b"{}" || body != "" {
        return Err(InvalidChanges)
      }
      match prepare_object_delete(binding, original) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    }
  }
  // Recheck exact authored/canonical and physical material independently. The
  // returned request belongs to this actual binding, never an old pointer
  // reconstructed by CID lookup or a newly authorized physical operation.
  if @utf8.encode(request.authored_changes) != changes ||
    request.body != body ||
    request.cid != request_cid {
    return Err(InvalidChanges)
  }
  Ok(request)
}

///|
/// Recover the exact retained target and request through the same mutation
/// admission used for live capture. The enclosing owner verifies the saved
/// member and funds this wire before lending it to the connector.
pub fn restore_object_delete_recovery_wire(
  binding : ObjectMutationBinding,
  wire : String,
  max_bytes : Int32,
) -> Result[ObjectMutationRequest, ObjectRequestIssue] {
  if @scalar.admit_utf8_length(wire, max_bytes) is Err(_) {
    return Err(CapacityExceeded)
  }
  guard binding.kind is DeleteObject &&
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: max_bytes,
      max_nodes: 32,
      max_depth: 4,
    })
    is Ok(node) &&
    @decode.admit(node, {
      max_nodes: 32,
      max_depth: 4,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "name", "responseStatus", "responseHeaders", "responseBase64", "responseSha256",
      "changesWire", "body", "requestCid",
    ])
    is Ok(fields) &&
    @decode.required(fields, "name").bind(@decode.text) is Ok(name) &&
    @decode.required(fields, "responseStatus").bind(@decode.safe_integer)
    is Ok(200L) &&
    @decode.required(fields, "responseHeaders") is Ok(header_cursor) &&
    @decode.array_length(header_cursor) is Some(header_count) &&
    header_count <= 3 &&
    @decode.required(fields, "responseBase64").bind(@decode.text) is Ok(encoded) &&
    @decode.required(fields, "responseSha256").bind(@decode.text)
    is Ok(response_sha256) &&
    @decode.required(fields, "changesWire").bind(@decode.text) is Ok("{}") &&
    @decode.required(fields, "body").bind(@decode.text) is Ok("") &&
    @decode.required(fields, "requestCid").bind(@decode.text) is Ok(request_cid) else {
    return Err(InvalidChanges)
  }
  // Refuse before decoding a string larger than the original response cap.
  guard @admitted.canonical_base64_wire_length(
      binding.limits.metadata.max_bytes,
    )
    is Some(max_encoded) &&
    encoded.length().to_int64() <= max_encoded else {
    return Err(CapacityExceeded)
  }
  let response = @base64.decode(encoded[:]) catch {
    _ => return Err(InvalidChanges)
  }
  if @base64.encode(response) != encoded {
    return Err(InvalidChanges)
  }
  let headers = Array(capacity=header_count)
  for index in 0..<header_count {
    guard @decode.element_at(header_cursor, index) is Some(pair) &&
      @decode.array_length(pair) == Some(2) &&
      @decode.element_at(pair, 0).bind(value => @decode.text(value).to_option())
      is Some(key) &&
      @decode.element_at(pair, 1).bind(value => @decode.text(value).to_option())
      is Some(value) else {
      return Err(InvalidChanges)
    }
    headers.push((key, value))
  }
  restore_object_mutation_value_wire(
    binding, name, 200, headers, response, response_sha256, b"{}", "", request_cid,
  )
}
