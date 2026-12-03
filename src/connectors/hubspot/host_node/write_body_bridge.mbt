///|
/// Pure write DATA projection in the original provider runtime. Account,
/// credential, target, Preview and physical request Owners are not bypassed.
pub fn hubspot_prepare_write_body(
  catalog : @catalog.PropertyCatalog,
  names : Array[String],
  bytes : Bytes,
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
) -> Result[@catalog.WriteBody, @catalog.WriteBodyIssue] {
  @catalog.prepare_write_body(catalog, names, bytes, {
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
#export_name("hubspotWriteBodyPropertiesJson")
pub fn hubspot_write_body_properties_json(body : @catalog.WriteBody) -> String {
  @catalog.write_body_properties_json(body)
}

///|
#export_name("hubspotWriteBodyValueJson")
pub fn hubspot_write_body_value_json(body : @catalog.WriteBody) -> String {
  @catalog.write_body_value_json(body)
}

///|
pub fn hubspot_write_body_property_names(
  body : @catalog.WriteBody,
) -> Array[String] {
  @catalog.write_body_property_names(body)
}

///|
#export_name("hubspotRecheckWriteBody")
pub fn hubspot_recheck_write_body(
  body : @catalog.WriteBody,
  current : @catalog.PropertyCatalog,
  max_properties : Int32,
) -> Result[Unit, @catalog.PropertyIssue] {
  @catalog.recheck_write_body(body, current, max_properties)
}

///|
#export_name("hubspotPrepareWriteBody")
pub fn hubspot_prepare_write_body__js(
  js_arg_0 : @catalog.PropertyCatalog,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Bytes,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
) -> Result[@catalog.WriteBody, @catalog.WriteBodyIssue] {
  let js_boundary_export_result = hubspot_prepare_write_body(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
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
#export_name("hubspotWriteBodyPropertyNames")
pub fn hubspot_write_body_property_names__js(
  js_arg_0 : @catalog.WriteBody,
) -> FixedArray[String] {
  let js_boundary_export_result = hubspot_write_body_property_names(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}
