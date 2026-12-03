///|
pub(all) enum ClientBoundTemplateIssue {
  ValuesGraph(ClientValuesPlanGraphIssue)
  UnsupportedPipeline
  OpaqueBindings(ClientEmptyInvocationBindingsIssue)
  Evidence(@publication.RunEvidenceValueIssue)
}

///|
pub(all) enum ClientTaskBoundTemplateIssue {
  Graph(ClientTaskPlanGraphIssue)
  OpaqueBindings(ClientEmptyInvocationBindingsIssue)
  Evidence(@publication.RunEvidenceValueIssue)
  Encoding
}

///|
pub(all) enum ClientInferBoundTemplateIssue {
  InvalidLimits
  ForeignGraph
  Template(ClientTaskBoundTemplateIssue)
}

///|
/// Bind the existing Infer profile to the actual prepared Program. This is
/// compilation material, not executable admission or model-egress authority.
/// The graph's unresolved physical dependencies remain explicit.
pub fn issue_prepared_client_infer_bound_template(
  value : PreparedClientProgram,
  graph : ClientInferPlanGraph,
  manifests : ClientCompilationManifests,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.RunEvidenceValue, ClientInferBoundTemplateIssue] {
  if max_wire_bytes <= 0 || max_nodes <= 0 || max_depth <= 0 {
    return Err(InvalidLimits)
  }
  if !physical_equal(value, graph.owner) {
    return Err(ForeignGraph)
  }
  issue_client_task_bound_template(
    value,
    manifests,
    max_wire_bytes,
    max_nodes,
    max_depth,
    required_profiles=client_infer_required_profiles(graph),
  ).map_err(issue => Template(issue))
}

///|
/// Bind an arbitrary checked Effect-free task graph with no opaque
/// declarations. Physical source evidence is supplied by the Observation Set
/// after capture; this template does not authorize a provider read.
pub fn issue_prepared_client_task_bound_template(
  value : PreparedClientProgram,
  manifests : ClientCompilationManifests,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.RunEvidenceValue, ClientTaskBoundTemplateIssue] {
  match
    issue_prepared_client_task_plan_graph(
      value, sequence_limits, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Graph(issue))
  }
  issue_client_task_bound_template(
    value, manifests, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
fn issue_client_task_bound_template(
  value : PreparedClientProgram,
  manifests : ClientCompilationManifests,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  required_profiles~ : Array[(String, String)] = [],
) -> Result[@publication.RunEvidenceValue, ClientTaskBoundTemplateIssue] {
  let bindings = match
    issue_prepared_client_empty_invocation_bindings(
      value, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(bindings) => bindings
    Err(issue) => return Err(OpaqueBindings(issue))
  }
  let profiles = try {
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    @encode.begin_array(writer)
    for (profile_id, contract_cid) in required_profiles {
      @encode.begin_object(writer)
      @encode.key(writer, "contract_cid")
      @encode.string_value(writer, contract_cid)
      @encode.key(writer, "profile_id")
      @encode.string_value(writer, profile_id)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(Encoding)
  }
  let identity = prepared_client_identity(value)
  let body = "{\"version\":\"actql-bound-invocation-template/0.1\"," +
    "\"program_definition_cid\":\"" +
    identity.program_definition_cid +
    "\",\"parameter_values_cid\":\"" +
    identity.parameter_values_cid +
    "\",\"invocation_bindings_cid\":\"" +
    @publication.run_evidence_value_identity(bindings) +
    "\",\"check_environment_cid\":\"" +
    prepared_client_check_environment_cid(value) +
    "\",\"grammar_manifest_cid\":\"" +
    manifests.grammar_manifest_cid +
    "\",\"required_profile_contracts\":" +
    profiles +
    "," +
    "\"barrier_contract_manifest_cid\":\"" +
    manifests.barrier_contract_manifest_cid +
    "\",\"source_evidence\":\"unbound\"}"
  @publication.seal_run_evidence_value(
    "bound_invocation_template", body, max_wire_bytes, max_nodes, max_depth,
  ).map_err(issue => Evidence(issue))
}

///|
/// Issue the source-free Bound Invocation Template from one checked Program.
/// This covers one Values-rooted task without opaque bindings or required
/// profiles.
/// Plan issuance still needs physical contract and complete fact admission.
pub fn issue_prepared_source_free_client_bound_template(
  value : PreparedClientProgram,
  manifests : ClientCompilationManifests,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.RunEvidenceValue, ClientBoundTemplateIssue] {
  let (_, _, aoa) = match
    issue_prepared_client_values_plan_graph_parts(
      value, sequence_limits, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(parts) => parts
    Err(issue) => return Err(ValuesGraph(issue))
  }
  issue_source_free_client_bound_template_from_aoa(
    value, manifests, aoa, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
// Only the same construction's checked Values graph supplies this AoA part.
// This emits compilation material, never Account or execution authorization.
fn issue_source_free_client_bound_template_from_aoa(
  value : PreparedClientProgram,
  manifests : ClientCompilationManifests,
  aoa : ClientValuesAoAParts,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.RunEvidenceValue, ClientBoundTemplateIssue] {
  guard @canonical.object_field(aoa.body, "steps")
    is Some(@canonical.Array(steps)) else {
    return Err(UnsupportedPipeline)
  }
  let steps = @canonical.array_values(steps)
  if steps.is_empty() {
    return Err(UnsupportedPipeline)
  }
  guard @canonical.object_field(steps[0], "op")
    is Some(@canonical.String("REL.values")) else {
    return Err(UnsupportedPipeline)
  }
  let bindings = match
    issue_prepared_client_empty_invocation_bindings(
      value, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(bindings) => bindings
    Err(issue) => return Err(OpaqueBindings(issue))
  }
  let identity = prepared_client_identity(value)
  let body = "{\"version\":\"actql-bound-invocation-template/0.1\"," +
    "\"program_definition_cid\":\"" +
    identity.program_definition_cid +
    "\",\"parameter_values_cid\":\"" +
    identity.parameter_values_cid +
    "\",\"invocation_bindings_cid\":\"" +
    @publication.run_evidence_value_identity(bindings) +
    "\",\"check_environment_cid\":\"" +
    prepared_client_check_environment_cid(value) +
    "\",\"grammar_manifest_cid\":\"" +
    manifests.grammar_manifest_cid +
    "\",\"required_profile_contracts\":[]," +
    "\"barrier_contract_manifest_cid\":\"" +
    manifests.barrier_contract_manifest_cid +
    "\",\"source_evidence\":\"unbound\"}"
  match
    @publication.seal_run_evidence_value(
      "bound_invocation_template", body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(template) => Ok(template)
    Err(issue) => Err(Evidence(issue))
  }
}
