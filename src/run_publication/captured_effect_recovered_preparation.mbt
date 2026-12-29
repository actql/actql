///|
// Immutable semantic DATA from one authenticated captured Run. The Request
// caller backs every constructor before entry. This is no Read/current grant.
struct PreparedCapturedEffectRun {
  captured : PublicationContract
  inventory : CapturedEffectDependencyInventory
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
/// Bind already admitted immutable inventory to this exact completed capture.
/// The closed original constructor backs the one encoder/compare first. No
/// graph/body admission or physical/current authority is repeated here.
pub fn bind_prepared_captured_effect_run(
  captured : PublicationContract,
  inventory : CapturedEffectDependencyInventory,
) -> Result[PreparedCapturedEffectRun, CapturedEffectDependencyIssue] {
  guard captured.name == "captured_run" &&
    captured.wire_usage is Some((max_bytes, max_nodes, max_depth)) &&
    @json.object_field(captured.value, "effect_context") is Some(context) &&
    @json.object_field(context, "effect_dependency_inventory") is Some(value) &&
    captured_effect_dependency_wire_matches(
      value,
      inventory.wire,
      max_bytes,
      max_nodes,
      max_depth,
    ) &&
    captured_effect_context_dependency_roots_match(
      context, inventory, max_bytes, max_nodes, max_depth,
    ) else {
    return Err(InvalidBody)
  }
  Ok({ captured, inventory, max_bytes, max_nodes, max_depth, })
}

///|
/// Retain the saved Capture's dependency original under the existing
/// saved-computation bounds before restoring the other Effect materials.
pub fn prepare_saved_captured_effect_run(
  captured : PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PreparedCapturedEffectRun, CapturedEffectDependencyIssue] {
  guard captured.name == "captured_run" &&
    @json.object_field(captured.value, "effect_context") is Some(context) &&
    captured_effect_context_dependency_inputs(context)
    is Some((sources, inventory)) &&
    canonical_value_wire(inventory, max_bytes, max_nodes, max_depth)
    is Some(wire) else {
    return Err(InvalidBody)
  }
  admit_effect_context_dependencies(
    sources.map(pair => pair.1),
    wire,
    max_bytes,
    max_nodes,
    max_depth,
  ).map(inventory => { captured, inventory, max_bytes, max_nodes, max_depth, })
}

///|
pub fn prepared_captured_effect_run_contract(
  value : PreparedCapturedEffectRun,
) -> PublicationContract {
  value.captured
}

///|
pub fn prepared_captured_effect_run_inventory(
  value : PreparedCapturedEffectRun,
) -> CapturedEffectDependencyInventory {
  value.inventory
}

///|
pub fn prepared_captured_effect_run_limits(
  value : PreparedCapturedEffectRun,
) -> (Int32, Int32, Int32) {
  (value.max_bytes, value.max_nodes, value.max_depth)
}

///|
pub fn validate_prepared_effectful_computation_evidence_chain(
  run_definition : PublicationContract,
  invocation : PublicationContract,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  receipt : PublicationContract,
  captured : PublicationContract,
  prepared : PreparedCapturedEffectRun,
  preview : EffectPreviewIdentity,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, RunEvidenceChainIssue] {
  if !physical_equal(captured, prepared.captured) {
    return Err(EvidenceInventoryMismatch("effect_dependency_inventory"))
  }
  validate_computation_run_evidence_chain(
    run_definition,
    invocation,
    definitions,
    artifacts,
    manifest,
    receipt,
    captured,
    Some(preview),
    Int32::max(max_bytes, prepared.max_bytes),
    Int32::max(max_nodes, prepared.max_nodes),
    Int32::max(max_depth, prepared.max_depth),
    dependency_inventory=Some(prepared.inventory),
  )
}
