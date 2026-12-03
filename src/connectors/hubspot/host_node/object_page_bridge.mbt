///|
/// Pure observations remain in their original HubSpot runtime. The Site sends
/// requests and owns current/credential checks; only typed row DATA crosses
/// into the independently admitted Common RowRun.
#export_name("hubspotProjectProperties")
pub fn hubspot_project_properties(
  bytes : Bytes,
  original_object_type : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_properties : Int32,
  max_name_units : Int32,
) -> Result[@catalog.PropertyCatalog, @catalog.PropertyIssue] {
  @catalog.project_properties(bytes, original_object_type, {
    max_bytes,
    max_nodes,
    max_depth,
    max_properties,
    max_name_units,
  })
}

///|
#export_name("hubspotPreparePropertyResponseSource")
pub fn hubspot_prepare_property_response_source(
  bytes : Bytes,
  path : String,
  object_type : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_properties : Int32,
  max_name_units : Int32,
) -> Result[@catalog.PropertyResponseSource, @catalog.PropertyIssue] {
  @catalog.prepare_property_response_source(bytes, path, object_type, {
    max_bytes,
    max_nodes,
    max_depth,
    max_properties,
    max_name_units,
  })
}

///|
pub fn hubspot_property_response_source_geometry_data(
  prepared : Result[@catalog.PropertyResponseSource, @catalog.PropertyIssue],
) -> Array[Int32] {
  @catalog.property_response_source_geometry_data(prepared)
}

///|
#export_name("hubspotConsumePropertyResponseSource")
pub fn hubspot_consume_property_response_source(
  prepared : Result[@catalog.PropertyResponseSource, @catalog.PropertyIssue],
  path : String,
  bytes : Bytes,
) -> Result[@catalog.PropertyCatalog, @catalog.PropertyIssue] {
  @catalog.consume_property_response_source(prepared, path, bytes)
}

///|
#export_name("hubspotRetirePropertyResponseSource")
pub fn hubspot_retire_property_response_source(
  prepared : Result[@catalog.PropertyResponseSource, @catalog.PropertyIssue],
) -> Unit {
  @catalog.retire_property_response_source(prepared)
}

///|
#export_name("hubspotRecheckPropertyCatalog")
pub fn hubspot_recheck_property_catalog(
  original : @catalog.PropertyCatalog,
  current : @catalog.PropertyCatalog,
  max_properties : Int32,
) -> Result[Unit, @catalog.PropertyIssue] {
  @catalog.recheck_property_catalog(original, current, max_properties)
}

///|
#export_name("hubspotPropertyCatalogObjectType")
pub fn hubspot_property_catalog_object_type(
  catalog : @catalog.PropertyCatalog,
) -> String {
  catalog.object_type
}

///|
pub fn hubspot_project_object_page(
  bytes : Bytes,
  catalog : @catalog.PropertyCatalog,
  names : Array[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_columns : Int32,
  max_cursor_units : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
) -> Result[@catalog.ObjectPage, @catalog.ObjectPageIssue] {
  @catalog.project_object_page(bytes, catalog, names, {
    max_bytes,
    max_nodes,
    max_depth,
    max_rows,
    max_columns,
    max_cursor_units,
    max_value_nodes,
    max_value_text_bytes,
  })
}

///|
#export_name("hubspotObjectPageRowsWire")
pub fn hubspot_object_page_rows_wire(
  page : @catalog.ObjectPage,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.ObjectPageIssue] {
  @catalog.encode_object_page_rows(page, max_bytes, max_nodes, max_depth)
}

///|
#export_name("hubspotObjectPageProgress")
pub fn hubspot_object_page_progress(
  page : @catalog.ObjectPage,
) -> (Int32, String) {
  // The page codec rejects empty cursors. Only an exhausted page projects "".
  (@catalog.object_page_row_count(page), page.next_after.unwrap_or(""))
}

///|
#export_name("hubspotPropertyResponseSourceGeometryData")
pub fn hubspot_property_response_source_geometry_data__js(
  js_arg_0 : Result[@catalog.PropertyResponseSource, @catalog.PropertyIssue],
) -> FixedArray[Int32] {
  let js_boundary_export_result = hubspot_property_response_source_geometry_data(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("hubspotProjectObjectPage")
pub fn hubspot_project_object_page__js(
  js_arg_0 : Bytes,
  js_arg_1 : @catalog.PropertyCatalog,
  js_arg_2 : FixedArray[String],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
) -> Result[@catalog.ObjectPage, @catalog.ObjectPageIssue] {
  let js_boundary_export_result = hubspot_project_object_page(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
  )
  js_boundary_export_result
}
