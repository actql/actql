// Private physical projections, not public value-wire types or apply receipts.
// Decimal generation text is emitted directly from the original Int64 owner.

///|
fn metadata_fields_json(fields : ObjectMetadataFields) -> Json {
  let result : Map[String, Json] = {
    "bucket": Json(fields.bucket),
    "name": Json(fields.name),
    "generation": Json(fields.generation.to_string()),
    "metageneration": Json(fields.metageneration.to_string()),
    "size": Json(fields.size.to_string()),
  }
  for
    (key, value) in [
      ("content_type", fields.content_type),
      ("content_encoding", fields.content_encoding),
      ("storage_class", fields.storage_class),
      ("updated", fields.updated),
      ("md5", fields.md5),
      ("crc32c", fields.crc32c),
    ] {
    if value is Some(value) {
      result[key] = Json(value)
    }
  }
  if fields.metadata is Some(entries) {
    let metadata : Map[String, Json] = Map([])
    for (key, value) in entries {
      metadata[key] = Json(value)
    }
    result["metadata"] = Json::object(metadata)
  }
  Json::object(result)
}

///|
pub fn object_metadata_logical_json(
  original : ObjectMetadata,
  limits : ObjectMetadataLimits,
) -> Result[String, ObjectMetadataIssue] {
  if limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_metadata_entries < 0 {
    return Err(InvalidLimits)
  }
  if original.fields.metadata is Some(entries) &&
    entries.length() > limits.max_metadata_entries {
    return Err(BudgetExceeded)
  }
  mutation_json(
    metadata_fields_json(object_metadata_fields(original)),
    limits.max_bytes,
    limits,
  ).map_err(_ => BudgetExceeded)
}

///|
pub fn admit_object_mutation_request(
  binding : ObjectMutationBinding,
  request : ObjectMutationRequest,
) -> Result[Unit, ObjectRequestIssue] {
  if physical_equal(binding, request.binding) {
    Ok(())
  } else {
    Err(ForeignBinding)
  }
}

///|
// Body is borrowed separately, rather than duplicating/escaping it into this
// control projection. max_bytes is an explicit caller projection clamp, not
// another reservation or an extension of the physical body/identity ceiling.
pub fn object_mutation_projection_json(
  binding : ObjectMutationBinding,
  request : ObjectMutationRequest,
  max_bytes : Int32,
) -> Result[String, ObjectRequestIssue] {
  if admit_object_mutation_request(binding, request) is Err(issue) {
    return Err(issue)
  }
  if max_bytes < 1 {
    return Err(CapacityExceeded)
  }
  let after = match object_mutation_after(request) {
    Some(fields) => metadata_fields_json(fields)
    None => Json::null()
  }
  let behavior = match object_mutation_protocol_behavior(request) {
    Some(value) => Json(value)
    None => Json::null()
  }
  let projection : Json = {
    "origin": "https://storage.googleapis.com",
    "method": Json(request.verb),
    "path": Json(request.path),
    "request_cid": Json(request.cid),
    "original_response_sha256": Json(request.original.response_sha256),
    "before": metadata_fields_json(object_mutation_before(request)),
    "after": after,
    "protocol_behavior": behavior,
    "operation": Json(
      match binding.kind {
        PatchMetadata => "gcs:object:metadata:update"
        DeleteObject => "gcs:object:delete"
      },
    ),
    "has_body": Json(binding.kind == PatchMetadata),
  }
  mutation_json(projection, max_bytes, binding.limits.metadata)
}

///|
pub fn object_mutation_changes_json(
  binding : ObjectMutationBinding,
  request : ObjectMutationRequest,
) -> Result[String, ObjectRequestIssue] {
  admit_object_mutation_request(binding, request).map(_ => {
    request.authored_changes
  })
}

///|
pub fn object_mutation_body_for(
  binding : ObjectMutationBinding,
  request : ObjectMutationRequest,
) -> Result[String, ObjectRequestIssue] {
  admit_object_mutation_request(binding, request).map(_ => request.body)
}

///|
// Initial capture reuses the original before-GET; apply still reads/rechecks
// current metadata through its separate approved path. The guard is the CID
// of those retained response bytes, not a generation-only or authority proof.
// Project authored fields and effective logical changes from this same
// request separately. The protocol marker can turn absent metadata into an
// empty user map without adding metadata to authored intended changes.
// Json fields retain the Common Value envelope; this is not permission.
pub fn object_metadata_patch_effect_target_json(
  binding : ObjectMutationBinding,
  request : ObjectMutationRequest,
  max_bytes : Int32,
) -> Result[String, ObjectRequestIssue] {
  if admit_object_mutation_request(binding, request) is Err(issue) {
    return Err(issue)
  }
  if binding.kind != PatchMetadata || request.verb != "PATCH" {
    return Err(InvalidBinding)
  }
  if max_bytes < 1 {
    return Err(CapacityExceeded)
  }
  guard request.marker is Some(marker) else { return Err(InvalidChanges) }
  let (content_type, metadata, changes_wire) = match
    admit_object_metadata_patch_input(
      binding,
      @utf8.encode(request.authored_changes),
      marker,
      true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // This String was emitted by the same bounded request owner and contains
  // only the checked field names, optional text and a one-level string map.
  // Retain no new Ref or reconstructed metadata/permission original here.
  let changes = @json.parse(changes_wire) catch {
    _ => return Err(InvalidChanges)
  }
  let fields = object_metadata_fields(request.original)
  guard request.logical_after is Some(effective) else {
    return Err(InvalidChanges)
  }
  let before : Map[String, Json] = Map([])
  let after : Map[String, Json] = Map([])
  if content_type is Some(_) {
    before["content_type"] = match fields.content_type {
      Some(text) => Json(text)
      None => Json::null()
    }
    guard effective.content_type is Some(text) else {
      return Err(InvalidChanges)
    }
    after["content_type"] = Json(text)
  }
  if metadata is Some(_) || fields.metadata is None {
    before["metadata"] = match fields.metadata {
      None => Json::null()
      Some(entries) => {
        let values : Map[String, Json] = Map([])
        for (name, value) in entries {
          values[name] = Json(value)
        }
        { "$json": Json::object(values) }
      }
    }
    guard effective.metadata is Some(entries) else {
      return Err(InvalidChanges)
    }
    let values : Map[String, Json] = Map([])
    for (name, value) in entries {
      values[name] = Json(value)
    }
    after["metadata"] = { "$json": Json::object(values) }
  }
  mutation_json(
    {
      "identity": Json(fields.name),
      "versionCid": Json("sha256:" + request.original.response_sha256),
      "before": Json::object(before),
      "after": Json::object(after),
      "value": changes,
      "requestCid": Json(request.cid),
      "protocol_behavior": "assign_original_request_marker:actql-request",
    },
    max_bytes,
    binding.limits.metadata,
  )
}

///|
// The original DELETE has a complete before value but no proposed after or
// authored SET value. Its physical response-byte guard is not a read grant,
// permission or proof of absence after dispatch.
pub fn object_delete_effect_target_json(
  binding : ObjectMutationBinding,
  request : ObjectMutationRequest,
  max_bytes : Int32,
) -> Result[String, ObjectRequestIssue] {
  if admit_object_mutation_request(binding, request) is Err(issue) {
    return Err(issue)
  }
  if binding.kind != DeleteObject ||
    request.verb != "DELETE" ||
    request.logical_after is Some(_) ||
    request.body != "" ||
    request.authored_changes != "{}" {
    return Err(InvalidBinding)
  }
  if max_bytes < 1 {
    return Err(CapacityExceeded)
  }
  mutation_json(
    {
      "identity": Json(request.original.fields.name),
      "versionCid": Json("sha256:" + request.original.response_sha256),
      "before": object_delete_effect_before(request),
      "requestCid": Json(request.cid),
    },
    max_bytes,
    binding.limits.metadata,
  )
}

///|
fn object_delete_effect_before(request : ObjectMutationRequest) -> Json {
  let fields = object_metadata_fields(request.original)
  let metadata : Json = match fields.metadata {
    None => Json::null()
    Some(entries) => {
      let values : Map[String, Json] = Map([])
      for (name, value) in entries {
        values[name] = Json(value)
      }
      { "$json": Json::object(values) }
    }
  }
  {
    "name": Json(fields.name),
    "content_type": fields.content_type
    .map(value => Json(value))
    .unwrap_or(Json::null()),
    "metadata": metadata,
  }
}
