///|
/// Pure borrowed-string geometry for one actual full Relation restore plus
/// DeclarationJson export. The installing parent reserves this SAME opaque
/// quantity before invoking either constructor; this port performs neither.
pub fn client_program_relation_restore_construction_capacity(
  connector_id : String,
  registration : String,
  version : String,
  views_wire : String,
  resources : Array[String],
  resource_kinds : Array[String],
  schema_wires : Array[String],
  request_wires : Array[String?],
  facts_wires : Array[String?],
  acquisition_wires : Array[String?],
  identity_wires : Array[String?],
) -> @execution.ExecutionCapacity? {
  guard @client_row_source_host.relation_restore_construction_inventory(
      connector_id, registration, version, views_wire, resources, resource_kinds,
      schema_wires, request_wires, facts_wires, acquisition_wires, identity_wires,
    )
    is Some(retained) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace: {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
#export_name("clientProgramRelationRestoreConstructionCapacity")
pub fn client_program_relation_restore_construction_capacity__js(
  js_arg_0 : String,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : String,
  js_arg_4 : FixedArray[String],
  js_arg_5 : FixedArray[String],
  js_arg_6 : FixedArray[String],
  js_arg_7 : FixedArray[String?],
  js_arg_8 : FixedArray[String?],
  js_arg_9 : FixedArray[String?],
  js_arg_10 : FixedArray[String?],
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_relation_restore_construction_capacity(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    Array::from_fixed_array(js_arg_9),
    Array::from_fixed_array(js_arg_10),
  )
  js_boundary_export_result
}
