///|
fn client_infer_graph_test_execution(
  prepared : PreparedClientProgram,
  occurrence~ : ClientInferOccurrence? = None,
) -> @environment.ModelExecutionContract {
  let checked = match occurrence {
    Some(checked) => checked
    None => prepared_client_composed_infer_occurrence(prepared).unwrap()
  }
  let step = checked.step
  let owner = checked.preparation
  guard @lower.payload(
      @lower.node_at(@lower.bound_preparation(owner), step).unwrap(),
    )
    is @lower.Infer(infer) else {
    abort("checked Infer fixture")
  }
  // Independent execution-contract vector from the contract reader tests.
  // Retry/backoff references here prove identity only, not executable policy.
  let wire =
    #|{"backoff_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","default_publication":"outcomes","max_attempts_per_slot":2,"max_total_attempts":4,"max_total_cost_units":0,"max_total_duration_ms":1000,"max_total_token_reservation":128,"max_total_wire_bytes":2048,"media_input_contracts":{},"model_task_contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","retry_classification_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","self_cid":"sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da","version":"actql-model-execution-contract/0.1"}
  @environment.read_model_execution_contract(
    @infer.model_task(infer),
    @utf8.encode(wire),
    "sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da",
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
    100000,
  ).unwrap()
}

///|
test "Infer graph binds the exact prefix model contract and Result port" {
  let prepared = client_infer_prefix_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let (task, stage, step) = client_infer_occurrence_coordinates(occurrence)
  assert_eq(
    @strategy.graph_stage_operation_task(prepared.graph, stage, step),
    Some(task),
  )
  assert_eq(
    client_infer_occurrence_model_task_cid(occurrence),
    Some(
      "sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560",
    ),
  )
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
  assert_true(client_infer_plan_graph_matches(issued, prepared, execution))
  let item_limit = client_infer_plan_graph_item_limit(issued)
  assert_eq(@checked.infer_item_limit_maximum(item_limit), 1L)
  assert_true(
    @checked.infer_item_limit_matches(
      item_limit,
      @strategy.graph_program(prepared.graph),
      stage,
      step,
    ),
  )
  assert_true(
    !client_infer_plan_graph_matches(
      issued,
      client_infer_prefix_test_program(),
      execution,
    ),
  )
  assert_eq(
    issued.request_wire,
    "{\"text\":{\"body\":\"text\",\"op\":\"field\"}}",
  )
  let graph = parse_plan_identity_value(issued.graph.wire, 100000, 10000, 100).unwrap()
  guard @canonical.object_field(graph, "nodes") is Some(@canonical.Array(nodes)) &&
    @canonical.object_field(graph, "data_edges")
    is Some(@canonical.Array(edges)) &&
    @canonical.object_field(graph, "root_refs") is Some(@canonical.Array(roots)) else {
    abort("complete graph fixture")
  }
  let nodes = @canonical.array_values(nodes)
  let edges = @canonical.array_values(edges)
  let roots = @canonical.array_values(roots)
  assert_eq(nodes.length(), 2)
  assert_eq(edges.length(), 1)
  assert_eq(roots.length(), 1)
  assert_true(
    @canonical.object_field(nodes[0], "kind")
    is Some(@canonical.String("aoa_fragment")),
  )
  assert_true(
    @canonical.object_field(nodes[1], "kind")
    is Some(@canonical.String("acquisition_barrier")),
  )
  assert_true(
    @canonical.object_field(nodes[1], "node_id") is Some(@canonical.String(id)) &&
    id == issued.output.node_id,
  )
  assert_true(
    @canonical.object_field(nodes[1], "profile_id")
    is Some(@canonical.String("actql-infer/0.1")),
  )
  let barrier = @canonical.object_field(nodes[1], "barrier").unwrap()
  for
    (field, expected) in [
      ("input_fragment_cid", issued.input_fragment_cid),
      ("request_fragment_cid", issued.request_cid),
      ("barrier_cid", issued.barrier_cid),
      (
        "model_execution_contract_cid",
        @environment.model_execution_cid(execution),
      ),
      ("limits_cid", "sha256:" + "b".repeat(64)),
      ("egress_requirements_cid", "sha256:" + "c".repeat(64)),
      ("on_non_success", "outcomes"),
    ] {
    assert_true(
      @canonical.object_field(barrier, field) is Some(@canonical.String(actual)) &&
      actual == expected,
    )
  }
  assert_true(@canonical.object_field(barrier, "value") is None)
  let from = @canonical.object_field(edges[0], "from").unwrap()
  assert_true(
    @canonical.object_field(from, "node_id") is Some(@canonical.String(id)) &&
    id == issued.input.node_id,
  )
  assert_true(
    @canonical.object_field(from, "port") is Some(@canonical.String(port)) &&
    port == issued.input.output_port,
  )
  let to = @canonical.object_field(edges[0], "to").unwrap()
  assert_true(
    @canonical.object_field(to, "node_id") is Some(@canonical.String(id)) &&
    id == issued.output.node_id,
  )
  let root_ref = @canonical.object_field(roots[0], "ref").unwrap()
  assert_true(
    @canonical.object_field(root_ref, "node_id") is Some(@canonical.String(id)) &&
    id == issued.output.node_id,
  )
  assert_eq(issued.graph.transformations.length(), 0)
}

///|
test "Infer projected Result and strict mode retain separate compilation identities" {
  let prepared = client_infer_prefix_test_program(
    result_fields="[\"id\",\"value\"]",
  )
  let strict = client_infer_prefix_test_program(
    result_fields="[\"id\",\"value\"]",
    strict=true,
  )
  let graph = prepared => {
    let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
    issue_prepared_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
      "sha256:" + "b".repeat(64),
      "sha256:" + "c".repeat(64),
      run_materials_limits().sequence,
      100000,
      10000,
      100,
    ).unwrap()
  }
  let projected = graph(prepared)
  let strict = graph(strict)
  assert_eq(projected.input_fragment_cid, strict.input_fragment_cid)
  assert_eq(projected.request_wire, strict.request_wire)
  assert_eq(projected.request_cid, strict.request_cid)
  assert_true(projected.barrier_cid != strict.barrier_cid)
  assert_eq(projected.graph.transformations.length(), 1)
  let value = parse_plan_identity_value(
    projected.graph.wire,
    100000,
    10000,
    100,
  ).unwrap()
  guard @canonical.object_field(value, "nodes") is Some(@canonical.Array(nodes)) &&
    @canonical.object_field(value, "data_edges")
    is Some(@canonical.Array(edges)) &&
    @canonical.object_field(value, "root_refs") is Some(@canonical.Array(roots)) else {
    abort("projected graph fixture")
  }
  let nodes = @canonical.array_values(nodes)
  let edges = @canonical.array_values(edges)
  let roots = @canonical.array_values(roots)
  assert_eq(nodes.length(), 3)
  assert_eq(edges.length(), 2)
  let from = @canonical.object_field(edges[1], "from").unwrap()
  assert_true(
    @canonical.object_field(from, "node_id") is Some(@canonical.String(id)) &&
    id == projected.output.node_id,
  )
  assert_true(
    @canonical.object_field(from, "port") is Some(@canonical.String(port)) &&
    port == projected.output.output_port,
  )
  let transform = @canonical.object_field(edges[1], "to").unwrap()
  let root_ref = @canonical.object_field(roots[0], "ref").unwrap()
  guard @canonical.object_field(root_ref, "node_id")
    is Some(@canonical.String(root_node)) &&
    @canonical.object_field(transform, "node_id")
    is Some(@canonical.String(transform_node)) else {
    fail("Missing projected Result root or producer")
  }
  assert_eq(root_node, transform_node)
  assert_eq(projected.graph.transformations[0].result, 0)
}

///|
test "Infer graph rejects foreign contract owners invalid dependencies and short budgets" {
  let prepared = client_infer_prefix_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let limits = run_materials_limits().sequence
  let dependency = "sha256:" + "b".repeat(64)
  let egress = "sha256:" + "c".repeat(64)
  assert_true(
    issue_prepared_client_composed_infer_plan_graph(
      occurrence,
      execution,
      dependency,
      egress,
      limits,
      100000,
      10000,
      100,
      capacity_work=0,
    )
    is Err(ItemLimit(Preparation(@checked.UnitBuildFailure::BudgetExceeded))),
  )
  let issue = (contract, dependency, sequence) => {
    issue_prepared_client_composed_infer_plan_graph(
      occurrence, contract, dependency, egress, sequence, 100000, 10000, 100,
    )
  }
  let foreign = client_infer_graph_test_execution(
    client_infer_prefix_test_program(),
  )
  assert_true(issue(foreign, dependency, limits) is Err(ForeignExecution))
  for bad in ["", "sha256:" + "G".repeat(64), "sha256:" + "b".repeat(63)] {
    assert_true(issue(execution, bad, limits) is Err(InvalidDependency))
  }
  let (_, stage, step) = client_infer_occurrence_coordinates(occurrence)
  for wrong in [0, 1, step + 1] {
    assert_false(
      client_infer_occurrence_matches(
        { ..occurrence, stage, step: wrong, },
        prepared,
      ),
    )
  }
  let model = @strategy.graph_task_interval(prepared.graph, occurrence.task).unwrap()
  assert_eq((model.first, model.end), (step, step + 1))
  // The selected input fragment forwards its checked slot using a sequence
  // indexed through the end of this Model interval in the original owner.
  let steps = model.end
  let issued = issue(execution, dependency, limits).unwrap()
  let exact = issue(execution, dependency, { ..limits, max_steps: steps, }).unwrap()
  assert_eq(exact.graph.wire, issued.graph.wire)
  assert_true(
    issue(execution, dependency, { ..limits, max_steps: steps - 1, })
    is Err(Input(Pipeline(Sequence(@lower.SequenceLimit)))),
  )
}
