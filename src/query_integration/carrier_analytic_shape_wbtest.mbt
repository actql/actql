///|
fn carrier_analytic_shape_document(variant : String) -> String {
  let before =
    #|{"version":"actql/0.1","id":"late-analytic-shape","params":{"minimum":{"type":"number","nullable":false}},"stages":[{"id":"a","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > $minimum","as":"filtered"},{"select":["id"],"as":"captured"}],"results":{"r":{"from":"captured","fields":["id"]}}},{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"seed"},{"from":"seed","analytic":{"partition_by":[],"order_by":[{"id":"asc"}],"functions":{"n":{"fn":"row_number"}}},"as":"numbered"},
  let steps = match variant {
    "late_values" | "late_carrier" =>
      (
        #|{"values":{"schema":{"id":{"type":"number","nullable":false},"n":{"type":"number","nullable":false}},"rows":[{"id":2,"n":1}]},"as":"later"},{"from":"numbered","append":{"with":"later"},"as":"combined"}
      )
    "late_binary" =>
      (
        #|{"from":"numbered","select":["id"],"as":"selected"},{"from":"selected","append":{"with":"seed"},"as":"combined"}
      )
    "repeated_analytic" =>
      (
        #|{"from":"numbered","analytic":{"partition_by":[],"order_by":[{"id":"asc"}],"functions":{"m":{"fn":"row_number"}}},"as":"renumbered"},{"from":"renumbered","select":["id"],"as":"selected"},{"from":"selected","append":{"with":"seed"},"as":"combined"}
      )
    _ => abort("unknown late analytic shape fixture")
  }
  let carrier = if variant == "late_carrier" {
    (
      #|,{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"combined","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[]},"as":"g"},{"from":"g","match_nodes":{"definition":"N","where":"true","fields":["id"]},"as":"out"}
    )
  } else {
    ""
  }
  let result = if variant == "late_carrier" { "out" } else { "combined" }
  before +
  steps +
  carrier +
  "],\"results\":{\"rows\":{\"from\":\"" +
  result +
  "\",\"fields\":[\"id\"]}}}],\"results\":{\"answer\":{\"from\":{\"stage\":\"main\",\"result\":\"rows\"}}}}"
}

///|
fn check_carrier_analytic_shape(
  variant : String,
  expected_operations : Array[Int32],
  original_operands : Array[(Int32, Int32, Int32)],
  main_extents : Array[(Int32, Int32)],
  old_refusal : Int32,
) -> Unit raise {
  let program = query_checked_program_fixture(
    program_text=Some(carrier_analytic_shape_document(variant)),
    local_values_analytic_chain=true,
    local_carrier_graph_chain=variant == "late_carrier",
  )
  let owners = physical_graph_owners(program)
  let requirements = expected_operations.fold((total, n) => total + n, init=0)
  assert_eq(
    @context.operation_closure_count(
      @context.stage_requirement_operations(
        @program_check.requirements(program),
      ),
    ),
    requirements,
  )
  let step_count = expected_operations.length()
  let external_ports = if main_extents.length() == 1 { 0 } else { 2 }
  let work = captured_carrier_work(
    program,
    step_count,
    original_operands.length(),
    main_extents.length(),
    external_ports,
    1,
    requirements,
  )
  for short in [old_refusal, work - 1] {
    assert_true(
      @strategy.prepare_checked_dag(program, owners, 10, short)
      is Err(WorkLimit),
    )
  }
  let graph = checkpoint_graph_issue(
    @strategy.prepare_checked_dag(program, owners, 10, work),
  )
  assert_eq(@strategy.graph_task_count(graph), main_extents.length() + 1)
  let acquire = @strategy.graph_stage_target_task(graph, 0, @pipeline.Step(1)).unwrap()
  assert_eq(@strategy.graph_task_operation_count(graph, acquire), Some(0))
  assert_true(
    physical_equal(
      @strategy.graph_task_owner(graph, acquire).unwrap(),
      owners[0],
    ),
  )
  for (first, end) in main_extents {
    let task = @strategy.graph_stage_target_task(
      graph,
      1,
      @pipeline.Step(end - 1),
    ).unwrap()
    assert_eq(
      @strategy.graph_task_interval(graph, task).map(interval => {
        (interval.first, interval.end)
      }),
      Some((first, end)),
    )
    assert_eq(
      @strategy.graph_task_target(graph, task),
      Some(@pipeline.Step(end - 1)),
    )
    let mut operations = 0
    for step in first..<end {
      operations += expected_operations[step]
    }
    assert_eq(
      @strategy.graph_task_operation_count(graph, task),
      Some(operations),
    )
    assert_true(
      physical_equal(
        @strategy.graph_task_owner(graph, task).unwrap(),
        owners[1],
      ),
    )
  }
  let original = @lower.bound_preparation(owners[1])
  for (producer, receiver, operand) in original_operands {
    let node = @lower.node_at(original, receiver).unwrap()
    assert_eq(
      @lower.node_input_target(node, operand),
      Some(@pipeline.Step(producer)),
    )
    let producer_task = @strategy.graph_stage_operation_task(graph, 1, producer).unwrap()
    let receiver_task = @strategy.graph_stage_operation_task(graph, 1, receiver).unwrap()
    let mut matches = 0
    for index in 0..<@strategy.graph_data_count(graph) {
      let edge = @strategy.graph_data_at(graph, index).unwrap()
      if edge.consumer == receiver_task &&
        @strategy.data_edge_operation_input(edge) == Some((receiver, operand)) {
        assert_eq(
          (edge.producer, edge.target),
          (producer_task, @pipeline.Step(producer)),
        )
        matches += 1
      }
    }
    assert_eq(matches, if producer_task == receiver_task { 0 } else { 1 })
  }
  assert_eq(@strategy.graph_data_count(graph), external_ports)
  assert_eq(@strategy.graph_control_count(graph), 1)
  let control = @strategy.graph_control_at(graph, 0).unwrap()
  let first = @strategy.graph_stage_operation_task(graph, 1, 0).unwrap()
  assert_eq((control.predecessor, control.consumer), (acquire, first))
  assert_eq(@strategy.graph_result_count(graph), 1)
  assert_eq(
    @strategy.graph_result_task(graph, 0),
    @strategy.graph_stage_target_task(graph, 1, @pipeline.Step(step_count - 1)),
  )
  assert_true(@strategy.graph_ordered_inputs_complete(graph))
}

///|
test "later analytic classification sees a Values root after the analytic" {
  check_carrier_analytic_shape(
    "late_values",
    [1, 4, 1, 4],
    [(0, 1, 0), (1, 3, 0), (2, 3, 1)],
    [(0, 4)],
    77,
  )
}

///|
test "later analytic classification sees a binary consumer after the analytic" {
  check_carrier_analytic_shape(
    "late_binary",
    [1, 4, 0, 4],
    [(0, 1, 0), (1, 2, 0), (2, 3, 0), (0, 3, 1)],
    [(0, 4)],
    79,
  )
}

///|
test "later analytic classification charges the complete shape only once" {
  check_carrier_analytic_shape(
    "repeated_analytic",
    [1, 4, 4, 0, 4],
    [(0, 1, 0), (1, 2, 0), (2, 3, 0), (3, 4, 0), (0, 4, 1)],
    [(0, 5)],
    92,
  )
}

///|
test "later analytic classification sees a Carrier output after the analytic" {
  check_carrier_analytic_shape(
    "late_carrier",
    [1, 4, 1, 4, 5, 5],
    [(0, 1, 0), (1, 3, 0), (2, 3, 1), (3, 4, 0), (4, 5, 0)],
    [(0, 4), (4, 5), (5, 6)],
    52,
  )
}
