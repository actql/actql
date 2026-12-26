///|
fn declaration_output(
  limits : @catalog.DeclarationLimits,
) -> @source.ParseLimits {
  {
    max_input_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
  }
}

///|
/// ONE genuine Describe recovery/static-declaration pass, with native export,
/// Source evidence and row projection. Call independently for provider and
/// Common restores; the capacity is always issued by the Common runtime.
/// Extents come from the same bounded published original, before any decode.
/// No current Site, authorization, or replacement declaration is constructed.
pub fn initialization_construction_capacity(
  body_lengths : Array[Int32],
  encoded_units : Int32,
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  describe : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  limits : @catalog.DeclarationLimits,
) -> @execution.ExecutionCapacity? {
  @installed_effect.referenced_catalog_capacity(
    body_lengths,
    body_lengths,
    encoded_units,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    referenced_fields(describe),
    max_observation_bytes,
    declaration_output(limits),
  )
}

///|
/// ONE actual execution Mapping. Fields/source names are original bounded
/// write inputs, not profile-wide maxima; Describe bytes bound required names.
/// The original StaticDeclaration and authorization remain in their issuer.
pub fn execution_mapping_construction_capacity(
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
  limits : @catalog.DeclarationLimits,
) -> @execution.ExecutionCapacity? {
  @installed_effect.referenced_mapping_capacity(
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
    declaration_output(limits),
  )
}
