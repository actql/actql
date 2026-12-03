///|
#export_name("hubspotMappingSource")
pub fn hubspot_mapping_source(
  target : String,
  field : String,
  null_behavior : String,
) -> @catalog.MappingSource {
  { target, field, null_behavior, }
}

///|
pub fn hubspot_prepare_execution_mapping(
  catalog : @catalog.PropertyCatalog,
  connector_id : String,
  manifest_cid : String,
  resource : String,
  kind : Int32,
  key : String,
  fields : Array[String],
  sources : Array[@catalog.MappingSource],
  max_properties : Int32,
  max_fields : Int32,
  max_name_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@catalog.ExecutionMapping, @catalog.MappingIssue] {
  let operation = match (kind, key) {
    (0, "") => @catalog.Create
    (1, "id") => @catalog.Update
    (2, key) if !key.is_empty() && key != "id" => @catalog.Upsert(key)
    _ => return Err(@catalog.InvalidWrite)
  }
  @catalog.prepare_execution_mapping(
    catalog,
    connector_id,
    manifest_cid,
    resource,
    operation,
    fields,
    sources,
    {
      max_properties,
      max_fields,
      max_name_bytes,
      max_bytes,
      max_nodes,
      max_depth,
    },
  )
}

///|
#export_name("hubspotExecutionMappingRef")
pub fn hubspot_execution_mapping_ref(
  value : @catalog.ExecutionMapping,
) -> String {
  value.mapping_ref
}

///|
#export_name("hubspotExecutionMappingCid")
pub fn hubspot_execution_mapping_cid(
  value : @catalog.ExecutionMapping,
) -> String {
  value.mapping_cid
}

///|
#export_name("hubspotExecutionMappingBody")
pub fn hubspot_execution_mapping_body(
  value : @catalog.ExecutionMapping,
) -> String {
  @catalog.execution_mapping_body(value)
}

///|
pub fn hubspot_execution_mapping_fields(
  value : @catalog.ExecutionMapping,
) -> Array[String] {
  @catalog.execution_mapping_fields(value)
}

///|
#export_name("hubspotRecheckExecutionMapping")
pub fn hubspot_recheck_execution_mapping(
  value : @catalog.ExecutionMapping,
  current : @catalog.PropertyCatalog,
  max_properties : Int32,
) -> Result[Unit, @catalog.PropertyIssue] {
  @catalog.recheck_execution_mapping(value, current, max_properties)
}

///|
#export_name("hubspotPrepareExecutionWriteBody")
pub fn hubspot_prepare_execution_write_body(
  value : @catalog.ExecutionMapping,
  current : @catalog.PropertyCatalog,
  bytes : Bytes,
  max_properties : Int32,
  max_input_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_fields : Int32,
  max_name_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_comparison_work : Int32,
  max_output_bytes : Int32,
  max_output_nodes : Int32,
  max_output_depth : Int32,
) -> Result[@catalog.WriteBody, @catalog.MappingIssue] {
  @catalog.prepare_execution_write_body(value, current, bytes, max_properties, {
    max_input_bytes,
    max_nodes,
    max_depth,
    max_fields,
    max_name_bytes,
    max_value_nodes,
    max_value_text_bytes,
    max_comparison_work,
    max_output_bytes,
    max_output_nodes,
    max_output_depth,
  })
}

///|
#export_name("hubspotPrepareExecutionMapping")
pub fn hubspot_prepare_execution_mapping__js(
  js_arg_0 : @catalog.PropertyCatalog,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : String,
  js_arg_4 : Int32,
  js_arg_5 : String,
  js_arg_6 : FixedArray[String],
  js_arg_7 : FixedArray[@catalog.MappingSource],
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
) -> Result[@catalog.ExecutionMapping, @catalog.MappingIssue] {
  let js_boundary_export_result = hubspot_prepare_execution_mapping(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
  )
  js_boundary_export_result
}

///|
#export_name("hubspotExecutionMappingFields")
pub fn hubspot_execution_mapping_fields__js(
  js_arg_0 : @catalog.ExecutionMapping,
) -> FixedArray[String] {
  let js_boundary_export_result = hubspot_execution_mapping_fields(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}
