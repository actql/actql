///|
/// Closed installing-code arguments. The returned original Option and tuples
/// go unchanged to Core's existing described-record recipe composer.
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

///|
#export_name("salesforceEffectConstructionProfile")
pub fn salesforce_effect_construction_profile__js(
  js_arg_0 : Int32,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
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
  js_arg_15 : Int32,
  js_arg_16 : Int32,
  js_arg_17 : Int32,
  js_arg_18 : Int32,
  js_arg_19 : Int32,
  js_arg_20 : Int32,
  js_arg_21 : Int32,
  js_arg_22 : Int32,
  js_arg_23 : Int32,
) -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = salesforce_effect_construction_profile(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7,
    js_arg_8, js_arg_9, js_arg_10, js_arg_11, js_arg_12, js_arg_13, js_arg_14, js_arg_15,
    js_arg_16, js_arg_17, js_arg_18, js_arg_19, js_arg_20, js_arg_21, js_arg_22,
    js_arg_23,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}

///|
#export_name("salesforceEffectCaptureConstructionProfile")
pub fn salesforce_effect_capture_construction_profile__js(
  js_arg_0 : FixedArray[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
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
  js_arg_15 : Int32,
  js_arg_16 : Int32,
  js_arg_17 : Int32,
  js_arg_18 : Int32,
  js_arg_19 : Int32,
  js_arg_20 : Int32,
  js_arg_21 : Int32,
  js_arg_22 : Int32,
) -> FixedArray[@execution.ExecutionCapacity]? {
  let js_boundary_export_result = salesforce_effect_capture_construction_profile(
    match js_arg_0 {
      Some(js_boundary_present_0) =>
        Some(Array::from_fixed_array(js_boundary_present_0))
      None => None
    },
    js_arg_1,
    js_arg_2,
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
    js_arg_15,
    js_arg_16,
    js_arg_17,
    js_arg_18,
    js_arg_19,
    js_arg_20,
    js_arg_21,
    js_arg_22,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_1) =>
      Some(FixedArray::from_array(js_boundary_present_1[:]))
    None => None
  }
}

///|
#export_name("salesforceEffectInputCaptureConstructionProfile")
pub fn salesforce_effect_input_capture_construction_profile__js(
  js_arg_0 : FixedArray[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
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
  js_arg_15 : Int32,
  js_arg_16 : Int32,
  js_arg_17 : Int32,
  js_arg_18 : Int32,
  js_arg_19 : Int32,
  js_arg_20 : Int32,
  js_arg_21 : Int32,
  js_arg_22 : Int32,
  js_arg_23 : Int32,
) -> FixedArray[@execution.ExecutionCapacity]? {
  let js_boundary_export_result = salesforce_effect_input_capture_construction_profile(
    match js_arg_0 {
      Some(js_boundary_present_0) =>
        Some(Array::from_fixed_array(js_boundary_present_0))
      None => None
    },
    js_arg_1,
    js_arg_2,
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
    js_arg_15,
    js_arg_16,
    js_arg_17,
    js_arg_18,
    js_arg_19,
    js_arg_20,
    js_arg_21,
    js_arg_22,
    js_arg_23,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_1) =>
      Some(FixedArray::from_array(js_boundary_present_1[:]))
    None => None
  }
}

///|
#export_name("salesforceEffectRecoveryInputConstructionProfile")
pub fn salesforce_effect_recovery_input_construction_profile__js(
  js_arg_0 : FixedArray[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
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
  js_arg_15 : Int32,
  js_arg_16 : Int32,
  js_arg_17 : Int32,
  js_arg_18 : Int32,
  js_arg_19 : Int32,
  js_arg_20 : Int32,
  js_arg_21 : Int32,
  js_arg_22 : Int32,
  js_arg_23 : Int32,
  js_arg_24 : Int32,
  js_arg_25 : Bytes,
) -> FixedArray[@execution.ExecutionCapacity]? {
  let js_boundary_export_result = salesforce_effect_recovery_input_construction_profile(
    match js_arg_0 {
      Some(js_boundary_present_0) =>
        Some(Array::from_fixed_array(js_boundary_present_0))
      None => None
    },
    js_arg_1,
    js_arg_2,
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
    js_arg_15,
    js_arg_16,
    js_arg_17,
    js_arg_18,
    js_arg_19,
    js_arg_20,
    js_arg_21,
    js_arg_22,
    js_arg_23,
    js_arg_24,
    js_arg_25,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_1) =>
      Some(FixedArray::from_array(js_boundary_present_1[:]))
    None => None
  }
}

///|
#export_name("salesforceEffectMetadataInputConstructionProfile")
pub fn salesforce_effect_metadata_input_construction_profile__js(
  js_arg_0 : FixedArray[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
) -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = salesforce_effect_metadata_input_construction_profile(
    match js_arg_0 {
      Some(js_boundary_present_0) =>
        Some(Array::from_fixed_array(js_boundary_present_0))
      None => None
    },
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_1) =>
      Some(FixedArray::from_array(js_boundary_present_1[:]))
    None => None
  }
}

///|
#export_name("salesforceEffectTargetInputConstructionProfile")
pub fn salesforce_effect_target_input_construction_profile__js(
  js_arg_0 : FixedArray[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = salesforce_effect_target_input_construction_profile(
    match js_arg_0 {
      Some(js_boundary_present_0) =>
        Some(Array::from_fixed_array(js_boundary_present_0))
      None => None
    },
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_1) =>
      Some(FixedArray::from_array(js_boundary_present_1[:]))
    None => None
  }
}

///|
#export_name("salesforceEffectCurrentMetadataConstructionProfile")
pub fn salesforce_effect_current_metadata_construction_profile__js(
  js_arg_0 : FixedArray[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Bytes,
) -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = salesforce_effect_current_metadata_construction_profile(
    match js_arg_0 {
      Some(js_boundary_present_0) =>
        Some(Array::from_fixed_array(js_boundary_present_0))
      None => None
    },
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_1) =>
      Some(FixedArray::from_array(js_boundary_present_1[:]))
    None => None
  }
}
