///|
/// Issue the unchanged compiler artifacts with their original per-codec bounds.
/// The final writer uses the Plan dimensions that funded this construction.
/// The work observation records only the final writer's value nodes.
pub fn issue_measured_client_serialization_compilation(
  owner : PreparedClientProgram,
  component : ClientSerializationPlanGraph,
  manifests : ClientCompilationManifests,
  construction : ClientPureCompilationConstruction,
  nodes_out~ : Ref[Int64],
) -> Result[ClientTaskCompilation, ClientTaskCompilationIssue] {
  nodes_out.val = 0L
  let limits = construction.limits
  if !physical_equal(owner, component.owner) {
    return Err(ForeignSerializationOwner)
  }
  let profiles = [
    ("actql-content/0.1", @environment.compiler_content_barrier_contract_cid()),
  ]
  let template = match
    issue_client_task_bound_template(
      owner,
      manifests,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      required_profiles=profiles,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Material(TaskTemplate(issue)))
  }
  let material = match
    issue_prepared_client_execution_material_with_template(
      owner,
      manifests,
      template,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      result_plans=component.graph.result_plans,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Material(issue))
  }
  let plan = match
    issue_prepared_client_executable_plan_with_parts(
      owner,
      component.graph.wire,
      component.graph.transformations,
      material,
      limits.max_facts,
      limits.max_witnesses,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      construction.executable_plan,
      required_profiles=profiles,
      result_plans=component.graph.result_plans,
      plan_encoding_nodes_out=Some(nodes_out),
    ) {
    Ok(plan) => { plan, }
    Err(issue) => return Err(Plan(issue))
  }
  finish_client_task_compilation(
    owner,
    plan,
    template,
    component.graph,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
    serialization=Some(component),
  )
}
