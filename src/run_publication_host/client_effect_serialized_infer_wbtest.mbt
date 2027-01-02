///|
fn client_effect_serialized_infer_fixture(
  keep~ : Bool = false,
) -> PreparedClientEffectComputation raise {
  let (_, _, limits) = client_composed_effect_base_fixture()
  let base = admit_client_check_environment(
    local_normalization_environment_wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  // This is an authored three-Unit Effect Program, not an Effect-free copy.
  // The Model contract here consumes the generated name; public media tests
  // additionally require the actual generated ContentRef and physical bytes.
  let document =
    #|{"version":"actql/0.1","id":"original-content-model-effect","stages":[{"id":"capture","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"classify","inputs":{"rows":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"serialize":{"format":"jsonl","fields":["id","amount"],"order_by":[{"id":"asc"}],"name":"out.jsonl","bounds":{"max_rows":2,"max_bytes":128}},"as":"attachment"},{"assert_rows":{"unique_by":["name"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"name","input":{"text":{"field":"name"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["name","outcome","value"]}}},{"id":"apply","inputs":{"classified":{"result":{"stage":"classify","result":"rows"}}},"steps":[{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"apply","result":"out"}}}}
  let document = if keep {
    document
    .replace(
      old="\"as\":\"classified\"}],\"results\"",
      new="\"as\":\"classified\"},{\"join\":{\"with\":\"attachment\",\"kind\":\"inner\",\"cardinality\":\"one_to_one\",\"on\":\"name\",\"select\":{\"name\":\"left.name\",\"outcome\":\"left.outcome\",\"value\":\"left.value\",\"content\":\"right.content\"}},\"as\":\"kept\"}],\"results\"",
    )
    .replace(
      old="\"from\":\"classified\",\"fields\":[\"name\",\"outcome\",\"value\"]",
      new="\"from\":\"kept\",\"fields\":[\"name\",\"outcome\",\"value\",\"content\"]",
    )
  } else {
    document
  }
  match
    prepare_client_effect_computation(
      Unsubmitted,
      document.replace(
        old="\"steps\":[{\"derive\":{\"value\":{\"literal\":1}}",
        new="\"steps\":[{\"select\":[\"name\"]},{\"derive\":{\"value\":{\"literal\":1}}",
      ),
      Json,
      client_composed_effect_test_environment(base),
      None,
      [],
      { ..limits, program: client_standard_program_preparation_limits(), },
    ) {
    Ok(value) => value
    Err(Candidate(Computation(Source(issue)))) =>
      match issue {
        Requests(_) => fail("Fixture Source requests")
        Checks(_) => fail("Fixture Source checks")
        Identity(_) => fail("Fixture Source identity")
        Declarations(_) => fail("Fixture Source declarations")
        Registration(_) => fail("Fixture Source registration")
        SourceView(Program(Program(Pipeline(stage, issue)))) =>
          fail(
            "Fixture pipeline stage " +
            stage.to_string() +
            ": " +
            @debug.to_string(issue.kind),
          )
        SourceView(Program(Program(_))) =>
          fail("Fixture Source view local Program")
        SourceView(Program(_)) => fail("Fixture Source view Program")
        SourceView(Context(_)) => fail("Fixture Source view context")
        SourceView(_) => fail("Fixture Source view binding")
        _ => fail("Fixture Source audit budget")
      }
    Err(Candidate(Computation(issue))) => raise issue
    Err(_) => fail("Original serialized Model Effect preparation failed")
  }
}

///|
test "read-only restriction sees the complete Source Model and Effect preparation before any execution" {
  let owner = client_effect_serialized_infer_fixture()
  assert_true(prepared_client_effect_infer_occurrence(owner) is Some(_))
  assert_true(
    @strategy.graph_captured_prefix(
      @strategy.checked_effect_computation_graph(
        prepared_client_effect_computation_graph(owner),
      ),
    ) >
    0,
  )
  let intent = prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":{},\"parameters\":null,\"readOnly\":true}",
    4096, 128, 16,
  ).unwrap()
  // The original static candidate owns all three stages. No Source reader,
  // Model port, Preview or dispatch is acquired to enforce this choice.
  assert_false(client_submitted_intent_effect_compatible(intent, owner))
}

///|
test "original Effect Infer KEEP retains the authentic Content producer edge" {
  let owner = client_effect_serialized_infer_fixture(keep=true)
  let occurrence = prepared_client_effect_infer_occurrence(owner).unwrap()
  let execution = client_infer_graph_test_execution(
    occurrence.owner,
    occurrence=Some(occurrence),
  )
  let component = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    run_materials_limits().sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  let compiled = issue_prepared_client_effect_compilation(
    owner,
    run_materials_manifests(),
    run_materials_limits().sequence,
    1000,
    10000,
    1000000,
    100000,
    100,
    infer=Some(component),
    source_free_policy=None,
  ).unwrap()
  let content = component.serialization.unwrap()
  let checked = prepared_client_graph(occurrence.owner)
  let (model_task, stage, model_step) = client_infer_occurrence_coordinates(
    occurrence,
  )
  let keep_step = model_step + 1
  let keep_task = @strategy.graph_stage_operation_task(
    checked, stage, keep_step,
  ).unwrap()
  let executable = parse_plan_identity_value(
    client_task_executable_plan_wire(compiled.compiled.plan),
    1000000,
    100000,
    100,
  ).unwrap()
  guard @canonical.object_field(executable, "data_edges")
    is Some(@canonical.Array(edges)) else {
    fail("Missing Content/Model KEEP edges")
  }
  let keep_node = client_compilation_task_node_id(keep_task)
  let incoming = @canonical.array_values(edges).filter(edge => {
    let to = @canonical.object_field(edge, "to").unwrap()
    @canonical.object_field(to, "node_id") is Some(@canonical.String(node)) &&
    node == keep_node
  })
  assert_eq(incoming.length(), 2)
  for
    (operand, step, producer, node) in [
      (0, model_step, model_task, component.output.node_id),
      (1, content.step, content.task, content.output.node_id),
    ] {
    let provenance = @strategy_view.checked_operand_provenance(
      checked, keep_task, keep_step, operand,
    ).unwrap()
    let index = provenance.operand_edge(checked, keep_task).unwrap()
    let edge = @strategy.graph_data_at(checked, index).unwrap()
    assert_eq(@strategy.data_edge_producer(edge), producer)
    assert_eq(@strategy.data_edge_target(edge), @pipeline.Step(step))
    let (port, _) = client_task_edge_input(checked, edge).unwrap()
    let matching = incoming.filter(edge => {
      let from = @canonical.object_field(edge, "from").unwrap()
      let to = @canonical.object_field(edge, "to").unwrap()
      @canonical.object_field(from, "node_id")
      is Some(@canonical.String(source)) &&
      source == node &&
      @canonical.object_field(to, "port")
      is Some(@canonical.String(destination)) &&
      destination == port
    })
    assert_eq(matching.length(), 1)
  }
  assert_true(
    physical_equal(
      compiled.compiled.serialization.unwrap(),
      component.serialization.unwrap(),
    ),
  )
}

///|
test "original Effect compilation retains Content and Model components and their input edge" {
  let owner = client_effect_serialized_infer_fixture()
  let occurrence = prepared_client_effect_infer_occurrence(owner).unwrap()
  let prepared = occurrence.owner
  let checked = prepared_client_graph(prepared)
  let (model_task, stage, model_step) = client_infer_occurrence_coordinates(
    occurrence,
  )
  guard prepared_client_effect_serialization_occurrences(owner)
    is [(content_task, content_step)] else {
    fail("Expected one checked Content occurrence")
  }
  let content_interval = @strategy.graph_task_interval(checked, content_task).unwrap()
  let model_interval = @strategy.graph_task_interval(checked, model_task).unwrap()
  assert_eq((content_interval.unit, model_interval.unit), (stage, stage))
  assert_eq(
    (content_interval.first, content_interval.end),
    (content_step, content_step + 1),
  )
  assert_eq(
    (model_interval.first, model_interval.end),
    (model_step, model_step + 1),
  )
  assert_true(content_task < model_task)
  assert_eq(
    client_infer_input_content_coordinates(occurrence),
    Some((content_task, content_step)),
  )
  let limits = run_materials_limits().sequence
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let component = issue_installed_client_composed_infer_plan_graph(
    occurrence, execution, limits, 1000000, 100000, 100,
  ).unwrap()
  assert_eq(
    (component.task, component.source_ordinal),
    (model_task, model_step),
  )
  assert_true(component.graph.transformations.is_empty())
  let compilation = issue_prepared_client_effect_compilation(
    owner,
    run_materials_manifests(),
    limits,
    1000,
    10000,
    1000000,
    100000,
    100,
    infer=Some(component),
    source_free_policy=None,
  ).unwrap()
  assert_true(physical_equal(compilation.owner, owner))
  assert_true(physical_equal(compilation.compiled.infer.unwrap(), component))
  let content = compilation.compiled.serialization.unwrap()
  assert_eq(
    client_serialization_plan_graph_coordinates(content),
    (content_task, content_step),
  )
  assert_true(physical_equal(content.owner, prepared))
  assert_true(
    physical_equal(
      @lower.serialization_owner(content.barrier),
      @strategy.graph_task_owner(checked, content_task).unwrap(),
    ),
  )
  assert_false(component.input.node_id == content.input.node_id)
  let plan = parse_plan_identity_value(
    client_task_executable_plan_wire(compilation.compiled.plan),
    1000000,
    100000,
    100,
  ).unwrap()
  // Build the expected AoA inventory from the original checked Tasks and
  // their Result ports, independently of the executable Plan's node array.
  let identity = (node : @canonical.CanonicalValue) => {
    guard @canonical.object_field(node, "node_id")
      is Some(@canonical.String(id)) &&
      @canonical.object_field(node, "logical_cid")
      is Some(@canonical.String(cid)) else {
      fail("Missing AoA fragment identity")
    }
    (id, cid)
  }
  let expected : Array[(String, String)] = []
  let outputs : Array[ClientTaskFragmentNode] = []
  for task in 0..<@strategy.graph_task_count(checked) {
    let (fragment, output) = if task == content_task {
      (content.input, content.output)
    } else if task == model_task {
      (component.input, component.output)
    } else {
      let pure = issue_prepared_client_task_fragment(
        prepared, task, limits, 1000000, 100000, 100,
      ).unwrap()
      (pure, pure)
    }
    expected.push((fragment.node_id, fragment.logical_cid))
    outputs.push(output)
  }
  guard @canonical.object_field(plan, "root_refs")
    is Some(@canonical.Array(roots)) else {
    fail("Missing executable Plan Result ports")
  }
  for result in 0..<@strategy.graph_result_count(checked) {
    let task = @strategy.graph_result_task(checked, result).unwrap()
    let (node, port, contract, infer_output) = if task == model_task {
      let (step, node, port, contract) = client_infer_result_producer(
        occurrence,
        result,
        component.result_producers,
      ).unwrap()
      (node, port, contract, Some((occurrence, step)))
    } else {
      let output = outputs[task]
      (output.node_id, output.output_port, output.output_contract_cid, None)
    }
    let parts = issue_client_result_plan_parts(
      prepared,
      result,
      node,
      port,
      contract,
      1000000,
      100000,
      100,
      infer_output~,
      serialization_output=if task == content_task {
        Some(content.barrier)
      } else {
        None
      },
    ).unwrap()
    let root = @canonical.stringify_value(parts.root, 1000000, 100000, 100)
    let mut occurrences = 0
    for actual in @canonical.array_values(roots) {
      if @canonical.stringify_value(actual, 1000000, 100000, 100) == root {
        occurrences += 1
      }
    }
    assert_eq(occurrences, 1)
    if parts.transformation is Some((node, _)) {
      expected.push(identity(node))
    }
  }
  guard @canonical.object_field(plan, "data_edges")
    is Some(@canonical.Array(edges)) else {
    fail("Missing executable Plan data edges")
  }
  let seen_inputs : Array[Int32] = []
  for index in 0..<@strategy.graph_data_count(checked) {
    let edge = @strategy.graph_data_at(checked, index).unwrap()
    let source = outputs[@strategy.data_edge_producer(edge)]
    let input = select_client_task_plan_input(checked, index, None).unwrap()
    let projection = issue_client_task_result_input_projection(
      input, source, 1000000, 100000, 100,
    ).unwrap()
    if projection is Some(projection) {
      expected.push(identity(projection.node))
    }
    let consumer = @strategy.data_edge_consumer(edge)
    let destination = if consumer == content_task {
      content.input
    } else if consumer == model_task {
      component.input
    } else {
      continue
    }
    assert_false(seen_inputs.contains(consumer))
    seen_inputs.push(consumer)
    let (to_port, _) = client_task_edge_input(checked, edge).unwrap()
    let (from_node, from_port) = match projection {
      Some(value) => (value.node_id, value.output_port)
      None => (source.node_id, source.output_port)
    }
    let mut matches = 0
    for actual in @canonical.array_values(edges) {
      let from = @canonical.object_field(actual, "from").unwrap()
      let to = @canonical.object_field(actual, "to").unwrap()
      if @canonical.object_field(from, "node_id") is Some(@canonical.String(id)) &&
        id == from_node &&
        @canonical.object_field(from, "port") is Some(@canonical.String(port)) &&
        port == from_port &&
        @canonical.object_field(to, "node_id") is Some(@canonical.String(id)) &&
        id == destination.node_id &&
        @canonical.object_field(to, "port") is Some(@canonical.String(port)) &&
        port == to_port {
        matches += 1
      }
    }
    assert_eq(matches, 1)
  }
  assert_true(seen_inputs.contains(content_task))
  assert_true(seen_inputs.contains(model_task))
  guard @canonical.object_field(plan, "nodes") is Some(@canonical.Array(nodes)) else {
    fail("Missing executable Plan nodes")
  }
  let actual = []
  let seen : Map[String, Unit] = Map([])
  for node in @canonical.array_values(nodes) {
    if @canonical.object_field(node, "kind")
      is Some(@canonical.String("aoa_fragment")) {
      let (id, cid) = identity(node)
      assert_false(seen.contains(id))
      seen[id] = ()
      actual.push((id, cid))
    }
  }
  assert_eq(actual, expected)
  let preimage = expected.map(pair => {
    Json::object({
      "logical_cid": Json::string(pair.1),
      "node_id": Json::string(pair.0),
    })
  })
  let expected_cid = @canonical.cid_value(
    @canonical.from_json(Json::array(preimage), 100000, 100, 1000000),
    1000000,
    100000,
    100,
  )
  let compiled = parse_plan_identity_value(
    @publication.publication_contract_json(compilation.compiled.compiled_plan),
    1000000,
    100000,
    100,
  ).unwrap()
  assert_true(
    @canonical.object_field(compiled, "aoa_logical_cid")
    is Some(@canonical.String(cid)) &&
    cid == expected_cid,
  )
  let expected_profiles = "[{\"contract_cid\":\"" +
    @environment.compiler_inference_barrier_contract_cid() +
    "\",\"profile_id\":\"actql-infer/0.1\"},{\"contract_cid\":\"" +
    @environment.compiler_content_barrier_contract_cid() +
    "\",\"profile_id\":\"actql-content/0.1\"}]"
  assert_eq(
    @canonical.stringify_value(
      @canonical.object_field(plan, "required_profiles").unwrap(),
      10000,
      1000,
      20,
    ),
    expected_profiles,
  )
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let model_run = client_effect_allowed_infer_run(allowed).unwrap()
  let content_run = client_effect_allowed_serialization_run(allowed).unwrap()
  assert_true(physical_equal(model_run.admission, content_run.admission))
  assert_true(physical_equal(model_run.owner, content_run.owner))
  assert_true(
    physical_equal(
      client_compiled_run_serialization(content_run).unwrap(),
      content,
    ),
  )
}

///|
test "mixed Effect components reject equal Programs with foreign checked owners" {
  let owner = client_effect_serialized_infer_fixture()
  let foreign = client_effect_serialized_infer_fixture()
  let occurrence = prepared_client_effect_infer_occurrence(owner).unwrap()
  let component = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(
      occurrence.owner,
      occurrence=Some(occurrence),
    ),
    run_materials_limits().sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_true(
    issue_prepared_client_effect_compilation(
      foreign,
      run_materials_manifests(),
      run_materials_limits().sequence,
      1000,
      10000,
      1000000,
      100000,
      100,
      infer=Some(component),
      source_free_policy=None,
    )
    is Err(ForeignInferOwner),
  )
  let content = issue_client_serialization_effect_plan(
      client_effect_program_view(foreign),
      run_materials_limits().sequence,
      1000000,
      100000,
      100,
      source_free_policy=None,
    )
    .unwrap()
    .unwrap()
  assert_true(
    issue_prepared_client_serialized_infer_plan_graph(
      occurrence,
      content,
      component.execution,
      run_materials_limits().sequence,
      1000000,
      100000,
      100,
      include_results=false,
    )
    is Err(UnsupportedProgram),
  )
}

///|
fn model_to_content_effect_fixture(
  plural : Bool,
) -> PreparedClientEffectComputation raise {
  let (_, _, limits) = client_composed_effect_base_fixture()
  let base = admit_client_check_environment(
    local_normalization_environment_wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"original-model-content-effect","stages":[{"id":"capture","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"classify","inputs":{"rows":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"classified"},{"select":["id","outcome"]},{"serialize":{"format":"jsonl","fields":["id","outcome"],"order_by":[{"id":"asc"}],"name":"out.jsonl","bounds":{"max_rows":2,"max_bytes":128}},"as":"attachment"},{"select":["name"],"as":"named"}],"results":{"rows":{"from":"named","fields":["name"]}}},{"id":"apply","inputs":{"classified":{"result":{"stage":"classify","result":"rows"}}},"steps":[{"select":["name"]},{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"apply","result":"out"}}}}
  let document = if plural {
    let earlier =
      #|{"id":"earlier","inputs":{"rows":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"earlier"}}},"as":"observed"}],"results":{"rows":{"from":"observed","fields":["id","outcome"]}}},
    let next =
      #|{"id":"classify"
    let published =
      #|"published":{"from":{"stage":"apply","result":"out"}}
    let earlier_publication =
      #|"earlier":{"from":{"stage":"earlier","result":"rows"}},
    document
    .replace(old=next, new=earlier + next)
    .replace(old=published, new=earlier_publication + published)
  } else {
    document
  }
  prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    client_composed_effect_test_environment(base),
    None,
    [],
    { ..limits, program: client_standard_program_preparation_limits(), },
  ).unwrap()
}

///|
test "Effect compilation and restoration keep the checked Model output leading to Content" {
  let owner = model_to_content_effect_fixture(false)
  let occurrence = prepared_client_effect_infer_occurrence(owner).unwrap()
  let (model_task, stage, infer_step) = client_infer_occurrence_coordinates(
    occurrence,
  )
  let (content_task, content_step) = client_terminal_model_content_coordinates(
    occurrence,
  ).unwrap()
  let graph = @strategy.checked_effect_computation_graph(owner.graph)
  let row_step = content_step - 1
  let row_task = @strategy.graph_stage_operation_task(graph, stage, row_step).unwrap()
  let model_output = client_infer_occurrence_output_step(occurrence).unwrap()
  assert_true(model_task < row_task && row_task < content_task)
  assert_eq(model_output, infer_step)
  assert_eq(
    @strategy.graph_stage_operation_task(graph, stage, infer_step),
    Some(model_task),
  )
  assert_eq(
    @strategy.graph_stage_operation_task(graph, stage, content_step),
    Some(content_task),
  )
  let mut model_to_row = false
  let mut row_to_content = false
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    let producer = @strategy.data_edge_producer(edge)
    let consumer = @strategy.data_edge_consumer(edge)
    if producer == model_task && consumer == row_task {
      assert_eq(@strategy.data_edge_target(edge), @pipeline.Step(model_output))
      model_to_row = true
    }
    if producer == row_task && consumer == content_task {
      assert_eq(@strategy.data_edge_target(edge), @pipeline.Step(row_step))
      row_to_content = true
    }
  }
  assert_true(model_to_row && row_to_content)
  assert_eq(prepared_client_effect_serialization_occurrences(owner), [
    (content_task, content_step),
  ])
  let execution = client_infer_graph_test_execution(
    occurrence.owner,
    occurrence=Some(occurrence),
  )
  let sequence = run_materials_limits().sequence
  let measured = measure_installed_client_composed_infer_graph_construction(
    occurrence, execution, sequence, 1000000, 100000, 100,
  ).unwrap()
  let initial = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    sequence,
    1000000,
    100000,
    100,
    construction=Some(measured),
  ).unwrap()
  let restored = issue_installed_client_composed_infer_plan_graph(
    occurrence, execution, sequence, 1000000, 100000, 100,
  ).unwrap()
  assert_eq(initial.graph.wire, restored.graph.wire)
  assert_true(initial.serialization is None)
  let compilation = issue_prepared_client_effect_compilation(
    owner,
    run_materials_manifests(),
    sequence,
    1000000,
    1000000,
    1000000,
    100000,
    100,
    infer=Some(initial),
    source_free_policy=None,
  ).unwrap()
  let content = client_task_compilation_terminal_model_content(
    compilation.compiled,
  ).unwrap()
  assert_eq(
    client_serialization_plan_graph_coordinates(content),
    (content_task, content_step),
  )
  assert_true(physical_equal(compilation.compiled.infers[0], initial))
  let original = match
    capture_client_static_effect_explanation_original(
      owner, compilation, 65536, 8192, 64,
    ) {
    Ok((original, _)) => original
    Err(issue) => fail(@debug.to_string(issue))
  }
  let facts = seal_client_static_effect_explanation_facts(
    original, owner, compilation, 65536, 8192, 64,
  ).unwrap()
  let map = @publication.interactive_logical_map_original(original.map).unwrap()
  let facts = parse_plan_identity_value(
    @publication.run_evidence_value_json(facts),
    65536,
    8192,
    64,
  ).unwrap()
  assert_eq(
    explanation_original_text(facts, "logical_map_cid"),
    explanation_original_text(map, "self_cid"),
  )
  let serialization_steps = value => {
    guard @canonical.object_field(value, "steps")
      is Some(@canonical.Array(steps)) else {
      fail("Missing checked steps")
    }
    @canonical.array_values(steps).filter(entry => {
      @canonical.object_field(entry, "operator")
      is Some(@canonical.String("serialize"))
    })
  }
  let map_steps = serialization_steps(map)
  let facts_steps = serialization_steps(facts)
  assert_eq(map_steps.length(), 1)
  assert_eq(facts_steps.length(), 1)
  assert_eq(
    explanation_original_text(map_steps[0], "step_id"),
    explanation_original_text(facts_steps[0], "step_id"),
  )
  let original_key = explanation_original_field(map_steps[0], "key")
  let position = explanation_original_field(original_key, "occurrence")
  assert_eq(
    explanation_original_ordinal(position, "operation_ordinal"),
    content_step,
  )
  let context = @encode.writer(65536, 8192, 64)
  write_client_static_effect_explanation_context(
    original,
    owner,
    compilation,
    ProjectCheckedAcquisitions(
      @strategy.checked_effect_computation_graph(owner.graph),
    ),
    context,
    10000,
  ).unwrap()
  assert_true(
    @publication.parse_interactive_run_control_shape(
      "explanation_context",
      @encode.finish(context),
      65536,
      8192,
      64,
    )
    is Ok(_),
  )
}

///|
test "one terminal Content producer keeps a plural Model inventory and rejects a replacement" {
  let owner = model_to_content_effect_fixture(true)
  let occurrences = prepared_client_effect_infer_occurrences(owner).unwrap()
  assert_eq(occurrences.length(), 2)
  let limits = client_standard_pure_compilation_limits()
  let sequence = run_materials_limits().sequence
  let issue = (occurrence : ClientInferOccurrence) => {
    let execution = client_infer_graph_test_execution(
      occurrence.owner,
      occurrence=Some(occurrence),
    )
    let construction = measure_installed_client_composed_infer_graph_construction(
      occurrence,
      execution,
      sequence,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      execution,
      sequence,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      construction=Some(construction),
    ).unwrap()
  }
  let components = occurrences.map(issue)
  let selection = select_client_effect_compiler(owner, None, components, None).unwrap()
  guard selection.content is CompilerContent(content) &&
    content.model is Some(model) else {
    fail("The second Model must supply the selected Content output")
  }
  assert_true(physical_equal(model, components[1]))
  assert_false(physical_equal(model, components[0]))
  let compilation = issue_selected_client_effect_compilation(
    selection,
    run_materials_manifests(),
    sequence,
    limits.max_facts,
    limits.max_witnesses,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
    None,
    (limits.max_wire_bytes, limits.max_nodes, limits.max_depth),
  ).unwrap()
  assert_eq(compilation.compiled.infers.length(), 2)
  assert_true(compilation.compiled.serialization is Some(_))
  assert_true(
    issue_prepared_client_multi_infer_task_plan_graph(
      selection.program,
      components,
      sequence,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      source_free_policy=None,
    )
    is Err(UnsupportedGraph),
  )
  let component = issue_client_terminal_model_content_component(
    selection.program,
    content,
    sequence,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let replacement = issue(occurrences[1])
  assert_false(physical_equal(replacement, model))
  let replaced = [components[0], replacement]
  let bindings = prepare_client_task_model_bindings(selection.program, replaced).unwrap()
  assert_true(
    issue_bound_client_task_plan_graph(
      selection.program,
      sequence,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      replaced,
      bindings,
      Some(component),
      EffectTaskPlan(selection.owner.graph),
    )
    is Err(UnsupportedGraph),
  )
}
