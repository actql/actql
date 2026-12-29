///|
/// Facts of the exact original capture inputs, not an allocation grant. Only
/// this package constructs the descriptor. The Host must reserve its existing
/// owner before starting the issuer with the same nominal plan.
priv struct CapturedRunConstructionExtent {
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  metadata_nodes : Int32
  results : Int32
  total_fields : Int32
  max_fields : Int32
  models : Int32
  source_work : Int64
}

///|
struct CapturedRunConstructionPlan {
  mut inputs : CapturedRunIssuanceInputs?
  extent : CapturedRunConstructionExtent
  max_workspace : Int32
}

///|
/// One funded capture plan for the original Results, Models and generated
/// Content. Source advances still belong to their existing issuer.
pub fn prepare_original_effect_free_capture_plan(
  run_definition : PublicationContract,
  invocation : PublicationContract,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  receipt : PublicationContract,
  snapshots : Array[CapturedResultSnapshot],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
  limits~ : (Int32, Int32, Int32, Int32)? = None,
  content_generations~ : Array[BoundContentGeneration] = [],
) -> CapturedRunConstructionPlan? {
  // These private reference inventories sever every caller-owned Array alias.
  // Nominal children (contracts, snapshots and canonical values) are immutable.
  // The Host funds this count-derived copy packet before entering this function.
  let definitions = definitions.copy()
  let artifacts = artifacts.copy()
  let snapshots = snapshots.copy()
  let models = models.copy()
  let content_generations = content_generations.copy()
  guard captured_plain_run_construction_extent(
      receipt,
      snapshots,
      authoring,
      models,
      content_generations~,
    )
    is Some(extent) else {
    return None
  }
  let workspace = publication_evidence_workspace(extent.max_nodes)
  let (bytes, nodes, depth, workspace) = match limits {
    Some((bytes, nodes, depth, limit)) =>
      (
        Int32::min(bytes, extent.max_wire_bytes),
        Int32::min(nodes, extent.max_nodes),
        Int32::min(depth, extent.max_depth),
        Int32::min(limit, workspace),
      )
    None =>
      (extent.max_wire_bytes, extent.max_nodes, extent.max_depth, workspace)
  }
  Some({
    inputs: Some({
      run_definition,
      invocation,
      definitions,
      artifacts,
      manifest,
      receipt,
      snapshots,
      sources: [],
      local_sources: [],
      advances: [],
      authoring,
      models,
      content_generations,
      preview: None,
      plan_values: [],
      max_wire_bytes: bytes,
      max_nodes: nodes,
      max_depth: depth,
      dependency_inventory: None,
    }),
    extent,
    max_workspace: workspace,
  })
}

///|
/// Read only while this plan still owns its exact input bag. Consuming or
/// cancelling a plan never fabricates a new original or releases Store custody.
pub fn capture_construction_layout_facts(
  original : CapturedRunConstructionPlan,
) -> (Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32)? {
  guard original.inputs is Some(_) else { return None }
  let e = original.extent
  Some(
    (
      e.max_wire_bytes,
      e.max_nodes,
      e.max_depth,
      e.metadata_nodes,
      e.results,
      e.total_fields,
      e.max_fields,
      e.models,
    ),
  )
}

///|
pub fn start_planned_captured_run(
  original : CapturedRunConstructionPlan,
) -> CapturedRunIssuancePreparation? {
  guard original.inputs is Some(inputs) else { return None }
  original.inputs = None
  let issuer = start_captured_computation_preparation(
    inputs,
    original.max_workspace,
  )
  issuer.source_work = original.extent.source_work
  Some(issuer)
}

///|
pub fn cancel_capture_construction_plan(
  original : CapturedRunConstructionPlan,
) -> Unit {
  original.inputs = None
}

///|
/// The exact original Run definition, not a CID substitute or a new binding.
pub fn capture_construction_run_definition(
  original : CapturedRunConstructionPlan,
) -> PublicationContract? {
  match original.inputs {
    Some(inputs) => Some(inputs.run_definition)
    None => None
  }
}

///|
pub fn capture_construction_invocation(
  original : CapturedRunConstructionPlan,
) -> PublicationContract? {
  match original.inputs {
    Some(inputs) => Some(inputs.invocation)
    None => None
  }
}
