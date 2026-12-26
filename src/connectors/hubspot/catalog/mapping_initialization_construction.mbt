///|
/// DATA inventory for the existing bounded Mapping constructor, before it
/// copies fields or opens any writer. The provider Catalog remains in its
/// runtime; the caller supplies only captured counts to the Common issuer.
/// This quote grants no writable property or permission.
pub fn execution_mapping_construction_capacity(
  field_count : Int32,
  source_count : Int32,
  input_units : Int64,
  limits : MappingLimits,
) -> @execution.ExecutionCapacity? {
  if limits.max_properties < 1 ||
    limits.max_fields < 1 ||
    field_count >= limits.max_fields ||
    source_count > limits.max_fields {
    return None
  }
  @installed_effect.selected_fields_mapping_capacity(
    field_count,
    source_count,
    input_units,
    limits.max_name_bytes,
    {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    },
  )
}
