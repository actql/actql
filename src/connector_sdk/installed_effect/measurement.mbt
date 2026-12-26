///|
/// Logical storage measurements for bounded provider codecs. The Host owns
/// the tariffs, checked arithmetic and admission of the resulting capacity.
pub using @execution {
  type ExecutionCapacity,
  type ExecutionCapacityItem,
  type ExecutionCapacityOverlap,
  type ExecutionCapacityUnit,
  type PreparationBacking,
  type PreparationCapacityProjection,
  type PreparationJsonInput,
  type PreparationJsonTree,
  type PreparationRepresentationUnits,
  add_execution_capacity,
  compose_preparation_representation,
  empty_preparation_units,
  execution_capacity,
  execution_capacity_inventory,
  preparation_branch_capacity,
  preparation_canonical_json_units,
  preparation_cofunded_capacity,
  preparation_closed_capacity,
  preparation_collection_units,
  preparation_count,
  preparation_json_input_units,
  preparation_json_traversal_units,
  preparation_json_tree_units,
  preparation_json_writer_units,
  preparation_layout_units,
  preparation_native_json_units,
  preparation_normalization_growth_capacity,
  preparation_normalization_units,
  preparation_phase_capacity,
  preparation_representation_cost,
  preparation_retained_capacity,
  preparation_storage_capacity,
  preparation_string_units,
  preparation_workspace_capacity,
  project_preparation_capacity,
}

///|
pub using @source {type ParseLimits}
