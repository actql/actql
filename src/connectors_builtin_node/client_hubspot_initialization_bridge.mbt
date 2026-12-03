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

///|
/// Retain the selected metadata CID and bound its original canonicalization
/// workspace. Counts come from the Host's closed metadata walk.
#export_name("clientProgramHubSpotMetadataIdentityCapacity")
pub fn client_program_hubspot_metadata_identity_capacity(
  objects : Int32,
  encoded_body_units : Int64,
  string_units : Int64,
) -> Result[@execution.ExecutionCapacity, @resources.PreparationCapacityIssue] {
  guard objects > 0 &&
    @execution.checked_preparation_add_product(
      encoded_body_units,
      objects.to_int64(),
      128L,
    )
    is Some(units) &&
    @execution.checked_preparation_add_product(units, string_units, 6L)
    is Some(units) &&
    @execution.checked_preparation_add_product(units, 256L, 1L) is Some(units) else {
    return Err(@resources.InvalidExtent)
  }
  let nodes = 15L + 8L * objects.to_int64()
  guard @client_local_host.installed_profile_construction_capacities(
      nodes, units,
    )
    is Some([profile, ..]) &&
    @execution.checked_preparation_add_product(128L, units, 3L) is Some(wire) &&
    @client_local_host.installed_source_construction_capacity(
      2L, 71L, 0L, 2L, 71L, wire,
    )
    is Some(output) &&
    @execution.add_execution_capacity(
      output,
      @client_local_host.installed_source_inspection_construction_capacity(
        profile,
      ),
    )
    is Some(capacity) else {
    return Err(@resources.InvalidExtent)
  }
  Ok(capacity)
}

///|
/// Original target vector, target records and their exact ordered fields.
/// Borrowed metadata and field Strings are already held by the Source.
#export_name("clientProgramHubSpotReadTargetCapacity")
pub fn client_program_hubspot_read_target_capacity(
  targets : Int32,
  fields : Int64,
) -> Result[@execution.ExecutionCapacity, @resources.PreparationCapacityIssue] {
  guard targets > 0 &&
    @execution.checked_preparation_add_product(fields, targets.to_int64(), 10L)
    is Some(slots) &&
    @execution.checked_preparation_add_product(slots, 1L, 1L) is Some(slots) &&
    @client_local_host.installed_source_construction_capacity(
      slots, 0L, 0L, slots, 0L, 0L,
    )
    is Some(capacity) else {
    return Err(@resources.InvalidExtent)
  }
  Ok(capacity)
}

///|
/// Keep the original aggregate response ceiling and request target encoding
/// bound together as DATA for the existing managed reader recipe.
#export_name("clientProgramHubSpotReadSequenceBounds")
pub fn client_program_hubspot_read_sequence_bounds(
  requests : Int32,
  response_bytes : Int32,
  origin_units : Int32,
  portal_units : Int32,
  object_units : Int32,
  field_units : Int64,
) -> Result[(Int32, Int32), @resources.PreparationCapacityIssue] {
  guard requests > 0 &&
    response_bytes > 0 &&
    origin_units > 0 &&
    portal_units > 0 &&
    object_units > 0 else {
    return Err(@resources.InvalidExtent)
  }
  let total = requests.to_int64() * response_bytes.to_int64()
  let prefix = origin_units.to_int64() +
    portal_units.to_int64() +
    object_units.to_int64()
  guard total <= 2147483647L &&
    @execution.checked_preparation_add_product(prefix, field_units, 1L)
    is Some(units) &&
    @execution.checked_preparation_add_product(1024L, units, 6L) is Some(target) &&
    target < 2147483647L else {
    return Err(@resources.InvalidExtent)
  }
  Ok((total.to_int(), target.to_int()))
}

///|
/// Same Common capacity issuer; provider Catalogs remain in their own runtime.
pub fn client_program_hubspot_source_reader_capacity(
  reader : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  protocol : Array[Int32],
  target_units : Int32,
  received : Array[Int32],
) -> @execution.ExecutionCapacity? {
  let native = @hubspot_catalog.source_read_construction_capacity(
    protocol, target_units, received,
  )
  hubspot_reader_common_capacity(
    reader, columns, secret_bytes, native, received, target_units,
  )
}

///|
pub fn client_program_hubspot_source_reader_observed_capacity(
  reader : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  protocol : Array[Int32],
  target_units : Int32,
  received : Array[Int32],
  property_geometry : Array[Int32],
) -> @execution.ExecutionCapacity? {
  let native = @hubspot_catalog.source_read_observed_construction_capacity(
    protocol, target_units, received, property_geometry,
  )
  hubspot_reader_common_capacity(
    reader, columns, secret_bytes, native, received, target_units,
  )
}

///|
fn hubspot_reader_common_capacity(
  reader : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  native : @execution.ExecutionCapacity?,
  received : Array[Int32],
  target_units : Int32,
) -> @execution.ExecutionCapacity? {
  let mut total = 0L
  for bytes in received {
    total = total + bytes.to_int64()
  }
  @client_local_host.installed_native_source_reader_capacity(
    reader,
    columns,
    secret_bytes,
    native,
    received=Some((total, received.length())),
    max_query_bytes=target_units,
  )
}

///|
#export_name("clientProgramHubSpotSourceReaderCapacity")
pub fn client_program_hubspot_source_reader_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : FixedArray[Int32],
  js_arg_4 : Int32,
  js_arg_5 : FixedArray[Int32],
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_hubspot_source_reader_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramHubSpotSourceReaderObservedCapacity")
pub fn client_program_hubspot_source_reader_observed_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : FixedArray[Int32],
  js_arg_4 : Int32,
  js_arg_5 : FixedArray[Int32],
  js_arg_6 : FixedArray[Int32],
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_hubspot_source_reader_observed_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
  )
  js_boundary_export_result
}
