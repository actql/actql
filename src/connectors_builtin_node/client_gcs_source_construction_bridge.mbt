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

///|
/// Project authored publication data for adoption fixtures. This does not open
/// a Site or return an installation, ResourceRef or credential.
#export_name("clientProgramGcsSourcePublicationData")
pub fn client_program_gcs_source_publication_data(
  profile_wire : String,
) -> String? {
  guard @source.parse_json(profile_wire, {
      max_input_bytes: 65536,
      max_nodes: 8192,
      max_depth: 32,
    })
    is Ok(parsed) &&
    @decode.admit(parsed, {
      max_nodes: 8192,
      max_depth: 32,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
    })
    is Ok(cursor) else {
    return None
  }
  let profile = @client_local_host.installed_http_source_profile(
    cursor,
    origin_units=@gcs_catalog.gcs_source_origin.length(),
  )
  let fund = (_, _) => true
  guard @gcs_catalog.prepare_gcs_source_catalog(profile, fund)
    is Ok((source, _)) &&
    source.upload_publication_data(fund) is Some((publication, mapping)) else {
    return None
  }
  let data : Json = {
    "declaration": Json(
      client_program_row_source_declaration_json(source.declaration),
    ),
    "publication": Json(publication),
    "mapping": Json(mapping),
  }
  Some(data.stringify())
}
