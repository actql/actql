///|
pub fn hubspot_prepare_record_read(
  catalog : @catalog.PropertyCatalog,
  targets : Array[@catalog.RecordTarget],
  names : Array[String],
  max_rows : Int32,
  max_properties : Int32,
  max_columns : Int32,
  max_request_bytes : Int32,
  max_request_nodes : Int32,
  max_request_depth : Int32,
) -> Result[@catalog.RecordReadRequest, @catalog.RecordReadIssue] {
  @catalog.prepare_record_read_request(catalog, targets, names, {
    max_rows,
    max_properties,
    max_columns,
    max_request_bytes,
    max_request_nodes,
    max_request_depth,
  })
}

///|
#export_name("hubspotRecordReadBody")
pub fn hubspot_record_read_body(request : @catalog.RecordReadRequest) -> String {
  @catalog.record_read_request_body(request)
}

///|
#export_name("hubspotRecordReadObjectType")
pub fn hubspot_record_read_object_type(
  request : @catalog.RecordReadRequest,
) -> String {
  @catalog.record_read_request_object_type(request)
}

///|
#export_name("hubspotRecheckRecordReadRequest")
pub fn hubspot_recheck_record_read_request(
  request : @catalog.RecordReadRequest,
  current : @catalog.PropertyCatalog,
  max_properties : Int32,
) -> Result[Unit, @catalog.PropertyIssue] {
  @catalog.recheck_record_read_request(request, current, max_properties)
}

///|
#export_name("hubspotProjectRecordRead")
pub fn hubspot_project_record_read(
  request : @catalog.RecordReadRequest,
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_columns : Int32,
  max_cursor_units : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_output_bytes : Int32,
  max_output_nodes : Int32,
  max_output_depth : Int32,
) -> Result[@catalog.RecordReadObservation, @catalog.RecordReadIssue] {
  @catalog.project_record_read_observation(
    request,
    bytes,
    {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows,
      max_columns,
      max_cursor_units,
      max_value_nodes,
      max_value_text_bytes,
    },
    max_output_bytes,
    max_output_nodes,
    max_output_depth,
  )
}

///|
#export_name("hubspotRecordReadWire")
pub fn hubspot_record_read_wire(
  observation : @catalog.RecordReadObservation,
) -> String {
  @catalog.record_read_observation_wire(observation)
}

///|
#export_name("hubspotRecheckRecordRead")
pub fn hubspot_recheck_record_read(
  original : @catalog.RecordReadObservation,
  current : @catalog.RecordReadObservation,
  max_properties : Int32,
  max_comparison_work : Int32,
) -> Result[Unit, @catalog.RecordReadIssue] {
  @catalog.recheck_record_read_observation(
    original, current, max_properties, max_comparison_work,
  )
}

///|
#export_name("hubspotPrepareRecordRead")
pub fn hubspot_prepare_record_read__js(
  js_arg_0 : @catalog.PropertyCatalog,
  js_arg_1 : FixedArray[@catalog.RecordTarget],
  js_arg_2 : FixedArray[String],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
) -> Result[@catalog.RecordReadRequest, @catalog.RecordReadIssue] {
  let js_boundary_export_result = hubspot_prepare_record_read(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
  )
  js_boundary_export_result
}
