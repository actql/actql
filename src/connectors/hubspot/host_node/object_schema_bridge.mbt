///|
/// Only schema DATA crosses into the independently compiled Common declaration
/// Owner. The original property catalog stays in this provider runtime.
pub fn hubspot_object_schema_wire(
  catalog : @catalog.PropertyCatalog,
  names : Array[String],
  max_columns : Int32,
  max_name_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @catalog.ObjectPageIssue] {
  @catalog.object_schema_wire(
    catalog, names, max_columns, max_name_bytes, max_bytes, max_nodes, max_depth,
  )
}

///|
/// Enumerate the original observed metadata through its existing Catalog owner.
/// Installation must admit every selected contract; no sampled rows infer types.
pub fn hubspot_property_catalog_names(
  catalog : @catalog.PropertyCatalog,
) -> Array[String] {
  @catalog.property_names(catalog)
}

///|
/// The top-level provider record id is the declared Source key, independently
/// of property uniqueness metadata. This is conditional declaration DATA:
/// duplicate record ids still refuse page admission and completion.
#export_name("hubspotObjectRelationFactsWire")
pub fn hubspot_object_relation_facts_wire() -> String {
  "{\"relation_keys\":{\"candidate_keys\":[[\"id\"]]}}"
}

///|
#export_name("hubspotObjectSchemaWire")
pub fn hubspot_object_schema_wire__js(
  js_arg_0 : @catalog.PropertyCatalog,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> Result[String, @catalog.ObjectPageIssue] {
  let js_boundary_export_result = hubspot_object_schema_wire(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
  )
  js_boundary_export_result
}

///|
#export_name("hubspotPropertyCatalogNames")
pub fn hubspot_property_catalog_names__js(
  js_arg_0 : @catalog.PropertyCatalog,
) -> FixedArray[String] {
  let js_boundary_export_result = hubspot_property_catalog_names(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}
