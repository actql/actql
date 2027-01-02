///|
fn analytic_shared_seed_document(join : Bool) -> String {
  // Independent machine Program. Both branches consume the same Values operation;
  // the binary operation receives two distinct operands before the analytic.
  let binary = if join {
    (
      #|{"from":"left","join":{"kind":"inner","with":"right","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","amount":"left.amount","branch":"right.branch"},"max_output_rows":2},"as":"combined"}
    )
  } else {
    (
      #|{"from":"left","append":{"with":"right"},"as":"combined"}
    )
  }
  let before =
    #|{"version":"actql/0.1","id":"analytic-shared-seed","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"amount":{"type":"number","nullable":false}},"rows":[{"id":3,"amount":30},{"id":1,"amount":10}]},"as":"seed"},{"from":"seed","derive":{"branch":{"literal":1}},"as":"left_derived"},{"from":"left_derived","select":["id","amount","branch"],"as":"left"},{"from":"seed","derive":{"branch":{"literal":2}},"as":"right_derived"},{"from":"right_derived","select":["id","amount","branch"],"as":"right"},
  let after =
    #|,{"from":"combined","analytic":{"partition_by":[],"order_by":[{"id":"asc"},{"branch":"asc"}],"frame":{"start":"unbounded_preceding","end":"current_row"},"functions":{"first":{"fn":"first_value","expr":"amount"},"n":{"fn":"count","field":"amount"},"previous":{"fn":"lag","expr":"amount"}}},"as":"windowed"},{"from":"windowed","select":["id","amount","branch","previous","first","n"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id","amount","branch","previous","first","n"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  before + binary + after
}

///|
fn analytic_shared_seed_environment(
  numeric~ : Bool = false,
) -> @program_check.CheckEnvironment {
  @program_check.checking_environment(
    @environment.member_environment(
      @environment.source_request_member(
        @environment.source_request_at(
          query_program_catalog_fixture(analytic=true),
          0,
        ).unwrap(),
      ),
    ),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    numeric_profile=if numeric {
      Some(@numeric.builtin_profile())
    } else {
      None
    },
  )
}

///|
fn analytic_shared_seed_limits() -> @publication_host.ClientProgramPreparationLimits {
  let (_, _, limits) = local_effect_export_fixture()
  { ..limits.program, max_tasks: 8, }
}

///|
fn analytic_shared_seed_prepared(
  join : Bool,
) -> @publication_host.PreparedClientProgram {
  @publication_host.prepare_effect_free_client_program(
    analytic_shared_seed_document(join),
    Json,
    analytic_shared_seed_environment(),
    None,
    analytic_shared_seed_limits(),
  ).unwrap()
}

///|
fn check_analytic_shared_seed_graph(join : Bool) -> Unit raise {
  let prepared = analytic_shared_seed_prepared(join)
  let graph = @publication_host.prepared_client_graph(prepared)
  let task_count = @strategy.graph_task_count(graph)
  assert_eq(@strategy.graph_captured_prefix(graph), 0)
  assert_true(@strategy.graph_ordered_inputs_complete(graph))
  let seed_task = @strategy.graph_stage_operation_task(graph, 0, 0).unwrap()
  let owner = @strategy.graph_task_owner(graph, seed_task).unwrap()
  let bound = @lower.bound_preparation(owner)
  let expected_operands = [[], [0], [1], [0], [3], [2, 4], [5], [6]]
  assert_eq(@lower.node_count(bound), expected_operands.length())
  let mut inter_task_edges = 0
  for step, inputs in expected_operands {
    let task = @strategy.graph_stage_operation_task(graph, 0, step).unwrap()
    assert_true(
      physical_equal(owner, @strategy.graph_task_owner(graph, task).unwrap()),
    )
    let node = @lower.node_at(bound, step).unwrap()
    assert_eq(@lower.node_input_count(node), inputs.length())
    for operand, input in inputs {
      assert_eq(
        @lower.node_input_target(node, operand),
        Some(@pipeline.Step(input)),
      )
      let producer = @strategy.graph_stage_operation_task(graph, 0, input).unwrap()
      if producer == task {
        continue
      }
      let mut matches = 0
      for index in 0..<@strategy.graph_data_count(graph) {
        let edge = @strategy.graph_data_at(graph, index).unwrap()
        if edge.producer == producer &&
          edge.consumer == task &&
          edge.target == @pipeline.Step(input) &&
          @strategy.data_edge_operation_input(edge) == Some((step, operand)) {
          matches += 1
        }
      }
      assert_eq(matches, 1)
      inter_task_edges += 1
    }
  }
  assert_eq(@strategy.graph_data_count(graph), inter_task_edges)
  let _ = analytic_shared_seed_owner(graph)
  assert_eq(@strategy.graph_result_count(graph), 1)
  assert_eq(@strategy.graph_result_name(graph, 0), Some("answer"))
  let (result_task, target) = local_managed_graph_test_result(
    graph, "main", "rows",
  )
  assert_eq(@strategy.graph_result_task(graph, 0), Some(result_task))
  let occurrence = @strategy.graph_result_occurrence(graph, 0).unwrap()
  assert_true(
    physical_equal(
      owner,
      @execution.managed_result_occurrence_owner(occurrence),
    ),
  )
  assert_eq(
    @relation_results.port_target(
      @execution.managed_result_occurrence_port(occurrence),
    ),
    target,
  )
  assert_eq(
    @strategy.graph_program_definition_cid(graph),
    @publication_host.prepared_client_identity(prepared).program_definition_cid,
  )
  assert_true(
    @publication_host.prepare_effect_free_client_program(
      analytic_shared_seed_document(join),
      Json,
      analytic_shared_seed_environment(),
      None,
      { ..analytic_shared_seed_limits(), max_tasks: task_count - 1, },
    )
    is Err(Graph(TaskLimit)),
  )
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let compilation = @publication_host.issue_prepared_client_task_compilation(
    prepared,
    manifests,
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(
    @publication_host.client_task_compilation_result_names(compilation),
    ["answer"],
  )
  let policy = "sha256:" + "1".repeat(64)
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared, compilation, policy, policy, "2027-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(@publication_host.client_compiled_run_matches(compiled, prepared))
}

///|
test "analytic shared Values append owns exact selected tasks and publication" {
  check_analytic_shared_seed_graph(false)
}

///|
test "analytic shared Values JOIN owns exact selected tasks and publication" {
  check_analytic_shared_seed_graph(true)
}

///|
// The ordinary graph may fuse the checked analytic with its predecessors.
fn analytic_shared_seed_owner(
  graph : @strategy.CheckedDAG,
) -> (Int32, Int32, @lower.PreparedNode) raise {
  let seed = @strategy.graph_stage_operation_task(graph, 0, 0).unwrap()
  let bound = @lower.bound_preparation(
    @strategy.graph_task_owner(graph, seed).unwrap(),
  )
  let steps = []
  for step in 0..<@lower.node_count(bound) {
    if @lower.payload(@lower.node_at(bound, step).unwrap())
      is @lower.Analytic(_) {
      steps.push(step)
    }
  }
  assert_eq(steps.length(), 1)
  let step = steps[0]
  let task = @strategy.graph_stage_operation_task(graph, 0, step).unwrap()
  (task, step, @lower.node_at(bound, step).unwrap())
}

///|
fn run_analytic_shared_seed(
  join : Bool,
  expected : Array[String],
  cancel~ : Bool = false,
) -> Unit raise {
  let prepared = analytic_shared_seed_prepared(join)
  let setup = @client_local_host.open_source_free_local_retained_host(
    prepared,
    registered_installed_sequence_contracts(),
    @identity.stringify_value(registered_values(), 100000, 10000, 100),
    1L,
    0L,
    0L,
    0L,
    fragment_body=Some(
      @identity.stringify_value(registered_fragment(), 100000, 10000, 100),
    ),
  ).unwrap()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(setup),
  ).unwrap()
  let ledger = @strategy.captured_dag_ledger(run)
  let graph = @strategy.captured_dag_graph(run)
  let task_count = @strategy.graph_task_count(graph)
  let (analytic_task, analytic_step, _) = analytic_shared_seed_owner(graph)
  let (result_task, result_target) = local_managed_graph_test_result(
    graph, "main", "rows",
  )
  assert_eq(@resources.ledger_limits(ledger).execution_bytes, 536870912L)
  assert_true(@strategy.captured_dag_strategy(run) is None)
  for task in 0..<task_count {
    assert_eq(
      @strategy.captured_task_analytic_envelope_count(run, task),
      Some(if task == analytic_task { 1 } else { 0 }),
    )
  }
  let envelope = @strategy.captured_task_analytic_envelope_at(
    run, analytic_task, 0,
  ).unwrap()
  assert_eq(@connector.analytic_envelope_step(envelope), analytic_step)
  assert_eq(@connector.analytic_envelope_input_wire_bytes(envelope), 10000L)
  assert_eq(@connector.analytic_envelope_output_wire_bytes(envelope), 10000L)
  assert_eq(@connector.analytic_envelope_partition_wire_bytes(envelope), 10000L)
  assert_eq(@connector.analytic_envelope_frame_memberships(envelope), 10000L)
  let before = @resources.ledger_usage(ledger).attempts
  let entered = Ref(0)
  let checked_result = Ref(false)
  walk_local_managed_test_graph(run, (task, inputs) => {
    assert_eq(@local_driver.local_dispatch_rejection(installed, task), None)
    let available = inputs.map(input => input.output)
    let original_rows = inputs.map(input => input.rows)
    let independent = @strategy.checked_task_independent_operation(graph, task)
      is Some(_)
    entered.val += 1
    if cancel && task == analytic_task {
      let operation = start_local_managed_test_task_operations(
        installed,
        run,
        task,
        available,
        original_rows,
        require_provider=independent,
      )
      for _ in 0..<3 {
        let next = (operation.advance)(1).unwrap()
        assert_false(next.complete)
        assert_eq(next.work, 1L)
      }
      assert_true((operation.request_cancel)())
      assert_true((operation.advance)(1) is Err(Execution(Stopped)))
      assert_true((operation.execution_stopped)())
      assert_true((operation.output_row)(0) is Err(_))
      assert_true(
        (operation.complete)(task, operation.storage_bytes, fn() { true })
        is Err(_),
      )
      assert_true((operation.settle)().unwrap() is InputsRetained)
      assert_true((operation.cleanup_refresh)())
      assert_false(@strategy.captured_task_completed(run, analytic_task))
      assert_false(@strategy.captured_task_completed(run, result_task))
      for input in available {
        assert_true(@execution.managed_completed_output_available(input))
      }
      return None
    }
    let live = Ref(true)
    let advances = Ref(0)
    let (operations, output) = run_local_managed_test_task(
      installed,
      run,
      task,
      available,
      original_rows,
      task,
      live,
      execution_quantum=1,
      execution_advances=Some(advances),
      require_provider=independent,
    )
    assert_true(@strategy.captured_task_completed(run, task))
    if task == analytic_task {
      assert_true(advances.val > 4)
    }
    let rows = local_managed_test_rows(operations)
    if task == result_task {
      assert_true(
        @strategy.captured_managed_task_output_matches(
          run, task, result_target, output,
        ),
      )
      assert_eq(rows, expected)
      checked_result.val = true
    }
    Some({ operations, output, rows, live, })
  })
  assert_eq(checked_result.val, !cancel)
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts - before, entered.val)
  if !cancel {
    assert_eq(entered.val, task_count)
  }
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_transfer_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
test "analytic shared Values append executes LAG FIRST_VALUE and frame count" {
  // Analytic position is (id, branch); publication retains append source order.
  run_analytic_shared_seed(false, [
    "{\"id\":3,\"amount\":30,\"branch\":1,\"previous\":10,\"first\":10,\"n\":3}",
    "{\"id\":1,\"amount\":10,\"branch\":1,\"previous\":null,\"first\":10,\"n\":1}",
    "{\"id\":3,\"amount\":30,\"branch\":2,\"previous\":30,\"first\":10,\"n\":4}",
    "{\"id\":1,\"amount\":10,\"branch\":2,\"previous\":10,\"first\":10,\"n\":2}",
  ])
}

///|
test "analytic shared Values JOIN executes LAG FIRST_VALUE and frame count" {
  run_analytic_shared_seed(true, [
    "{\"id\":3,\"amount\":30,\"branch\":2,\"previous\":10,\"first\":10,\"n\":2}",
    "{\"id\":1,\"amount\":10,\"branch\":2,\"previous\":null,\"first\":10,\"n\":1}",
  ])
}

///|
test "analytic shared Values cancellation releases the selected analytic attempt" {
  run_analytic_shared_seed(false, [], cancel=true)
}

///|
test "analytic shared Values retains the numeric profile admission owner" {
  let document = analytic_shared_seed_document(false).replace(
    old="\"fn\":\"count\"",
    new="\"fn\":\"sum\"",
  )
  guard @publication_host.prepare_effect_free_client_program(
      document,
      Json,
      analytic_shared_seed_environment(),
      None,
      analytic_shared_seed_limits(),
    )
    is Err(NeedsInputs(requests)) else {
    fail("binary64 analytic sum must retain its numeric profile request")
  }
  assert_eq(@program_check.input_request_count(requests), 1)
  assert_true(
    @program_check.input_request_at(requests, 0).unwrap().kind
    is @program_check.NumericReductionProfile(_),
  )
  let prepared = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    analytic_shared_seed_environment(numeric=true),
    None,
    analytic_shared_seed_limits(),
  ).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  let (analytic_task, analytic_step, _) = analytic_shared_seed_owner(graph)
  let sequence = prepared_sequence(
    @strategy.graph_task_owner(graph, analytic_task).unwrap(),
  )
  guard @lower.sequence_step(sequence, analytic_step)
    is Some(@lower.RowStep(kernel)) else {
    fail("the selected analytic occurrence must remain a row kernel")
  }
  let analytic = @lower.kernel_analytic(kernel).unwrap()
  assert_false(@execution.analytic_execution_supported(analytic))
  assert_true(@execution.analytic_execution_supported_with_numeric(analytic))
}

///|
test "analytic shared Values does not admit structured ordering" {
  // Structured ordering is rejected by the existing checker before providers.
  let document = analytic_shared_seed_document(false)
    .replace(
      old="\"branch\":{\"literal\":1}",
      new="\"branch\":{\"literal\":[1]}",
    )
    .replace(
      old="\"branch\":{\"literal\":2}",
      new="\"branch\":{\"literal\":[2]}",
    )
  assert_true(
    @publication_host.prepare_effect_free_client_program(
      document,
      Json,
      analytic_shared_seed_environment(),
      None,
      analytic_shared_seed_limits(),
    )
    is Err(Check(_)),
  )
}
