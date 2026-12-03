///|
// One DATA original shared by all explicitly declared physical relations.
#export_name("clientProgramRelationAdmitDocument")
pub fn client_program_relation_admit_document(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_work : Int32,
) -> Result[
  @client_row_source_host.RelationDocument,
  @client_row_source_host.RowSourceIssue,
] {
  @client_row_source_host.admit_relation_document(
    bytes,
    { max_bytes, max_nodes, max_depth, max_rows, },
    max_work,
  )
}

///|
pub fn client_program_relation_project_target_document(
  original : @client_row_source_host.RelationDocument,
  declaration : @client_row_source_host.RowDeclaration,
  resource : String,
  items_path : Array[String],
  key_path : Array[String],
  primary_identity : String?,
  prepared_key : @client_row_source_host.RelationDocumentPreparedKey?,
  writable_fields : Array[String],
) -> Result[
  @client_row_source_host.RelationTargetDocument,
  @client_row_source_host.RowSourceIssue,
] {
  @client_row_source_host.project_relation_target_document_from_catalog_key(
    original,
    declaration,
    resource,
    items_path,
    Some(key_path),
    primary_identity,
    prepared_key,
    writable_fields,
  )
}

///|
/// Quote metadata from the original declaration before building a key layout.
#export_name("clientProgramRelationFileKeyMetadataCapacity")
pub fn client_program_relation_file_key_metadata_capacity(
  original : @execution.ExecutionCapacity,
  declaration : @client_row_source_host.RowDeclaration,
  resource : String,
  width : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
) -> Result[@execution.ExecutionCapacity, @resources.PreparationCapacityIssue] {
  guard @client_row_source_host.relation_document_key_metadata_capacity(
      declaration,
      resource,
      { max_bytes, max_nodes, max_depth, max_rows, },
      width,
    )
    is Some(key) &&
    @execution.add_execution_capacity(original, key) is Some(composed) else {
    return Err(@resources.InvalidExtent)
  }
  Ok(composed)
}

///|
/// Return the opaque optional layout for the existing projection bridge.
pub fn client_program_relation_prepare_file_key(
  declaration : @client_row_source_host.RowDeclaration,
  resource : String,
  fields : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
) -> Result[
  @client_row_source_host.RelationDocumentPreparedKey?,
  @client_row_source_host.RowMappingIssue,
] {
  @client_row_source_host.prepare_relation_document_key_contract(
    declaration,
    resource,
    fields,
    { max_bytes, max_nodes, max_depth, max_rows, },
  ).map(key => Some(key))
}

///|
// Cumulative observation DATA: bytes/nodes/depth/text, attempts/projections,
// rows/cells and remaining work. This is not a pre-I/O capacity quotation.

pub fn client_program_relation_document_usage(
  original : @client_row_source_host.RelationDocument,
) -> Array[Int64]? {
  @client_row_source_host.relation_document_usage(original).map(usage => {
    [
      usage.raw_bytes.to_int64(),
      usage.raw_nodes.to_int64(),
      usage.raw_depth.to_int64(),
      usage.raw_text_bytes.to_int64(),
      usage.projection_attempts.to_int64(),
      usage.projections.to_int64(),
      usage.projected_rows,
      usage.projected_cells,
      usage.remaining_work.to_int64(),
    ]
  })
}

///|
// Shared relation-document DATA codec. Installation, grants, physical backing,
// conditional writes and cleanup stay with the existing Host owners.

pub fn client_program_relation_admit_target_document(
  declaration : @client_row_source_host.RowDeclaration,
  resource : String,
  items_path : Array[String],
  key_path : Array[String],
  primary_identity : String,
  writable_fields : Array[String],
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_work : Int32,
) -> Result[
  @client_row_source_host.RelationTargetDocument,
  @client_row_source_host.RowSourceIssue,
] {
  @client_row_source_host.admit_relation_target_document(
    declaration,
    resource,
    items_path,
    Some(key_path),
    primary_identity,
    writable_fields,
    bytes,
    { max_bytes, max_nodes, max_depth, max_rows, },
    max_work,
  )
}

///|
#export_name("clientProgramRelationObserveTarget")
pub fn client_program_relation_observe_target(
  document : @client_row_source_host.RelationTargetDocument,
  declaration : @client_row_source_host.RowDeclaration,
  identity : String,
) -> Result[
  @client_row_source_host.RelationTargetRow,
  @client_row_source_host.RowSourceIssue,
] {
  @client_row_source_host.observe_relation_target_from_catalog_key(
    document, declaration, identity,
  )
}

///|
pub fn client_program_relation_find_ordered_target(
  document : @client_row_source_host.RelationTargetDocument,
  declaration : @client_row_source_host.RowDeclaration,
  identity : String,
) -> Result[
  Array[@client_row_source_host.RelationTargetRow],
  @client_row_source_host.RowSourceIssue,
] {
  @client_row_source_host.find_relation_target_from_catalog_key(
    document, declaration, identity,
  ).map(found => {
    match found {
      Some(row) => [row]
      None => []
    }
  })
}

///|
#export_name("clientProgramRelationTargetBefore")
pub fn client_program_relation_target_before(
  row : @client_row_source_host.RelationTargetRow,
) -> String? {
  @client_row_source_host.relation_target_before(row)
}

///|
#export_name("clientProgramRelationTargetVersion")
pub fn client_program_relation_target_version(
  row : @client_row_source_host.RelationTargetRow,
) -> String? {
  @client_row_source_host.relation_target_version(row)
}

///|
#export_name("clientProgramRelationTargetText")
pub fn client_program_relation_target_text(
  row : @client_row_source_host.RelationTargetRow,
  field : String,
) -> String? {
  @client_row_source_host.relation_target_text(row, field)
}

///|
#export_name("clientProgramRelationTargetTextBytes")
pub fn client_program_relation_target_text_bytes(
  row : @client_row_source_host.RelationTargetRow,
  field : String,
) -> Bytes? {
  @client_row_source_host.relation_target_text_bytes(row, field)
}

///|
#export_name("clientProgramRelationPrepareTargetUpdate")
pub fn client_program_relation_prepare_target_update(
  document : @client_row_source_host.RelationTargetDocument,
  row : @client_row_source_host.RelationTargetRow,
  expected_version : String,
  value_wire : String,
  max_work : Int32,
) -> Result[Bytes, @client_row_source_host.RowSourceIssue] {
  @client_row_source_host.prepare_relation_target_update(
    document, row, expected_version, value_wire, max_work,
  )
}

///|
#export_name("clientProgramRelationPrepareTargetDelete")
pub fn client_program_relation_prepare_target_delete(
  document : @client_row_source_host.RelationTargetDocument,
  row : @client_row_source_host.RelationTargetRow,
  expected_version : String,
  max_work : Int32,
) -> Result[Bytes, @client_row_source_host.RowSourceIssue] {
  @client_row_source_host.prepare_relation_target_delete(
    document, row, expected_version, max_work,
  )
}

///|
#export_name("clientProgramRelationPrepareInsertContract")
pub fn client_program_relation_prepare_insert_contract(
  declaration : @client_row_source_host.RowDeclaration,
  resource : String,
  primary_identity : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
) -> Result[
  @client_row_source_host.RelationDocumentPreparedContract,
  @client_row_source_host.RowMappingIssue,
] {
  @client_row_source_host.prepare_relation_document_contract(
    declaration,
    resource,
    primary_identity,
    { max_bytes, max_nodes, max_depth, max_rows, },
  )
}

///|
pub fn client_program_relation_prepare_target_insert(
  original : @client_row_source_host.RelationDocument,
  prepared : @client_row_source_host.RelationDocumentPreparedContract,
  items_path : Array[String],
  key_path : Array[String],
  identity : String,
  mapped_wire : String,
) -> Result[Bytes, @client_row_source_host.RowSourceIssue] {
  @client_row_source_host.prepare_relation_target_insert(
    original,
    prepared,
    items_path,
    Some(key_path),
    identity,
    mapped_wire,
  )
}

///|
pub fn client_program_relation_prepare_ordered_target_insert(
  original : @client_row_source_host.RelationDocument,
  prepared : @client_row_source_host.RelationDocumentPreparedKey?,
  items_path : Array[String],
  key_path : Array[String],
  identity : String,
  mapped_wire : String,
) -> Result[Bytes, @client_row_source_host.RowSourceIssue] {
  guard prepared is Some(key) else { return Err(InvalidInputSchema) }
  @client_row_source_host.prepare_relation_target_insert_with_key(
    original,
    key,
    items_path,
    Some(key_path),
    identity,
    mapped_wire,
  )
}

///|
#export_name("clientProgramRelationInsertWorkspaceCapacity")
pub fn client_program_relation_insert_workspace_capacity(
  prepared : @client_row_source_host.RelationDocumentPreparedContract,
  items_path_depth : Int32,
  original_bytes : Int32,
  mapped_utf16 : Int32,
) -> Result[
  @execution.ExecutionCapacity,
  @client_row_source_host.RowSourceIssue,
] {
  guard @client_row_source_host.relation_target_insert_workspace_inventory(
      prepared, items_path_depth, original_bytes, mapped_utf16,
    )
    is Some(inventory) &&
    @execution.preparation_representation_cost(inventory) is Some(bytes) &&
    @execution.execution_capacity(0L, bytes) is Some(capacity) else {
    return Err(InvalidPage)
  }
  Ok(capacity)
}

///|
/// Quote the additional ordered probe and optional insertion while the
/// original document and its ordinary projection are funded separately.
#export_name("clientProgramRelationOrderedMutationWorkspaceCapacity")
pub fn client_program_relation_ordered_mutation_workspace_capacity(
  prepared : @client_row_source_host.RelationDocumentPreparedKey?,
  items_path_depth : Int32,
  original_bytes : Int32,
  key_utf16 : Int32,
  mapped_utf16 : Int32?,
) -> Result[
  @execution.ExecutionCapacity,
  @client_row_source_host.RowSourceIssue,
] {
  guard prepared is Some(key) &&
    @client_row_source_host.relation_target_key_wire_workspace_inventory(
      key, key_utf16,
    )
    is Some(probe) else {
    return Err(InvalidPage)
  }
  let units = match mapped_utf16 {
    None => probe
    Some(mapped_utf16) => {
      guard @client_row_source_host.relation_target_ordered_insert_workspace_inventory(
          key, items_path_depth, original_bytes, mapped_utf16,
        )
        is Some(insert) &&
        @execution.compose_preparation_representation([probe, insert])
        is Some(combined) else {
        return Err(InvalidPage)
      }
      combined
    }
  }
  guard @execution.preparation_representation_cost(units) is Some(bytes) &&
    @execution.execution_capacity(0L, bytes) is Some(capacity) else {
    return Err(InvalidPage)
  }
  Ok(capacity)
}

///|
#export_name("clientProgramEffectFileCreateStorageKey")
pub fn client_program_effect_file_create_storage_key(
  run_definition_cid : String,
  installation_cid : String,
  effect_identity_cid : String,
  content_cid : String,
  occurrence : Int32,
) -> Result[String, @publication.EffectRowOutcomeIssue] {
  @publication.effect_file_create_storage_key(
    run_definition_cid, installation_cid, effect_identity_cid, content_cid, occurrence,
  )
}

///|
#export_name("clientProgramRelationAcceptChargedDocument")
pub fn client_program_relation_accept_charged_document(
  run : @client_row_source_host.RowRun,
  charge : @client_row_source_host.RowPageCharge,
  acquisition : @client_row_source_host.RowAcquisition,
  document : @client_row_source_host.RelationTargetDocument,
  max_work : Int32,
) -> Result[Int32, @client_row_source_host.RowHostIssue] {
  @client_row_source_host.accept_charged_relation_document(
    run, charge, acquisition, document, max_work,
  )
}

///|
#export_name("clientProgramRelationAcceptChargedInputDocument")
pub fn client_program_relation_accept_charged_input_document(
  run : @client_row_source_host.RowRun,
  charge : @client_row_source_host.RowPageCharge,
  acquisition : @client_row_source_host.RowInputAcquisition,
  document : @client_row_source_host.RelationTargetDocument,
  max_work : Int32,
) -> Result[Int32, @client_row_source_host.RowHostIssue] {
  @client_row_source_host.accept_charged_relation_input_document(
    run, charge, acquisition, document, max_work,
  )
}

///|
#export_name("clientProgramRelationTargetRowCount")
pub fn client_program_relation_target_row_count(
  document : @client_row_source_host.RelationTargetDocument,
) -> Int32? {
  @client_row_source_host.relation_target_row_count(document)
}

///|
#export_name("clientProgramRelationTargetRowIdentity")
pub fn client_program_relation_target_row_identity(
  document : @client_row_source_host.RelationTargetDocument,
  index : Int32,
) -> String? {
  @client_row_source_host.relation_target_row_identity(document, index)
}

///|
#export_name("clientProgramRelationProjectTargetDocument")
pub fn client_program_relation_project_target_document__js(
  js_arg_0 : @client_row_source_host.RelationDocument,
  js_arg_1 : @client_row_source_host.RowDeclaration,
  js_arg_2 : String,
  js_arg_3 : FixedArray[String],
  js_arg_4 : FixedArray[String],
  js_arg_5 : String?,
  js_arg_6 : @client_row_source_host.RelationDocumentPreparedKey?,
  js_arg_7 : FixedArray[String],
) -> Result[
  @client_row_source_host.RelationTargetDocument,
  @client_row_source_host.RowSourceIssue,
] {
  let js_boundary_export_result = client_program_relation_project_target_document(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    Array::from_fixed_array(js_arg_4),
    js_arg_5,
    js_arg_6,
    Array::from_fixed_array(js_arg_7),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRelationPrepareFileKey")
pub fn client_program_relation_prepare_file_key__js(
  js_arg_0 : @client_row_source_host.RowDeclaration,
  js_arg_1 : String,
  js_arg_2 : FixedArray[String],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> Result[
  @client_row_source_host.RelationDocumentPreparedKey?,
  @client_row_source_host.RowMappingIssue,
] {
  let js_boundary_export_result = client_program_relation_prepare_file_key(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRelationDocumentUsage")
pub fn client_program_relation_document_usage__js(
  js_arg_0 : @client_row_source_host.RelationDocument,
) -> FixedArray[Int64]? {
  let js_boundary_export_result = client_program_relation_document_usage(
    js_arg_0,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}

///|
#export_name("clientProgramRelationAdmitTargetDocument")
pub fn client_program_relation_admit_target_document__js(
  js_arg_0 : @client_row_source_host.RowDeclaration,
  js_arg_1 : String,
  js_arg_2 : FixedArray[String],
  js_arg_3 : FixedArray[String],
  js_arg_4 : String,
  js_arg_5 : FixedArray[String],
  js_arg_6 : Bytes,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
) -> Result[
  @client_row_source_host.RelationTargetDocument,
  @client_row_source_host.RowSourceIssue,
] {
  let js_boundary_export_result = client_program_relation_admit_target_document(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRelationFindOrderedTarget")
pub fn client_program_relation_find_ordered_target__js(
  js_arg_0 : @client_row_source_host.RelationTargetDocument,
  js_arg_1 : @client_row_source_host.RowDeclaration,
  js_arg_2 : String,
) -> Result[
  FixedArray[@client_row_source_host.RelationTargetRow],
  @client_row_source_host.RowSourceIssue,
] {
  let js_boundary_export_result = client_program_relation_find_ordered_target(
    js_arg_0, js_arg_1, js_arg_2,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramRelationPrepareTargetInsert")
pub fn client_program_relation_prepare_target_insert__js(
  js_arg_0 : @client_row_source_host.RelationDocument,
  js_arg_1 : @client_row_source_host.RelationDocumentPreparedContract,
  js_arg_2 : FixedArray[String],
  js_arg_3 : FixedArray[String],
  js_arg_4 : String,
  js_arg_5 : String,
) -> Result[Bytes, @client_row_source_host.RowSourceIssue] {
  let js_boundary_export_result = client_program_relation_prepare_target_insert(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRelationPrepareOrderedTargetInsert")
pub fn client_program_relation_prepare_ordered_target_insert__js(
  js_arg_0 : @client_row_source_host.RelationDocument,
  js_arg_1 : @client_row_source_host.RelationDocumentPreparedKey?,
  js_arg_2 : FixedArray[String],
  js_arg_3 : FixedArray[String],
  js_arg_4 : String,
  js_arg_5 : String,
) -> Result[Bytes, @client_row_source_host.RowSourceIssue] {
  let js_boundary_export_result = client_program_relation_prepare_ordered_target_insert(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
  )
  js_boundary_export_result
}
