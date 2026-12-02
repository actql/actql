// The SAME common runtime issues the opaque quantity consumed by its Resource
// owner. The GCS provider runtime keeps its actual declaration/binding outputs.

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
#export_name("clientProgramGcsSourceFactsConstructionCapacity")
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
