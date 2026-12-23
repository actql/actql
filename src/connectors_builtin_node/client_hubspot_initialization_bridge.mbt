// Pure initialization demand, compiled in the SAME Common capacity issuer.
// Actual HubSpot catalogs remain provider-runtime originals; no foreign opaque
// capacity, declaration, account or observation crosses this bridge.

///|
#export_name("clientProgramHubSpotMappingConstructionCapacity")
pub fn client_program_hubspot_mapping_construction_capacity(
  fields : Int32,
  sources : Int32,
  input_units : Int64,
  max_properties : Int32,
  max_fields : Int32,
  max_name_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @hubspot_catalog.execution_mapping_construction_capacity(
    fields,
    sources,
    input_units,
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
#export_name("clientProgramHubSpotAccountConstructionCapacity")
pub fn client_program_hubspot_account_construction_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  portal_units : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @hubspot_catalog.account_initialization_construction_capacity(
    body_bytes, encoded_units, portal_units, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramHubSpotObjectConstructionCapacity")
pub fn client_program_hubspot_object_construction_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  object_units : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_properties : Int32,
  max_name_units : Int32,
  max_columns : Int32,
  max_name_bytes : Int32,
  max_schema_bytes : Int32,
  max_schema_nodes : Int32,
  max_schema_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @hubspot_catalog.object_initialization_construction_capacity(
    body_bytes,
    encoded_units,
    object_units,
    { max_bytes, max_nodes, max_depth, max_properties, max_name_units, },
    max_columns,
    max_name_bytes,
    max_schema_bytes,
    max_schema_nodes,
    max_schema_depth,
  )
}
