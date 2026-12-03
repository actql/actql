///|
pub fn client_program_salesforce_initialization_construction_capacity(
  body_lengths : Array[Int32],
  encoded_units : Int32,
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_describe_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
  max_declaration_bytes : Int32,
  max_declaration_nodes : Int32,
  max_declaration_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.initialization_construction_capacity(
    body_lengths,
    encoded_units,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    {
      max_bytes: max_describe_bytes,
      max_nodes: max_describe_nodes,
      max_depth: max_describe_depth,
      max_fields: max_describe_fields,
      max_name_units: max_describe_name_units,
    },
    max_observation_bytes,
    {
      max_bytes: max_declaration_bytes,
      max_nodes: max_declaration_nodes,
      max_depth: max_declaration_depth,
    },
  )
}

///|
pub fn client_program_salesforce_original_initialization_construction_capacity(
  encoded_bodies : Array[String?],
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_describe_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
  max_declaration_bytes : Int32,
  max_declaration_nodes : Int32,
  max_declaration_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.initialization_original_construction_capacity(
    encoded_bodies,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    {
      max_bytes: max_describe_bytes,
      max_nodes: max_describe_nodes,
      max_depth: max_describe_depth,
      max_fields: max_describe_fields,
      max_name_units: max_describe_name_units,
    },
    max_observation_bytes,
    {
      max_bytes: max_declaration_bytes,
      max_nodes: max_declaration_nodes,
      max_depth: max_declaration_depth,
    },
  )
}

///|
pub fn client_program_salesforce_observation_construction_capacity(
  encoded_bodies : Array[String?],
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_describe_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
  max_declaration_bytes : Int32,
  max_declaration_nodes : Int32,
  max_declaration_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.initialization_observation_construction_capacity(
    encoded_bodies,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    {
      max_bytes: max_describe_bytes,
      max_nodes: max_describe_nodes,
      max_depth: max_describe_depth,
      max_fields: max_describe_fields,
      max_name_units: max_describe_name_units,
    },
    max_observation_bytes,
    {
      max_bytes: max_declaration_bytes,
      max_nodes: max_declaration_nodes,
      max_depth: max_declaration_depth,
    },
  )
}

///|
pub fn client_program_salesforce_declaration_construction_capacity(
  dimensions : Array[Int32],
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_describe_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
  max_declaration_bytes : Int32,
  max_declaration_nodes : Int32,
  max_declaration_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.initialization_declaration_construction_capacity(
    dimensions,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    {
      max_bytes: max_describe_bytes,
      max_nodes: max_describe_nodes,
      max_depth: max_describe_depth,
      max_fields: max_describe_fields,
      max_name_units: max_describe_name_units,
    },
    max_observation_bytes,
    {
      max_bytes: max_declaration_bytes,
      max_nodes: max_declaration_nodes,
      max_depth: max_declaration_depth,
    },
  )
}

///|
pub fn client_program_salesforce_observation_construction_dimensions(
  observation : @salesforce_catalog.CatalogObservation,
) -> Array[Int32] {
  @salesforce_catalog.catalog_observation_construction_dimensions(observation)
}

///|
#export_name("clientProgramSalesforceExecutionMappingConstructionCapacity")
pub fn client_program_salesforce_execution_mapping_construction_capacity(
  field_count : Int32,
  field_units : Int32,
  source_count : Int32,
  source_units : Int32,
  key_units : Int32,
  resource_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  describe_bytes : Int32,
  max_fields : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @salesforce_host.execution_mapping_construction_capacity(
    field_count,
    field_units,
    source_count,
    source_units,
    key_units,
    resource_units,
    connector_units,
    revision_units,
    describe_bytes,
    max_fields,
    { max_bytes, max_nodes, max_depth, },
  )
}

///|
#export_name("clientProgramSalesforceInitializationConstructionCapacity")
pub fn client_program_salesforce_initialization_construction_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : FixedArray[Int32],
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
  js_arg_15 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_salesforce_initialization_construction_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSalesforceOriginalInitializationConstructionCapacity")
pub fn client_program_salesforce_original_initialization_construction_capacity__js(
  js_arg_0 : FixedArray[String?],
  js_arg_1 : Int32,
  js_arg_2 : FixedArray[Int32],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_salesforce_original_initialization_construction_capacity(
    Array::from_fixed_array(js_arg_0),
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
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSalesforceObservationConstructionCapacity")
pub fn client_program_salesforce_observation_construction_capacity__js(
  js_arg_0 : FixedArray[String?],
  js_arg_1 : Int32,
  js_arg_2 : FixedArray[Int32],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_salesforce_observation_construction_capacity(
    Array::from_fixed_array(js_arg_0),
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
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSalesforceDeclarationConstructionCapacity")
pub fn client_program_salesforce_declaration_construction_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : FixedArray[Int32],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : Int32,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_salesforce_declaration_construction_capacity(
    Array::from_fixed_array(js_arg_0),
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
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSalesforceObservationConstructionDimensions")
pub fn client_program_salesforce_observation_construction_dimensions__js(
  js_arg_0 : @salesforce_catalog.CatalogObservation,
) -> FixedArray[Int32] {
  let js_boundary_export_result = client_program_salesforce_observation_construction_dimensions(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
