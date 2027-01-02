///|
fn effect_serialization_prefix_fixture(
  preserve~ : Bool = false,
  rows~ : Int32 = 2,
) -> @publication_host.PreparedClientEffectComputation raise {
  let (_, environment, limits) = local_effect_export_fixture()
  let document =
    #|{"version":"actql/0.1","id":"effect-prefix-original-input","stages":[{"id":"capture","inputs":{},"steps":[{"values":{"schema":{"value":{"type":"number","nullable":false}},"rows":[{"value":2},{"value":1}]},"as":"original"}],"results":{"out":{"from":"original","fields":["value"]}}},{"id":"save","inputs":{"original":{"result":{"stage":"capture","result":"out"}}},"steps":[{"filter":"value > 0"},{"select":["value"]},{"assert_rows":{"unique_by":["value"]}},{"serialize":{"format":"jsonl","fields":["value"],"order_by":[{"value":"asc"}],"name":"out.jsonl","bounds":{"max_rows":2,"max_bytes":32}},"as":"attachment"},{"derive":{"value":"row_count"}},{"select":["value"],"as":"statistics"}],"results":{"out":{"from":"statistics","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"save","result":"out"}}}}
  let document = if preserve {
    document.replace(
      old="{\"serialize\":{\"format\":\"jsonl\",\"fields\":[\"value\"],\"order_by\":[{\"value\":\"asc\"}]",
      new="{\"sort\":[{\"value\":\"desc\"}]},{\"serialize\":{\"format\":\"jsonl\",\"fields\":[\"value\"],\"preserve_order\":true",
    )
  } else {
    document
  }
  let document = document.replace(
    old="[{\"value\":2},{\"value\":1}]",
    new=match rows {
      0 => "[]"
      1 => "[{\"value\":1}]"
      2 => "[{\"value\":2},{\"value\":1}]"
      _ => "[{\"value\":3},{\"value\":2},{\"value\":1}]"
    },
  )
  let prepare = limits => {
    @publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      limits,
    )
  }
  // The generic mapping fixture permits a Task per authored Unit. This
  // Program also owns the pre-Content and Content Tasks inside the save Unit.
  assert_true(prepare(limits) is Err(Graph(TaskLimit)))
  let units = 2
  let content_boundaries = 2
  let program = { ..limits.program, max_tasks: units + content_boundaries, }
  match prepare({ ..limits, program, }) {
    Ok(value) => value
    Err(Candidate(Computation(issue))) => raise issue
    Err(Syntax(_)) => fail("Effect serialization fixture syntax failed")
    Err(Candidate(_)) =>
      fail("Effect serialization fixture candidate binding failed")
    Err(Mapping(_)) => fail("Effect serialization fixture mapping failed")
    Err(Static(_)) => fail("Effect serialization fixture static Effect failed")
    Err(Stage(_)) =>
      fail("Effect serialization fixture Stage preparation failed")
    Err(Graph(_)) =>
      fail("Effect serialization fixture Graph preparation failed")
    Err(TargetSelection(_)) =>
      fail("Effect serialization fixture target selection failed")
    Err(RequestValuePolicies(_)) =>
      fail("Effect serialization fixture request value policies failed")
    Err(RequestValuePolicyConstruction) =>
      fail(
        "Effect serialization fixture request value policy construction failed",
      )
    Err(ReadOnlyEffect) =>
      fail(
        "Unsubmitted Effect serialization fixture received a read-only refusal",
      )
  }
}

///|
fn effect_prefix_complete(
  execution : @local_connector.ManagedProviderExecution,
  quantum : Int32,
) -> @execution.CompletedOutput raise {
  for _ in 0..<10000 {
    match
      @local_connector.advance_managed_provider(execution, quantum).unwrap() {
      Complete(output, ..) => return output
      Continue(..) => ()
      _ => fail("Original bounded Effect prefix did not complete")
    }
  }
  fail("Original bounded Effect prefix exceeded its diagnostic deadline")
}

///|
fn effect_content_fixture_edge(
  graph : @strategy.CheckedDAG,
  receiver : Int32,
) -> @strategy.DataEdge raise {
  let mut selected = None
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if edge.consumer == receiver {
      assert_true(selected is None)
      let operation = @strategy.data_edge_operation_input(edge).unwrap()
      assert_eq(
        @strategy.graph_task_input_origin_at(graph, receiver, edge.input),
        Some(@execution.OperationOperand(operation.0, operation.1)),
      )
      selected = Some(edge)
    }
  }
  selected.unwrap()
}

///|
fn effect_content_fixture_read(
  graph : @strategy.CheckedDAG,
  edge : @strategy.DataEdge,
  output : @execution.CompletedOutput,
) -> @execution.ProducerRead raise {
  let receiver = @strategy.graph_task_owner(graph, edge.consumer).unwrap()
  let producer = @strategy.graph_task_owner(graph, edge.producer).unwrap()
  let (step, operand) = @strategy.data_edge_operation_input(edge).unwrap()
  assert_true(
    @execution.completed_output_matches_port(output, producer, edge.target),
  )
  let bound = match edge.source_input {
    Some(input) => {
      let node = @lower.node_at(@lower.bound_preparation(receiver), step).unwrap()
      assert_eq(
        @lower.node_input_target(node, operand),
        Some(@pipeline.Input(input)),
      )
      @execution.bind_completed_input(receiver, input, producer, output)
    }
    None =>
      @execution.bind_completed_operation_input(
        receiver, step, operand, producer, output,
      )
  }
  @execution.prepare_producer_read(receiver, bound.unwrap(), 10000, 10000).unwrap()
}

///|
fn effect_content_fixture_start_relation(
  sequence : @execution.GeneratedSequence,
  reads : Array[@execution.ProducerRead],
) -> @local_connector.ManagedProviderExecution {
  let dispatch = dispatch_test_limits()
  let provider = @local_connector.local_bounded_relation_provider(
    dispatch.local_execution,
    dispatch.guards,
    sequence,
  ).unwrap()
  @local_connector.start_managed_provider_with_execution(
    provider,
    sequence,
    reads,
    100,
    10000,
    dispatch.local_execution,
  ).unwrap()
}
