///|
/// The approved Resolution or the exact configuration that granted Allow.
/// Neither retained identity can authorize another dispatch.
#derive(Eq)
pub(all) enum EffectFileAuthority {
  FileResolution(String)
  FileAccountAllow(String)
}

///|
fn EffectFileAuthority::field(self : Self) -> (String, String) {
  match self {
    FileResolution(cid) => ("resolution_cid", cid)
    FileAccountAllow(cid) => ("account_configuration_cid", cid)
  }
}

///|
/// Original file-operation binding DATA. The Host checks current authority
/// before dispatch and before every physical replacement.
pub struct EffectFileOperation {
  kind : String
  effect_preview_cid : String
  member_preview_cid : String
  row_preview_cid : String
  installation_cid : String
  target_cid : String
  canonical_request_cid : String
  dispatch_entry_cid : String
  authorization_context_cid : String
  authority : EffectFileAuthority
  target_version_cid : String?
}

///|
/// A bounded byte/generation observation. Only the Native physical owner can
/// establish a replacement ACK; this pure constructor cannot do so.
struct EffectFileReplacementEvidence {
  physical_sha256 : String
  replacement : Bytes
  device : String
  inode : String
}

///|
pub struct EffectFileOperationReceipt {
  operation : EffectFileOperation
  evidence : EffectFileReplacementEvidence
  contract : PublicationContract
  typed_outcome_wire : String
}

///|
/// Borrow the same bytes that supplied the retained replacement digest.
pub fn EffectFileOperationReceipt::replacement_bytes(self : Self) -> Bytes {
  self.evidence.replacement
}

///|
/// Exact selected file location and original row selector, without DATA
/// normalization. Equal digests are not physical identity or authorization.
pub fn effect_file_target_cid(
  installation_cid : String,
  directory : String,
  name : String,
  resource : String,
  row_identity_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, EffectRowOutcomeIssue] {
  if !valid_contract_cid(installation_cid) ||
    directory.is_empty() ||
    name.is_empty() ||
    name.contains("/") ||
    name == "." ||
    name == ".." ||
    directory.length() > max_wire_bytes ||
    name.length() > max_wire_bytes ||
    resource.is_empty() ||
    resource.length() > max_wire_bytes ||
    row_identity_wire.length() > max_wire_bytes {
    return Err(ForeignRow)
  }
  let row = match
    parse_contract_wire(
      row_identity_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
      data_keys=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignRow)
  }
  try {
    if @json.stringify_value(row, max_wire_bytes, max_nodes, max_depth) !=
      row_identity_wire {
      return Err(ForeignRow)
    }
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    @encode.begin_object(writer)
    local_operation_text(writer, "backend_kind", "json_file")
    local_operation_text(writer, "directory", directory)
    local_operation_text(writer, "name", name)
    local_operation_text(writer, "installation_cid", installation_cid)
    local_operation_text(writer, "resource", resource)
    @encode.key(writer, "row_identity")
    @json.emit_value(row, writer)
    @encode.end_object(writer)
    let body = match
      parse_contract_wire(
        @encode.finish(writer),
        max_wire_bytes,
        max_nodes,
        max_depth,
        data_keys=true,
      ) {
      Ok(value) => value
      Err(_) => return Err(Encoding)
    }
    Ok(@json.cid_value(body, max_wire_bytes, max_nodes, max_depth))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// File Mock's allocated Text key from the checked CREATE occurrence data.
/// The original Run definition distinguishes identical independent invocations.
/// The key can be computed before provider requests and Preview are sealed.
pub fn effect_file_create_storage_key(
  run_definition_cid : String,
  installation_cid : String,
  effect_identity_cid : String,
  content_cid : String,
  occurrence : Int32,
) -> Result[String, EffectRowOutcomeIssue] {
  guard valid_contract_cid(run_definition_cid) &&
    valid_contract_cid(installation_cid) &&
    valid_contract_cid(effect_identity_cid) &&
    valid_contract_cid(content_cid) &&
    occurrence >= 0 else {
    return Err(ForeignRow)
  }
  // Four fixed-width CIDs, one bounded ordinal and a fixed domain.
  try {
    let hash = @encode.hashing_writer(512, 7, 1)
    @encode.begin_object(hash)
    local_operation_text(hash, "content_cid", content_cid)
    local_operation_text(hash, "effect_identity_cid", effect_identity_cid)
    local_operation_text(hash, "installation_cid", installation_cid)
    @encode.key(hash, "occurrence")
    @encode.number_value(hash, occurrence.to_double())
    local_operation_text(hash, "run_definition_cid", run_definition_cid)
    local_operation_text(hash, "version", "actql-mock-file-create-key/0.1")
    @encode.end_object(hash)
    Ok(@encode.finish_hash(hash))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Recover the same key from the original admitted Preview strictly as DATA.
/// The caller must separately own the original current claim to send a write.
pub fn effect_file_create_storage_key_from_preview(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  ordered_row_index : Int32,
  run_definition_cid : String,
  installation_cid : String,
) -> Result[String, EffectRowOutcomeIssue] {
  guard effect_preview_run_identity(preview) == run_definition_cid &&
    effect_preview_member_kind(preview, member_index) == Some("create") &&
    effect_preview_member_source_binding_cid(preview, member_index) ==
    Some(installation_cid) &&
    effect_preview_member_effect_identity_cid(preview, member_index)
    is Some(effect) &&
    effect_preview_ordered_row_correlation_wire(
      preview, member_index, ordered_row_index,
    )
    is Some(wire) &&
    parse_contract_wire(wire, 128, 3, 1, data_keys=true) is Ok(row) &&
    @json.object_field_count(row) == Some(2) &&
    @json.object_field(row, "content_cid") is Some(@json.String(content)) &&
    @json.object_field(row, "occurrence") is Some(@json.Number(index)) &&
    index >= 0.0 &&
    index <= 2147483647.0 &&
    index == index.to_int().to_double() else {
    return Err(ForeignRow)
  }
  effect_file_create_storage_key(
    run_definition_cid,
    installation_cid,
    effect,
    content,
    index.to_int(),
  )
}

///|
pub fn prepare_effect_file_operation(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  installation_cid : String,
  target_cid : String,
  canonical_request_cid : String,
  dispatch_entry_cid : String,
  authorization_context_cid : String,
  authority : EffectFileAuthority,
  target_version_cid : String,
) -> Result[EffectFileOperation, EffectRowOutcomeIssue] {
  for
    cid in [
      installation_cid,
      target_cid,
      canonical_request_cid,
      dispatch_entry_cid,
      authorization_context_cid,
      authority.field().1,
    ] {
    if !valid_contract_cid(cid) {
      return Err(InvalidDispatch)
    }
  }
  guard effect_preview_member_kind(preview, member_index)
    is Some("update" | "delete" | "create" | "upsert" as member_kind) else {
    return Err(ForeignRow)
  }
  let version = if target_version_cid.is_empty() {
    None
  } else if valid_contract_cid(target_version_cid) {
    Some(target_version_cid)
  } else {
    return Err(InvalidDispatch)
  }
  if (member_kind == "create" && version is Some(_)) ||
    ((member_kind == "update" || member_kind == "delete") && version is None) {
    return Err(InvalidDispatch)
  }
  guard effect_preview_member_identity(preview, member_index)
    is Some(member_preview_cid) &&
    // The caller and terminal reducer use the execution ordinal. Guard
    // storage uses the raw changes index; join them through the original CID.
    effect_preview_ordered_row_identity(preview, member_index, row_index)
    is Some(row_preview_cid) &&
    effect_preview_row_index(preview, member_index, row_preview_cid)
    is Some(raw_row_index) &&
    effect_preview_member_source_binding_cid(preview, member_index) ==
    Some(installation_cid) &&
    effect_preview_member_authority_scope_cid(preview, member_index) ==
    Some(authorization_context_cid) &&
    effect_preview_row_guard_version_cid(preview, member_index, raw_row_index) ==
    version else {
    return Err(ForeignRow)
  }
  // The receipt describes the physical file operation. For UPSERT the
  // admitted Preview row binds the branch, even on Saved readback.
  let kind = if member_kind == "upsert" {
    guard effect_preview_ordered_row_correlation_wire(
        preview, member_index, row_index,
      )
      is Some(selector) &&
      selector.has_prefix("[") else {
      return Err(ForeignRow)
    }
    match
      (
        preview.row_transitions
        .get(member_index)
        .bind(rows => rows.get(raw_row_index)),
        version,
      ) {
      (Some(state), None) if state == preview_row_absent_to_present => "create"
      (Some(state), Some(_)) if state == preview_row_present_to_present =>
        "update"
      _ => return Err(ForeignRow)
    }
  } else {
    member_kind
  }
  Ok({
    kind,
    effect_preview_cid: effect_preview_semantic_identity(preview),
    member_preview_cid,
    row_preview_cid,
    installation_cid,
    target_cid,
    canonical_request_cid,
    dispatch_entry_cid,
    authorization_context_cid,
    authority,
    target_version_cid: version,
  })
}

///|
fn file_generation_word_valid(value : String) -> Bool {
  protocol_string_pattern(value, 15)
}

///|
pub fn admit_effect_file_replacement_evidence(
  replacement : Bytes,
  device : String,
  inode : String,
  generation_size : Int64,
  max_replacement_bytes : Int32,
) -> Result[EffectFileReplacementEvidence, EffectRowOutcomeIssue] {
  if max_replacement_bytes < 1 ||
    replacement.length() > max_replacement_bytes ||
    !file_generation_word_valid(device) ||
    !file_generation_word_valid(inode) ||
    generation_size != replacement.length().to_int64() {
    return Err(ForeignResponse)
  }
  Ok({ physical_sha256: @sha.hex(replacement), replacement, device, inode, })
}

///|
fn file_operation_outcome(
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@json.CanonicalValue, EffectRowOutcomeIssue] {
  let value = match
    parse_effect_outcome_shape(wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(Outcome(issue))
  }
  if !(@json.object_field(value, "state") is Some(@json.String("applied"))) ||
    @json.object_field(value, "action") is Some(_) {
    return Err(ForeignResponse)
  }
  Ok(value)
}

///|
/// Pure receipt DATA, not a physical ACK or an atomic file+Journal COMMIT.
/// The Host must first retain the actual original replacement ACK, then commit
/// these exact bytes with their independent Journal custody witness. An
/// uncertain replacement/append permits neither an applied claim nor a resend.
pub fn prepare_effect_file_operation_receipt(
  operation : EffectFileOperation,
  evidence : EffectFileReplacementEvidence,
  typed_outcome_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectFileOperationReceipt, EffectRowOutcomeIssue] {
  let outcome = match
    file_operation_outcome(
      typed_outcome_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let body = try {
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    @encode.begin_object(writer)
    for
      (name, value) in [
        ("version", "actql-local-effect-operation-receipt/0.1"),
        ("backend_kind", "json_file"),
        ("operation_kind", operation.kind),
        ("replacement_status", "acknowledged"),
        ("effect_preview_cid", operation.effect_preview_cid),
        ("effect_member_preview_cid", operation.member_preview_cid),
        ("row_preview_cid", operation.row_preview_cid),
        ("installation_cid", operation.installation_cid),
        ("target_cid", operation.target_cid),
        ("canonical_request_cid", operation.canonical_request_cid),
        ("dispatch_entry_cid", operation.dispatch_entry_cid),
        ("authorization_context_cid", operation.authorization_context_cid),
        operation.authority.field(),
        ("replacement_physical_sha256", evidence.physical_sha256),
        (
          "typed_outcome_cid",
          @json.cid_value(outcome, max_wire_bytes, max_nodes, max_depth),
        ),
      ] {
      local_operation_text(writer, name, value)
    }
    if operation.target_version_cid is Some(version) {
      local_operation_text(writer, "target_version_cid", version)
    }
    @encode.key(writer, "replacement_byte_count")
    @encode.number_value(writer, evidence.replacement.length().to_double())
    @encode.key(writer, "replacement_generation")
    @encode.begin_object(writer)
    local_operation_text(writer, "device", evidence.device)
    local_operation_text(writer, "inode", evidence.inode)
    local_operation_text(
      writer,
      "size",
      evidence.replacement.length().to_string(),
    )
    @encode.end_object(writer)
    @encode.key(writer, "typed_outcome")
    @json.emit_value(outcome, writer)
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(Encoding)
  }
  let contract = match
    seal_publication_contract(
      "effect_local_operation_receipt", body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Outcome(issue))
  }
  Ok({ operation, evidence, contract, typed_outcome_wire, })
}

///|
/// Admit exact saved bytes against the original bounded replacement evidence.
/// A self-consistent receipt CID alone does not prove the bytes/generation.
pub fn admit_effect_file_operation_receipt(
  operation : EffectFileOperation,
  evidence : EffectFileReplacementEvidence,
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectFileOperationReceipt, EffectRowOutcomeIssue] {
  let contract = match
    admit_publication_contract(
      "effect_local_operation_receipt", wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Outcome(issue))
  }
  guard @json.object_field(contract.value, "typed_outcome") is Some(outcome) else {
    return Err(ForeignResponse)
  }
  let outcome_wire = @json.stringify_value(
    outcome, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(Encoding)
  }
  let expected = match
    prepare_effect_file_operation_receipt(
      operation, evidence, outcome_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if contract.wire != expected.contract.wire {
    return Err(ForeignResponse)
  }
  Ok(expected)
}

///|
pub fn effect_file_operation_receipt_wire(
  receipt : EffectFileOperationReceipt,
) -> String {
  publication_contract_json(receipt.contract)
}

///|
pub fn effect_file_operation_receipt_cid(
  receipt : EffectFileOperationReceipt,
) -> String {
  receipt.contract.identity
}

///|
pub fn issue_effect_row_outcome_receipt_from_file(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  dispatch_entry_cid : String,
  response : EffectFileOperationReceipt,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, EffectRowOutcomeIssue] {
  let operation = response.operation
  let expected = match
    prepare_effect_file_operation(
      preview,
      member_index,
      row_index,
      operation.installation_cid,
      operation.target_cid,
      operation.canonical_request_cid,
      dispatch_entry_cid,
      operation.authorization_context_cid,
      operation.authority,
      operation.target_version_cid.unwrap_or(""),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if operation.kind != expected.kind ||
    operation.effect_preview_cid != expected.effect_preview_cid ||
    operation.member_preview_cid != expected.member_preview_cid ||
    operation.row_preview_cid != expected.row_preview_cid ||
    operation.dispatch_entry_cid != dispatch_entry_cid {
    return Err(ForeignRow)
  }
  let outcome = match
    file_operation_outcome(
      response.typed_outcome_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The logical UPSERT result comes from the original approved physical
  // branch. The saved physical receipt cannot supply an action.
  let outcome = if effect_preview_member_kind(preview, member_index) ==
    Some("upsert") {
    guard file_upsert_outcome(outcome, expected.kind) is Some(value) else {
      return Err(ForeignResponse)
    }
    value
  } else {
    outcome
  }
  seal_effect_local_row_outcome(
    operation.effect_preview_cid,
    operation.member_preview_cid,
    operation.row_preview_cid,
    dispatch_entry_cid,
    response.contract,
    outcome,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn file_upsert_outcome(
  outcome : @json.CanonicalValue,
  physical_kind : String,
) -> @json.CanonicalValue? {
  let action = match physical_kind {
    "create" => "created"
    "update" => "updated"
    _ => return None
  }
  @json.object_with_string_field(outcome, "action", action)
}

///|
pub fn admit_effect_row_outcome_receipt_from_file(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  dispatch_entry_cid : String,
  response : EffectFileOperationReceipt,
  receipt_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, EffectRowOutcomeIssue] {
  let candidate = match
    admit_publication_contract(
      "effect_row_outcome_receipt", receipt_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Outcome(issue))
  }
  let expected = match
    issue_effect_row_outcome_receipt_from_file(
      preview, member_index, row_index, dispatch_entry_cid, response, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if candidate.wire != expected.wire {
    return Err(ForeignResponse)
  }
  Ok(candidate)
}

///|
/// Bounded saved response DATA only. The protected Journal must compare its
/// independent witness and original dispatch, context and authority. Row admission
/// separately checks the original Preview. This does not recreate physical IO.
pub fn admit_saved_effect_file_operation_receipt(
  wire : String,
  replacement : Bytes,
  max_replacement_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectFileOperationReceipt, EffectRowOutcomeIssue] {
  let contract = match
    admit_publication_contract(
      "effect_local_operation_receipt", wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Outcome(issue))
  }
  let value = contract.value
  fn text(value : @json.CanonicalValue, key : String) -> String? {
    match @json.object_field(value, key) {
      Some(@json.String(text)) => Some(text)
      _ => None
    }
  }
  let authority : EffectFileAuthority = match
    (
      @json.object_field(value, "resolution_cid"),
      @json.object_field(value, "account_configuration_cid"),
    ) {
    (Some(@json.String(cid)), None) => FileResolution(cid)
    (None, Some(@json.String(cid))) => FileAccountAllow(cid)
    _ => return Err(ForeignResponse)
  }
  let version = text(value, "target_version_cid")
  let kind = match text(value, "operation_kind") {
    Some("update") if version is Some(_) => "update"
    Some("delete") if version is Some(_) => "delete"
    Some("create") if @json.object_field(value, "target_version_cid") is None =>
      "create"
    _ => return Err(ForeignResponse)
  }
  guard text(value, "backend_kind") == Some("json_file") &&
    text(value, "effect_preview_cid") is Some(effect_preview_cid) &&
    text(value, "effect_member_preview_cid") is Some(member_preview_cid) &&
    text(value, "row_preview_cid") is Some(row_preview_cid) &&
    text(value, "installation_cid") is Some(installation_cid) &&
    text(value, "target_cid") is Some(target_cid) &&
    text(value, "canonical_request_cid") is Some(canonical_request_cid) &&
    text(value, "dispatch_entry_cid") is Some(dispatch_entry_cid) &&
    text(value, "authorization_context_cid") is Some(authorization_context_cid) &&
    @json.object_field(value, "replacement_generation") is Some(generation) &&
    text(generation, "device") is Some(device) &&
    text(generation, "inode") is Some(inode) &&
    text(generation, "size") == Some(replacement.length().to_string()) &&
    @json.object_field(value, "typed_outcome") is Some(outcome) else {
    return Err(ForeignResponse)
  }
  let evidence = match
    admit_effect_file_replacement_evidence(
      replacement,
      device,
      inode,
      replacement.length().to_int64(),
      max_replacement_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let count_matches = match
    @json.object_field(value, "replacement_byte_count") {
    Some(@json.Number(count)) =>
      count == evidence.replacement.length().to_double()
    _ => false
  }
  let outcome_cid = @json.cid_value(
    outcome, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(Encoding)
  }
  if !count_matches ||
    text(value, "replacement_physical_sha256") != Some(evidence.physical_sha256) ||
    text(value, "typed_outcome_cid") != Some(outcome_cid) {
    return Err(ForeignResponse)
  }
  let typed_outcome_wire = @json.stringify_value(
    outcome, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(Encoding)
  }
  let operation : EffectFileOperation = {
    kind,
    effect_preview_cid,
    member_preview_cid,
    row_preview_cid,
    installation_cid,
    target_cid,
    canonical_request_cid,
    dispatch_entry_cid,
    authorization_context_cid,
    authority,
    target_version_cid: version,
  }
  Ok({ operation, evidence, contract, typed_outcome_wire, })
}

///|
/// Confirm the stored receipt's exact linkage to this already bound response.
pub fn confirm_saved_effect_file_outcome(
  response : EffectFileOperationReceipt,
  wire : String,
  identity : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  match saved_effect_file_outcome(response, max_bytes, max_nodes, max_depth) {
    Some(expected) =>
      expected.identity == identity && expected.wire == Some(wire)
    None => false
  }
}

///|
/// A cold custody read has the physical operation and the sealed row digest.
/// Publication also has the original Preview and must match its logical kind.
pub fn saved_effect_file_outcome_matches(
  response : EffectFileOperationReceipt,
  identity : String,
  preview : EffectPreviewIdentity?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  let operation = response.operation
  if preview is Some(preview) {
    for member_index in 0..<effect_preview_member_count(preview) {
      if effect_preview_member_identity(preview, member_index) !=
        Some(operation.member_preview_cid) {
        continue
      }
      guard effect_preview_row_count(preview, member_index) is Some(count) else {
        return false
      }
      for ordinal in 0..<count {
        if effect_preview_ordered_row_identity(preview, member_index, ordinal) ==
          Some(operation.row_preview_cid) {
          return issue_effect_row_outcome_receipt_from_file(
              preview,
              member_index,
              ordinal,
              operation.dispatch_entry_cid,
              response,
              max_bytes,
              max_nodes,
              max_depth,
            )
            is Ok(expected) &&
            expected.identity == identity
        }
      }
      return false
    }
    return false
  }
  // Both the ordinary and logical UPSERT receipts bind the same physical
  // receipt. Only UPSERT adds the action derived from the physical branch.
  fn matches(upsert : Bool) -> Bool {
    saved_effect_file_outcome(
      response,
      max_bytes,
      max_nodes,
      max_depth,
      upsert~,
    )
    is Some(expected) &&
    expected.identity == identity
  }
  matches(false) || (operation.kind is ("create" | "update") && matches(true))
}

///|
fn saved_effect_file_outcome(
  response : EffectFileOperationReceipt,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  upsert~ : Bool = false,
) -> PublicationContract? {
  guard @json.object_field(response.contract.value, "typed_outcome")
    is Some(outcome) else {
    return None
  }
  let operation = response.operation
  let outcome = if upsert {
    guard file_upsert_outcome(outcome, operation.kind) is Some(value) else {
      return None
    }
    value
  } else {
    outcome
  }
  match
    seal_effect_local_row_outcome(
      operation.effect_preview_cid,
      operation.member_preview_cid,
      operation.row_preview_cid,
      operation.dispatch_entry_cid,
      response.contract,
      outcome,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(expected) if effect_row_outcome_receipt_terminal_state(expected) ==
      Some("applied") => Some(expected)
    _ => None
  }
}

///|
/// The final stored receipt must name the Checkpoint's exact Preview and the
/// captured run addressed by the same observed index.
pub fn saved_file_final_receipt_matches(
  receipt : PublicationContract,
  preview : String,
  captured : String,
) -> Bool {
  receipt.name == "run_receipt" &&
  contract_string(receipt, "effect_preview_cid") == Some(preview) &&
  contract_string(receipt, "effect_set_apply_receipt_cid").map(
    valid_contract_cid,
  ) ==
  Some(true) &&
  contract_string(receipt, "captured_run_cid") == Some(captured)
}
