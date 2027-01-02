///|
test "captured INFER retains its original result port before a managed Graph suffix" {
  let (original, _, _, _) = composed_infer_run_materials_fixture()
  let source = @checked.checked_environment(
    @strategy.graph_program(original.graph),
  )
  let writer = @encode.writer(100000, 10000, 64)
  @environment.emit(source, writer)
  let body = @encode.finish(writer)
    .replace(
      old="\"evidence_bundle_cid\":\"" + @environment.cid(source) + "\",",
      new="",
    )
    .replace(
      old="\"max_graph_input_edges\":",
      new="\"max_graph_construction_edges\":1000," +
        "\"max_graph_construction_input_rows\":1000," +
        "\"max_graph_construction_nodes\":1000,\"max_graph_input_edges\":",
    )
  let unsigned = parse_plan_identity_value(body, 100000, 10000, 64).unwrap()
  let cid = @canonical.cid_value(unsigned, 100000, 10000, 64)
  let wire = @canonical.stringify_value(
    @canonical.object_with_string_field(unsigned, "evidence_bundle_cid", cid).unwrap(),
    100000,
    10000,
    64,
  )
  let environment = admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: true, tea: false, calendar: false, text_rank: false, },
    graph=true,
  ).unwrap()
  let document =
    #|{
    #|  "version": "actql/0.1", "id": "captured-model-graph",
    #|  "stages": [{
    #|    "id": "main", "inputs": {"remote": {"connector": "crm/main", "resource": "r"}},
    #|    "steps": [
    #|      {"filter": "id >= 0"},
    #|      {"select": ["id", "amount"]},
    #|      {"derive": {"text": {"literal": "original source input"}}},
    #|      {"assert_rows": {"unique_by": ["id"]}},
    #|      {"infer": {"contract": "model-task:risk-score.v1", "key": "id",
    #|        "input": {"text": {"field": "text"}}}, "as": "inferred"},
    #|      {"derive": {"record_key": "id", "status": "outcome"}, "as": "classified"},
    #|      {"graph": {"version": "actql-graph-constructor/0.1", "nodes": [{
    #|        "name": "Record", "from": "classified", "key": ["record_key"], "labels": [{
    #|          "name": "Record", "properties": {"mode": "columns", "columns": [
    #|            {"from": "status", "to": "status"}
    #|          ]}
    #|        }]
    #|      }], "edges": []}, "as": "g"},
    #|      {"from": "g", "node_rows": {"definition": "Record"}},
    #|      {"sort": [{"record_key": "asc"}], "as": "ordered"}
    #|    ],
    #|    "results": {"rows": {"from": "ordered", "fields": ["record_key", "status"]}}
    #|  }],
    #|  "results": {"answer": {"from": {"stage": "main", "result": "rows"}}}
    #|}
  let prepared = match
    prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Check(issue)) =>
      match @checked.diagnostic_cause(issue) {
        @checked.LocalConstructionFailure::Source(
          @checked.SourceFailure::SourceView(
            Program(Program(Pipeline(_, nested))),
          ),
        ) => fail(@debug.to_string(nested.kind))
        cause => raise cause
      }
    Err(Graph(issue)) => fail(@debug.to_string(issue))
    Err(_) => fail("the checked acquired Model and Graph Program must prepare")
  }
  assert_eq(prepared_client_captured_prefix_count(prepared), 1)
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let (model_task, unit, model_step) = client_infer_occurrence_coordinates(
    occurrence,
  )
  assert_eq((unit, model_step), (0, 4))
  assert_eq(client_infer_occurrence_output_step(occurrence), Some(model_step))
  let graph = prepared.graph
  let interval = @strategy.graph_task_interval(graph, model_task).unwrap()
  assert_eq(
    (interval.unit, interval.first, interval.end),
    (unit, model_step, model_step + 1),
  )
  let mut predecessor = @strategy.graph_stage_operation_task(graph, unit, 0).unwrap()
  for step in 1..<=8 {
    let consumer = @strategy.graph_stage_operation_task(graph, unit, step).unwrap()
    if consumer != predecessor {
      let edge = @strategy_view.graph_task_output_ports(graph, predecessor)
        .unwrap()
        .iter()
        .filter_map(port => {
          match port {
            @strategy_view.TaskDataOutput(edge) if edge.consumer == consumer =>
              Some(edge)
            _ => None
          }
        })
        .find_first(edge => edge.operation_input == Some((step, 0)))
        .unwrap()
      assert_eq(edge.producer, predecessor)
      assert_eq(edge.target, @pipeline.Step(step - 1))
      let owner = @strategy.graph_task_owner(graph, consumer).unwrap()
      assert_eq(
        @strategy_view.graph_task_operation_receiving_slot(
          graph, consumer, owner, step, 0,
        ),
        Some(edge.input),
      )
    }
    predecessor = consumer
  }
  let result_task = @strategy.graph_result_task(graph, 0).unwrap()
  assert_eq(result_task, predecessor)
  assert_true(result_task != model_task)
  assert_true(@strategy.graph_ordered_inputs_complete(graph))
  let bounds = {
    ..run_materials_limits(),
    sequence: client_standard_values_sequence_limits(),
  }
  let component = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let compilation = issue_prepared_client_multi_infer_compilation(
    prepared,
    [component],
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  assert_eq(compilation.infers.length(), 1)
  assert_true(physical_equal(compilation.infers[0], component))
  assert_eq(client_task_compilation_result_names(compilation), ["answer"])
  let selected = @strategy.graph_result_occurrence(graph, 0).unwrap()
  let port = @execution.managed_result_occurrence_port(selected)
  assert_eq(@results.port_target(port), @pipeline.Step(8))
  guard compilation.plan.plan.transformations is [projection] else {
    fail("Expected projection of the original ordered Result")
  }
  assert_true(physical_equal(projection.occurrence, selected))
  assert_eq(client_result_transformation_task(projection), result_task)
  let result_node = client_compilation_result_node_id(projection.result)
  assert_eq(model_result_plan_roots(compilation.plan.plan.wire), [
    ("answer", "requested_result", result_node, "projected"),
  ])
  let producer = issue_prepared_client_task_fragment(
    prepared,
    result_task,
    bounds.sequence,
    100000,
    10000,
    100,
  ).unwrap()
  let body = parse_plan_identity_value(
    compilation.plan.plan.wire,
    100000,
    10000,
    100,
  ).unwrap()
  guard @canonical.object_field(body, "data_edges")
    is Some(@canonical.Array(edges)) else {
    fail("Missing Result projection input")
  }
  let incoming = @canonical.array_values(edges).filter(edge => {
    @canonical.object_field(edge, "to") is Some(to) &&
    composed_infer_wire_ref(to, result_node, "input_0")
  })
  assert_eq(incoming.length(), 1)
  assert_true(
    @canonical.object_field(incoming[0], "from") is Some(from) &&
    composed_infer_wire_ref(from, producer.node_id, producer.output_port),
  )
  assert_true(
    @canonical.object_field(incoming[0], "contract_cid")
    is Some(@canonical.String(cid)) &&
    cid == producer.output_contract_cid,
  )
}

///|
fn captured_infer_result_fixture(
  model_result~ : Bool = false,
) -> (PreparedClientEffectComputation, ClientInferPlanGraph) raise {
  let (_, _, base_limits) = client_composed_effect_base_fixture()
  let (original, _, _, _) = composed_infer_run_materials_fixture()
  let checked = @strategy.graph_program(original.graph)
  let environment = @checked.checking_environment(
    @checked.checked_environment(checked),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    model_tasks=@checked.checked_model_tasks(checked),
  )
  let document =
    #|{"version":"actql/0.1","id":"captured-infer-result","stages":[{"id":"left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"classify","inputs":{"left_rows":{"result":{"stage":"left","result":"rows"}},"right_rows":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":2,"select":{"id":"left.id","value":"right.amount"}}},{"derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]},"as":"joined"},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"join":{"with":"joined","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"value":"right.value"}}},{"select":["value"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"}}}}}],"results":{"published":{"from":{"stage":"classify","result":"rows"}}}}
  // Public Result and Effect input are different checked occurrences in the
  // same Unit. The Result precedes the later Effect-only projection.
  let document = document
    .replace(
      old="\"select\":{\"value\":\"right.value\"}}}",
      new="\"select\":{\"value\":\"right.value\"}},\"as\":\"reviewed\"}",
    )
    .replace(
      old="\"rows\":{\"from\":\"selected\",\"fields\":[\"value\"]}",
      new="\"rows\":{\"from\":\"reviewed\",\"fields\":[\"value\"]},\"write_rows\":{\"from\":\"selected\",\"fields\":[\"value\"]}",
    )
    .replace(
      old="\"from\":{\"result\":\"rows\"}",
      new="\"from\":{\"result\":\"write_rows\"}",
    )
  let document = if model_result {
    document.replace(
      old="\"rows\":{\"from\":\"reviewed\",\"fields\":[\"value\"]}",
      new="\"rows\":{\"from\":\"inferred\",\"fields\":[\"id\",\"outcome\",\"value\"]}",
    )
  } else {
    document
  }
  let owner = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    { ..base_limits, program: client_standard_program_preparation_limits(), },
  ).unwrap()
  let occurrence = prepared_client_effect_infer_occurrence(owner).unwrap()
  let (model_task, unit, model_step) = client_infer_occurrence_coordinates(
    occurrence,
  )
  assert_eq((unit, model_step), (2, 3))
  let graph = occurrence.owner.graph
  let effect = graph.effect_members()[0]
  let effect_task = effect.producer_task().unwrap()
  let expected_result_step = if model_result {
    model_step
  } else {
    model_step + 1
  }
  let result_task = @strategy.graph_stage_operation_task(
    graph, unit, expected_result_step,
  ).unwrap()
  assert_eq(@strategy.graph_result_task(graph, 0), Some(result_task))
  let result = @strategy.graph_result_occurrence(graph, 0).unwrap()
  assert_eq(
    @results.port_target(@execution.managed_result_occurrence_port(result)),
    @pipeline.Step(expected_result_step),
  )
  assert_eq(
    @strategy.graph_stage_operation_task(graph, unit, model_step),
    Some(model_task),
  )
  assert_eq(
    @strategy.graph_task_target(graph, effect_task),
    Some(@pipeline.Step(5)),
  )
  assert_true(result_task != effect_task)
  let component = issue_prepared_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(
      occurrence.owner,
      occurrence=Some(occurrence),
    ),
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    run_materials_limits().sequence,
    100000,
    10000,
    100,
    include_results=false,
  ).unwrap()
  (owner, component)
}

///|
fn compile_captured_infer_result(
  owner : PreparedClientEffectComputation,
  component : ClientInferPlanGraph,
) -> ClientEffectCompilation raise {
  match
    issue_prepared_client_effect_compilation(
      owner,
      run_materials_manifests(),
      run_materials_limits().sequence,
      1000,
      10000,
      100000,
      10000,
      100,
      infer=Some(component),
      source_free_policy=None,
    ) {
    Ok(value) => value
    Err(Graph(Fragment(_))) => fail("original intermediate Result fragment")
    Err(Graph(InvalidEdge)) => fail("original intermediate Result edge")
    Err(Graph(ContractMismatch)) =>
      fail("original intermediate Result contract")
    Err(Graph(Root(_))) => fail("original intermediate Result root")
    Err(Graph(_)) => fail("original intermediate Result graph")
    Err(Template(_)) => fail("original intermediate Result template")
    Err(Plan(_)) => fail("original intermediate Result plan")
    Err(Material(_)) => fail("original intermediate Result material")
    Err(Compilation(_)) =>
      fail("original intermediate Result compilation admission")
    Err(_) => fail("original intermediate Result preparation")
  }
}

///|
fn model_result_plan_roots(
  wire : String,
) -> Array[(String, String, String, String)] {
  let plan = parse_plan_identity_value(wire, 100000, 10000, 100).unwrap()
  guard @canonical.object_field(plan, "root_refs")
    is Some(@canonical.Array(roots)) else {
    abort("the checked plan must issue its root list")
  }
  @canonical.array_values(roots).map(root => {
    let text = (value, field) => {
      guard @canonical.object_field(value, field)
        is Some(@canonical.String(text)) else {
        abort("the issued root must identify its exact port")
      }
      text
    }
    let from = @canonical.object_field(root, "ref").unwrap()
    (
      text(root, "name"),
      text(root, "role"),
      text(from, "node_id"),
      text(from, "port"),
    )
  })
}

///|
fn checked_model_result_root(
  owner : PreparedClientProgram,
  task : Int32,
  name : String,
  role : String,
) -> (String, String, String, String) {
  let fragment = issue_prepared_client_task_fragment(
    owner,
    task,
    run_materials_limits().sequence,
    100000,
    10000,
    100,
  ).unwrap()
  (name, role, fragment.node_id, fragment.output_port)
}

///|
fn assert_captured_infer_result_roots(
  compiled : ClientEffectCompilation,
  component : ClientInferPlanGraph,
) -> Unit raise {
  let owner = component.owner
  let graph = owner.graph
  let result = @strategy.graph_result_task(graph, 0).unwrap()
  let effect = graph.effect_members()[0].producer_task().unwrap()
  let (model, _, _) = client_infer_occurrence_coordinates(component.occurrence)
  assert_true(result != model && result != effect && model != effect)
  assert_eq(model_result_plan_roots(compiled.compiled.plan.plan.wire), [
    checked_model_result_root(owner, result, "published", "requested_result"),
    checked_model_result_root(owner, effect, "save", "effect_result"),
  ])
}

///|
test "captured JOIN INFER Result retains its original intermediate producer in an Effect compilation" {
  let (owner, component) = captured_infer_result_fixture()
  let compiled = compile_captured_infer_result(owner, component)
  assert_eq(compiled.compiled.result_names, ["published"])
  // This task now completes the exact named one-field Relation itself.
  // No redundant projection may substitute a different producer occurrence.
  assert_eq(compiled.compiled.plan.plan.transformations.length(), 0)
  assert_true(physical_equal(compiled.compiled.infer.unwrap(), component))
  assert_true(
    client_infer_result_producer(
      component.occurrence,
      0,
      component.result_producers,
    )
    is None,
  )
  assert_captured_infer_result_roots(compiled, component)
  let allowed = issue_client_effect_allowed_run(
    compiled,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "namespace-a", "intermediate-infer-result", "2026-10-20T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(
    bind_client_effect_compiled_run(owner, allowed, definition) is Ok(_),
  )
  let foreign = captured_infer_result_fixture().0
  assert_true(
    issue_prepared_client_effect_compilation(
      foreign,
      run_materials_manifests(),
      run_materials_limits().sequence,
      1000,
      10000,
      100000,
      10000,
      100,
      infer=Some(component),
      source_free_policy=None,
    )
    is Err(ForeignInferOwner),
  )
}

///|
test "captured INFER Result transformation refuses a foreign occurrence and wrong producer step or port" {
  let (_, component) = captured_infer_result_fixture(model_result=true)
  let occurrence = component.occurrence
  let producer = client_infer_result_producer(
    occurrence,
    0,
    component.result_producers,
  ).unwrap()
  let original = issue_client_result_plan_parts(
    component.owner,
    0,
    producer.1,
    producer.2,
    producer.3,
    100000,
    10000,
    100,
    infer_output=Some((occurrence, producer.0)),
  ).unwrap()
  assert_true(original.transformation is None)
  let from = @canonical.object_field(original.root, "ref").unwrap()
  guard @canonical.object_field(from, "node_id")
    is Some(@canonical.String(node)) &&
    @canonical.object_field(from, "port") is Some(@canonical.String(port)) else {
    abort("the actual Model producer must own the published port")
  }
  assert_eq((node, port), (producer.1, producer.2))
  let (_, foreign) = captured_infer_result_fixture(model_result=true)
  let foreign_occurrence = foreign.occurrence
  for
    (selected, step, port) in [
      (foreign_occurrence, producer.0, producer.2),
      (occurrence, producer.0 + 1, producer.2),
      (occurrence, producer.0, "foreign-output"),
    ] {
    assert_true(
      issue_client_result_plan_parts(
        component.owner,
        0,
        producer.1,
        port,
        producer.3,
        100000,
        10000,
        100,
        infer_output=Some((selected, step)),
      )
      is Err(Root(RequiresResultTransformation)),
    )
  }
}

///|
test "direct INFER component keeps an intermediate Result before the final Effect projection" {
  let (owner, original) = captured_infer_result_fixture()
  let component = issue_prepared_client_composed_infer_plan_graph(
    original.occurrence,
    original.execution,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    run_materials_limits().sequence,
    100000,
    10000,
    100,
  ).unwrap()
  assert_eq(component.graph.transformations.length(), 0)
  assert_eq(model_result_plan_roots(component.graph.wire), [])
  let compiled = compile_captured_infer_result(owner, component)
  assert_captured_infer_result_roots(compiled, component)
}
