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
