///|
fn client_composed_infer_test_program(
  authored~ : String? = None,
) -> PreparedClientProgram raise {
  let fixture = client_infer_prefix_test_program()
  let environment = @checked.checking_environment(
    @checked.checked_environment(@strategy.graph_program(fixture.graph)),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    model_tasks=@checked.checked_model_tasks(
      @strategy.graph_program(fixture.graph),
    ),
  )
  let document =
    #|{"version":"actql/0.1","id":"composed-infer","stages":[{"id":"left","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"rows"}],"results":{"rows":{"from":"rows","fields":["id","text"]}}},{"id":"right","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"tag":{"type":"string","nullable":false}},"rows":[{"id":"a","tag":"match"}]},"as":"rows"}],"results":{"rows":{"from":"rows","fields":["id","tag"]}}},{"id":"classify","inputs":{"left_rows":{"result":{"stage":"left","result":"rows"}},"right_rows":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":2,"select":{"id":"left.id","text":"left.text"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"classify","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    authored.unwrap_or(document),
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  )
  match prepared {
    Ok(value) => value
    Err(Syntax(_)) => abort("composition fixture syntax")
    Err(Check(issue)) => raise @checked.diagnostic_cause(issue)
    Err(Graph(_)) => abort("composition fixture graph")
    Err(_) => abort("composition fixture preparation")
  }
}

///|
fn original_infer_graph_parts_fixture() -> (
  PreparedClientProgram,
  ClientInferPlanGraph,
) {
  let prepared = client_infer_prefix_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let bounds = run_materials_limits()
  let graph = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  (prepared, graph)
}

///|
fn assert_composed_infer_task(
  prepared : PreparedClientProgram,
  occurrence : ClientInferOccurrence,
  unit : Int32,
  step : Int32,
) -> Int32 raise {
  let graph = prepared_client_graph(prepared)
  let task = @strategy.graph_stage_operation_task(graph, unit, step).unwrap()
  let interval = @strategy.graph_task_interval(graph, task).unwrap()
  assert_eq(client_infer_occurrence_coordinates(occurrence), (task, unit, step))
  assert_eq(
    (interval.unit, interval.first, interval.end),
    (unit, step, step + 1),
  )
  assert_true(client_infer_occurrence_matches(occurrence, prepared))
  task
}

///|
fn assert_composed_infer_input(
  graph : @strategy.CheckedDAG,
  producer : Int32,
  target : @pipeline.Target,
  consumer : Int32,
  origin : @execution.TaskInputOrigin,
) -> Int32 raise {
  let selected = []
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if @strategy.data_edge_consumer(edge) == consumer &&
      @strategy_view.data_edge_input_origin(edge) == origin {
      assert_eq(@strategy.data_edge_producer(edge), producer)
      assert_eq(@strategy_view.data_edge_target(edge), target)
      assert_eq(
        @strategy.graph_task_input_origin_at(
          graph,
          consumer,
          @strategy.data_edge_input(edge),
        ),
        Some(origin),
      )
      assert_true(
        @strategy_view.graph_data_producer_target_matches(graph, edge),
      )
      selected.push(index)
    }
  }
  assert_eq(selected.length(), 1)
  selected[0]
}

///|
fn composed_infer_wire_ref(
  ref_value : @canonical.CanonicalValue,
  node : String,
  port : String,
) -> Bool {
  @canonical.object_field(ref_value, "node_id") is Some(@canonical.String(id)) &&
  id == node &&
  @canonical.object_field(ref_value, "port") is Some(@canonical.String(name)) &&
  name == port
}

///|
fn assert_composed_infer_wire_edge(
  edges : Array[@canonical.CanonicalValue],
  source : ClientTaskFragmentNode,
  destination : ClientTaskFragmentNode,
  port : String,
) -> Unit raise {
  assert_eq(
    edges
    .filter(edge => {
      @canonical.object_field(edge, "from") is Some(from) &&
      composed_infer_wire_ref(from, source.node_id, source.output_port) &&
      @canonical.object_field(edge, "to") is Some(to) &&
      composed_infer_wire_ref(to, destination.node_id, port) &&
      @canonical.object_field(edge, "contract_cid")
      is Some(@canonical.String(cid)) &&
      cid == source.output_contract_cid
    })
    .length(),
    1,
  )
}

///|
fn composed_infer_test_fragment(
  prepared : PreparedClientProgram,
  task : Int32,
) -> ClientTaskFragmentNode {
  issue_prepared_client_task_fragment(
    prepared,
    task,
    run_materials_limits().sequence,
    100000,
    10000,
    100,
  ).unwrap()
}

///|
fn assert_composed_infer_plan_input(
  plan : @canonical.CanonicalValue,
  graph : @strategy.CheckedDAG,
  index : Int32,
  source : ClientTaskFragmentNode,
  receiver : ClientTaskFragmentNode,
) -> Unit raise {
  let input = select_client_task_plan_input(graph, index, None).unwrap()
  guard @canonical.object_field(plan, "data_edges")
    is Some(@canonical.Array(plan_edges)) else {
    fail("missing compiled data edges")
  }
  let edges = @canonical.array_values(plan_edges)
  match
    issue_client_task_result_input_projection(input, source, 100000, 10000, 100).unwrap() {
    None =>
      assert_composed_infer_wire_edge(
        edges,
        source,
        receiver,
        input.destination_port,
      )
    Some(projection) => {
      guard @canonical.object_field(plan, "nodes")
        is Some(@canonical.Array(plan_nodes)) else {
        fail("missing compiled nodes")
      }
      let nodes = @canonical.array_values(plan_nodes)
      let expected = client_task_result_input_projection_edge(
        projection,
        receiver.node_id,
        input.destination_port,
        100000,
        10000,
        100,
      ).unwrap()
      for
        (original, actual) in [
          (projection.node, nodes),
          (projection.edge, edges),
          (expected, edges),
        ] {
        let wire = @canonical.stringify_value(original, 100000, 10000, 100)
        let mut occurrences = 0
        for value in actual {
          if @canonical.stringify_value(value, 100000, 10000, 100) == wire {
            occurrences += 1
          }
        }
        assert_eq(occurrences, 1)
      }
    }
  }
}

///|
test "a Model completion supplies the checked fused WHERE and SELECT interval" {
  let document =
    #|{"version":"actql/0.1","id":"model-filter-suffix","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"seed"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"},{"filter":{"eq":[{"field":"id"},{"literal":"a"}]}},{"select":["id","outcome","value"],"as":"answer"}],"results":{"rows":{"from":"answer","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(document))
  let graph = prepared_client_graph(prepared)
  let model = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let (task, unit, step) = client_infer_occurrence_coordinates(model)
  assert_eq((unit, step), (0, 2))
  let model_interval = @strategy.graph_task_interval(graph, task).unwrap()
  assert_eq((model_interval.first, model_interval.end), (2, 3))
  let suffix = @strategy.graph_stage_operation_task(graph, unit, 3).unwrap()
  assert_eq(@strategy.graph_stage_operation_task(graph, unit, 4), Some(suffix))
  let compute = @strategy.graph_task_interval(graph, suffix).unwrap()
  assert_eq((compute.first, compute.end), (3, 5))
  assert_eq(@strategy.graph_task_input_count(graph, suffix), Some(1))
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, suffix, 0),
    Some(@execution.OperationOperand(3, 0)),
  )
  let bounds = run_materials_limits()
  let fragment = issue_prepared_client_task_fragment(
    prepared,
    suffix,
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let compiled = parse_plan_identity_value(
    fragment.wire,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let pipeline = @canonical.object_field(compiled, "pipeline").unwrap()
  guard @canonical.object_field(pipeline, "steps")
    is Some(@canonical.Array(steps)) else {
    fail("missing the checked Model suffix")
  }
  assert_eq(@canonical.array_values(steps).length(), 2)
  let expected = ["REL.where", "REL.select"]
  for index, node in @canonical.array_values(steps) {
    assert_true(
      @canonical.object_field(node, "op") is Some(@canonical.String(op)) &&
      op == expected[index],
    )
  }
}

///|
test "Model component graph retains its original arrays and completed writer geometry for the actual task compiler" {
  let (prepared, component) = original_infer_graph_parts_fixture()
  let bounds = run_materials_limits()
  let parsed = @source.parse_json_bytes_measured(
    @utf8.encode(component.graph.wire),
    {
      max_input_bytes: bounds.max_evidence_bytes,
      max_nodes: bounds.max_evidence_nodes,
      max_depth: bounds.max_evidence_depth,
    },
  ).unwrap()
  assert_eq(component.graph_wire_bytes, parsed.usage.input_bytes)
  assert_eq(component.graph_wire_nodes, parsed.usage.nodes)
  assert_eq(component.graph_wire_depth, parsed.usage.depth)
  let (nodes, edges, roots) = client_infer_graph_original_parts(
    component,
    prepared,
    parsed.usage.input_bytes,
    parsed.usage.nodes,
    parsed.usage.depth,
  ).unwrap()
  assert_true(physical_equal(nodes, component.graph_nodes))
  assert_true(physical_equal(edges, component.graph_edges))
  assert_true(physical_equal(roots, component.graph_roots))
  assert_eq(nodes.length(), 2)
  assert_eq(edges.length(), 1)
  assert_true(roots.is_empty())
  let task = assert_composed_infer_task(prepared, component.occurrence, 0, 2)
  assert_eq(client_infer_plan_graph_coordinates(component), (task, 0, 2))
  assert_true(
    @canonical.object_field(nodes[1], "node_id") is Some(@canonical.String(id)) &&
    id == component.output.node_id,
  )
  assert_composed_infer_wire_edge(
    edges,
    component.input,
    component.output,
    "input_0",
  )
  let compiled = issue_prepared_client_multi_infer_compilation(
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
  assert_eq(compiled.infers.length(), 1)
  assert_true(physical_equal(compiled.infers[0], component))
  assert_eq(client_task_compilation_result_names(compiled), ["answer"])
}

///|
test "Model original graph parts keep tighter codec bounds and refuse foreign or changed wire" {
  let (prepared, component) = original_infer_graph_parts_fixture()
  let b = component.graph_wire_bytes
  let n = component.graph_wire_nodes
  let d = component.graph_wire_depth
  for
    (bytes, nodes, depth) in [
      (b - 1, n, d),
      (b, n - 1, d),
      (b, n, d - 1),
      (0, n, d),
    ] {
    assert_true(
      client_infer_graph_original_parts(
        component, prepared, bytes, nodes, depth,
      )
      is None,
    )
  }
  assert_true(
    client_infer_graph_original_parts(
      component,
      client_infer_prefix_test_program(),
      b,
      n,
      d,
    )
    is None,
  )
  let changed = { ..component, graph: { ..component.graph, wire: "{}", }, }
  assert_true(
    client_infer_graph_original_parts(changed, prepared, b, n, d) is None,
  )
  let equal_copy = {
    ..component,
    graph: { ..component.graph, wire: component.graph.wire, },
  }
  assert_true(!physical_equal(equal_copy.graph, component.graph))
  assert_true(
    client_infer_graph_original_parts(equal_copy, prepared, b, n, d) is None,
  )
  let bounds = run_materials_limits()
  assert_true(
    issue_prepared_client_multi_infer_task_plan_graph(
      prepared,
      [component],
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
      source_free_policy=None,
    )
    is Ok(_),
  )
  assert_true(
    issue_prepared_client_multi_infer_task_plan_graph(
      prepared,
      [changed],
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
      source_free_policy=None,
    )
    is Err(UnsupportedGraph),
  )
}

///|
test "composed INFER selects its checked JOIN task rather than task zero" {
  let prepared = client_composed_infer_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  assert_eq(client_infer_occurrence_coordinates(occurrence), (3, 2, 2))
  assert_true(client_infer_occurrence_matches(occurrence, prepared))
  assert_true(
    !client_infer_occurrence_matches(
      occurrence,
      client_composed_infer_test_program(),
    ),
  )
  assert_true(
    physical_equal(
      occurrence.preparation,
      @strategy.graph_task_owner(prepared.graph, 3).unwrap(),
    ),
  )
}

///|
test "composed INFER borrows both internal Named Results at their original producer steps" {
  let document =
    #|{"version":"actql/0.1","id":"f20-14-h-m1-w0","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"one","text":"first"}]},"as":"seed_row"}],"results":{"rows":{"from":"seed_row","fields":["id","text"]}}},{"id":"split","inputs":{"previous":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"previous","select":["id"],"as":"id_rows"},{"from":"previous","select":["id","text"],"as":"text_rows"}],"results":{"ids":{"from":"id_rows","fields":["id"]},"texts":{"from":"text_rows","fields":["id","text"]}}},{"id":"main","inputs":{"left_rows":{"result":{"stage":"split","result":"ids"}},"right_rows":{"result":{"stage":"split","result":"texts"}}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"joined"},{"from":"joined","assert_rows":{"unique_by":["id"]},"as":"keyed"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"from":"inferred","select":["outcome"],"as":"projected"}],"results":{"answer":{"from":"projected","fields":["outcome"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(document))
  let graph = prepared.graph
  let names = []
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if @strategy.graph_task_unit_index(graph, edge.producer) != Some(1) {
      continue
    }
    guard @strategy_view.graph_result_input_port(graph, index) is Ok(Some(port)) else {
      fail("missing original private Result edge")
    }
    let name = @results.name(@results.port_result(port))
    assert_true(name == "ids" || name == "texts")
    let step = if name == "ids" { 0 } else { 1 }
    let interval = @strategy.graph_task_interval(graph, edge.producer).unwrap()
    assert_eq(
      (interval.unit, interval.first, interval.end),
      (1, step, step + 1),
    )
    names.push(name)
  }
  names.sort()
  assert_eq(names, ["ids", "texts"])
  let bounds = run_materials_limits()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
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
  assert_eq(client_task_compilation_result_names(compilation), ["answer"])
}

///|
test "Model suffix JOIN selects both original producer ports before optional Content" {
  let document =
    #|{"version":"actql/0.1","id":"f20-14-i-m1-w0","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"one","text":"first"}]},"as":"seed"},{"values":{"schema":{"id":{"type":"string","nullable":false},"label":{"type":"string","nullable":false}},"rows":[{"id":"one","label":"matched"}]},"as":"labels"},{"from":"seed","assert_rows":{"unique_by":["id"]},"as":"keyed"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"from":"inferred","join":{"with":"labels","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"outcome":"left.outcome","label":"right.label"}},"as":"joined"},{"from":"joined","select":["outcome","label"],"as":"projected"}],"results":{"answer":{"from":"projected","fields":["outcome","label"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let content =
    #|,{"from":"projected","serialize":{"format":"jsonl","fields":["outcome","label"],"name":"one.jsonl","bounds":{"max_rows":1,"max_bytes":512},"preserve_order":true},"as":"attachment"}
  for (serialize, model_input) in [(false, 0), (true, 0), (true, 1)] {
    let document = if model_input == 0 {
      document
    } else {
      document
      .replace(old="\"from\":\"inferred\"", new="\"from\":\"labels\"")
      .replace(old="\"with\":\"labels\"", new="\"with\":\"inferred\"")
      .replace(old="left.outcome", new="right.outcome")
      .replace(old="right.label", new="left.label")
    }
    let authored = if serialize {
      document
      .replace(
        old="\"as\":\"projected\"}]",
        new="\"as\":\"projected\"}" + content + "]",
      )
      .replace(
        old="\"from\":\"projected\",\"fields\":[\"outcome\",\"label\"]",
        new="\"from\":\"attachment\",\"fields\":[\"name\",\"content\"]",
      )
    } else {
      document
    }
    let prepared = client_composed_infer_test_program(authored=Some(authored))
    let graph = prepared.graph
    let model = prepared_client_composed_infer_occurrence(prepared).unwrap()
    let join = @strategy.graph_stage_operation_task(graph, 0, 4).unwrap()
    let labels = @strategy.graph_stage_operation_task(graph, 0, 1).unwrap()
    let original = if model_input == 0 {
      [model.task, labels]
    } else {
      [labels, model.task]
    }
    assert_not_eq(original[0], original[1])
    for port in 0..<original.length() {
      let edge = graph
        .data_iter()
        .find_first(edge => edge.consumer == join && edge.input == port)
        .unwrap()
      assert_eq(edge.producer, original[port])
      assert_eq(
        edge.target,
        @pipeline.Step(if port == model_input { 3 } else { 1 }),
      )
      assert_eq(edge.operation_input, Some((4, port)))
    }
    let bounds = run_materials_limits()
    assert_true(
      issue_installed_client_composed_infer_plan_graph(
        model,
        client_infer_graph_test_execution(prepared, occurrence=Some(model)),
        bounds.sequence,
        bounds.max_evidence_bytes,
        bounds.max_evidence_nodes,
        bounds.max_evidence_depth,
      )
      is Ok(_),
    )
    if serialize {
      let content = @strategy.graph_stage_operation_task(graph, 0, 6).unwrap()
      assert_eq(
        client_terminal_model_content_coordinates(model),
        Some((content, 6)),
      )
      assert_false(client_serialization_model_output_direct(model, content, 6))
    }
  }
}

///|
test "composition selection preserves the existing source-free occurrence" {
  let prepared = client_infer_prefix_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  assert_eq(client_infer_occurrence_coordinates(occurrence), (1, 0, 2))
  assert_true(prepared_client_has_infer_tasks(prepared))
  assert_false(
    prepared_client_has_infer_tasks(values_compilation_parts_prepared()),
  )
  let (task, unit, step) = client_infer_occurrence_coordinates(occurrence)
  assert_eq(
    @strategy.graph_stage_operation_task(prepared.graph, unit, step),
    Some(task),
  )
  let owner = @strategy.graph_task_owner(prepared.graph, task).unwrap()
  assert_true(physical_equal(owner, occurrence.preparation))
  assert_eq(
    client_infer_occurrence_model_task_cid(occurrence).unwrap(),
    client_infer_owner_model_task_cid(owner, step).unwrap(),
  )
}

///|
fn client_two_independent_infer_test_program() -> PreparedClientProgram raise {
  let document =
    #|{"version":"actql/0.1","id":"two-independent-infer","stages":[{"id":"input","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"é\r"},{"id":"b","text":"é\n"}]},"as":"items"}],"results":{"rows":{"from":"items","fields":["id","text"]}}},{"id":"first","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"first_assessment"}],"results":{"rows":{"from":"first_assessment","fields":["id","outcome","value"]}}},{"id":"second","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"second_assessment"}],"results":{"rows":{"from":"second_assessment","fields":["id","outcome","value"]}}},{"id":"combine","inputs":{"first":{"result":{"stage":"first","result":"rows"}},"second":{"result":{"stage":"second","result":"rows"}}},"steps":[{"from":"first","join":{"with":"second","kind":"inner","cardinality":"one_to_one","max_output_rows":2,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","first":"left.value","second":"right.value"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","first","second"]}}}],"results":{"answer":{"from":{"stage":"combine","result":"rows"}}}}
  client_composed_infer_test_program(authored=Some(document))
}

///|
test "two independent INFER Units retain distinct logical occurrences for the same item keys" {
  let prepared = client_two_independent_infer_test_program()
  // This old single-component getter must not silently choose just the first.
  assert_true(prepared_client_composed_infer_occurrence(prepared) is None)
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  let first = assert_composed_infer_task(prepared, occurrences[0], 1, 1)
  let second = assert_composed_infer_task(prepared, occurrences[1], 2, 1)
  assert_true(first != second)
  assert_eq(
    client_infer_occurrence_target_name(occurrences[0]),
    Some("first_assessment"),
  )
  assert_eq(
    client_infer_occurrence_target_name(occurrences[1]),
    Some("second_assessment"),
  )
  for occurrence in occurrences {
    assert_true(client_infer_occurrence_matches(occurrence, prepared))
    assert_true(
      !client_infer_occurrence_matches(
        occurrence,
        client_composed_infer_test_program(),
      ),
    )
  }
}

///|
test "historical independent INFER scopes resolve the same checked Source by its graph edge" {
  let base = admit_client_check_environment(
    local_normalization_environment_wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"saved-shared-source","stages":[{"id":"source","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"first","inputs":{"items":{"result":{"stage":"source","result":"rows"}}},"steps":[{"derive":{"text":{"literal":"first"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"first_assessment"}],"results":{"rows":{"from":"first_assessment","fields":["id","outcome","value"]}}},{"id":"second","inputs":{"items":{"result":{"stage":"source","result":"rows"}}},"steps":[{"derive":{"text":{"literal":"second"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"second_assessment"}],"results":{"rows":{"from":"second_assessment","fields":["id","outcome","value"]}}}],"results":{"first":{"from":{"stage":"first","result":"rows"}},"second":{"from":{"stage":"second","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    client_composed_effect_test_environment(base),
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  assert_eq(@strategy.graph_captured_prefix(prepared.graph), 1)
  let expected = @planning.query_acquisition_source_evidence_facts(
    prepare_client_query_acquisition(prepared, 0, 0).unwrap(),
  ).unwrap()
  for occurrence in occurrences {
    let resolved = infer_scope_expected_sources(occurrence).unwrap()
    assert_eq(resolved.length(), 1)
    assert_eq(resolved[0].0, "items")
    assert_eq(resolved[0].1.source_ref, expected.source_ref)
    assert_eq(resolved[0].1.source_contract_cid, expected.source_contract_cid)
    assert_eq(
      resolved[0].1.source_data_policy_cid,
      expected.source_data_policy_cid,
    )
  }

  let (capture, identity, requirement, evidence, logical) = pure_three_source_capture(
    prepared,
    0,
    Ref(true),
  )
  let original = test_admit_client_infer_composed_sources(
    occurrences[0],
    [capture],
    [identity],
    [requirement],
    [logical],
    [evidence],
    "sha256:" + "a".repeat(64),
    "2026-11-11T00:00:00.000Z",
    "2026-11-11T00:00:02.000Z",
  ).unwrap()
  assert_true(
    client_infer_composed_unkeyed_sources_original(original, occurrences[0]),
  )
  assert_false(
    client_infer_composed_whole_sources_original(original, occurrences[0]),
  )
  assert_false(
    client_infer_composed_unkeyed_sources_original(original, occurrences[1]),
  )
  let sibling = bind_client_infer_composed_sibling(original, occurrences[1]).unwrap()
  assert_true(client_infer_composed_sources_matches(sibling, occurrences[1]))
  assert_eq(sibling.ports[0].1, "items")
  assert_true(physical_equal(sibling.inputs[0].source, capture))
  assert_true(physical_equal(sibling.inputs[0].identity, identity))
  assert_true(
    physical_equal(
      sibling.inputs[0].observation,
      original.inputs[0].observation,
    ),
  )
  assert_true(
    sibling.inputs[0].original is Query(query) &&
    physical_equal(query, requirement),
  )
  let foreign = prepare_effect_free_client_program(
    document,
    Json,
    client_composed_effect_test_environment(base),
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  assert_true(
    bind_client_infer_composed_sibling(
      original,
      prepared_client_composed_infer_occurrences(foreign).unwrap()[1],
    )
    is Err(ForeignInput),
  )
}

///|
test "historical INFER source scope follows the original checked Result through intermediate Units" {
  let base = admit_client_check_environment(
    local_normalization_environment_wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let seed =
    #|{"id":"seed","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}}
  let intermediate =
    #|{"id":"NEXT","inputs":{"prior":{"result":{"stage":"PREVIOUS","result":"rows"}}},"steps":[{"from":"prior","select":["id","amount"],"as":"projected"}],"results":{"rows":{"from":"projected","fields":["id","amount"]}}}
  let model =
    #|{"id":"model","inputs":{"items":{"result":{"stage":"PREVIOUS","result":"rows"}}},"steps":[{"derive":{"text":{"literal":"input"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"assessed"}],"results":{"rows":{"from":"assessed","fields":["id","outcome","value"]}}}
  for depth in [0, 1, 3] {
    let stages = [seed]
    let mut previous = "seed"
    for index in 0..<depth {
      let next = "projection_\{index}"
      stages.push(
        intermediate
        .replace_all(old="NEXT", new=next)
        .replace_all(old="PREVIOUS", new=previous),
      )
      previous = next
    }
    stages.push(model.replace_all(old="PREVIOUS", new=previous))
    let document =
      #|{"version":"actql/0.1","id":"original-source-through-result","stages":[
    let ending =
      #|],"results":{"answer":{"from":{"stage":"model","result":"rows"}}}}
    let prepared = prepare_effect_free_client_program(
      document + stages.join(",") + ending,
      Json,
      client_composed_effect_test_environment(base),
      None,
      client_standard_program_preparation_limits(),
    ).unwrap()
    let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
    assert_eq(@strategy.graph_captured_prefix(prepared.graph), 1)
    let original = @planning.query_acquisition_source_evidence_facts(
      prepare_client_query_acquisition(prepared, 0, 0).unwrap(),
    ).unwrap()
    let resolved = infer_scope_expected_sources(occurrence).unwrap()
    assert_eq(resolved.length(), 1)
    assert_eq(resolved[0].0, "items")
    assert_eq(resolved[0].1.source_ref, original.source_ref)
    assert_eq(resolved[0].1.source_contract_cid, original.source_contract_cid)
    assert_eq(
      resolved[0].1.source_data_policy_cid,
      original.source_data_policy_cid,
    )
    let (capture, identity, requirement, evidence, logical) = pure_three_source_capture(
      prepared,
      0,
      Ref(true),
    )
    let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
    let decided = test_bound_source_receivers(direct, _ => {
      Some(Query(requirement))
    })
    let admit = occurrence => {
      admit_client_infer_composed_sources(
        occurrence,
        decided,
        [capture],
        [identity],
        [requirement],
        [logical],
        [evidence],
        "sha256:" + "a".repeat(64),
        "2026-11-11T00:00:00.000Z",
        "2026-11-11T00:00:02.000Z",
      )
    }
    let admitted = admit(occurrence).unwrap()
    assert_true(client_infer_composed_sources_matches(admitted, occurrence))
    assert_eq(admitted.inputs.length(), 1)
    assert_eq(admitted.ports[0].1, resolved[0].0)
    assert_true(physical_equal(admitted.inputs[0].source, capture))
    assert_true(physical_equal(admitted.inputs[0].identity, identity))
    let foreign = prepare_effect_free_client_program(
      document + stages.join(",") + ending,
      Json,
      client_composed_effect_test_environment(base),
      None,
      client_standard_program_preparation_limits(),
    ).unwrap()
    let other = prepared_client_composed_infer_occurrence(foreign).unwrap()
    let foreign_sources = select_client_direct_acquisition_occurrences(
      foreign, 1000000,
    ).unwrap()
    assert_true(
      infer_scope_expected_direct_sources(occurrence, foreign_sources)
      is Err(ForeignInput),
    )
    assert_true(admit(other) is Err(ForeignInput))
  }
}

///|
test "common graph retains both independent Model barriers and rejects incomplete or substituted inventories" {
  let prepared = client_two_independent_infer_test_program()
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  let components = occurrences.map(occurrence => {
    issue_prepared_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
      "sha256:" + "b".repeat(64),
      "sha256:" + "c".repeat(64),
      run_materials_limits().sequence,
      100000,
      10000,
      100,
      include_results=false,
    ).unwrap()
  })
  let issued = issue_prepared_client_multi_infer_task_plan_graph(
    prepared,
    components,
    run_materials_limits().sequence,
    100000,
    10000,
    100,
    source_free_policy=None,
  ).unwrap()
  let graph = parse_plan_identity_value(issued.wire, 100000, 10000, 100).unwrap()
  guard @canonical.object_field(graph, "nodes") is Some(@canonical.Array(nodes)) &&
    @canonical.object_field(graph, "data_edges")
    is Some(@canonical.Array(edges)) &&
    @canonical.object_field(graph, "root_refs") is Some(@canonical.Array(roots)) else {
    fail("complete two-INFER graph")
  }
  let checked_graph = prepared_client_graph(prepared)
  let combine = @strategy.graph_stage_operation_task(checked_graph, 3, 0).unwrap()
  let receiver = composed_infer_test_fragment(prepared, combine)
  let shared = @strategy.graph_stage_operation_task(checked_graph, 0, 0).unwrap()
  let shared_fragment = composed_infer_test_fragment(prepared, shared)
  for index, component in components {
    let unit = index + 1
    let model = assert_composed_infer_task(
      prepared,
      occurrences[index],
      unit,
      1,
    )
    let predecessor = @strategy.graph_stage_operation_task(
      checked_graph, unit, 0,
    ).unwrap()
    let model_input = assert_composed_infer_input(
      checked_graph,
      predecessor,
      @pipeline.Step(0),
      model,
      @execution.OperationOperand(1, 0),
    )
    let producer = composed_infer_test_fragment(prepared, predecessor)
    let imported_input = assert_composed_infer_input(
      checked_graph,
      shared,
      @pipeline.Step(0),
      predecessor,
      @execution.OperationOperand(0, 0),
    )
    assert_composed_infer_plan_input(
      graph, checked_graph, imported_input, shared_fragment, producer,
    )
    assert_composed_infer_plan_input(
      graph,
      checked_graph,
      model_input,
      producer,
      component.input,
    )
    assert_eq(
      @canonical.array_values(nodes)
      .filter(node => {
        @canonical.object_field(node, "node_id") is Some(@canonical.String(id)) &&
        id == component.output.node_id
      })
      .length(),
      1,
    )
    assert_composed_infer_wire_edge(
      @canonical.array_values(edges),
      component.input,
      component.output,
      "input_0",
    )
    let into_join = assert_composed_infer_input(
      checked_graph,
      model,
      @pipeline.Step(1),
      combine,
      @execution.DeclaredInput(index),
    )
    assert_composed_infer_plan_input(
      graph,
      checked_graph,
      into_join,
      component.output,
      receiver,
    )
  }
  assert_eq(@canonical.array_values(roots).length(), 1)
  assert_eq(@strategy.graph_result_task(checked_graph, 0), Some(combine))
  assert_eq(@strategy.graph_result_name(checked_graph, 0), Some("answer"))
  let compilation = issue_prepared_client_multi_infer_compilation(
    prepared,
    components,
    run_materials_manifests(),
    run_materials_limits().sequence,
    1000,
    10000,
    100000,
    10000,
    100,
    source_free_policy=None,
  ).unwrap()
  assert_true(client_task_compilation_infer(compilation) is None)
  let retained = client_task_compilation_infers(compilation)
  assert_eq(retained.length(), 2)
  assert_true(physical_equal(retained[0], components[0]))
  assert_true(physical_equal(retained[1], components[1]))
  assert_eq(client_task_compilation_result_names(compilation), ["answer"])
  assert_true(
    issue_client_task_source_free_invocation(
      compilation,
      "sha256:" + "d".repeat(64),
      100000,
      10000,
      100,
    )
    is Err(@publication.RunEvidenceReferenceMismatch("model_capture")),
  )
  for
    inventory in [
      [components[0]],
      [components[0], components[0]],
      components.rev(),
    ] {
    assert_true(
      issue_prepared_client_multi_infer_task_plan_graph(
        prepared,
        inventory,
        run_materials_limits().sequence,
        100000,
        10000,
        100,
        source_free_policy=None,
      )
      is Err(UnsupportedGraph),
    )
  }
  assert_true(
    issue_prepared_client_multi_infer_task_plan_graph(
      client_two_independent_infer_test_program(),
      components,
      run_materials_limits().sequence,
      100000,
      10000,
      100,
      source_free_policy=None,
    )
    is Err(UnsupportedGraph),
  )
}

///|
test "composed egress follows checked source-free imports for each sibling" {
  let prepared = client_two_independent_infer_test_program()
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  let program = @strategy.graph_program(prepared_client_graph(prepared))
  for occurrence in occurrences {
    assert_true(
      @checked.prepare_infer_input_policy(
        program,
        occurrence.stage,
        occurrence.step,
        1000000,
        1000000,
        100000,
        100,
      )
      is Some(@checked.ClosedLocal),
    )
    let execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(occurrence),
    )
    assert_true(
      admit_client_infer_occurrence_egress(occurrence, execution, () => {
        Some({
          classification: @environment.Public,
          region: "fixture-region",
          provider_retention: false,
          training_use: false,
        })
      })
      is Ok(_),
    )
  }
  let first = occurrences[0]
  try
    @checked.prepare_infer_input_policy(
      program,
      first.stage,
      first.step,
      1000000,
      1000000,
      100000,
      0,
    )
  catch {
    @checked.BudgetExceeded => ()
    issue => raise issue
  } noraise {
    _ => fail("checked imports require bounded traversal")
  }
}

///|
fn client_composed_whole_sibling_test_program(
  confidential~ : Bool = false,
  unknown~ : Bool = false,
  authored~ : String? = None,
  project_second_model~ : Bool = false,
  filter_source_with_literal~ : Bool = false,
  later_source~ : String? = None,
  fanout_first_import~ : Bool = false,
) -> PreparedClientProgram raise {
  let base =
    #|{"version":"actql/0.1","id":"model-whole-egress","stages":[{"id":"source","inputs":{"left":{"connector":"crm/main","resource":"r","view":"v"},"right":{"connector":"crm/right","resource":"r","view":"v"}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":100,"select":{"id":"left.id","amount":"right.amount"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","amount"]}}},{"id":"first","inputs":{"rows":{"result":{"stage":"source","result":"rows"}}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"answer"}],"results":{"rows":{"from":"answer","fields":["id","outcome","value"]}}},{"id":"second","inputs":{"rows":{"result":{"stage":"source","result":"rows"}}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"answer"}],"results":{"rows":{"from":"answer","fields":["id","outcome","value"]}}}],"results":{"a":{"from":{"stage":"first","result":"rows"}},"b":{"from":{"stage":"second","result":"rows"}}}}
  let base = if filter_source_with_literal {
    base.replace(
      old=(
        #|"as":"joined"}],"results":{"rows":{"from":"joined"
      ),
      new=(
        #|"as":"joined"},{"filter":"id > 0","as":"selected"}],"results":{"rows":{"from":"selected"
      ),
    )
  } else {
    base
  }
  let document = if project_second_model {
    let final_result = "\"as\":\"answer\"}],\"results\":{\"rows\":{\"from\":\"answer\",\"fields\":[\"id\",\"outcome\",\"value\"]}}}],"
    base.replace(
      old=final_result,
      new="\"as\":\"answer\"},{\"select\":[\"id\",\"outcome\"],\"as\":\"projected\"}],\"results\":{\"rows\":{\"from\":\"projected\",\"fields\":[\"id\",\"outcome\"]}}}],",
    )
  } else {
    base
  }
  let document = match later_source {
    Some(source) =>
      document.replace(
        old="}],\"results\":{\"a\":",
        new="}," +
          source +
          "],\"results\":{\"late\":{\"from\":{\"stage\":\"later\",\"result\":\"rows\"}},\"a\":",
      )
    None => document
  }
  let document = if fanout_first_import {
    document
    .replace(
      old=(
        #|"steps":[{"from":"rows","assert_rows"
      ),
      new=(
        #|"steps":[{"from":"rows","select":["id"],"as":"ids"},{"from":"rows","select":["amount"],"as":"amounts"},{"from":"rows","assert_rows"
      ),
    )
    .replace(
      old=(
        #|],"results":{"rows":{"from":"answer","fields":["id","outcome","value"]}}},{"id":"second"
      ),
      new=(
        #|],"results":{"ids":{"from":"ids","fields":["id"]},"amounts":{"from":"amounts","fields":["amount"]},"rows":{"from":"answer","fields":["id","outcome","value"]}}},{"id":"second"
      ),
    )
    .replace(
      old=(
        #|],"results":{"a":
      ),
      new=(
        #|],"results":{"ids":{"from":{"stage":"first","result":"ids"}},"amounts":{"from":{"stage":"first","result":"amounts"}},"a":
      ),
    )
  } else {
    document
  }
  // The original right View and its Catalog are independently sealed with a
  // Confidential policy. Both controls keep the exact same Program and Tasks.
  let (environment_wire, environment_cid) = if unknown {
    (
      local_normalization_environment_wire, "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    )
  } else if confidential {
    let wire = mixed_known_policy_environment
      .replace_all(
        old="\"classification\":\"internal\"",
        new="\"classification\":\"confidential\"",
      )
      .replace_all(
        old="\"data_classification\":\"internal\"",
        new="\"data_classification\":\"confidential\"",
      )
      .replace_all(
        old="sha256:49c2c1c7fa4075fd3b6fe3f4475af5fc8928c0f4afb6555407777475e436fa71",
        new="sha256:fa43c4bc38c5d8122483eeef4309239e61a69752983a953d029e5c42411ea702",
      )
      .replace_all(
        old="sha256:dadbf9cb08280610faba740ca1699ba0f21e3f4f53c466bf1e47cc077aca7451",
        new="sha256:e4b0e5d281576fca9fbc98fad7340cc30fe5813739a92df07c11f2701fb3e10b",
      )
      .replace_all(
        old="sha256:370a20e504ba8d42463f6adf972fa3df9ae4e70657ba28e70f2da0e72f416f0d",
        new="sha256:1bd69695dbcdf833492f8137a9aa7bae945755dfe4df49de6c2a5c8aa35b9d53",
      )
      .replace_all(
        old="sha256:a789489e096d742e32125c57801a7b8662174befe3c3b2a6369e19533a471115",
        new="sha256:1fe36b910d3b3bb4f18a862533658777abfa7f9311a2e55980e45a19f9a2630e",
      )
    // The two exact Snapshot member hashes reverse order under the new wire.
    let value = parse_plan_identity_value(wire, 20000, 4000, 64).unwrap()
    let writer = @encode.writer(20000, 4000, 64)
    @encode.begin_object(writer)
    for (name, item) in @canonical.object_fields(value).unwrap() {
      @encode.key(writer, name)
      if name == "schema_snapshots" {
        guard item is @canonical.Array(original_snapshots) else {
          fail("Missing original fixture Snapshot array")
        }
        let snapshots = @canonical.array_values(original_snapshots)
        assert_eq(snapshots.length(), 2)
        @encode.begin_array(writer)
        @canonical.emit_value(snapshots[1], writer)
        @canonical.emit_value(snapshots[0], writer)
        @encode.end_array(writer)
      } else if name == "connector_catalogs" {
        guard item is @canonical.Array(original_catalogs) else {
          fail("Missing original fixture Catalog array")
        }
        let catalogs = @canonical.array_values(original_catalogs)
        assert_eq(catalogs.length(), 2)
        @encode.begin_array(writer)
        @encode.begin_object(writer)
        for (field, content) in @canonical.object_fields(catalogs[0]).unwrap() {
          @encode.key(writer, field)
          if field == "contracts" {
            guard content is @canonical.Array(original_contracts) else {
              fail("Missing original right Catalog contracts")
            }
            let contracts = @canonical.array_values(original_contracts)
            assert_eq(contracts.length(), 5)
            @encode.begin_array(writer)
            for index in [0, 2, 3, 4, 1] {
              @canonical.emit_value(contracts[index], writer)
            }
            @encode.end_array(writer)
          } else {
            @canonical.emit_value(content, writer)
          }
        }
        @encode.end_object(writer)
        @canonical.emit_value(catalogs[1], writer)
        @encode.end_array(writer)
      } else {
        @canonical.emit_value(item, writer)
      }
    }
    @encode.end_object(writer)
    (
      @encode.finish(writer),
      "sha256:1fe36b910d3b3bb4f18a862533658777abfa7f9311a2e55980e45a19f9a2630e",
    )
  } else {
    (
      mixed_known_policy_environment, "sha256:a789489e096d742e32125c57801a7b8662174befe3c3b2a6369e19533a471115",
    )
  }
  let known = admit_client_check_environment(
    environment_wire,
    environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  match
    prepare_effect_free_client_program(
      authored.unwrap_or(document),
      Json,
      client_composed_effect_test_environment(known),
      None,
      client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Check(issue)) => raise @checked.diagnostic_cause(issue)
    Err(_) => fail("Whole sibling preparation")
  }
}

///|
test "composed egress retains both source policies at each sibling input" {
  let prepared = client_composed_whole_sibling_test_program()
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  let program = @strategy.graph_program(prepared_client_graph(prepared))
  for occurrence in occurrences {
    assert_true(
      @checked.prepare_infer_input_policy(
        program,
        occurrence.stage,
        occurrence.step,
        1000000,
        1000000,
        100000,
        100,
      )
      is Some(@checked.CheckedSources(@environment.Internal)),
    )
    let execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(occurrence),
    )
    assert_true(
      admit_client_infer_occurrence_egress(occurrence, execution, () => {
        Some({
          classification: @environment.Public,
          region: "fixture-region",
          provider_retention: false,
          training_use: false,
        })
      })
      is Ok(_),
    )
  }
}

///|
test "composed Model input sees the literal-filtered Source policy behind an unchanged Result" {
  let prepared = client_composed_whole_sibling_test_program(
    filter_source_with_literal=true,
  )
  let program = @strategy.graph_program(prepared_client_graph(prepared))
  let source = @checked.unit_publication_at(program, 0, 0).unwrap()
  let policy = @checked.publication_source_policy(source).unwrap()
  assert_eq(
    @checked.publication_policy_classification(policy),
    @environment.Unknown,
  )
  for
    occurrence in prepared_client_composed_infer_occurrences(prepared).unwrap() {
    assert_true(
      @checked.prepare_infer_input_policy(
        program,
        occurrence.stage,
        occurrence.step,
        1000000,
        1000000,
        100000,
        100,
      )
      is Some(@checked.CheckedSources(@environment.Internal)),
    )
  }
}

///|
test "composed Model egress checks declared Source and authored VALUES on their own Result ports" {
  let authored =
    #|{"version":"actql/0.1","id":"mixed-import-egress","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":1,"text":"from-values"}]},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["id","text"]}}},{"id":"capture","inputs":{"remote":{"connector":"crm/right","resource":"r","view":"v"}},"steps":[{"from":"remote","filter":"id = 1","as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"main","inputs":{"left":{"result":{"stage":"seed","result":"rows"}},"right":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"cardinality":"one_to_one","select":{"id":"right.id","text":"left.text"}},"as":"joined"},{"from":"joined","assert_rows":{"unique_by":["id"]},"as":"keyed"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"answer":{"from":"classified","fields":["outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let parameter = authored
    .replace(
      old="\"stages\":",
      new="\"params\":{\"label\":{\"type\":\"string\",\"default\":\"from-values\"}},\"stages\":",
    )
    .replace(
      old="\"text\":\"from-values\"",
      new="\"text\":{\"$param\":\"label\"}",
    )
  for
    (document, unknown_source, refused) in [
      (authored, false, false),
      (authored, true, true),
      (parameter, false, true),
    ] {
    let prepared = client_composed_whole_sibling_test_program(
      unknown=unknown_source,
      authored=Some(document),
    )
    let program = @strategy.graph_program(prepared_client_graph(prepared))
    for stage in [0, 1] {
      let original = @checked.unit_publication_at(program, stage, 0).unwrap()
      let ordinary = @checked.publication_source_policy(original).unwrap()
      assert_eq(
        @checked.publication_policy_classification(ordinary),
        @environment.Unknown,
      )
    }
    guard prepared_client_composed_infer_occurrences(prepared)
      is Some([occurrence]) else {
      fail("one Model consuming both original ports")
    }
    let policy = @checked.prepare_infer_input_policy(
      program,
      occurrence.stage,
      occurrence.step,
      1000000,
      1000000,
      100000,
      100,
    )
    assert_true(
      policy is Some(@checked.CheckedSources(classification)) &&
      classification ==
      (if refused { @environment.Unknown } else { @environment.Internal }),
    )
    let execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(occurrence),
    )
    let admission = prepare_client_infer_occurrence_egress(
      occurrence,
      execution,
      () => {
        Some({
          classification: @environment.Public,
          region: "fixture-region",
          provider_retention: false,
          training_use: false,
        })
      },
    )
    if refused {
      assert_true(admission is Err(UnknownClassification))
    } else {
      assert_true(admission is Ok(EgressAdmitted(_)))
    }
  }
}

///|
test "a Model consuming an imported VALUES Parameter alone keeps closed local egress" {
  let document =
    #|{"version":"actql/0.1","id":"local-parameter-egress","params":{"label":{"type":"string","default":"from-values"}},"stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":1,"text":{"$param":"label"}}]},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["id","text"]}}},{"id":"main","inputs":{"rows":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"answer":{"from":"classified","fields":["outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let prepared = client_composed_whole_sibling_test_program(
    authored=Some(document),
  )
  let program = @strategy.graph_program(prepared_client_graph(prepared))
  guard prepared_client_composed_infer_occurrences(prepared)
    is Some([occurrence]) else {
    fail("one Model consuming only the VALUES Parameter")
  }
  assert_true(
    @checked.prepare_infer_input_policy(
      program,
      occurrence.stage,
      occurrence.step,
      1000000,
      1000000,
      100000,
      100,
    )
    is Some(@checked.ClosedLocal),
  )
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  assert_true(
    prepare_client_infer_occurrence_egress(occurrence, execution, () => {
      Some({
        classification: @environment.Public,
        region: "fixture-region",
        provider_retention: false,
        training_use: false,
      })
    })
    is Ok(EgressAdmitted(_)),
  )
}

///|
test "composed egress refuses a Confidential contributing Whole View for either sibling" {
  let prepared = client_composed_whole_sibling_test_program(confidential=true)
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  let program = @strategy.graph_program(prepared_client_graph(prepared))
  for occurrence in occurrences {
    assert_true(
      @checked.prepare_infer_input_policy(
        program,
        occurrence.stage,
        occurrence.step,
        1000000,
        1000000,
        100000,
        100,
      )
      is Some(@checked.CheckedSources(@environment.Confidential)),
    )
    let execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(occurrence),
    )
    assert_true(
      admit_client_infer_occurrence_egress(occurrence, execution, () => {
        Some({
          classification: @environment.Public,
          region: "fixture-region",
          provider_retention: false,
          training_use: false,
        })
      })
      is Err(ClassificationDenied),
    )
  }
}

///|
test "Whole sibling INFER prefixes receive the same original declared Result port" {
  let prepared = client_composed_whole_sibling_test_program()
  let graph = prepared_client_graph(prepared)
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  let mut previous : @results.ResultPort? = None
  for occurrence in occurrences {
    let mut selected : @results.ResultPort? = None
    for index in 0..<@strategy.graph_data_count(graph) {
      let edge = @strategy.graph_data_at(graph, index).unwrap()
      if @strategy.graph_task_unit_index(
          graph,
          @strategy.data_edge_consumer(edge),
        ) !=
        Some(occurrence.stage) {
        continue
      }
      if @strategy_view.graph_result_input_port(graph, index).unwrap()
        is Some(port) {
        assert_true(selected is None)
        assert_eq(
          @strategy.graph_task_unit_index(
            graph,
            @strategy.data_edge_producer(edge),
          ),
          Some(0),
        )
        assert_eq(@results.name(@results.port_result(port)), "rows")
        selected = Some(port)
      }
    }
    guard selected is Some(port) else {
      fail("missing original Whole Result import")
    }
    if previous is Some(first) {
      assert_true(physical_equal(first, port))
    }
    previous = Some(port)
  }

  let port = previous.unwrap()
  let program = @strategy.graph_program(graph)
  let (policy, _) = @checked.prepare_local_result_source_policy(
    program, 0, port, 100000, 65536, 8192, 64,
  ).unwrap()
  assert_false(policy.unknown_provenance)
  assert_eq(
    @checked.publication_policy_classification(policy),
    @environment.Internal,
  )
  assert_eq(@checked.publication_policy_source_count(policy), 2)
  let contributors = []
  for index in 0..<2 {
    let source = @checked.publication_policy_source_at(policy, index).unwrap()
    contributors.push(
      @acquisition.declaration(@checked.source_execution_subject(source).source).input_name,
    )
  }
  contributors.sort_by(@canonical_value.compare_utf16)
  assert_eq(contributors, ["left", "right"])
  assert_true(
    prepared_client_publication_data_policy_cid(prepared) != Some(policy.cid),
  )
  let foreign = @strategy.graph_program(
    prepared_client_graph(client_composed_whole_sibling_test_program()),
  )
  try
    @checked.prepare_local_result_source_policy(
      foreign, 0, port, 100000, 65536, 8192, 64,
    )
  catch {
    @checked.ForeignOwner => ()
    issue => raise issue
  } noraise {
    _ => fail("same-Program foreign producer port admitted")
  }
  try
    @checked.prepare_local_result_source_policy(
      program, 0, port, 0, 65536, 8192, 64,
    )
  catch {
    @checked.BudgetExceeded => ()
    issue => raise issue
  } noraise {
    _ => fail("producer policy accepted without work")
  }
}

///|
test "composed egress refuses unattested prior Model output without acquisitions" {
  let document =
    #|{"version":"actql/0.1","id":"model-output-policy-unproven","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"one","text":"first prompt"}]},"as":"rows"}],"results":{"rows":{"from":"rows","fields":["id","text"]}}},{"id":"first","inputs":{"rows":{"result":{"stage":"source","result":"rows"}}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"assessed"}],"results":{"rows":{"from":"assessed","fields":["id","outcome","value"]}}},{"id":"second","inputs":{"rows":{"result":{"stage":"first","result":"rows"}},"unused":{"result":{"stage":"first","result":"rows"}}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"outcome"}}},"as":"assessed"}],"results":{"rows":{"from":"assessed","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"second","result":"rows"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(document))
  let graph = prepared_client_graph(prepared)
  assert_eq(@strategy.graph_captured_prefix(graph), 0)
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  let observe = () => {
    Some({
      classification: @environment.Public,
      region: "fixture-region",
      provider_retention: false,
      training_use: false,
    })
  }
  let first = occurrences[0]
  let second = occurrences[1]
  let program = @strategy.graph_program(graph)
  let mut imported : @results.ResultPort? = None
  for edge in 0..<@strategy.graph_data_count(graph) {
    let data = @strategy.graph_data_at(graph, edge).unwrap()
    if @strategy.graph_task_unit_index(
        graph,
        @strategy.data_edge_producer(data),
      ) ==
      Some(first.stage) &&
      @strategy.graph_task_unit_index(graph, @strategy.data_edge_consumer(data)) ==
      Some(second.stage) &&
      @strategy_view.graph_result_input_port(graph, edge) is Ok(Some(port)) {
      imported = Some(port)
      break
    }
  }
  let (local_policy, _) = @checked.prepare_local_result_source_policy(
    program,
    first.stage,
    imported.unwrap(),
    1000000,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(@checked.publication_policy_source_count(local_policy), 0)
  assert_eq(@checked.publication_policy_model_step_count(local_policy), 1)
  assert_eq(@checked.publication_policy_import_count(local_policy), 1)
  assert_true(@checked.publication_policy_edge_count(local_policy) > 0)
  assert_true(local_policy.unknown_provenance)
  assert_true(
    client_infer_input_custody(first, None) is Ok(PendingWholeOutcome),
  )
  assert_true(client_infer_input_custody(second, None) is Ok(OrdinaryInput))
  guard @checked.prepare_infer_input_policy(
      program,
      second.stage,
      second.step,
      1000000,
      1000000,
      100000,
      100,
    )
    is Some(@checked.PendingModelOutputs(waiting)) else {
    fail("exact first Model output must remain pending at the receiving input")
  }
  assert_true(
    @checked.checked_infer_model_inputs_match(
      waiting,
      program,
      second.stage,
      second.step,
    ),
  )
  assert_true(
    !@checked.checked_infer_model_inputs_match(
      waiting,
      program,
      first.stage,
      first.step,
    ),
  )
  let foreign = client_composed_infer_test_program(authored=Some(document))
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 16,
    holdings: 16,
    transfer_bytes: 1000000L,
    retained_bytes: 1000000L,
    execution_bytes: 1000000L,
  }).unwrap()
  let run = @strategy.open_source_free_dag(graph, ledger).unwrap()
  defer @strategy.stop_captured_dag(run)
  assert_true(client_whole_local_unit_source_free_original(first, run))
  assert_true(client_whole_local_unit_source_free_original(second, run))
  let foreign_first = prepared_client_composed_infer_occurrences(foreign).unwrap()[0]
  assert_false(client_whole_local_unit_source_free_original(foreign_first, run))
  assert_true(
    !@checked.checked_infer_model_inputs_match(
      waiting,
      @strategy.graph_program(prepared_client_graph(foreign)),
      second.stage,
      second.step,
    ),
  )
  let receiving = @checked.unit_result_import_at(program, second.stage, 0).unwrap()
  let unused = @checked.unit_result_import_at(program, second.stage, 1).unwrap()
  assert_eq(receiving.input_name, "rows")
  assert_eq(unused.input_name, "unused")
  assert_eq(receiving.result_name, unused.result_name)
  assert_eq(
    receiving.producer_unit_definition_cid,
    unused.producer_unit_definition_cid,
  )
  assert_true(
    @checked.checked_infer_model_result_dependency_matches(
      waiting,
      receiving,
      first.stage,
      first.step,
    ),
  )
  assert_false(
    @checked.checked_infer_model_result_dependency_matches(
      waiting,
      unused,
      first.stage,
      first.step,
    ),
  )
  let foreign_import = @checked.unit_result_import_at(
    @strategy.graph_program(prepared_client_graph(foreign)),
    second.stage,
    0,
  ).unwrap()
  assert_eq(receiving.cid, foreign_import.cid)
  assert_false(
    @checked.checked_infer_model_result_dependency_matches(
      waiting,
      foreign_import,
      first.stage,
      first.step,
    ),
  )
  assert_false(
    @checked.checked_infer_model_result_dependency_matches(
      waiting,
      receiving,
      first.stage,
      first.step + 1,
    ),
  )
  assert_eq(@checked.checked_infer_model_inputs_count(waiting), 1)
  assert_eq(
    @checked.checked_infer_model_input_at(waiting, 0),
    Some((first.stage, first.step)),
  )
  assert_eq(@checked.checked_infer_model_input_at(waiting, 1), None)
  assert_true(
    @checked.checked_infer_model_input_source_classification(waiting) is None,
  )
  assert_true(
    admit_client_infer_occurrence_egress(
      first,
      client_infer_graph_test_execution(prepared, occurrence=Some(first)),
      observe,
    )
    is Ok(_),
  )
  assert_true(
    admit_client_infer_occurrence_egress(
      second,
      client_infer_graph_test_execution(prepared, occurrence=Some(second)),
      observe,
    )
    is Err(UnknownClassification),
  )

  // The same literal leaves a dependency only when the selected rows come
  // from the first Model. The unused import remains present in both cases.
  let literal = document.replace_all(
    old="\"text\":{\"field\":\"outcome\"}",
    new="\"text\":{\"literal\":\"downstream\"}",
  )
  let source_rows = literal.replace_all(
    old="\"rows\":{\"result\":{\"stage\":\"first\",\"result\":\"rows\"}}",
    new="\"rows\":{\"result\":{\"stage\":\"source\",\"result\":\"rows\"}}",
  )
  assert_true(literal != document && source_rows != literal)
  for (authored, depends_on_first) in [(literal, true), (source_rows, false)] {
    let prepared = client_composed_infer_test_program(authored=Some(authored))
    let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
    let second = occurrences[1]
    let execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(second),
    )
    let selected = prepare_client_infer_occurrence_egress(
      second, execution, observe,
    )
    if depends_on_first {
      assert_true(selected is Ok(EgressPending(_)))
      assert_true(
        admit_client_infer_occurrence_egress(second, execution, observe)
        is Err(UnknownClassification),
      )
    } else {
      assert_true(selected is Ok(EgressAdmitted(_)))
    }
  }
}

///|
test "composed egress retains direct Whole policy beside a pending Model export" {
  let document =
    #|{"version":"actql/0.1","id":"model-whole-dependent-egress","stages":[{"id":"source","inputs":{"left":{"connector":"crm/main","resource":"r","view":"v"},"right":{"connector":"crm/right","resource":"r","view":"v"}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":100,"select":{"id":"left.id","amount":"right.amount"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","amount"]}}},{"id":"first","inputs":{"rows":{"result":{"stage":"source","result":"rows"}}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"answer"}],"results":{"rows":{"from":"answer","fields":["id","outcome","value"]}}},{"id":"second","inputs":{"first_rows":{"result":{"stage":"first","result":"rows"}},"source_rows":{"result":{"stage":"source","result":"rows"}}},"steps":[{"from":"first_rows","join":{"with":"source_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":100,"select":{"id":"left.id","outcome":"left.outcome","amount":"right.amount"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"outcome"}}},"as":"answer"}],"results":{"rows":{"from":"answer","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"second","result":"rows"}}}}
  for
    (unknown, confidential, expected) in [
      (false, false, Some(@environment.Internal)),
      (false, true, Some(@environment.Confidential)),
      (true, false, None),
    ] {
    let authored = if unknown {
      document.replace_all(old=",\"view\":\"v\"", new="")
    } else {
      document
    }
    let prepared = client_composed_whole_sibling_test_program(
      unknown~,
      confidential~,
      authored=Some(authored),
    )
    let graph = prepared_client_graph(prepared)
    let program = @strategy.graph_program(graph)
    let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
    assert_eq(occurrences.length(), 2)
    let first = occurrences[0]
    let second = occurrences[1]
    let policy = @checked.prepare_infer_input_policy(
      program,
      second.stage,
      second.step,
      1000000,
      1000000,
      100000,
      100,
    )
    match expected {
      None =>
        assert_true(
          policy is Some(@checked.CheckedSources(@environment.Unknown)),
        )
      Some(classification) => {
        guard policy is Some(@checked.PendingModelOutputs(waiting)) else {
          fail("the checked Whole policy must survive the pending Model output")
        }
        let model_import = @checked.unit_result_import_at(
          program,
          second.stage,
          0,
        ).unwrap()
        let whole_import = @checked.unit_result_import_at(
          program,
          second.stage,
          1,
        ).unwrap()
        assert_eq(model_import.input_name, "first_rows")
        assert_eq(whole_import.input_name, "source_rows")
        assert_true(
          @checked.checked_infer_model_result_dependency_matches(
            waiting,
            model_import,
            first.stage,
            first.step,
          ),
        )
        assert_false(
          @checked.checked_infer_model_result_dependency_matches(
            waiting,
            whole_import,
            first.stage,
            first.step,
          ),
        )
        assert_eq(@checked.checked_infer_model_inputs_count(waiting), 1)
        assert_eq(
          @checked.checked_infer_model_input_at(waiting, 0),
          Some((first.stage, first.step)),
        )
        assert_eq(
          @checked.checked_infer_model_input_source_classification(waiting),
          Some(classification),
        )
      }
    }
    let execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(second),
    )
    let observed : Ref[ClientInferEgressObservation?] = Ref(
      Some({
        classification: @environment.Public,
        region: "fixture-region",
        provider_retention: false,
        training_use: false,
      }),
    )
    assert_true(
      admit_client_infer_occurrence_egress(second, execution, () => observed.val)
      is Err(UnknownClassification),
    )
    let selected = prepare_client_infer_occurrence_egress(second, execution, () => {
      observed.val
    })
    if unknown {
      assert_true(selected is Err(UnknownClassification))
      continue
    }
    if confidential {
      assert_true(selected is Err(ClassificationDenied))
      continue
    }
    guard selected is Ok(EgressPending(pending)) else {
      fail("known Source policy with an unsettled producer must be pending")
    }
    assert_true(pending.candidate.classification == @environment.Internal)
    assert_eq(client_infer_pending_egress_dependency_count(pending), 1)
    assert_true(
      client_infer_pending_egress_accepts_classification(
        pending,
        @environment.Public,
      ),
    )
    assert_false(
      client_infer_pending_egress_accepts_classification(
        pending,
        @environment.Confidential,
      ),
    )
    assert_false(
      client_infer_pending_egress_accepts_classification(
        pending,
        @environment.Unknown,
      ),
    )
    assert_true(
      client_infer_pending_egress_classification(
        pending,
        @environment.Public,
        @environment.Internal,
      )
      is Ok(@environment.Internal),
    )
    assert_true(
      client_infer_pending_egress_classification(
        pending,
        @environment.Public,
        @environment.Confidential,
      )
      is Err(ClassificationDenied),
    )
    assert_true(
      client_infer_pending_egress_classification(
        pending,
        @environment.Public,
        @environment.Unknown,
      )
      is Err(UnknownClassification),
    )
    fn plan_for(
      occurrence : ClientInferOccurrence,
      selected_execution : @environment.ModelExecutionContract,
    ) -> ClientInferPlanGraph {
      issue_prepared_client_composed_infer_plan_graph(
        occurrence,
        selected_execution,
        "sha256:" + "b".repeat(64),
        "sha256:" + "c".repeat(64),
        run_materials_limits().sequence,
        100000,
        10000,
        100,
        include_results=false,
      ).unwrap()
    }
    let first_execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(first),
    )
    let first_plan = plan_for(first, first_execution)
    let second_plan = plan_for(second, execution)
    let fresh = client_composed_whole_sibling_test_program(
      authored=Some(document),
    )
    let foreign = prepared_client_composed_infer_occurrences(fresh).unwrap()[0]
    let foreign_execution = client_infer_graph_test_execution(
      fresh,
      occurrence=Some(foreign),
    )
    let foreign_plan = plan_for(foreign, foreign_execution)
    let original = admit_client_infer_occurrence_egress(
      first,
      first_execution,
      () => observed.val,
    ).unwrap()
    assert_true(original.observed.classification == @environment.Public)
    assert_true(original.classification == @environment.Internal)
    assert_true(client_infer_pending_egress_matches(pending, second_plan))
    assert_false(client_infer_pending_egress_matches(pending, first_plan))
    assert_true(
      resolve_client_infer_pending_egress(pending, second_plan, [], () => true)
      is Err(ForeignOwner),
    )
    assert_true(
      client_infer_pending_egress_dependency_matches(
        pending, second_plan, 0, first_plan,
      ),
    )
    assert_false(
      client_infer_pending_egress_dependency_matches(
        pending, second_plan, 1, first_plan,
      ),
    )
    assert_false(
      client_infer_pending_egress_dependency_matches(
        pending, second_plan, 0, foreign_plan,
      ),
    )
    assert_false(
      client_infer_pending_egress_dependency_matches(
        pending, second_plan, 0, second_plan,
      ),
    )
    assert_true(check_client_infer_pending_egress_current(pending) is Ok(_))
    observed.val = Some({ ..observed.val.unwrap(), region: "elsewhere", })
    assert_true(
      check_client_infer_pending_egress_current(pending)
      is Err(ChangedObservation),
    )
    observed.val = None
    assert_true(
      check_client_infer_pending_egress_current(pending)
      is Err(MissingObservation),
    )
    let two_ports = document
      .replace(
        old="\"source_rows\":{\"result\":{\"stage\":\"source\",\"result\":\"rows\"}}",
        new="\"source_rows\":{\"result\":{\"stage\":\"first\",\"result\":\"rows\"}}",
      )
      .replace(
        old="\"outcome\":\"left.outcome\",\"amount\":\"right.amount\"",
        new="\"outcome\":\"left.outcome\",\"copy\":\"right.outcome\"",
      )
    let two_ports = client_composed_whole_sibling_test_program(
      authored=Some(two_ports),
    )
    let two = prepared_client_composed_infer_occurrences(two_ports).unwrap()
    let selected = client_infer_graph_test_execution(
      two_ports,
      occurrence=Some(two[1]),
    )
    let two_ports_policy = prepare_client_infer_occurrence_egress(
      two[1],
      selected,
      () => {
        Some({
          classification: @environment.Public,
          region: "fixture-region",
          provider_retention: false,
          training_use: false,
        })
      },
    ).unwrap()
    guard two_ports_policy is EgressPending(two_ports_policy) else {
      fail("two ports from one checked producer remain separate obligations")
    }
    assert_eq(
      @checked.checked_infer_model_inputs_count(two_ports_policy.dependency),
      1,
    )
    assert_eq(client_infer_pending_egress_dependency_count(two_ports_policy), 2)
    let receiving = plan_for(two[1], selected)
    let producing = plan_for(
      two[0],
      client_infer_graph_test_execution(two_ports, occurrence=Some(two[0])),
    )
    assert_true(
      client_infer_pending_egress_dependency_matches(
        two_ports_policy, receiving, 0, producing,
      ),
    )
    assert_true(
      client_infer_pending_egress_dependency_matches(
        two_ports_policy, receiving, 1, producing,
      ),
    )
  }
}

///|
test "composed egress binds the actual Unit and refuses changed or foreign authority" {
  let prepared = client_composed_infer_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let observed : Ref[ClientInferEgressObservation?] = Ref(
    Some({
      classification: @environment.Public,
      region: "fixture-region",
      provider_retention: false,
      training_use: false,
    }),
  )
  let admission = admit_client_infer_occurrence_egress(occurrence, execution, () => {
    observed.val
  }).unwrap()
  let graph = issue_prepared_client_composed_infer_plan_graph(
    occurrence,
    execution,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    run_materials_limits().sequence,
    100000,
    10000,
    100,
  ).unwrap()
  assert_true(client_infer_egress_matches(admission, prepared, graph))
  assert_true(check_client_infer_egress_current(admission) is Ok(_))
  let retained_reader = Ref(true)
  let dependent = {
    ..admission,
    dispatch_current: Some(() => retained_reader.val),
  }
  assert_true(check_client_infer_egress_current(dependent) is Ok(_))
  retained_reader.val = false
  assert_true(
    check_client_infer_egress_current(dependent) is Err(MissingObservation),
  )
  assert_true(check_client_infer_egress_observation(dependent) is Ok(_))
  assert_true(
    admit_client_infer_occurrence_egress(
      occurrence,
      client_infer_graph_test_execution(client_infer_prefix_test_program()),
      () => observed.val,
    )
    is Err(ForeignOwner),
  )
  observed.val = Some({
    classification: @environment.Public,
    region: "elsewhere",
    provider_retention: false,
    training_use: false,
  })
  assert_true(
    check_client_infer_egress_current(admission) is Err(ChangedObservation),
  )
  assert_true(
    check_client_infer_egress_observation(dependent) is Err(ChangedObservation),
  )
  observed.val = None
  assert_true(
    check_client_infer_egress_current(admission) is Err(MissingObservation),
  )
  assert_true(
    check_client_infer_egress_observation(dependent) is Err(MissingObservation),
  )
}

///|
test "joined task uses the existing Model barrier compiler with both inputs" {
  let prepared = client_composed_infer_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let issued = issue_prepared_client_composed_infer_plan_graph(
    occurrence,
    execution,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    run_materials_limits().sequence,
    100000,
    10000,
    100,
  ).unwrap()
  let model = assert_composed_infer_task(prepared, occurrence, 2, 2)
  assert_eq(client_infer_plan_graph_coordinates(issued), (model, 2, 2))
  assert_true(client_infer_plan_graph_matches(issued, prepared, execution))
  assert_true(
    @checked.infer_item_limit_matches(
      issued.item_limit,
      @strategy.graph_program(prepared.graph),
      2,
      2,
    ),
  )
  assert_eq(@checked.infer_item_limit_maximum(issued.item_limit), 1L)
  let graph = parse_plan_identity_value(issued.graph.wire, 100000, 10000, 100).unwrap()
  guard @canonical.object_field(graph, "nodes") is Some(@canonical.Array(nodes)) &&
    @canonical.object_field(graph, "data_edges")
    is Some(@canonical.Array(edges)) &&
    @canonical.object_field(graph, "root_refs") is Some(@canonical.Array(roots)) else {
    fail("complete joined Model component")
  }
  let nodes = @canonical.array_values(nodes)
  assert_eq(nodes.length(), 2)
  assert_eq(@canonical.array_values(edges).length(), 1)
  assert_eq(@canonical.array_values(roots).length(), 1)
  assert_true(
    @canonical.object_field(nodes[1], "node_id") is Some(@canonical.String(id)) &&
    id == issued.output.node_id,
  )
  assert_composed_infer_wire_edge(
    @canonical.array_values(edges),
    issued.input,
    issued.output,
    "input_0",
  )
  let checked_graph = prepared_client_graph(prepared)
  let join = @strategy.graph_stage_operation_task(checked_graph, 2, 0).unwrap()
  assert_eq(
    @strategy.graph_stage_operation_task(checked_graph, 2, 1),
    Some(join),
  )
  let receiving = assert_composed_infer_input(
    checked_graph,
    join,
    @pipeline.Step(1),
    model,
    @execution.OperationOperand(2, 0),
  )
  assert_eq(client_infer_checked_receiving_edge(occurrence), Some(receiving))
  let join_fragment = composed_infer_test_fragment(prepared, join)
  let join_node = parse_plan_identity_value(
    join_fragment.wire,
    100000,
    10000,
    100,
  ).unwrap()
  let inputs = @canonical.object_field(join_node, "input_contracts").unwrap()
  let join_owner = @strategy.graph_task_owner(checked_graph, join).unwrap()
  let join_preparation = @lower.bound_preparation(join_owner)
  let join_operation = @lower.node_at(join_preparation, 0).unwrap()
  let checked = @strategy.graph_program(checked_graph)
  let join_unit = @strategy.graph_task_unit_index(checked_graph, join).unwrap()
  let declaration = @syntax.stages(@checked.checked_source_program(checked))[join_unit]
  for index, name in ["left_rows", "right_rows"] {
    assert_eq(
      @lower.node_input_target(join_operation, index),
      Some(@pipeline.Input(index)),
    )
    assert_eq(
      @syntax.stage_input_declaration_name_at(declaration, index),
      Some(name),
    )
    let producer = @strategy.graph_stage_operation_task(checked_graph, index, 0).unwrap()
    let edge = assert_composed_infer_input(
      checked_graph,
      producer,
      @pipeline.Step(0),
      join,
      @execution.OperationOperand(0, index),
    )
    let input = select_client_task_plan_input(checked_graph, edge, None).unwrap()
    let slot = @strategy.data_edge_input(input.edge)
    assert_eq(input.destination_port, client_task_input_label(slot))
    let (_, expected_contract) = client_task_carrier_contract(
      input.carrier,
      100000,
      10000,
      100,
    ).unwrap()
    assert_true(
      @canonical.object_field(inputs, input.destination_port)
      is Some(@canonical.String(contract)) &&
      contract == expected_contract,
    )
  }
  assert_true(
    issue_prepared_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(client_infer_prefix_test_program()),
      "sha256:" + "b".repeat(64),
      "sha256:" + "c".repeat(64),
      run_materials_limits().sequence,
      100000,
      10000,
      100,
    )
    is Err(ForeignExecution),
  )
}

///|
test "common graph connects independent producers to JOIN and the Model barrier" {
  let prepared = client_composed_infer_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let component = issue_prepared_client_composed_infer_plan_graph(
    occurrence,
    execution,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    run_materials_limits().sequence,
    100000,
    10000,
    100,
    include_results=false,
  ).unwrap()
  let issued = issue_prepared_client_composed_task_plan_graph(
    prepared,
    component,
    run_materials_limits().sequence,
    100000,
    10000,
    100,
  ).unwrap()
  let graph = parse_plan_identity_value(issued.wire, 100000, 10000, 100).unwrap()
  guard @canonical.object_field(graph, "nodes") is Some(@canonical.Array(nodes)) &&
    @canonical.object_field(graph, "data_edges")
    is Some(@canonical.Array(edges)) &&
    @canonical.object_field(graph, "root_refs") is Some(@canonical.Array(roots)) else {
    fail("complete common composed graph")
  }
  let checked_graph = prepared_client_graph(prepared)
  let model = assert_composed_infer_task(prepared, occurrence, 2, 2)
  let join = @strategy.graph_stage_operation_task(checked_graph, 2, 0).unwrap()
  let joined = composed_infer_test_fragment(prepared, join)
  for unit in 0..<2 {
    let producer = @strategy.graph_stage_operation_task(checked_graph, unit, 0).unwrap()
    let input = assert_composed_infer_input(
      checked_graph,
      producer,
      @pipeline.Step(0),
      join,
      @execution.OperationOperand(0, unit),
    )
    let original = composed_infer_test_fragment(prepared, producer)
    assert_composed_infer_plan_input(
      graph, checked_graph, input, original, joined,
    )
  }
  let model_input = assert_composed_infer_input(
    checked_graph,
    join,
    @pipeline.Step(1),
    model,
    @execution.OperationOperand(2, 0),
  )
  assert_composed_infer_plan_input(
    graph,
    checked_graph,
    model_input,
    joined,
    component.input,
  )
  assert_eq(
    @canonical.array_values(nodes)
    .filter(node => {
      @canonical.object_field(node, "node_id") is Some(@canonical.String(id)) &&
      id == component.output.node_id
    })
    .length(),
    1,
  )
  assert_composed_infer_wire_edge(
    @canonical.array_values(edges),
    component.input,
    component.output,
    "input_0",
  )
  let roots = @canonical.array_values(roots)
  assert_eq(roots.length(), 1)
  assert_true(
    @canonical.object_field(roots[0], "name")
    is Some(@canonical.String("answer")),
  )
  let from = @canonical.object_field(roots[0], "ref").unwrap()
  assert_eq(@strategy.graph_result_task(checked_graph, 0), Some(model))
  assert_true(
    composed_infer_wire_ref(
      from,
      component.output.node_id,
      component.output.output_port,
    ),
  )
  assert_true(
    issue_prepared_client_composed_task_plan_graph(
      client_composed_infer_test_program(),
      component,
      run_materials_limits().sequence,
      100000,
      10000,
      100,
    )
    is Err(UnsupportedGraph),
  )
}

///|
fn client_composed_effect_test_environment(
  effect : @checked.CheckEnvironment,
) -> @checked.CheckEnvironment raise {
  let model = client_infer_prefix_test_program()
  let model_writer = @encode.writer(100000, 10000, 100)
  @environment.emit(
    @checked.checked_environment(@strategy.graph_program(model.graph)),
    model_writer,
  )
  let model_value = parse_plan_identity_value(
    @encode.finish(model_writer),
    100000,
    10000,
    100,
  ).unwrap()
  let tasks = @canonical.object_field(model_value, "model_task_contracts").unwrap()
  let effect_writer = @encode.writer(100000, 10000, 100)
  @environment.emit(@checked.checking_environment_wire(effect), effect_writer)
  let effect_value = parse_plan_identity_value(
    @encode.finish(effect_writer),
    100000,
    10000,
    100,
  ).unwrap()
  let writer = @encode.writer(100000, 10000, 100)
  @encode.begin_object(writer)
  for (key, value) in @canonical.object_fields(effect_value).unwrap() {
    if key == "evidence_bundle_cid" {
      continue
    }
    @encode.key(writer, key)
    @canonical.emit_value(
      if key == "model_task_contracts" {
        tasks
      } else {
        value
      },
      writer,
    )
  }
  @encode.end_object(writer)
  let unsigned = parse_plan_identity_value(
    @encode.finish(writer),
    100000,
    10000,
    100,
  ).unwrap()
  let cid = @canonical.cid_value(unsigned, 100000, 10000, 100)
  let wire = @canonical.stringify_value(
    @canonical.object_with_string_field(unsigned, "evidence_bundle_cid", cid).unwrap(),
    100000,
    10000,
    100,
  )
  admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
}

///|
test "Effect compiler keeps the original Model barrier and KEEP in one Plan" {
  let (_, base, limits) = client_composed_effect_base_fixture()
  let environment = client_composed_effect_test_environment(base)
  let document =
    #|{"version":"actql/0.1","id":"infer-effect","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true},"value":{"type":"number","nullable":false}},"rows":[{"id":"a","text":"hello","value":1}]},"as":"input"},{"assert_rows":{"unique_by":["id"]},"as":"joined"},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"join":{"with":"joined","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"value":"right.value"}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  let prepare = (bounds : ClientEffectComputationLimits) => {
    prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      bounds,
    )
  }
  assert_true(prepare(limits) is Err(Graph(@strategy_view.TaskLimit)))
  let task_limit = client_standard_program_preparation_limits().max_tasks
  let composed_limits = {
    ..limits,
    program: { ..limits.program, max_tasks: task_limit, },
  }
  let owner = match prepare(composed_limits) {
    Ok(owner) => owner
    Err(Candidate(@checked.Computation(issue))) => raise issue
    Err(Syntax(_)) => fail("Effect syntax")
    Err(Mapping(_)) => fail("Effect mapping")
    Err(Static(_)) => fail("Effect static")
    Err(Stage(_)) => fail("Effect stage")
    Err(Graph(_)) => fail("Effect graph")
    Err(_) => fail("composed Effect preparation")
  }
  let manifests = run_materials_manifests()
  assert_true(
    issue_prepared_client_effect_compilation(
      owner,
      manifests,
      run_materials_limits().sequence,
      1000,
      10000,
      100000,
      10000,
      100,
      source_free_policy=None,
    )
    is Err(Graph(Fragment(Pipeline(ClientTaskPipelineIssue::Encoding)))),
  )
  let occurrence = prepared_client_effect_infer_occurrence(owner).unwrap()
  let execution = client_infer_graph_test_execution(
    occurrence.owner,
    occurrence=Some(occurrence),
  )
  let component = issue_prepared_client_composed_infer_plan_graph(
    occurrence,
    execution,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    run_materials_limits().sequence,
    100000,
    10000,
    100,
    include_results=false,
  ).unwrap()
  let selection = select_client_effect_compiler(
    owner,
    Some(component),
    [],
    None,
  ).unwrap()
  let construction_input = {
    selection,
    normalization: None,
    sequence: run_materials_limits().sequence,
  }
  let codec = {
    max_facts: 1000,
    max_witnesses: 10000,
    max_wire_bytes: 100000,
    max_executable_plan_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
  }
  let storage = prepared_client_effect_measurement_storage(
    construction_input, codec,
  ).unwrap()
  assert_true(storage.record_headers > 0L && storage.reference_slots > 0L)
  let measured = measure_prepared_client_effect_compilation_construction(
    construction_input, manifests, codec,
  ).unwrap()
  assert_true(client_effect_compilation_construction_matches(measured, owner))
  assert_true(
    measure_prepared_client_model_compilation_construction(
      component.owner,
      [component],
      manifests,
      run_materials_limits().sequence,
      codec,
    )
    is Err(TaskGraph(UnsupportedGraph)),
  )
  let compilation = issue_prepared_client_effect_compilation(
    owner,
    manifests,
    run_materials_limits().sequence,
    1000,
    10000,
    100000,
    10000,
    100,
    infer=Some(component),
    source_free_policy=None,
  ).unwrap()
  assert_true(
    physical_equal(client_effect_compilation_owner(compilation), owner),
  )
  assert_true(physical_equal(compilation.compiled.infer.unwrap(), component))
  assert_eq(compilation.compiled.result_names, ["published"])
  let measured_geometry = client_effect_compilation_construction_geometry(
    measured,
  )
  let actual_plan = parse_plan_identity_value(
    compilation.compiled.plan.plan.wire,
    100000,
    10000,
    100,
  ).unwrap()
  for
    (name, bound) in [
      ("nodes", measured_geometry.nodes),
      ("data_edges", measured_geometry.edges),
      ("root_refs", measured_geometry.roots),
      ("execution_material", measured_geometry.material),
    ] {
    assert_compilation_geometry_covers(
      bound,
      @canonical.object_field(actual_plan, name).unwrap(),
    )
  }
  assert_compilation_geometry_covers(
    measured_geometry.executable_plan,
    actual_plan,
  )
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "composed-scope", "composed-run", "2026-10-03T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let host_policy_wire = "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}"
  let host_policy_cid = "sha256:" + @sha.hex(@utf8.encode(host_policy_wire))
  assert_true(
    client_effect_allowed_infer_run(allowed) is Err(MissingResultPolicy),
  )
  let model_run = client_effect_allowed_infer_run_with_policy_body(
    allowed,
    Some(host_policy_cid),
    Some(host_policy_wire),
    1024,
    100,
    8,
  ).unwrap()
  assert_eq(client_compiled_run_has_infers(model_run), true)
  assert_eq(
    client_compiled_run_has_infers(model_run),
    !client_compiled_run_infers(model_run).is_empty(),
  )
  assert_true(
    client_effect_allowed_infer_run_with_policy_body(
      allowed,
      Some("sha256:" + "a".repeat(64)),
      Some(host_policy_wire),
      1024,
      100,
      8,
    )
    is Err(InvalidResultPolicy),
  )
  assert_true(client_compiled_run_matches_effect(model_run, owner, compilation))
  // Identical compilation bodies do not substitute their physical owner.
  let other_compilation = issue_prepared_client_effect_compilation(
    owner,
    manifests,
    run_materials_limits().sequence,
    1000,
    10000,
    100000,
    10000,
    100,
    infer=Some(component),
    source_free_policy=None,
  ).unwrap()
  assert_false(
    client_compiled_run_matches_effect(model_run, owner, other_compilation),
  )
  let original = client_compiled_run_source_free_result_policy_body(model_run).unwrap()
  let result_policy = @publication.captured_effect_dependency_body_cid(original)
  assert_true(
    result_policy !=
    @environment.model_task_data_handling_cid(
      @environment.model_execution_task(component.execution),
    ),
  )
  assert_eq(
    client_compiled_run_infer_observation_policy(model_run),
    Some(result_policy),
  )
  assert_eq(
    @publication.captured_effect_dependency_body_json(original),
    host_policy_wire,
  )
  assert_true(
    @publication.admit_captured_effect_dependency_body(
      "data_policy",
      Some(result_policy),
      @publication.captured_effect_dependency_body_json(original),
      1024,
      100,
      8,
    )
    is Ok(_),
  )
  assert_true(
    check_client_compiled_run_definition(model_run, definition) is Ok(_),
  )
  assert_true(
    client_infer_occurrence_matches_compiled_run(occurrence, model_run),
  )
  assert_true(
    physical_equal(client_compiled_run_infer(model_run).unwrap(), component),
  )
  // The Model component shares the Effect admission, but cannot use an
  // Effect-free invocation issuer or substitute a second Run owner.
  assert_true(
    issue_client_compiled_source_free_task_invocation(
      model_run,
      definition,
      "sha256:" + "d".repeat(64),
      100000,
      10000,
      100,
    )
    is Err(_),
  )
  let plan = compilation.compiled.plan.plan
  let saved = admit_prepared_client_effect_compilation(
    owner,
    plan.wire,
    plan.fact_manifest_wire,
    @publication.run_evidence_value_json(compilation.compiled.template),
    @publication.publication_contract_json(compilation.compiled.compiled_plan),
    manifests,
    run_materials_limits().sequence,
    1000,
    10000,
    100000,
    10000,
    100,
    infer=Some(component),
    source_free_policy=None,
  ).unwrap()
  assert_true(physical_equal(client_effect_compilation_owner(saved), owner))
  assert_true(
    admit_prepared_client_effect_compilation(
      owner,
      plan.wire,
      plan.fact_manifest_wire,
      @publication.run_evidence_value_json(compilation.compiled.template),
      @publication.publication_contract_json(compilation.compiled.compiled_plan),
      manifests,
      run_materials_limits().sequence,
      1000,
      10000,
      100000,
      10000,
      100,
      source_free_policy=None,
    )
    is Err(Issue(Graph(_))),
  )
  let foreign = prepare(composed_limits).unwrap()
  assert_true(
    issue_prepared_client_effect_compilation(
      foreign,
      manifests,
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
  assert_false(
    client_effect_compilation_construction_matches(measured, foreign),
  )
  // Construction sizing cannot receive a model owned by another preparation.
  assert_true(
    select_client_effect_compiler(foreign, Some(component), [], None)
    is Err(ForeignInferOwner),
  )
  let template = parse_plan_identity_value(
    @publication.run_evidence_value_json(compilation.compiled.template),
    100000,
    10000,
    100,
  ).unwrap()
  guard @canonical.object_field(template, "required_profile_contracts")
    is Some(@canonical.Array(profiles)) else {
    fail("Model profile remains bound by the Effect template")
  }
  assert_eq(@canonical.array_values(profiles).length(), 1)
}

///|
test "two acquired roots JOIN INFER KEEP and downstream Effect compile together" {
  let (_, _, base_limits) = client_composed_effect_base_fixture()
  let limits = {
    ..base_limits,
    program: client_standard_program_preparation_limits(),
  }
  let base = admit_client_check_environment(
    local_normalization_environment_wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let environment = client_composed_effect_test_environment(base)
  let document =
    #|{"version":"actql/0.1","id":"two-source-infer-effect","stages":[{"id":"left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"classify","inputs":{"left_rows":{"result":{"stage":"left","result":"rows"}},"right_rows":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":2,"select":{"id":"left.id","value":"right.amount"}}},{"derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]},"as":"joined"},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"join":{"with":"joined","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"value":"right.value"}}},{"select":["value"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["value"]}}},{"id":"apply","inputs":{"classified":{"result":{"stage":"classify","result":"rows"}}},"steps":[{"filter":"value >= 1","as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"apply","result":"out"}}}}
  let owner = match
    prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      limits,
    ) {
    Ok(owner) => owner
    Err(Candidate(@checked.Computation(issue))) => raise issue
    Err(Syntax(_)) => fail("Effect syntax")
    Err(Mapping(_)) => fail("Effect mapping")
    Err(Static(_)) => fail("Effect static")
    Err(Stage(_)) => fail("Effect stage")
    Err(Graph(_)) => fail("Effect graph")
    Err(_) => fail("acquired composed Effect preparation")
  }
  let occurrence = prepared_client_effect_infer_occurrence(owner).unwrap()
  let graph = prepared_client_graph(occurrence.owner)
  let model = assert_composed_infer_task(occurrence.owner, occurrence, 2, 3)
  let join = @strategy.graph_stage_operation_task(graph, 2, 0).unwrap()
  let model_input = assert_composed_infer_input(
    graph,
    join,
    @pipeline.Step(2),
    model,
    @execution.OperationOperand(3, 0),
  )
  assert_eq(client_infer_checked_receiving_edge(occurrence), Some(model_input))
  let keep = @strategy.graph_stage_operation_task(graph, 2, 4).unwrap()
  ignore(
    assert_composed_infer_input(
      graph,
      model,
      @pipeline.Step(3),
      keep,
      @execution.OperationOperand(4, 0),
    ),
  )
  ignore(
    assert_composed_infer_input(
      graph,
      join,
      @pipeline.Step(2),
      keep,
      @execution.OperationOperand(4, 1),
    ),
  )
  assert_true(
    issue_prepared_client_effect_compilation(
      owner,
      run_materials_manifests(),
      run_materials_limits().sequence,
      1000,
      10000,
      100000,
      10000,
      100,
      source_free_policy=None,
    )
    is Err(Graph(Fragment(Pipeline(ClientTaskPipelineIssue::Encoding)))),
  )
  let execution = client_infer_graph_test_execution(
    occurrence.owner,
    occurrence=Some(occurrence),
  )
  let component = issue_prepared_client_composed_infer_plan_graph(
    occurrence,
    execution,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    run_materials_limits().sequence,
    100000,
    10000,
    100,
    include_results=false,
  ).unwrap()
  assert_true(client_infer_occurrence_matches_plan(occurrence, component))
  let compilation = issue_prepared_client_effect_compilation(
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
  ).unwrap()
  assert_true(
    physical_equal(client_effect_compilation_owner(compilation), owner),
  )
  let (original, checked_occurrence) = client_effect_compilation_infer_original(
    compilation,
  ).unwrap()
  assert_true(physical_equal(original, component))
  assert_eq(
    client_infer_occurrence_coordinates(checked_occurrence),
    client_infer_occurrence_coordinates(occurrence),
  )
  assert_eq(compilation.compiled.result_names, ["published"])
  // Both independent captures remain prerequisites of the actual JOIN task.
  for unit in 0..<2 {
    let capture = @strategy.graph_stage_target_task(
      graph,
      unit,
      @pipeline.Step(1),
    ).unwrap()
    assert_true(graph.is_capture_task(capture))
    ignore(
      assert_composed_infer_input(
        graph,
        capture,
        @pipeline.Step(1),
        join,
        @execution.OperationOperand(0, unit),
      ),
    )
  }
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let model_run = client_effect_allowed_infer_run(allowed).unwrap()
  let source_policy = prepared_client_effect_publication_data_policy_cid(owner)
  assert_true(source_policy is Some(_))
  assert_true(
    client_effect_allowed_infer_run_with_policy_body(
      allowed,
      source_policy,
      Some(
        "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}",
      ),
      1024,
      100,
      8,
    )
    is Err(InvalidResultPolicy),
  )
  assert_true(
    client_compiled_run_source_free_result_policy_body(model_run) is None,
  )
  assert_eq(
    client_compiled_run_infer_observation_policy(model_run),
    source_policy,
  )
  guard client_compiled_run_evaluation_policy_body(model_run)
    is Some((kind, policy_cid, wire)) else {
    fail("Source-backed Evidence needs the actual Result policy original")
  }
  assert_eq(kind, "data_policy")
  assert_eq(Some(policy_cid), source_policy)
  let policy = parse_plan_identity_value(wire, 16384, 1024, 20).unwrap()
  assert_true(
    @canonical.object_field(policy, "unknown_provenance")
    is Some(@canonical.Bool(true)),
  )
  guard @canonical.object_field(policy, "source_data_policy_cids")
    is Some(@canonical.Array(policies)) else {
    fail("Source constraints cannot be discarded by Evidence capture")
  }
  assert_eq(@canonical.array_values(policies).length(), 2)
  // The two declared source policies are unknown. A public provider-side
  // observation must not make their combined input eligible for dispatch.
  assert_true(
    admit_client_infer_occurrence_egress(occurrence, execution, () => {
      Some({
        classification: @environment.Public,
        region: "fixture-region",
        provider_retention: false,
        training_use: false,
      })
    })
    is Err(UnknownClassification),
  )
}

///|
test "composed Model construction geometry covers original repeated edges Results and final writer work" {
  for
    prepared in [
      client_infer_prefix_test_program(),
      client_composed_infer_test_program(),
      client_two_independent_infer_test_program(),
    ] {
    let bounds = run_materials_limits()
    let components = prepared_client_composed_infer_occurrences(prepared)
      .unwrap()
      .map(occurrence => {
        issue_installed_client_composed_infer_plan_graph(
          occurrence,
          client_infer_graph_test_execution(
            prepared,
            occurrence=Some(occurrence),
          ),
          bounds.sequence,
          bounds.max_evidence_bytes,
          bounds.max_evidence_nodes,
          bounds.max_evidence_depth,
        ).unwrap()
      })
    let geometry = measure_prepared_client_model_compilation_construction(
      prepared,
      components,
      run_materials_manifests(),
      bounds.sequence,
      client_run_material_compilation_limits(bounds),
    ).unwrap()
    let count = Ref(-1L)
    let compiled = issue_measured_client_multi_infer_compilation(
      prepared,
      components,
      run_materials_manifests(),
      bounds.sequence,
      geometry,
      nodes_out=Some(count),
      source_free_policy=None,
    ).unwrap()
    let parsed = @source.parse_json_bytes_measured(
      @utf8.encode(compiled.plan.plan.wire),
      {
        max_input_bytes: bounds.max_evidence_bytes,
        max_nodes: bounds.max_evidence_nodes,
        max_depth: bounds.max_evidence_depth,
      },
    ).unwrap()
    assert_eq(count.val, 2L * parsed.usage.nodes.to_int64() - 1L)
    assert_true(parsed.usage.input_bytes <= geometry.executable_plan.0)
    assert_true(parsed.usage.nodes <= geometry.executable_plan.1)
    assert_true(parsed.usage.depth <= geometry.executable_plan.2)
    assert_eq(geometry.borrowed_inputs.length(), components.length())
    assert_eq(
      geometry.fragments.length() + components.length(),
      @strategy.graph_task_count(prepared.graph),
    )
    for index in 0..<components.length() {
      assert_true(physical_equal(compiled.infers[index], components[index]))
    }
    let limits = client_standard_pure_compilation_limits()
    let units = prepared_client_model_measurement_storage(
      prepared, components, limits,
    ).unwrap()
    assert_true(
      units ==
      prepared_client_model_measurement_storage(prepared, components, {
        ..limits,
        max_wire_bytes: 2000000,
        max_nodes: 200000,
        max_depth: 200,
      }).unwrap(),
    )
  }
}

///|
test "composed Model measurement retains foreign inventory refusal and bounded compiler failure prefix" {
  let (prepared, component) = original_infer_graph_parts_fixture()
  let bounds = run_materials_limits()
  let measure = (value, components) => {
    measure_prepared_client_model_compilation_construction(
      value,
      components,
      run_materials_manifests(),
      bounds.sequence,
      client_run_material_compilation_limits(bounds),
    )
  }
  assert_true(
    measure(client_infer_prefix_test_program(), [component]) is Err(_),
  )
  assert_true(measure(prepared, [component, component]) is Err(_))
  measure(prepared, [component]).unwrap() |> ignore
  let successful = issue_prepared_client_multi_infer_compilation(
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
  let original = @source.parse_json_bytes_measured(
    @utf8.encode(successful.plan.plan.wire),
    {
      max_input_bytes: bounds.max_evidence_bytes,
      max_nodes: bounds.max_evidence_nodes,
      max_depth: bounds.max_evidence_depth,
    },
  ).unwrap()
  let one_short = original.usage.nodes - 1
  let count = Ref(-1L)
  let limits = client_run_material_compilation_limits(bounds)
  let geometry = measure_prepared_client_model_compilation_construction(
    prepared,
    [component],
    run_materials_manifests(),
    bounds.sequence,
    { ..limits, max_nodes: one_short, },
  ).unwrap()
  let result = issue_measured_client_multi_infer_compilation(
    prepared,
    [component],
    run_materials_manifests(),
    bounds.sequence,
    geometry,
    nodes_out=Some(count),
    source_free_policy=None,
  )
  assert_true(result is Err(_))
  assert_true(count.val >= 0L && count.val <= 2L * one_short.to_int64())
}

///|
test "plural inventory keeps both original Model positions inside one checked Unit" {
  let authored =
    #|{"version":"actql/0.1","id":"same-unit-model-boundaries","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"a","text":"original"}]},"as":"items"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"first"},{"select":["id"]},{"derive":{"text":{"literal":"second"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"second"}],"results":{"rows":{"from":"second","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(authored))
  let program = @strategy.graph_program(prepared_client_graph(prepared))
  guard @checked.prepare_infer_input_policy(
      program, 0, 6, 1000000, 1000000, 100000, 100,
    )
    is Some(@checked.PendingModelOutputs(predecessor)) else {
    fail("the literal must not erase the original Model dependency")
  }
  assert_eq(@checked.checked_infer_model_inputs_count(predecessor), 1)
  assert_eq(@checked.checked_infer_model_input_at(predecessor, 0), Some((0, 2)))
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(prepared_client_composed_infer_count(prepared), Some(2))
  let first = assert_composed_infer_task(prepared, occurrences[0], 0, 2)
  let second = assert_composed_infer_task(prepared, occurrences[1], 0, 6)
  let graph = prepared_client_graph(prepared)
  let suffix = @strategy.graph_stage_operation_task(graph, 0, 3).unwrap()
  ignore(
    assert_composed_infer_input(
      graph,
      first,
      @pipeline.Step(2),
      suffix,
      @execution.OperationOperand(3, 0),
    ),
  )
  let receiver = @strategy.graph_stage_target_task(graph, 0, @pipeline.Step(5)).unwrap()
  let input = assert_composed_infer_input(
    graph,
    receiver,
    @pipeline.Step(5),
    second,
    @execution.OperationOperand(6, 0),
  )
  assert_eq(client_infer_checked_receiving_edge(occurrences[1]), Some(input))
  assert_true(
    occurrences.all(occurrence => {
      client_infer_occurrence_matches(occurrence, prepared)
    }),
  )
  assert_true(prepared_client_composed_infer_occurrence(prepared) is None)
}

///|
test "the second Model retains its checked receiving edge in the same Unit" {
  let authored =
    #|{"version":"actql/0.1","id":"same-unit-dependent-model-boundary","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"a","text":"original"}]},"as":"items"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"first"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"outcome"}}},"as":"second"}],"results":{"rows":{"from":"second","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = client_composed_infer_test_program(authored=Some(authored))
  let program = @strategy.graph_program(prepared_client_graph(prepared))
  guard @checked.prepare_infer_input_policy(
      program, 0, 4, 1000000, 1000000, 100000, 100,
    )
    is Some(@checked.PendingModelOutputs(waiting)) else {
    fail("the second checked occurrence must identify its first Model input")
  }
  assert_true(@checked.checked_infer_model_inputs_match(waiting, program, 0, 4))
  assert_eq(@checked.checked_infer_model_inputs_count(waiting), 1)
  assert_eq(@checked.checked_infer_model_input_at(waiting, 0), Some((0, 2)))
  let graph = prepared_client_graph(prepared)
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  let first = assert_composed_infer_task(prepared, occurrences[0], 0, 2)
  let second = assert_composed_infer_task(prepared, occurrences[1], 0, 4)
  let between = @strategy.graph_stage_operation_task(graph, 0, 3).unwrap()
  assert_true(@strategy.graph_ordered_inputs_complete(graph))
  ignore(
    assert_composed_infer_input(
      graph,
      first,
      @pipeline.Step(2),
      between,
      @execution.OperationOperand(3, 0),
    ),
  )
  let receiver = assert_composed_infer_input(
    graph,
    between,
    @pipeline.Step(3),
    second,
    @execution.OperationOperand(4, 0),
  )
  let bounds = run_materials_limits()
  let components = occurrences.map(occurrence => {
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
    ).unwrap()
  })
  let compile = components => {
    issue_prepared_client_multi_infer_task_plan_graph(
      prepared,
      components,
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
      source_free_policy=None,
    )
  }
  let observe = () => {
    Some({
      classification: @environment.Public,
      region: "fixture-region",
      provider_retention: false,
      training_use: false,
    })
  }
  guard prepare_client_infer_occurrence_egress(
      occurrences[1],
      components[1].execution,
      observe,
    )
    is Ok(EgressPending(pending)) else {
    fail("the checked internal input needs its original producer")
  }
  assert_eq(client_infer_pending_egress_dependency_count(pending), 1)
  guard client_infer_pending_egress_dependency_edge(
      pending,
      components[1],
      0,
      components[0],
    )
    is Some(InternalOperation(index, edge)) else {
    fail("the actual checked receiving edge must be internal")
  }
  assert_eq(@strategy.data_edge_operation_input(edge), Some((4, 0)))
  assert_eq(index, receiver)
  assert_true(
    physical_equal(edge, @strategy.graph_data_at(graph, receiver).unwrap()),
  )
  let foreign = client_composed_infer_test_program(authored=Some(authored))
  let foreign_occurrence = prepared_client_composed_infer_occurrences(foreign).unwrap()[0]
  let foreign_producer = issue_installed_client_composed_infer_plan_graph(
    foreign_occurrence,
    client_infer_graph_test_execution(
      foreign,
      occurrence=Some(foreign_occurrence),
    ),
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  assert_true(
    client_infer_pending_egress_dependency_edge(
      pending,
      components[1],
      0,
      foreign_producer,
    )
    is None,
  )
  assert_true(
    client_infer_pending_egress_dependency_edge(
      pending,
      components[1],
      1,
      components[0],
    )
    is None,
  )
  assert_true(
    client_infer_pending_egress_dependency_edge(
      pending,
      components[1],
      0,
      components[1],
    )
    is None,
  )
  assert_true(
    resolve_client_infer_pending_egress(pending, components[1], [], () => true)
    is Err(ForeignOwner),
  )
  let plan = compile(components).unwrap()
  for component in components {
    assert_true(
      plan.wire.contains("\"node_id\":\"" + component.output.node_id + "\""),
    )
  }
  assert_true(compile([components[0], components[0]]) is Err(UnsupportedGraph))
}

///|
test "two AQL Model occurrences retain the original KEEP input and compile" {
  let authored =
    #|SELECT 'key-a' AS id, 'first' AS text
    #||> ASSERT UNIQUE BY (id)
    #||> INFER `model-task:risk-score.v1` ITEM KEY (id) INPUT (text = text) KEEP (id) AS assessment
    #||> SELECT id, assessment.outcome AS text
    #||> ASSERT UNIQUE BY (id)
    #||> INFER `model-task:risk-score.v1` ITEM KEY (id) INPUT (text = text) AS assessment
    #||> SELECT assessment.outcome AS outcome
    #||> RESULT answer
  let (_, environment) = client_infer_prefix_test_environment()
  let context = @source_frontend.bind_query_context(
    [],
    @checked.checking_environment_cid(environment),
    model_tasks=@checked.checking_environment_model_tasks(environment),
  ).unwrap()
  let lowered = @source_frontend.lower(
    authored,
    Text,
    Some(context),
    public_primary=true,
  ).unwrap()
  let prepared = prepare_parsed_effect_free_client_program(
    lowered.program.unwrap(),
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let graph = prepared_client_graph(prepared)
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  let first = assert_composed_infer_task(prepared, occurrences[0], 0, 5)
  ignore(assert_composed_infer_task(prepared, occurrences[1], 0, 13))
  let keep = @strategy.graph_stage_operation_task(graph, 0, 6).unwrap()
  let prior = @strategy.graph_stage_target_task(graph, 0, @pipeline.Step(4)).unwrap()
  ignore(
    assert_composed_infer_input(
      graph,
      first,
      @pipeline.Step(5),
      keep,
      @execution.OperationOperand(6, 0),
    ),
  )
  ignore(
    assert_composed_infer_input(
      graph,
      prior,
      @pipeline.Step(4),
      keep,
      @execution.OperationOperand(6, 1),
    ),
  )
  assert_true(@strategy.graph_ordered_inputs_complete(graph))
  let bounds = run_materials_limits()
  let sequence = client_standard_values_sequence_limits()
  let components = occurrences.map(occurrence => {
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
      sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
    ).unwrap()
  })
  assert_true(
    issue_prepared_client_multi_infer_task_plan_graph(
      prepared,
      components,
      sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
      source_free_policy=None,
    )
    is Ok(_),
  )
}
