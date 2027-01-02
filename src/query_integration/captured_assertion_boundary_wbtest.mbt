///|
fn assert_captured_boundary_ports(
  graph : @strategy.CheckedDAG,
  result_step : Int32,
) -> (Int32, Int32) raise {
  let acquisition = @strategy.graph_stage_target_task(
    graph,
    0,
    @pipeline.Step(1),
  ).unwrap()
  let receiver = @strategy.graph_stage_operation_task(graph, 0, 2).unwrap()
  let imported = @strategy.graph_stage_target_task(graph, 1, @pipeline.Step(0)).unwrap()
  assert_true(graph.is_capture_task(acquisition))
  assert_true(acquisition != receiver)
  assert_eq(
    @strategy.graph_task_interval(graph, acquisition).map(interval => {
      (interval.first, interval.end)
    }),
    Some((0, 2)),
  )
  assert_eq(
    @strategy.graph_task_interval(graph, receiver).map(interval => {
      (interval.first, interval.end)
    }),
    Some((2, result_step + 1)),
  )
  assert_eq(
    @strategy.graph_task_target(graph, acquisition),
    Some(@pipeline.Step(1)),
  )
  assert_eq(
    @strategy.graph_task_target(graph, receiver),
    Some(@pipeline.Step(result_step)),
  )
  assert_eq(
    @strategy.graph_stage_target_task(graph, 0, @pipeline.Step(result_step)),
    Some(receiver),
  )
  if result_step > 2 {
    let owner = @strategy.graph_task_owner(graph, receiver).unwrap()
    let prepared = @lower.bound_preparation(owner)
    let terminal = @lower.node_at(prepared, result_step).unwrap()
    assert_eq(
      @lower.node_input_target(terminal, 0),
      Some(@pipeline.Step(result_step - 1)),
    )
  }
  let mut acquisition_edge = None
  let mut result_edge = None
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if edge.consumer == receiver {
      assert_true(acquisition_edge is None)
      assert_eq(edge.producer, acquisition)
      assert_eq(edge.target, @pipeline.Step(1))
      assert_eq(@strategy.data_edge_operation_input(edge), Some((2, 0)))
      assert_eq(
        @strategy.graph_task_input_origin_at(graph, receiver, edge.input),
        Some(@execution.OperationOperand(2, 0)),
      )
      acquisition_edge = Some(edge.input)
    }
    if edge.consumer == imported {
      assert_true(result_edge is None)
      assert_eq(edge.producer, receiver)
      assert_eq(edge.target, @pipeline.Step(result_step))
      assert_eq(
        @strategy.graph_task_input_origin_at(graph, imported, edge.input),
        Some(@execution.DeclaredInput(0)),
      )
      guard @program_check.unit_input_completeness(
          @strategy.graph_program(graph),
          1,
          0,
        )
        is Some({ binding: @program_check.Imported(_, producer), .. }) else {
        fail("the public suffix must read its declared upstream Result")
      }
      let original = @strategy.graph_task_owner(graph, receiver).unwrap()
      let lowered = @lower.bound_preparation(original)
      assert_true(
        physical_equal(
          @pipeline.producer_pipeline(producer),
          @lower.pipeline(lowered),
        ),
      )
      assert_eq(
        @pipeline.producer_target(producer),
        @pipeline.Step(result_step),
      )
      result_edge = Some(edge.input)
    }
  }
  assert_true(result_edge is Some(_))
  assert_eq(@strategy.graph_result_task(graph, 0), Some(imported))
  assert_true(@strategy.graph_ordered_inputs_complete(graph))
  (receiver, acquisition_edge.unwrap())
}

///|
test "captured row assertion keeps the acquisition and later Result ports distinct" {
  // The Source completes Step 1. The independent key assertion is Step 2;
  // its Stage Result must not borrow the earlier acquisition as completion.
  let document =
    #|{"version":"actql/0.1","id":"captured-assertion","stages":[{"id":"capture","inputs":{"records":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"records","filter":{"literal":true}},{"select":["id"],"as":"captured"},{"from":"captured","assert_rows":{"unique_by":["id"]},"as":"unique_rows"}],"results":{"source":{"from":"unique_rows","fields":["id"]}}},{"id":"main","inputs":{"records":{"result":{"stage":"capture","result":"source"}}},"steps":[{"from":"records","sort":[{"id":"asc"}],"as":"out"}],"results":{"rows":{"from":"out","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let checked = acquired_relation_branch_checked(document)
  let sequence = query_checked_sequence(checked, prefix_end=Some(1))
  let owners = physical_graph_owners(checked)
  owners[0] = @query.query_sequence_owner(sequence)
  let graph = @strategy.prepare_checked_dag(checked, owners, 10, 100000).unwrap()
  assert_captured_boundary_ports(graph, 2) |> ignore
}

///|
test "captured row assertion and sort retain every checked predecessor port" {
  let document =
    #|{"version":"actql/0.1","id":"captured-assertion-sort","stages":[{"id":"capture","inputs":{"records":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"records","filter":{"literal":true}},{"select":["id"],"as":"captured"},{"from":"captured","assert_rows":{"unique_by":["id"]},"as":"unique_rows"},{"from":"unique_rows","sort":[{"id":"asc"}],"as":"ordered_rows"}],"results":{"source":{"from":"ordered_rows","fields":["id"]}}},{"id":"main","inputs":{"records":{"result":{"stage":"capture","result":"source"}}},"steps":[{"from":"records","select":["id"],"as":"out"}],"results":{"rows":{"from":"out","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let checked = acquired_relation_branch_checked(document)
  let sequence = query_checked_sequence(checked, prefix_end=Some(1))
  let owners = physical_graph_owners(checked)
  owners[0] = @query.query_sequence_owner(sequence)
  let graph = @strategy.prepare_checked_dag(checked, owners, 10, 100000).unwrap()
  assert_captured_boundary_ports(graph, 3) |> ignore
}
