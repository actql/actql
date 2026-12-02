///|
/// Closed installing-code arguments. The returned original Option and tuples
/// go unchanged to Core's existing described-record recipe composer.
#export_name("salesforceEffectConstructionProfile")
pub fn salesforce_effect_construction_profile(
  body_bytes : Int32,
  body_nodes : Int32,
  body_depth : Int32,
  path_bytes : Int32,
  target_bytes : Int32,
  request_bytes : Int32,
  target_response_bytes : Int32,
  target_nodes : Int32,
  target_depth : Int32,
  identity_bytes : Int32,
  response_bytes : Int32,
  response_nodes : Int32,
  response_depth : Int32,
  describe_bytes : Int32,
  describe_nodes : Int32,
  describe_depth : Int32,
  describe_fields : Int32,
  describe_names : Int32,
  observation_bytes : Int32,
  binding_units : Int32,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
) -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  @salesforce_host.effect_construction_profile(
    { max_bytes: body_bytes, max_nodes: body_nodes, max_depth: body_depth, },
    {
      max_path_bytes: path_bytes,
      max_target_bytes: target_bytes,
      max_body_bytes: request_bytes,
    },
    {
      max_bytes: target_response_bytes,
      max_nodes: target_nodes,
      max_depth: target_depth,
      max_identity_bytes: identity_bytes,
    },
    {
      max_bytes: response_bytes,
      max_nodes: response_nodes,
      max_depth: response_depth,
      max_rows: 1,
    },
    {
      max_bytes: describe_bytes,
      max_nodes: describe_nodes,
      max_depth: describe_depth,
      max_fields: describe_fields,
      max_name_units: describe_names,
    },
    observation_bytes,
    binding_units,
    fields,
    field_name_units,
    api_units,
    resource_units,
  )
}

///|
#export_name("salesforceEffectCaptureConstructionProfile")
pub fn salesforce_effect_capture_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  preview_bytes : Int32,
  preview_nodes : Int32,
  preview_depth : Int32,
  list_bytes : Int32,
  list_nodes : Int32,
  list_depth : Int32,
  list_resources : Int32,
  list_selected : Int32,
  list_names : Int32,
  describe_bytes : Int32,
  describe_nodes : Int32,
  describe_depth : Int32,
  describe_fields : Int32,
  describe_names : Int32,
  observation_bytes : Int32,
  raw_bytes : Int32,
  recovery_bytes : Int32,
  binding_units : Int32,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
) -> Array[@execution.ExecutionCapacity]? {
  @salesforce_host.effect_capture_construction_profile(
    original,
    {
      max_input_bytes: preview_bytes,
      max_nodes: preview_nodes,
      max_depth: preview_depth,
    },
    {
      max_bytes: list_bytes,
      max_nodes: list_nodes,
      max_depth: list_depth,
      max_resources: list_resources,
      max_selected: list_selected,
      max_name_units: list_names,
    },
    {
      max_bytes: describe_bytes,
      max_nodes: describe_nodes,
      max_depth: describe_depth,
      max_fields: describe_fields,
      max_name_units: describe_names,
    },
    observation_bytes,
    raw_bytes,
    recovery_bytes,
    binding_units,
    fields,
    field_name_units,
    api_units,
    resource_units,
  )
}

///|
#export_name("salesforceEffectInputCaptureConstructionProfile")
pub fn salesforce_effect_input_capture_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  preview_bytes : Int32,
  preview_nodes : Int32,
  preview_depth : Int32,
  list_bytes : Int32,
  list_nodes : Int32,
  list_depth : Int32,
  list_resources : Int32,
  list_selected : Int32,
  list_names : Int32,
  describe_bytes : Int32,
  describe_nodes : Int32,
  describe_depth : Int32,
  describe_fields : Int32,
  describe_names : Int32,
  observation_bytes : Int32,
  raw_bytes : Int32,
  recovery_bytes : Int32,
  binding_units : Int32,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
  input_bytes : Int32,
) -> Array[@execution.ExecutionCapacity]? {
  @salesforce_host.effect_capture_construction_profile(
    original,
    {
      max_input_bytes: preview_bytes,
      max_nodes: preview_nodes,
      max_depth: preview_depth,
    },
    {
      max_bytes: list_bytes,
      max_nodes: list_nodes,
      max_depth: list_depth,
      max_resources: list_resources,
      max_selected: list_selected,
      max_name_units: list_names,
    },
    {
      max_bytes: describe_bytes,
      max_nodes: describe_nodes,
      max_depth: describe_depth,
      max_fields: describe_fields,
      max_name_units: describe_names,
    },
    observation_bytes,
    raw_bytes,
    recovery_bytes,
    binding_units,
    fields,
    field_name_units,
    api_units,
    resource_units,
    recovery_input_bytes=input_bytes,
  )
}

///|
#export_name("salesforceEffectRecoveryInputConstructionProfile")
pub fn salesforce_effect_recovery_input_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  preview_bytes : Int32,
  preview_nodes : Int32,
  preview_depth : Int32,
  list_bytes : Int32,
  list_nodes : Int32,
  list_depth : Int32,
  list_resources : Int32,
  list_selected : Int32,
  list_names : Int32,
  describe_bytes : Int32,
  describe_nodes : Int32,
  describe_depth : Int32,
  describe_fields : Int32,
  describe_names : Int32,
  observation_bytes : Int32,
  raw_bytes : Int32,
  recovery_bytes : Int32,
  binding_units : Int32,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
  input_bytes : Int32,
  input_nodes : Int32,
  original_body : Bytes,
) -> Array[@execution.ExecutionCapacity]? {
  let limits : @catalog.DescribeLimits = {
    max_bytes: describe_bytes,
    max_nodes: describe_nodes,
    max_depth: describe_depth,
    max_fields: describe_fields,
    max_name_units: describe_names,
  }
  let geometry = if original_body.length() == 0 {
    None
  } else {
    @salesforce_host.named_describe_response_geometry(original_body, limits)
  }
  // A refused lexical preflight retains the complete old path/quote. It is
  // never a grammar, digest, observation, policy or authorization admission.
  let fallback = original_body.length() > 0 && geometry is None
  @salesforce_host.effect_capture_construction_profile(
    original,
    {
      max_input_bytes: preview_bytes,
      max_nodes: preview_nodes,
      max_depth: preview_depth,
    },
    {
      max_bytes: list_bytes,
      max_nodes: list_nodes,
      max_depth: list_depth,
      max_resources: list_resources,
      max_selected: list_selected,
      max_name_units: list_names,
    },
    {
      max_bytes: describe_bytes,
      max_nodes: describe_nodes,
      max_depth: describe_depth,
      max_fields: describe_fields,
      max_name_units: describe_names,
    },
    observation_bytes,
    raw_bytes,
    recovery_bytes,
    binding_units,
    fields,
    field_name_units,
    api_units,
    resource_units,
    recovery_input_bytes=input_bytes,
    recovery_source_nodes=if fallback { None } else { Some(input_nodes) },
    recovery_preflight=original_body.length() == 0,
    named_source_geometry=geometry,
  )
}

///|
#export_name("salesforceEffectMetadataInputConstructionProfile")
pub fn salesforce_effect_metadata_input_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  describe_bytes : Int32,
  describe_nodes : Int32,
  describe_depth : Int32,
  describe_fields : Int32,
  describe_names : Int32,
  observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  response_bytes : Int32,
) -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  @salesforce_host.effect_metadata_input_construction_profile(
    original,
    {
      max_bytes: describe_bytes,
      max_nodes: describe_nodes,
      max_depth: describe_depth,
      max_fields: describe_fields,
      max_name_units: describe_names,
    },
    observation_bytes,
    binding_units,
    resource_units,
    response_bytes,
  )
}

///|
#export_name("salesforceEffectTargetInputConstructionProfile")
pub fn salesforce_effect_target_input_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_identity_bytes : Int32,
  fields : Int32,
  response_bytes : Int32,
) -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  @salesforce_host.effect_target_input_construction_profile(
    original,
    { max_bytes, max_nodes, max_depth, max_identity_bytes, },
    fields,
    response_bytes,
  )
}

///|
/// The same already-owned response supplies only next-constructor geometry.
/// The original staged metadata extent backs this decode/preflight beforehand;
/// unchanged parser, field and policy limits remain the later consumer's job.
#export_name("salesforceEffectCurrentMetadataConstructionProfile")
pub fn salesforce_effect_current_metadata_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  describe_bytes : Int32,
  describe_nodes : Int32,
  describe_depth : Int32,
  describe_fields : Int32,
  describe_names : Int32,
  observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  body : Bytes,
) -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let describe : @catalog.DescribeLimits = {
    max_bytes: describe_bytes,
    max_nodes: describe_nodes,
    max_depth: describe_depth,
    max_fields: describe_fields,
    max_name_units: describe_names,
  }
  let geometry = @salesforce_host.named_describe_response_geometry(
    body, describe,
  )
  @salesforce_host.effect_metadata_input_construction_profile(
    original,
    describe,
    observation_bytes,
    binding_units,
    resource_units,
    body.length(),
    source_geometry=geometry,
  )
}
