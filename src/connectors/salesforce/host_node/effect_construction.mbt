///|
#export_name("salesforceEffectDriverConstructionCapacity")
pub fn salesforce_effect_driver_construction_capacity() -> @execution.ExecutionCapacity? {
  @salesforce_host.effect_driver_construction_capacity()
}

///|
#export_name("salesforceEffectRecoveryPreviewConstructionCapacity")
pub fn salesforce_effect_recovery_preview_construction_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.effect_recovery_preview_construction_capacity(
    bytes, nodes, depth,
  )
}

///|
/// Reuse the existing Salesforce named Describe Owner's complete constructor
/// geometry. These immutable quantities do not perform a provider read or
/// admit an Effect; the same checked Plan adds physical/secret/Host overlap.
#export_name("salesforceEffectMetadataConstructionCapacity")
pub fn salesforce_effect_metadata_construction_capacity(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_fields : Int32,
  max_name_units : Int32,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.named_describe_construction_capacity(
    { max_bytes, max_nodes, max_depth, max_fields, max_name_units, },
    max_observation_bytes,
    binding_units,
    resource_units,
  )
}

///|
/// Original request/body constructor quantities only. The caller supplies
/// immutable implementation limits and actual original declaration lengths;
/// the same managed Plan still owns admission, authority and retirement.
#export_name("salesforceEffectRequestConstructionCapacity")
pub fn salesforce_effect_request_construction_capacity(
  body_bytes : Int32,
  body_nodes : Int32,
  body_depth : Int32,
  path_bytes : Int32,
  target_bytes : Int32,
  request_bytes : Int32,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.effect_request_construction_capacity(
    { max_bytes: body_bytes, max_nodes: body_nodes, max_depth: body_depth, },
    {
      max_path_bytes: path_bytes,
      max_target_bytes: target_bytes,
      max_body_bytes: request_bytes,
    },
    fields,
    field_name_units,
    api_units,
    resource_units,
  )
}

///|
#export_name("salesforceEffectTargetConstructionCapacity")
pub fn salesforce_effect_target_construction_capacity(
  response_bytes : Int32,
  response_nodes : Int32,
  response_depth : Int32,
  identity_bytes : Int32,
  fields : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.effect_target_construction_capacity(
    {
      max_bytes: response_bytes,
      max_nodes: response_nodes,
      max_depth: response_depth,
      max_identity_bytes: identity_bytes,
    },
    fields,
  )
}

///|
#export_name("salesforceEffectResponseConstructionCapacity")
pub fn salesforce_effect_response_construction_capacity(
  response_bytes : Int32,
  response_nodes : Int32,
  response_depth : Int32,
  identity_bytes : Int32,
  fields : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.effect_response_construction_capacity(
    {
      max_bytes: response_bytes,
      max_nodes: response_nodes,
      max_depth: response_depth,
      max_rows: 1,
    },
    identity_bytes,
    fields,
  )
}
