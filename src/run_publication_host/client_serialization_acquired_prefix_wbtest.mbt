///|
test "acquired Serialize prefix retains its checked Source port and common internal sort" {
  let document =
    #|{"version":"actql/0.1","id":"acquired-content-prefix","stages":[{"id":"main","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0","as":"filtered"},{"assert_rows":{"unique_by":["id"]},"as":"unique"},{"serialize":{"format":"jsonl","fields":["id","amount"],"order_by":[{"id":"asc"}],"name":"out.jsonl"},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let owner = multi_source_prepared(document)
  assert_eq(prepared_client_captured_prefix_count(owner), 1)
  guard prepared_client_serialization_occurrences(owner) is [(task, step)] else {
    fail("Expected one checked Serialize task")
  }
  assert_eq(step, 2)
  let predecessor = @strategy_view.checked_operand_provenance(
    owner.graph,
    task,
    step,
    0,
  ).unwrap()
  let edge = @strategy.graph_data_at(
    owner.graph,
    predecessor.operand_edge(owner.graph, task).unwrap(),
  ).unwrap()
  assert_eq(@strategy.data_edge_target(edge), @pipeline.Step(1))
  let producer = @strategy.data_edge_producer(edge)
  assert_eq(
    @strategy.graph_stage_operation_task(owner.graph, 0, 0),
    Some(producer),
  )
  let sequence = client_standard_values_sequence_limits()
  let input = issue_prepared_client_task_fragment(
    owner, producer, sequence, 1000000, 100000, 100,
  ).unwrap()
  let prefix = issue_prepared_client_serialization_prefix_fragment(
    owner, task, step, 10000, sequence, 1000000, 100000, 100,
  ).unwrap()
  let body = parse_plan_identity_value(input.wire, 1000000, 100000, 100).unwrap()
  let pipeline = @canonical.object_field(body, "pipeline").unwrap()
  let producer_owner = @strategy.graph_task_owner(owner.graph, producer).unwrap()
  let ordered = @lower.bound_preparation(producer_owner)
  let filter = @lower.node_at(ordered, 0).unwrap()
  guard @lower.node_input_target(filter, 0)
    is Some(@pipeline.Input(input_index)) else {
    fail("Expected checked Source operand of Filter")
  }
  let slot = @strategy_view.graph_task_operation_receiving_slot(
    owner.graph,
    producer,
    producer_owner,
    0,
    0,
  ).unwrap()
  let origin = @strategy.graph_task_input_origin_at(owner.graph, producer, slot).unwrap()
  assert_eq(origin, @execution.OperationOperand(0, 0))
  let program = @strategy.graph_program(owner.graph)
  let authored = @syntax.stages(@checked.checked_source_program(program))[0]
  assert_eq(
    @syntax.stage_input_declaration_name_at(authored, input_index),
    Some("remote"),
  )
  let (port, _) = client_task_fragment_input(ordered, slot, origin).unwrap()
  let sources = @canonical.object_field(pipeline, "sources").unwrap()
  assert_eq(@canonical.object_fields(sources).unwrap().length(), 1)
  let relation = @canonical.object_field(sources, port).unwrap()
  assert_eq(
    @canonical.stringify_value(relation, 10000, 1000, 20),
    "{\"sort\":\"relation\"}",
  )
  let contracts = @canonical.object_field(body, "input_contracts").unwrap()
  assert_eq(@canonical.object_fields(contracts).unwrap().length(), 1)
  // Independently hashed bare Carrier schema for the original remote input.
  assert_true(
    @canonical.object_field(contracts, port)
    is Some(
      @canonical.String(
        "sha256:9acb07a25a365ae4cc47286f663bea8727eea912cdc188cddb55ca136c38c163",
      ),
    ),
  )
  assert_true(input.wire.contains("REL.where"))
  assert_true(prefix.wire.contains("REL.orderByStable"))
  assert_false(input.wire.contains("REL.values"))
  assert_false(prefix.wire.contains("REL.values"))
  assert_false(prefix.wire.contains("Content.serialize"))
  assert_eq(prefix.output_carrier, "relation")
  // A pure prefix is not acquisition evidence or a completed Content Run.
  // Until the capture inventory is connected, the old source-free issuer must
  // still refuse this Program rather than issue a fabricated empty inventory.
  assert_true(
    issue_prepared_client_serialization_plan_graph(
      owner,
      task,
      step,
      serialization_plan_test_policy(),
      10,
      1000,
      10000,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Err(UnsupportedGraph),
  )
}

///|
test "acquired Serialize Plan retains its complete checked policy without source-free evidence" {
  let document =
    #|{"version":"actql/0.1","id":"acquired-content-plan","stages":[{"id":"main","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0","as":"filtered"},{"select":["id","amount"],"as":"captured"},{"assert_rows":{"unique_by":["id"]},"as":"unique"},{"serialize":{"format":"jsonl","fields":["id","amount"],"order_by":[{"id":"asc"}],"name":"out.jsonl"},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let owner = multi_source_prepared(document)
  let bodies = match
    prepared_client_publication_policy_bodies(owner, 1000000, 100000, 100) {
    Ok(bodies) => bodies
    Err(@checked.MissingUnit) =>
      fail("original publication policy bodies: MissingUnit")
    Err(@checked.MissingDependency) =>
      fail("original publication policy bodies: MissingDependency")
    Err(@checked.Encoding(_)) =>
      fail("original publication policy bodies: Encoding")
    Err(@checked.ForeignBody) =>
      fail("original publication policy bodies: ForeignBody")
    Err(@checked.BudgetExceeded) =>
      fail("original publication policy bodies: BudgetExceeded")
  }
  assert_eq(
    bodies[0].1,
    prepared_client_publication_data_policy_cid(owner).unwrap(),
  )
  // Independent Catalog pin for the input Source policy, not the Result's
  // effective policy or the Host's empty unknown-provenance policy.
  assert_true(
    bodies[0].2.contains(
      "sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf",
    ),
  )
  assert_false(bodies[0].2.contains("\"source_data_policy_cids\":[]"))
  guard prepared_client_serialization_occurrences(owner) is [(task, step)] else {
    fail("Expected one checked Serialize task")
  }
  assert_eq(step, 3)
  assert_eq(prepared_client_captured_prefix_count(owner), 1)
  assert_true(client_single_direct_observation_covers_sources(owner))
  let component = match
    issue_prepared_client_acquired_serialization_plan_graph(
      owner,
      task,
      step,
      10,
      1000,
      10000,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    ) {
    Ok(value) => value
    Err(Policy(_)) => fail("checked policy rejected: " + bodies[0].2)
    Err(UnsupportedGraph) => fail("acquired graph shape rejected")
    Err(Preparation(_)) => fail("Serialize preparation rejected")
    Err(Input(_)) => fail("Serialize input fragment rejected")
    Err(Root(_)) => fail("Serialize Result root rejected")
    Err(Encoding) => fail("Serialize graph encoding rejected")
    Err(PolicyClosure(_)) => fail("Serialize policy closure rejected")
    Err(_) => fail("another acquired graph issue")
  }
  assert_eq(
    @publication.captured_effect_dependency_body_cid(component.policy),
    bodies[0].1,
  )
  assert_eq(
    @publication.captured_effect_dependency_body_json(component.policy),
    bodies[0].2,
  )
  let (target, producer) = client_serialization_original_input(
    owner.graph,
    task,
    component.barrier,
  ).unwrap()
  let (producer_task, producer_step) = producer.unwrap()
  assert_eq(target, @pipeline.Step(2))
  assert_eq(producer_step, 2)
  assert_eq(
    @strategy.graph_stage_operation_task(owner.graph, 0, producer_step),
    Some(producer_task),
  )
  let source = client_serialization_plan_direct_occurrences(component, owner).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(source), 1)
  let source_task = @strategy.graph_stage_operation_task(owner.graph, 0, 1).unwrap()
  assert_eq(
    client_direct_acquisition_occurrence_at(source, 0),
    Some((0, 0, source_task)),
  )
  assert_eq(
    client_direct_acquisition_binding_at(source, 0),
    Some(CaptureTask(source_task)),
  )
  let source_owner = @strategy.graph_task_owner(owner.graph, source_task).unwrap()
  let source_preparation = @lower.bound_preparation(source_owner)
  assert_eq(
    @pipeline.input_at(@lower.pipeline(source_preparation), 0).map(input => {
      input.0
    }),
    Some("remote"),
  )
  assert_eq(@lower.input_id(source_preparation, 0), Some("input_0"))
  assert_true(component.input.wire.contains("REL.orderByStable"))
  assert_false(component.input.wire.contains("REL.values"))
  let intermediate = issue_prepared_client_acquired_serialization_plan_component(
    owner,
    task,
    step,
    10,
    1000,
    10000,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(intermediate.input.wire, component.input.wire)
  assert_eq(intermediate.output.wire, component.output.wire)
  assert_eq(
    @publication.captured_effect_dependency_body_cid(intermediate.policy),
    bodies[0].1,
  )
  let body = parse_plan_identity_value(
    intermediate.graph.wire,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(
    @canonical.stringify_value(
      @canonical.object_field(body, "root_refs").unwrap(),
      10000,
      1000,
      20,
    ),
    "[]",
  )
  let manifests = run_materials_manifests()
  let limits : ClientPureCompilationLimits = {
    max_facts: 1000,
    max_witnesses: 1000,
    max_wire_bytes: 1000000,
    max_executable_plan_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 100,
  }
  let construction = measure_prepared_client_serialization_compilation_construction(
    owner, component, manifests, limits,
  ).unwrap()
  let compilation = issue_measured_client_serialization_compilation(
    owner,
    component,
    manifests,
    construction,
    nodes_out=Ref(0L),
  ).unwrap()
  let run = issue_client_task_compiled_run(
    owner,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(client_compiled_run_source_free_result_policy_body(run) is None)
  assert_true(
    client_compiled_run_serialization_policy_body(run) is Some(original) &&
    physical_equal(original, component.policy),
  )
  assert_true(
    issue_client_task_source_free_invocation(
      compilation,
      bodies[0].1,
      1000000,
      100000,
      100,
    )
    is Err(@publication.RunEvidenceReferenceMismatch("content_generation")),
  )
  let source_free = serialization_preparation_test_program()
  guard prepared_client_serialization_occurrences(source_free)
    is [(source_free_task, source_free_step)] else {
    fail("Expected one checked source-free Serialize task")
  }
  assert_true(
    issue_prepared_client_acquired_serialization_plan_graph(
      source_free,
      source_free_task,
      source_free_step,
      10,
      1000,
      10000,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Err(UnsupportedGraph),
  )
  assert_true(
    issue_prepared_client_acquired_serialization_plan_component(
      source_free,
      source_free_task,
      source_free_step,
      10,
      1000,
      10000,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Err(UnsupportedGraph),
  )
  assert_true(
    issue_prepared_client_acquired_serialization_plan_graph(
      owner,
      task,
      step,
      10,
      1000,
      10000,
      client_standard_values_sequence_limits(),
      1,
      100000,
      100,
    )
    is Err(PolicyClosure(_)),
  )
  assert_true(
    issue_prepared_client_acquired_serialization_plan_component(
      owner,
      producer_task,
      producer_step,
      10,
      1000,
      10000,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Err(SourcePolicy(@checked.ForeignOwner)),
  )
  assert_true(
    issue_prepared_client_acquired_serialization_plan_component(
      owner,
      task,
      step,
      10,
      1000,
      0,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Err(PolicyClosure(@checked.BudgetExceeded)),
  )
}
