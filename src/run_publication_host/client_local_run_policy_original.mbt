///|
/// Exact acceptance metadata. This is not authenticated Host custody,
/// current authorization, committed acceptance or a read/dispatch grant.
struct ClientLocalRunPolicyOriginal {
  body : Bytes
  retention : @publication.PublicationContract
  issued_at : String
  // The body getter can expose a mutable Host/FFI byte view. The private
  // fixed-size digest gates reuse of these already-admitted scalar facts.
  body_digest : Bytes
  request : ClientRequestIdentity
  run_definition_cid : String
  host_adoption_cid : String
  read_selection_cid : String
  project_source_selection : String?
}

///|
fn local_run_policy_original_keys() -> Array[String] {
  [
    "host_adoption_cid", "issued_at", "profile_wire", "read_selection_cid", "request_wire",
    "retention_policy_wire", "run_definition_cid", "submission_reference_wire", "version",
  ]
}

///|
let project_source_selection_key = "project_source_selection_cid"

///|
fn local_run_policy_original_fields(
  body : Bytes,
) -> Result[(Array[String], String?), ClientLocalRunPolicyProfileIssue] {
  client_local_original_record_fields_with_optional(
    body,
    local_run_policy_original_keys(),
    Some(project_source_selection_key),
  )
  .map_err(_ => ClientLocalRunPolicyProfileIssue::InvalidOriginal)
  .bind(pair => {
    let (_, source) = pair
    if source.map(local_run_policy_original_cid).unwrap_or(true) {
      Ok(pair)
    } else {
      Err(InvalidOriginal)
    }
  })
}

///|
pub struct ClientLocalRunPolicyReadReferences {
  submission_reference : ClientSubmissionReferenceRecord
  read_selection_cid : String
}

///|
/// Restore the locators from either retained policy packet shape. The Run
/// owner still proves the submission and its authority before opening a read.
pub fn client_saved_run_policy_read_references(
  body : Bytes,
) -> Result[
  ClientLocalRunPolicyReadReferences,
  ClientLocalRunPolicyProfileIssue,
] {
  local_run_policy_original_fields(body).bind(pair => {
    let (fields, _) = pair
    guard fields[8] == "actql-local-run-policy-original/0.1" &&
      local_run_policy_original_cid(fields[3]) &&
      admit_client_submission_reference_record(fields[7])
      is Ok(submission_reference) else {
      return Err(InvalidOriginal)
    }
    Ok({ submission_reference, read_selection_cid: fields[3], })
  })
}

///|
fn local_run_policy_original_cid(text : String) -> Bool {
  if !text.has_prefix("sha256:") || text.length() != 71 {
    return false
  }
  for index in 7..<71 {
    let unit = text[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
pub const CLIENT_LOCAL_RUN_DEFINITION_LIFETIME_MS : Int64 = 86400000L

///|
/// The Run identity has a fixed lifetime. Result availability and deletion
/// are separate deadlines selected by the original installed profile.
pub fn client_local_run_definition_until(issued_at : String) -> String? {
  @values.timestamp_epoch_milliseconds(issued_at).bind(at => {
    @values.epoch_milliseconds_timestamp(
      at + CLIENT_LOCAL_RUN_DEFINITION_LIFETIME_MS,
    )
  })
}

///|
fn local_run_policy_original_intervals(
  profile : ClientLocalRunPolicyProfile,
  retention : @publication.PublicationContract,
  definition : @publication.PublicationContract,
  issued_at : String,
) -> Bool {
  guard client_local_run_policy_retention_deadlines(profile, issued_at)
    is Some((available, deletion, extension, metadata)) &&
    client_local_run_definition_until(issued_at) is Some(valid_until) &&
    @publication.publication_contract_name(retention) ==
    "result_retention_policy" &&
    @publication.result_retention_intervals_valid(retention) &&
    @publication.publication_contract_name(definition) == "run_definition" &&
    run_profile_value(@publication.publication_contract_json(retention))
    is Some(policy) &&
    run_profile_value(@publication.publication_contract_json(definition))
    is Some(run) else {
    return false
  }
  run_profile_text(policy, "effective_data_policy_cid") ==
  Some(profile.result_policy_cid) &&
  run_profile_text(policy, "retention_contract_cid") ==
  Some(profile.retention_contract_cid) &&
  run_profile_text(policy, "metadata_retention_policy_cid") ==
  Some(profile.metadata_retention_policy_cid) &&
  run_profile_text(policy, "clock_contract_cid") ==
  Some(profile.clock_contract_cid) &&
  run_profile_text(policy, "available_until") == Some(available) &&
  run_profile_text(policy, "delete_by") == Some(deletion) &&
  run_profile_text(policy, "extension_ceiling_at") == Some(extension) &&
  run_profile_text(policy, "metadata_delete_by") == Some(metadata) &&
  run_profile_text(run, "created_at") == Some(issued_at) &&
  run_profile_text(run, "valid_until") == Some(valid_until)
}

///|
/// Bind the already issued finite Policy and checked-family Run definition.
/// Only the existing Native accept transaction may turn this into custody.
/// Its physical prepared owner, current Host and epoch checks remain required.
pub fn bind_client_local_run_policy_original(
  profile : ClientLocalRunPolicyProfile,
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  issued_at : String,
  host_adoption_cid : String,
  read_selection_cid : String,
  project_source_selection~ : String? = None,
) -> Result[ClientLocalRunPolicyOriginal, ClientLocalRunPolicyProfileIssue] {
  if !client_submission_reference_matches_request(reference, request) ||
    !local_run_policy_original_cid(host_adoption_cid) ||
    !local_run_policy_original_cid(read_selection_cid) ||
    !project_source_selection.map(local_run_policy_original_cid).unwrap_or(true) ||
    !local_run_policy_original_intervals(
      profile, retention, definition, issued_at,
    ) {
    return Err(InvalidOriginal)
  }
  let request_wire = match client_request_identity_record_wire(request) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  let fields = [
    ("host_adoption_cid", host_adoption_cid),
    ("issued_at", issued_at),
    ("profile_wire", profile.wire),
    ("read_selection_cid", read_selection_cid),
    ("request_wire", request_wire),
    ("retention_policy_wire", @publication.publication_contract_json(retention)),
    (
      "run_definition_cid",
      @publication.publication_contract_identity(definition),
    ),
    (
      "submission_reference_wire",
      client_submission_reference_record_wire(reference),
    ),
    ("version", "actql-local-run-policy-original/0.1"),
  ]
  if project_source_selection is Some(cid) {
    fields.push((project_source_selection_key, cid))
  }
  let body = match client_local_original_record_body(fields) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  Ok({
    body,
    retention,
    issued_at,
    body_digest: @sha.digest(body),
    request,
    run_definition_cid: @publication.publication_contract_identity(definition),
    host_adoption_cid,
    read_selection_cid,
    project_source_selection,
  })
}

///|
/// Read the saved original and validate its old issuance time. No current
/// clock, new Policy issuance, custody repair, grant or I/O is performed.
pub fn admit_client_local_run_policy_original(
  body : Bytes,
  profile : ClientLocalRunPolicyProfile,
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  host_adoption_cid : String,
  read_selection_cid : String,
  admit_alternate_read_selection~ : ((String) -> Bool)? = None,
) -> Result[ClientLocalRunPolicyOriginal, ClientLocalRunPolicyProfileIssue] {
  let (fields, project_source_selection) = match
    local_run_policy_original_fields(body) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  if fields[8] != "actql-local-run-policy-original/0.1" {
    return Err(InvalidOriginal)
  }
  let retention = match
    @publication.admit_publication_contract(
      "result_retention_policy",
      fields[5],
      8192,
      512,
      8,
    ) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  bind_client_local_run_policy_original(
    profile,
    reference,
    request,
    definition,
    retention,
    fields[1],
    host_adoption_cid,
    fields[3],
    project_source_selection~,
  ).bind(original => {
    if original.body != body {
      return Err(InvalidOriginal)
    }
    // The installed original needs no alternate authorization or allocation.
    // A caller may recognize another selected CID after exact packet binding.
    if fields[3] != read_selection_cid {
      guard admit_alternate_read_selection is Some(admit) && admit(fields[3]) else {
        return Err(InvalidOriginal)
      }
    }
    Ok(original)
  })
}

///|
pub fn client_local_run_policy_original_body(
  original : ClientLocalRunPolicyOriginal,
) -> Bytes {
  original.body
}

///|
pub fn client_local_run_policy_original_retention(
  original : ClientLocalRunPolicyOriginal,
) -> @publication.PublicationContract {
  original.retention
}

///|
pub fn client_local_run_policy_original_issued_at(
  original : ClientLocalRunPolicyOriginal,
) -> String {
  original.issued_at
}

///|
/// Project the already-admitted original read endpoint. This is not a grant,
/// a current clock, a renewed Policy or a change to the retention endpoint.
pub fn client_local_run_policy_original_read_expires_at(
  original : ClientLocalRunPolicyOriginal,
) -> String {
  @publication.result_retention_available_until(original.retention).unwrap_or(
    "",
  )
}

///|
/// Read only the dependencies already bound into the admitted original body.
/// This metadata neither observes current adoption nor supplies read authority.
pub fn client_local_run_policy_original_read_dependencies(
  original : ClientLocalRunPolicyOriginal,
) -> Result[(String, String), ClientLocalRunPolicyProfileIssue] {
  local_run_policy_original_fields(original.body).map(pair => {
    (pair.0[0], pair.0[3])
  })
}

///|
/// Identifies the Source document used by an admitted Run. The CID alone
/// confers no read permission and cannot stand in for the retained document.
pub fn client_saved_run_project_source_selection(
  body : Bytes,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[String?, ClientLocalRunPolicyProfileIssue] {
  client_saved_run_policy_details(body, request, definition).map(details => {
    details.project_source_selection
  })
}

///|
fn local_run_policy_original_matches(
  original : ClientLocalRunPolicyOriginal,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Bool {
  @sha.digest(original.body) == original.body_digest &&
  original.request == request &&
  original.run_definition_cid ==
  @publication.publication_contract_identity(definition)
}

///|
/// Project the Source selection of an already admitted policy packet.
pub fn client_local_run_policy_original_source_selection(
  original : ClientLocalRunPolicyOriginal,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[String?, ClientLocalRunPolicyProfileIssue] {
  if original.body.length() > 8192 {
    return Err(InvalidOriginal)
  }
  if local_run_policy_original_matches(original, request, definition) {
    return Ok(original.project_source_selection)
  }
  client_saved_run_project_source_selection(original.body, request, definition)
}

///|
/// Project the original Run correspondence and its dependent read metadata
/// together, without reparsing an unchanged admitted packet. Request equality
/// includes its immutable scope and every intent component. A Run definition's
/// admitted canonical identity also binds its issuance and expiry timestamps;
/// independently admitted equal values need no shared object identity.
///
/// Bytes can be mutated through a Host/FFI alias. A changed body follows the
/// original raw checks, including their acceptance of valid changed metadata.
/// This is structural metadata only, never custody or current permission.
pub fn client_local_run_policy_original_run_dependencies(
  original : ClientLocalRunPolicyOriginal,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[(String, String), ClientLocalRunPolicyProfileIssue] {
  if original.body.length() > 8192 {
    return Err(InvalidOriginal)
  }
  if local_run_policy_original_matches(original, request, definition) {
    return Ok((original.host_adoption_cid, original.read_selection_cid))
  }
  match
    validate_client_local_run_policy_original_run(
      original.body,
      request,
      definition,
    ) {
    Err(issue) => Err(issue)
    Ok(_) => client_local_run_policy_original_read_dependencies(original)
  }
}

///|
/// Structural Run correspondence for the existing journal inventory reader.
/// This returns no selected profile, original custody or permission. Native
/// current/adoption and actual dependency-body admission remain separate.
pub fn validate_client_local_run_policy_original_run(
  body : Bytes,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[Unit, ClientLocalRunPolicyProfileIssue] {
  client_saved_run_retention(body, request, definition).map(_ => ())
}

///|
/// Project the original deletion deadline for a no-work decision. A caller
/// still needs admitted custody and current authorization to delete a holding.
pub fn client_saved_run_retention_delete_by(
  body : Bytes,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[String, ClientLocalRunPolicyProfileIssue] {
  client_saved_run_retention(body, request, definition).bind(retention => {
    match @publication.result_retention_delete_by(retention) {
      Some(deadline) => Ok(deadline)
      None => Err(InvalidOriginal)
    }
  })
}

///|
fn client_saved_run_retention(
  body : Bytes,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[@publication.PublicationContract, ClientLocalRunPolicyProfileIssue] {
  client_saved_run_policy_details(body, request, definition).map(details => {
    details.retention
  })
}

///|
priv struct ClientSavedRunPolicyDetails {
  retention : @publication.PublicationContract
  project_source_selection : String?
}

///|
fn client_saved_run_policy_details(
  body : Bytes,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[ClientSavedRunPolicyDetails, ClientLocalRunPolicyProfileIssue] {
  let (fields, project_source_selection) = match
    local_run_policy_original_fields(body) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  guard fields[8] == "actql-local-run-policy-original/0.1" &&
    local_run_policy_original_cid(fields[0]) &&
    local_run_policy_original_cid(fields[3]) &&
    client_request_identity_record_wire(request) == Ok(fields[4]) &&
    @publication.publication_contract_identity(definition) == fields[6] &&
    admit_client_submission_reference_record(fields[7]) is Ok(reference) &&
    client_submission_reference_matches_request(reference, request) &&
    run_profile_value(fields[2]) is Some(profile_value) &&
    run_profile_text(profile_value, "effective_data_policy_cid") is Some(policy) &&
    run_profile_text(profile_value, "retention_contract_cid")
    is Some(retention_cid) &&
    run_profile_text(profile_value, "metadata_retention_policy_cid")
    is Some(metadata) &&
    run_profile_text(profile_value, "clock_contract_cid") is Some(clock) &&
    [policy, retention_cid, metadata, clock].all(local_run_policy_original_cid) &&
    @publication.admit_publication_contract(
      "result_retention_policy",
      fields[5],
      8192,
      512,
      8,
    )
    is Ok(retention) else {
    return Err(InvalidOriginal)
  }
  let (bootstrap, effect) = match
    (
      @canonical.object_field(profile_value, "available_for_ms"),
      @canonical.object_field(profile_value, "delete_after_ms"),
    ) {
    (Some(@canonical.Number(3600000.0)), Some(@canonical.Number(7200000.0))) =>
      (ConfiguredHttpsHost, false)
    (Some(@canonical.Number(86400000.0)), Some(@canonical.Number(172800000.0))) =>
      (StandardLocal, false)
    (Some(@canonical.Number(86400000.0)), Some(@canonical.Number(90000000.0))) =>
      (StandardLocal, true)
    _ => return Err(InvalidOriginal)
  }
  guard run_profile_wire(
      policy,
      retention_cid,
      metadata,
      clock,
      bootstrap,
      effect~,
    ) ==
    Ok(fields[2]) else {
    return Err(InvalidOriginal)
  }
  // This temporary value is used only for structural interval correspondence;
  // it is never returned as an admitted original dependency/profile.
  let profile : ClientLocalRunPolicyProfile = {
    wire: fields[2],
    result_policy_cid: policy,
    retention_contract_cid: retention_cid,
    metadata_retention_policy_cid: metadata,
    clock_contract_cid: clock,
    bootstrap,
    effect,
  }
  if local_run_policy_original_intervals(
      profile,
      retention,
      definition,
      fields[1],
    ) {
    Ok({ retention, project_source_selection, })
  } else {
    Err(InvalidOriginal)
  }
}
