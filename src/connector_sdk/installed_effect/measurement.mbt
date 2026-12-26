///|
/// Logical storage measurements for bounded provider codecs. The Host owns
/// the tariffs, checked arithmetic and admission of the resulting capacity.
pub using @execution {
  type ExecutionCapacity,
  type ExecutionCapacityItem,
  type ExecutionCapacityOverlap,
  type ExecutionCapacityUnit,
  type PreparationExecutionInventory,
  type PreparationRepresentationUnits,
  add_execution_capacity,
  checked_preparation_add_product,
  compose_preparation_representation,
  execution_capacity,
  execution_capacity_execution_bytes,
  execution_capacity_inventory,
  execution_capacity_inventory_add,
  execution_capacity_retained_bytes,
  preparation_execution_capacity,
  preparation_representation_cost,
  preparation_json_writer_units,
}

///|
pub using @source {
  type ParseLimits,
  json_literal_construction_extent,
  json_tree_retained_construction_extent,
}
