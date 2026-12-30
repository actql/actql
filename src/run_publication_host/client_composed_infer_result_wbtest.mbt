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
  assert_eq(client_infer_occurrence_coordinates(occurrence), (0, 0, 4))
  assert_eq(client_infer_occurrence_output_step(occurrence), Some(4))
  let graph = prepared.graph
  assert_eq(@strategy.graph_task_count(graph), 5)
  assert_true(graph.task_extent_at(0) is Some(@strategy_view.Prefix(4)))
  assert_eq(@strategy.graph_task_prefix_end(graph, 0), Some(4))
  assert_eq(@strategy.graph_task_selected_step(graph, 0), None)
  for consumer in 1..<5 {
    let step = consumer + 4
    assert_eq(@strategy.graph_task_selected_step(graph, consumer), Some(step))
    let edge = @strategy.graph_data_at(graph, consumer - 1).unwrap()
    assert_eq(
      (edge.producer, edge.consumer, edge.target),
      (consumer - 1, consumer, @pipeline.Step(step - 1)),
    )
    assert_eq(@strategy.data_edge_operation_input(edge), Some((step, 0)))
  }
  assert_eq(@strategy.graph_result_task(graph, 0), Some(4))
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
}

///|
fn captured_infer_result_fixture() -> (
  PreparedClientEffectComputation,
  ClientInferPlanGraph,
) raise {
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
  assert_eq(client_infer_occurrence_coordinates(occurrence), (2, 2, 3))
  assert_eq(
    @strategy.graph_task_target(occurrence.owner.graph, 2),
    Some(@pipeline.Step(4)),
  )
  assert_eq(@strategy.graph_task_prefix_end(occurrence.owner.graph, 2), Some(4))
  assert_eq(
    @strategy.graph_task_selected_step(occurrence.owner.graph, 3),
    Some(5),
  )
  assert_eq(
    @strategy.graph_stage_target_task(
      occurrence.owner.graph,
      2,
      @pipeline.Step(4),
    ),
    Some(2),
  )
  assert_eq(
    @strategy.graph_stage_target_task(
      occurrence.owner.graph,
      2,
      @pipeline.Step(5),
    ),
    Some(3),
  )
  assert_eq(
    @results.port_target(
      @execution.managed_result_occurrence_port(
        @strategy.graph_result_occurrence(occurrence.owner.graph, 0).unwrap(),
      ),
    ),
    @pipeline.Step(4),
  )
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
test "captured JOIN INFER Result retains its original intermediate producer in an Effect compilation" {
  let (owner, component) = captured_infer_result_fixture()
  let compiled = match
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
  assert_eq(compiled.compiled.result_names, ["published"])
  // This task now completes the exact named one-field Relation itself.
  // No redundant projection may substitute a different producer occurrence.
  assert_eq(compiled.compiled.plan.plan.transformations.length(), 0)
  assert_true(physical_equal(compiled.compiled.infer.unwrap(), component))
  let producer = client_infer_result_producer(
    component.occurrence,
    0,
    component.result_producers,
  ).unwrap()
  assert_eq(producer.0, 4)
  assert_eq(producer.1, "task_2_after_infer_4")
  assert_eq(producer.1, component.output.node_id)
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
  let run = bind_client_effect_compiled_run(owner, allowed, definition).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 100000,
    attempts: 32,
    holdings: 32,
    transfer_bytes: 1000000L,
    retained_bytes: 1000000L,
    execution_bytes: 1000000L,
  }).unwrap()
  // Complete dependency traversal must retain both exact Result producers.
  // The empty capture list fails the existing arity check before capture identity.
  assert_true(
    open_prepared_multi_captured_client_effect_run(run, [], ledger)
    is Err(Run(@strategy.UnsupportedGraph)),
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
  let (_, component) = captured_infer_result_fixture()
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
  assert_true(
    @canonical.object_field(from, "node_id")
    is Some(@canonical.String("task_2_after_infer_4")),
  )
  let (_, foreign) = captured_infer_result_fixture()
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
  let (_, original) = captured_infer_result_fixture()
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
  let graph = parse_plan_identity_value(
    component.graph.wire,
    100000,
    10000,
    100,
  ).unwrap()
  guard @canonical.object_field(graph, "root_refs")
    is Some(@canonical.Array(roots)) else {
    fail("original component roots")
  }
  assert_eq(@canonical.array_values(roots).length(), 1)
  let from = @canonical.object_field(@canonical.array_values(roots)[0], "ref").unwrap()
  assert_true(
    @canonical.object_field(from, "node_id")
    is Some(@canonical.String("task_2_after_infer_4")),
  )
}
