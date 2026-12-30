///|
// The exact completed Unit and supplied Source originals belong to the same
// physical Run as the Model Read scope. This remains a semantic issuer, not
// authority to dispatch or to publish a public Program Result.
struct ClientWholeLocalUnitOriginal {
  scope : ClientModelReadScope
  definition : @publication.PublicationContract
  run : @strategy.CapturedDAG
  unit : Int32
  results : @strategy.CapturedCompletedUnitResults
  sources : ClientInferComposedSources
  request : ClientRequestIdentity
  model : ClientWholeModelUnitOriginal?
  imports : Array[ClientWholeUnitResultInput]
}

///|
pub type ClientWholeLocalUnitInvocation = ClientLocalUnitInvocation[
  ClientWholeLocalUnitOriginal,
]

///|
/// The original import staged before its checked consumer starts.
struct ClientWholeUnitResultInput {
  task : Int32
  index : Int32
  edge : Int32
  interface : @checked.BuiltResultInterface
  artifact : ClientWholeLocalResultArtifact
  manifest : ClientWholeLocalResultManifest
  read : @execution.ProducerRead
}

///|
pub fn prepare_client_whole_unit_result_input(
  task : Int32,
  index : Int32,
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
  read : @execution.ProducerRead,
) -> ClientWholeUnitResultInput? {
  let producer = artifact.invocation.owner
  let graph = @strategy.captured_dag_graph(producer.run)
  guard @strategy.graph_task_unit_index(graph, task) is Some(unit) &&
    producer.unit < unit &&
    @checked.unit_result_import_at(@strategy.graph_program(graph), unit, index)
    is Some(interface) &&
    artifact.invocation.unit_definition_cid ==
    interface.producer_unit_definition_cid &&
    artifact.source.result_name == interface.result_name &&
    client_whole_local_result_manifest_member(manifest, artifact) is Some(_) &&
    client_whole_unit_result_import_edge(producer.run, task, index)
    is Some(edge) &&
    @strategy.captured_completed_unit_result_input_matches(
      artifact.custody,
      edge,
      read,
    ) else {
    return None
  }
  Some({ task, index, edge, interface, artifact, manifest, read, })
}

///|
pub fn order_client_whole_unit_result_inputs(
  inputs : Array[ClientWholeUnitResultInput],
) -> Unit {
  inputs.sort_by((a, b) => a.index.compare(b.index))
}

///|
fn client_whole_unit_result_input_current(
  original : ClientWholeLocalUnitOriginal,
  input : ClientWholeUnitResultInput,
  index : Int32,
) -> Bool {
  let producer = input.artifact.invocation.owner
  let graph = @strategy.captured_dag_graph(original.run)
  index == input.index &&
  @strategy.graph_task_unit_index(graph, input.task) == Some(original.unit) &&
  physical_equal(original.run, producer.run) &&
  physical_equal(original.request, producer.request) &&
  physical_equal(original.definition, producer.definition) &&
  @checked.unit_result_import_at(
    @strategy.graph_program(graph),
    original.unit,
    index,
  )
  is Some(checked) &&
  physical_equal(checked, input.interface) &&
  client_whole_local_result_manifest_member(input.manifest, input.artifact)
  is Some(_) &&
  @strategy.captured_completed_unit_result_input_retained(
    input.artifact.custody,
    input.edge,
    input.read,
  )
}

///|
fn client_whole_local_unit_owners_match(
  scope : ClientModelReadScope,
  definition : @publication.PublicationContract,
  run : @strategy.CapturedDAG,
  unit : Int32,
  results : @strategy.CapturedCompletedUnitResults,
  sources : ClientInferComposedSources,
) -> Bool {
  let compiled = scope.origin.compiled
  let plan = scope.origin.plan
  compiled.definition_binding is Some(facts) &&
  client_compiled_run_definition_facts_match(facts, compiled, definition) &&
  physical_equal(scope.ledger, @strategy.captured_dag_ledger(run)) &&
  client_model_read_scope_live(scope, compiled, definition, plan) &&
  @strategy.captured_completed_unit_results_match(results, run, unit) &&
  client_infer_composed_whole_sources_original(sources, plan.occurrence)
}

///|
fn client_whole_unit_result_inputs_current(
  original : ClientWholeLocalUnitOriginal,
) -> Bool {
  for index, input in original.imports {
    if !client_whole_unit_result_input_current(original, input, index) {
      return false
    }
  }
  true
}

///|
fn client_whole_local_unit_original_live(
  original : ClientWholeLocalUnitOriginal,
) -> Bool {
  client_whole_local_unit_owners_match(
    original.scope,
    original.definition,
    original.run,
    original.unit,
    original.results,
    original.sources,
  ) &&
  client_whole_unit_result_inputs_current(original)
}

///|
/// Take one complete producer Unit from its existing installed Run and funded
/// Model Read scope. The two funding callbacks precede the control inventory
/// and the actual semantic invocation wire respectively.
pub fn prepare_client_whole_local_unit_invocation(
  scope : ClientModelReadScope,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  run : @strategy.CapturedDAG,
  results : @strategy.CapturedCompletedUnitResults,
  sources : ClientInferComposedSources,
  unit : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund_original : (Int32) -> Bool,
  fund_body : (String, @encode.EncodingConstructionGeometry) -> Bool,
  imports~ : Array[ClientWholeUnitResultInput] = [],
) -> Result[ClientWholeLocalUnitInvocation, ClientEffectLocalInvocationIssue] {
  let compiled = scope.origin.compiled
  let graph = compiled.owner.graph
  let program = @strategy.graph_program(graph)
  let count = sources.inputs.length().to_int64() + imports.length().to_int64()
  guard count > 0 &&
    count <= max_nodes.to_int64() &&
    unit < scope.origin.plan.occurrence.stage &&
    @checked.unit_definition_cid(program, unit) is Some(unit_definition) &&
    @checked.unit_used_values_cid(program, unit) is Some(used_values) &&
    @checked.unit_contracts_cid(program, unit) is Some(contracts) &&
    @checked.unit_pipeline(program, unit) is Some(pipeline) &&
    client_effect_source_unit_without_model(pipeline) &&
    @checked.unit_result_import_count(program, unit) == Some(imports.length()) &&
    @checked.unit_import_cid_count(program, unit) == Some(imports.length()) else {
    return Err(MissingUnit)
  }
  if !client_whole_local_unit_owners_match(
      scope, definition, run, unit, results, sources,
    ) {
    return Err(ForeignCapturedInput)
  }
  if !fund_original(count.to_int()) {
    return Err(Encoding)
  }
  let original : ClientWholeLocalUnitOriginal = {
    scope,
    definition,
    run,
    unit,
    results,
    sources,
    request,
    model: None,
    imports: imports.copy(),
  }
  if !client_whole_local_unit_original_live(original) ||
    !client_infer_composed_whole_sources_match_run(
      sources,
      run,
      after_completion=true,
    ) {
    return Err(ForeignCapturedInput)
  }
  let observations : Array[String] = Array(capacity=count.to_int())
  for input in sources.inputs {
    guard input.original is Whole(acquisition) else {
      return Err(ForeignSourceObservation)
    }
    let declaration = @acquisition.declaration(
      @acquisition.mode_input(@acquisition.source_acquisition_mode(acquisition)),
    )
    // The Model's original Read includes the whole joined Source set. This
    // producer attests only the checked inputs assigned to its own Unit.
    if declaration.stage_index != unit {
      continue
    }
    guard @publication.model_source_observation_matches_authority(
      input.observation,
      client_request_authority_scope_cid(request),
    ) else {
      return Err(ForeignSourceObservation)
    }
    observations.push(
      @publication.model_source_observation_fields(input.observation).0,
    )
  }
  for imported in original.imports {
    let current = () => client_whole_local_unit_original_live(original)
    match
      encode_client_result_import(
        unit_definition,
        imported.interface,
        client_whole_local_result_artifact_cid(imported.artifact),
        imported.manifest.cid,
        current,
        max_bytes,
        max_nodes,
        max_depth,
        Some(fund_body),
      ) {
      Ok((cid, _)) => observations.push(cid)
      Err(ForeignInput) => return Err(ForeignResultImport)
      Err(_) => return Err(Encoding)
    }
  }
  if observations.is_empty() {
    return Err(MissingCapturedInput)
  }
  if !original.imports.is_empty() {
    observations.sort_by(@canonical_value.compare_utf16)
  }
  // The wire funding callback may run Host code. Recheck both the exact
  // nominal owner and the physical reads before the writer takes the body.
  issue_client_local_unit_invocation(
    original,
    unit,
    unit_definition,
    used_values,
    contracts,
    @checked.checked_local_policy_cid(program),
    observations,
    max_bytes,
    max_nodes,
    max_depth,
    before_body=Some((name, geometry) => {
      fund_body(name, geometry) &&
      client_whole_local_unit_original_live(original) &&
      client_infer_composed_whole_sources_match_run(
        sources,
        run,
        after_completion=true,
      )
    }),
  )
}

///|
/// Compare the exact local Invocation's owners without running a Source
/// callback. The caller retains its existing current-authority fence.
pub fn client_whole_local_unit_invocation_matches(
  value : ClientWholeLocalUnitInvocation,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  run : @strategy.CapturedDAG,
) -> Bool {
  let original = value.owner
  physical_equal(original.scope.origin.compiled, compiled) &&
  physical_equal(original.definition, definition) &&
  physical_equal(original.request, request) &&
  physical_equal(original.run, run) &&
  client_whole_local_unit_original_live(original)
}
