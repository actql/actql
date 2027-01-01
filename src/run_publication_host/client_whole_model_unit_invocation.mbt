///|
/// A completed Model Unit contributes its own semantic observation and the
/// imports read at that Unit. Its original Model and Result remain borrowed.
priv struct ClientWholeModelUnitOriginal {
  call : ClientInferCallScope
  model : @publication.CapturedEffectDependencyBody
  imports : Array[ClientScopeResultImportObservation]
  current : () -> Bool
}

///|
fn client_whole_model_unit_sources_match(
  original : ClientWholeLocalUnitOriginal,
  ports : Array[(Int32, String)],
  call : ClientInferCallScope,
) -> Bool {
  if ports.is_empty() && call.source is Some(_) {
    return false
  }
  if call.sources.length() != ports.length() ||
    call.named_sources.length() != ports.length() {
    return false
  }
  for index, port in ports {
    guard original.sources.get(port.0) is Some(input) else { return false }
    if !physical_equal(call.sources[index], input.observation) ||
      call.named_sources[index].0 != port.1 ||
      !physical_equal(call.named_sources[index].1, input.observation) ||
      !@publication.model_source_observation_matches_authority(
        input.observation,
        client_request_authority_scope_cid(original.request),
      ) {
      return false
    }
  }
  true
}

///|
/// The completed Model owner supplies the checked A Scope and its observed
/// outcomes. The same Run lends the completed Unit and original Whole
/// captures. Both owners are fenced after each writer funding callback.
pub fn issue_client_whole_model_unit_invocation(
  scope : ClientModelReadScope,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  run : @strategy.CapturedDAG,
  results : @strategy.CapturedCompletedUnitResults,
  sources : ClientInferComposedSources?,
  call : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  outcome : @execution.CompletedRelationExportReceipt,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  original_current : () -> Bool,
  fund_controls : (Int32) -> Bool,
  fund_body : (String, @encode.EncodingConstructionGeometry) -> Bool,
) -> Result[ClientWholeLocalUnitInvocation, ClientEffectLocalInvocationIssue] {
  let compiled = scope.origin.compiled
  let plan = scope.origin.plan
  let unit = plan.occurrence.stage
  let program = @strategy.graph_program(compiled.owner.graph)
  let identity = prepared_client_identity(compiled.owner)
  let provenance = plan.occurrence.input.provenance
  let (receipt_inputs, observation_ports) = match sources {
    Some(original) => {
      guard physical_equal(original.occurrence, plan.occurrence) else {
        return Err(ForeignCapturedInput)
      }
      (original.inputs, original.observation_ports)
    }
    None => {
      guard client_whole_local_unit_source_free_original(plan.occurrence, run) else {
        return Err(ForeignCapturedInput)
      }
      (Map([]), [])
    }
  }
  guard compiled.compilation is Tasks(_) &&
    physical_equal(call.owner, compiled.owner) &&
    physical_equal(call.plan, plan) &&
    identity.program_definition_cid == request.program_definition_cid &&
    identity.parameter_values_cid == request.parameter_values_cid &&
    @checked.unit_definition_cid(program, unit) is Some(unit_definition) &&
    @checked.unit_used_values_cid(program, unit) is Some(used_values) &&
    @checked.unit_contracts_cid(program, unit) is Some(contracts) else {
    return Err(ForeignCapturedInput)
  }
  let import_count = provenance.result_import_ordinals().length()
  let count = 1L + receipt_inputs.length().to_int64() + import_count.to_int64()
  guard count <= max_nodes.to_int64() &&
    call.unit_definition_cid == unit_definition &&
    call.source_ordinal == plan.occurrence.step &&
    client_whole_model_observation_matches(call, model, outcome) else {
    return Err(ForeignSourceObservation)
  }
  let whole : ClientWholeLocalUnitOriginal = {
    scope,
    definition,
    run,
    unit,
    results,
    sources: receipt_inputs,
    request,
    model: None,
    imports: [],
  }
  let current = () => {
    client_whole_local_unit_original_live(whole) &&
    client_whole_model_unit_sources_match(whole, observation_ports, call) &&
    client_infer_call_scope_matches(call, compiled.owner, call.input) &&
    (match sources {
      Some(original) =>
        client_infer_composed_sources_match_run(original, run, true)
      None => client_whole_local_unit_source_free_original(plan.occurrence, run)
    }) &&
    original_current() &&
    client_whole_model_outcome_matches(call, outcome) &&
    call.whole_terminal is Recorded(_) &&
    client_whole_local_unit_original_live(whole) &&
    client_infer_result_input_inventory_current(call) &&
    client_whole_model_unit_sources_match(whole, observation_ports, call)
  }
  if !current() {
    return Err(ForeignCapturedInput)
  }
  if !fund_controls(count.to_int()) || !current() {
    return Err(Encoding)
  }
  let backed = (name, geometry) => fund_body(name, geometry) && current()
  let imports = match
    issue_original_scope_result_import_observations(
      program,
      call,
      WholeScope(run, request, definition),
      max_bytes,
      max_nodes,
      max_depth,
      before_body=Some((name, geometry, _) => backed(name, geometry)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original : ClientWholeModelUnitOriginal = {
    call,
    model,
    imports,
    current,
  }
  let observations = [
    @publication.captured_effect_dependency_body_cid(original.model),
  ]
  for imported in original.imports {
    observations.push(imported.cid)
  }
  for _, input in receipt_inputs {
    guard input.original_stage() is Some(stage) else {
      return Err(ForeignSourceObservation)
    }
    // Imported Source provenance is carried by the exact Result.
    // Only this Unit's declared Source is an immediate observation.
    if stage == original.call.plan.occurrence.stage {
      observations.push(
        @publication.model_source_observation_fields(input.observation).0,
      )
    }
  }
  observations.sort_by(@canonical_value.compare_utf16)
  issue_client_local_unit_invocation(
    { ..whole, model: Some(original), },
    unit,
    unit_definition,
    used_values,
    contracts,
    @checked.checked_local_policy_cid(program),
    observations,
    max_bytes,
    max_nodes,
    max_depth,
    before_body=Some((name, geometry, _) => {
      fund_body(name, geometry) && (original.current)()
    }),
  )
}
