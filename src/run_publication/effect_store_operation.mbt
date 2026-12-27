///|
pub(all) struct EffectStoreCommandRequest {
  relative_path : String
  components : Array[String]
  overwrite : Bool
  content_wire : String
  content_ref_cid : String
  content_cid : String
  content_byte_count : Int32
  canonical_request_cid : String
}

///|
/// Use the existing Project File STORE path restrictions for both the original
/// proposal and the saved operation. The path is always relative to the adopted Root.
fn effect_store_path_components(path : String) -> Array[String]? {
  guard !path.is_empty() &&
    !path.contains("\u{0000}") &&
    @scalar.utf8_length_within(path, 4096) is Some(_) else {
    return None
  }
  let components = []
  for part in path.split("/") {
    let name = part.to_owned()
    guard components.length() < 128 &&
      !name.is_empty() &&
      name != "." &&
      name != ".." &&
      name.to_lower() != ".actql-publication-owner.sqlite3" &&
      name.to_lower() != ".actql-publication-owner.sqlite3-journal" &&
      @scalar.utf8_length_within(name, 1024) is Some(_) else {
      return None
    }
    components.push(name)
  }
  Some(components)
}

///|
/// Only the original Command input supplies the path and Content. Preparing
/// this DATA does not issue a Reference, select a physical Root or grant a write.
pub fn prepare_effect_store_command_request(
  installation_cid : String,
  command_cid : String,
  target_wire : String,
  proposal_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> EffectStoreCommandRequest? {
  guard valid_contract_cid(installation_cid) &&
    valid_contract_cid(command_cid) &&
    parse_contract_wire(
      target_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
      data_keys=true,
    )
    is Ok(target) &&
    parse_contract_wire(
      proposal_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
      data_keys=true,
    )
    is Ok(proposal) &&
    @json.object_field_count(proposal) == Some(2) &&
    contract_string_from_value(proposal, "state") == Some("present") &&
    @json.object_field(proposal, "value") is Some(value) &&
    contract_string_from_value(value, "path") is Some(relative_path) &&
    effect_store_path_components(relative_path) is Some(components) &&
    @json.object_field(value, "content") is Some(content) &&
    contract_string_from_value(content, "$actql_ref") == Some("content") &&
    contract_string_from_value(content, "version") ==
    Some("actql-content-ref/0.1") &&
    contract_string_from_value(content, "content_ref_cid")
    is Some(content_ref_cid) &&
    valid_contract_cid(content_ref_cid) &&
    @json.object_field(content, "metadata") is Some(metadata) &&
    contract_string_from_value(metadata, "content_cid") is Some(content_cid) &&
    valid_contract_cid(content_cid) &&
    effect_store_byte_count(metadata, "size_bytes") is Some(content_byte_count) else {
    return None
  }
  let overwrite = match
    (@json.object_field(value, "overwrite"), @json.object_field_count(value)) {
    (None, Some(2)) => false
    (Some(@json.Bool(overwrite)), Some(3)) => overwrite
    _ => return None
  }
  try {
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    @encode.begin_object(writer)
    local_operation_text(writer, "binding", installation_cid)
    local_operation_text(writer, "command", command_cid)
    @encode.key(writer, "target")
    @json.emit_value(target, writer)
    @encode.key(writer, "value")
    @json.emit_value(value, writer)
    @encode.end_object(writer)
    let request = @encode.finish(writer)
    let content_wire = @json.stringify_value(
      content, max_wire_bytes, max_nodes, max_depth,
    )
    Some({
      relative_path,
      components,
      overwrite,
      content_wire,
      content_ref_cid,
      content_cid,
      content_byte_count,
      canonical_request_cid: "sha256:" + @sha.hex(@utf8.encode(request)),
    })
  } catch {
    _ => None
  }
}

///|
fn effect_store_byte_count(
  value : @json.CanonicalValue,
  key : String,
) -> Int32? {
  guard @json.object_field(value, key) is Some(@json.Number(count)) &&
    count >= 0 &&
    count <= 2147483647 &&
    count == count.to_int().to_double() else {
    return None
  }
  Some(count.to_int())
}

///|
#derive(Eq)
pub(all) struct EffectStoreOperationBinding {
  installation_cid : String
  root_cid : String
  authorization_context_cid : String
  account_configuration_cid : String
  resolution_cid : String
}

///|
#derive(Eq)
pub struct EffectStoreOperation {
  binding : EffectStoreOperationBinding
  run_definition_cid : String
  effect_preview_cid : String
  member_preview_cid : String
  row_preview_cid : String
  command_cid : String
  dispatch_entry_cid : String
  canonical_request_cid : String
  relative_path : String
  overwrite : Bool
  content_ref_cid : String
  content_cid : String
  content_byte_count : Int32
}

///|
pub fn prepare_effect_store_operation(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  binding : EffectStoreOperationBinding,
  dispatch_entry_cid : String,
  canonical_request_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectStoreOperation, EffectRowOutcomeIssue] {
  guard valid_contract_cid(binding.root_cid) &&
    valid_contract_cid(binding.account_configuration_cid) &&
    valid_contract_cid(binding.resolution_cid) &&
    valid_contract_cid(dispatch_entry_cid) &&
    effect_preview_member_kind(preview, member_index) == Some("command") &&
    effect_preview_member_source_binding_cid(preview, member_index) ==
    Some(binding.installation_cid) &&
    effect_preview_member_authority_scope_cid(preview, member_index) ==
    Some(binding.authorization_context_cid) &&
    effect_preview_member_identity(preview, member_index)
    is Some(member_preview_cid) &&
    effect_preview_ordered_row_identity(preview, member_index, row_index)
    is Some(row_preview_cid) &&
    effect_preview_member_resolved_contract_cid(preview, member_index)
    is Some(command_cid) &&
    effect_preview_ordered_row_correlation_wire(
      preview, member_index, row_index,
    )
    is Some(target_wire) &&
    effect_preview_ordered_row_intended_changes_wire(
      preview, member_index, row_index,
    )
    is Some(proposal_wire) &&
    prepare_effect_store_command_request(
      binding.installation_cid,
      command_cid,
      target_wire,
      proposal_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Some(original) &&
    !original.overwrite &&
    original.canonical_request_cid == canonical_request_cid else {
    return Err(ForeignRow)
  }
  Ok({
    binding,
    run_definition_cid: effect_preview_run_identity(preview),
    effect_preview_cid: effect_preview_semantic_identity(preview),
    member_preview_cid,
    row_preview_cid,
    command_cid,
    dispatch_entry_cid,
    canonical_request_cid,
    relative_path: original.relative_path,
    overwrite: original.overwrite,
    content_ref_cid: original.content_ref_cid,
    content_cid: original.content_cid,
    content_byte_count: original.content_byte_count,
  })
}

///|
/// Only the existing physical Writer and its confirmed no-replace operation
/// supply these facts. There is no evidence variant for an uncertain return.
pub(all) enum EffectStoreWriteEvidence {
  StorePublished(
    device~ : UInt64,
    inode~ : UInt64,
    size~ : Int64,
    physical_sha256~ : String,
  )
  StoreConflict
}

///|
pub struct EffectStoreOperationReceipt {
  operation : EffectStoreOperation
  contract : PublicationContract
  typed_outcome_wire : String
}

///|
fn effect_store_outcome_wire(published : Bool) -> String {
  if published {
    "{\"result\":{},\"state\":\"applied\"}"
  } else {
    "{\"error\":{\"code\":\"conflict\",\"message\":\"The destination already exists\"},\"state\":\"failed\"}"
  }
}

///|
pub fn prepare_effect_store_operation_receipt(
  operation : EffectStoreOperation,
  evidence : EffectStoreWriteEvidence,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectStoreOperationReceipt, EffectRowOutcomeIssue] {
  let published = match evidence {
    StorePublished(inode~, size~, physical_sha256~, ..) if inode != 0UL &&
      size == operation.content_byte_count.to_int64() &&
      "sha256:" + physical_sha256 == operation.content_cid => true
    StoreConflict if !operation.overwrite => false
    _ => return Err(ForeignResponse)
  }
  let typed_outcome_wire = effect_store_outcome_wire(published)
  guard parse_contract_wire(
      typed_outcome_wire, max_wire_bytes, max_nodes, max_depth,
    )
    is Ok(outcome) else {
    return Err(Encoding)
  }
  let body = try {
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    @encode.begin_object(writer)
    for
      (name, value) in [
        ("version", "actql-local-effect-operation-receipt/0.1"),
        ("run_definition_cid", operation.run_definition_cid),
        ("effect_preview_cid", operation.effect_preview_cid),
        ("effect_member_preview_cid", operation.member_preview_cid),
        ("row_preview_cid", operation.row_preview_cid),
        ("installation_cid", operation.binding.installation_cid),
        ("root_cid", operation.binding.root_cid),
        ("command_cid", operation.command_cid),
        ("canonical_request_cid", operation.canonical_request_cid),
        ("dispatch_entry_cid", operation.dispatch_entry_cid),
        (
          "authorization_context_cid",
          operation.binding.authorization_context_cid,
        ),
        (
          "account_configuration_cid",
          operation.binding.account_configuration_cid,
        ),
        ("resolution_cid", operation.binding.resolution_cid),
        ("backend_kind", "local_file_store"),
        ("operation_kind", "command"),
        ("relative_path", operation.relative_path),
        (
          "publication_status",
          if published {
            "acknowledged"
          } else {
            "conflict"
          },
        ),
        ("content_ref_cid", operation.content_ref_cid),
        ("content_cid", operation.content_cid),
        (
          "typed_outcome_cid",
          @json.cid_value(outcome, max_wire_bytes, max_nodes, max_depth),
        ),
      ] {
      local_operation_text(writer, name, value)
    }
    @encode.key(writer, "overwrite")
    @encode.bool_value(writer, operation.overwrite)
    @encode.key(writer, "content_byte_count")
    @encode.number_value(writer, operation.content_byte_count.to_double())
    if evidence is StorePublished(device~, inode~, size~, physical_sha256~) {
      @encode.key(writer, "replacement_byte_count")
      @encode.number_value(writer, size.to_double())
      @encode.key(writer, "replacement_generation")
      @encode.begin_object(writer)
      local_operation_text(writer, "device", device.to_string())
      local_operation_text(writer, "inode", inode.to_string())
      local_operation_text(writer, "size", size.to_string())
      @encode.end_object(writer)
      local_operation_text(
        writer, "replacement_physical_sha256", physical_sha256,
      )
    }
    @encode.key(writer, "typed_outcome")
    @json.emit_value(outcome, writer)
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(Encoding)
  }
  seal_publication_contract(
    "effect_local_operation_receipt", body, max_wire_bytes, max_nodes, max_depth,
  )
  .map_err(issue => Outcome(issue))
  .map(contract => { operation, contract, typed_outcome_wire, })
}

///|
pub fn effect_store_operation_receipt_wire(
  receipt : EffectStoreOperationReceipt,
) -> String {
  publication_contract_json(receipt.contract)
}

///|
/// A cold read checks the closed saved evidence. Matching file contents at
/// the destination cannot reconstruct the writer acknowledgment.
pub fn admit_saved_effect_store_operation_receipt(
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectStoreOperationReceipt, EffectRowOutcomeIssue] {
  let contract = match
    admit_publication_contract(
      "effect_local_operation_receipt", wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Outcome(issue))
  }
  let value = contract.value
  let text = field => contract_string_from_value(value, field)
  guard text("backend_kind") == Some("local_file_store") &&
    text("installation_cid") is Some(installation_cid) &&
    text("root_cid") is Some(root_cid) &&
    text("authorization_context_cid") is Some(authorization_context_cid) &&
    text("account_configuration_cid") is Some(account_configuration_cid) &&
    text("resolution_cid") is Some(resolution_cid) &&
    text("run_definition_cid") is Some(run_definition_cid) &&
    text("effect_preview_cid") is Some(effect_preview_cid) &&
    text("effect_member_preview_cid") is Some(member_preview_cid) &&
    text("row_preview_cid") is Some(row_preview_cid) &&
    text("command_cid") is Some(command_cid) &&
    text("dispatch_entry_cid") is Some(dispatch_entry_cid) &&
    text("canonical_request_cid") is Some(canonical_request_cid) &&
    text("relative_path") is Some(relative_path) &&
    effect_store_path_components(relative_path) is Some(_) &&
    @json.object_field(value, "overwrite") is Some(@json.Bool(overwrite)) &&
    text("content_ref_cid") is Some(content_ref_cid) &&
    text("content_cid") is Some(content_cid) &&
    effect_store_byte_count(value, "content_byte_count")
    is Some(content_byte_count) &&
    @json.object_field(value, "typed_outcome") is Some(outcome) else {
    return Err(ForeignResponse)
  }
  let published = text("publication_status") == Some("acknowledged")
  if published {
    guard @json.object_field(value, "replacement_generation")
      is Some(generation) &&
      contract_string_from_value(generation, "size") ==
      Some(content_byte_count.to_string()) &&
      contract_string_from_value(generation, "inode") != Some("0") &&
      effect_store_byte_count(value, "replacement_byte_count") ==
      Some(content_byte_count) &&
      text("replacement_physical_sha256").map(hash => "sha256:" + hash) ==
      Some(content_cid) else {
      return Err(ForeignResponse)
    }
  }
  let typed_outcome_wire = effect_store_outcome_wire(published)
  try {
    guard @json.stringify_value(outcome, max_wire_bytes, max_nodes, max_depth) ==
      typed_outcome_wire &&
      text("typed_outcome_cid") ==
      Some(@json.cid_value(outcome, max_wire_bytes, max_nodes, max_depth)) else {
      return Err(ForeignResponse)
    }
  } catch {
    _ => return Err(Encoding)
  }
  let operation : EffectStoreOperation = {
    binding: {
      installation_cid,
      root_cid,
      authorization_context_cid,
      account_configuration_cid,
      resolution_cid,
    },
    run_definition_cid,
    effect_preview_cid,
    member_preview_cid,
    row_preview_cid,
    command_cid,
    dispatch_entry_cid,
    canonical_request_cid,
    relative_path,
    overwrite,
    content_ref_cid,
    content_cid,
    content_byte_count,
  }
  Ok({ operation, contract, typed_outcome_wire, })
}

///|
pub fn issue_effect_row_outcome_receipt_from_store(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  dispatch_entry_cid : String,
  response : EffectStoreOperationReceipt,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, EffectRowOutcomeIssue] {
  let operation = response.operation
  guard prepare_effect_store_operation(
      preview,
      member_index,
      row_index,
      operation.binding,
      dispatch_entry_cid,
      operation.canonical_request_cid,
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Ok(expected) &&
    expected == operation &&
    parse_contract_wire(
      response.typed_outcome_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Ok(outcome) else {
    return Err(ForeignRow)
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
