// The SAME common runtime issues the opaque quantity consumed by its Resource
// owner. The GCS provider runtime keeps its actual declaration/binding outputs.

///|
#export_name("clientProgramGcsListingReportCapacity")
pub fn client_program_gcs_listing_report_capacity(
  max_items : Int32,
  max_page_bytes : Int32,
  max_listing_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard max_items > 0 && max_page_bytes > 0 && max_listing_bytes > 0 else {
    return None
  }
  // The direct reader funds the configured envelope. Its version is at most
  // 20 characters, and content type is at most 1024 bytes in the raw page.
  let rows = max_items.to_int64()
  let media = Int64::min(1024L, max_page_bytes.to_int64())
  @client_row_source_host.row_listing_report_inventory(
    rows,
    Int64::min(rows * (20L + media), max_listing_bytes.to_int64()),
    media,
  )
}

///|
#export_name("clientProgramGcsUploadCatalogConstructionCapacity")
pub fn client_program_gcs_upload_catalog_construction_capacity(
  declared_wire : String,
  connector_units : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @gcs_catalog.object_upload_catalog_construction_capacity(
    declared_wire,
    connector_units,
    { max_bytes, max_nodes, max_depth, },
  )
}

///|
#export_name("clientProgramGcsCollectionMappingConstructionCapacity")
pub fn client_program_gcs_collection_mapping_construction_capacity(
  declared_wire : String,
  project_units : Int32,
  bucket_units : Int32,
  prefix_units : Int32,
  target_ref_units : Int32,
  connector_units : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @gcs_catalog.object_collection_mapping_construction_capacity(
    declared_wire,
    project_units,
    bucket_units,
    prefix_units,
    target_ref_units,
    connector_units,
    { max_bytes, max_nodes, max_depth, },
  )
}

///|
pub fn client_program_gcs_source_facts_construction_capacity(
  view_count : Int32,
  scope_cid : String,
  version_cid : String,
  listing_schema_cid : String,
  content_schema_cid : String,
  limits : Array[Int64],
) -> @execution.ExecutionCapacity? {
  @gcs_catalog.source_facts_construction_capacity(
    view_count, scope_cid, version_cid, listing_schema_cid, content_schema_cid, limits,
  )
}

///|
#export_name("clientProgramGcsSourceFactsConstructionCapacity")
pub fn client_program_gcs_source_facts_construction_capacity__js(
  js_arg_0 : Int32,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : FixedArray[Int64],
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_gcs_source_facts_construction_capacity(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
  )
  js_boundary_export_result
}
