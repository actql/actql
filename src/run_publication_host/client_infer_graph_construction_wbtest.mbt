///|
test "terminal Content borrows the exact preceding Model task in the original graph" {
  let (_, environment) = client_infer_prefix_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"infer-content-edge","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"input"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"answer"},{"serialize":{"format":"jsonl","fields":["id","outcome"],"order_by":[{"id":"asc"}],"name":"model.jsonl","bounds":{"max_rows":2,"max_bytes":128}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  assert_terminal_model_content_edge(prepared, 2, 0)
}

///|
test "terminal Content keeps adopted Source capture on the preceding Model task" {
  let base = admit_client_check_environment(
    local_normalization_environment_wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"acquired-infer-content-edge","stages":[{"id":"main","inputs":{"rows":{"connector":"crm/main","resource":"r","view":"v"}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"answer"},{"serialize":{"format":"jsonl","fields":["id","outcome"],"order_by":[{"id":"asc"}],"name":"model.jsonl"},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    client_composed_effect_test_environment(base),
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  assert_eq(prepared_client_captured_prefix_count(prepared), 1)
  assert_terminal_model_content_edge(prepared, 1, 1)
  let physical = @strategy.prepare_source_inputs_dag(prepared.graph, [
    prepare_client_source_acquisition(prepared, 0, 0).unwrap(),
  ]).unwrap()
  assert_true(
    @strategy.source_inputs_dag_matches_original(physical, prepared.graph),
  )
  assert_eq(@strategy.graph_task_target(physical, 0), Some(@pipeline.Step(1)))
  let policy = @checked.prepare_serialization_output_source_policy(
    @strategy.graph_program(prepared.graph),
    0,
    2,
    10000,
    100000,
    10000,
    100,
  ).unwrap()
  assert_eq(@checked.publication_policy_source_count(policy), 1)
  assert_eq(@checked.publication_policy_model_step_count(policy), 1)
  assert_eq(
    @checked.publication_policy_model_step_at(policy, 0).unwrap().step,
    1,
  )
  assert_true(policy.unknown_provenance)
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let bounds = run_materials_limits()
  let geometry = measure_installed_client_composed_infer_graph_construction(
    occurrence,
    execution,
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let model = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    bounds.sequence,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    construction=Some(geometry),
  ).unwrap()
  let compilation = issue_prepared_client_multi_infer_compilation(
    prepared,
    [model],
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let content = compilation.serialization.unwrap()
  assert_eq((content.max_rows, content.max_bytes), (1000, 1000))
  assert_true(physical_equal(compilation.infers[0], model))
  assert_true(physical_equal(content.input, model.output))
  assert_eq(
    @publication.captured_effect_dependency_body_cid(content.policy),
    policy.cid,
  )
  assert_eq(client_task_compilation_result_names(compilation), ["file"])
  let plan = parse_plan_identity_value(
    compilation.plan.plan.wire,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let quote = measure_prepared_client_model_compilation_construction(
    prepared,
    [model],
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
  ).unwrap()
  let (content_geometry, policy_geometry) = quote.terminal_content.unwrap()
  assert_true(content_geometry.prefix is None)
  assert_eq(
    policy_geometry,
    @checked.serialization_source_policy_construction(
      @strategy.graph_program(prepared.graph),
      0,
    ).unwrap(),
  )
  assert_compilation_geometry_covers(quote.executable_plan, plan)
  for
    (field, geometry) in [
      ("nodes", quote.nodes),
      ("data_edges", quote.edges),
      ("root_refs", quote.roots),
    ] {
    assert_compilation_geometry_covers(
      geometry,
      @canonical.object_field(plan, field).unwrap(),
    )
  }
  guard @canonical.object_field(plan, "data_edges")
    is Some(@canonical.Array(edges)) else {
    fail("terminal Content Plan edges")
  }
  let mut model_to_content = 0
  for edge in @canonical.array_values(edges) {
    let from = @canonical.object_field(edge, "from").unwrap()
    let to = @canonical.object_field(edge, "to").unwrap()
    if @canonical.object_field(to, "node_id") is Some(@canonical.String(id)) &&
      id == content.output.node_id {
      assert_true(
        @canonical.object_field(from, "node_id") is Some(@canonical.String(id)) &&
        id == model.output.node_id,
      )
      model_to_content += 1
    }
  }
  assert_eq(model_to_content, 1)
  assert_terminal_model_content_materials(prepared, compilation, model)
  assert_terminal_model_content_input_evidence(prepared, compilation, model)
}

///|
fn assert_terminal_model_content_materials(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  model : ClientInferPlanGraph,
) -> Unit raise {
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "terminal-content-scope", "original-terminal-content", "2026-10-01T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let wire = issue_original_client_infer_run_materials(
    compiled,
    definition,
    None,
    (_, _, _, _) => true,
  ).unwrap()
  let restored = infer_run_materials_admit(wire, definition).unwrap()
  let original = client_task_run_materials_compiled_original(restored).unwrap()
  let content = client_compiled_run_serialization(original).unwrap()
  let models = client_compiled_run_infers(original)
  assert_eq(models.length(), 1)
  assert_true(models[0].serialization is None)
  assert_eq(models[0].graph.wire, model.graph.wire)
  assert_true(physical_equal(content.input, models[0].output))
  assert_eq((content.max_rows, content.max_bytes), (1000, 1000))
  assert_eq(
    @publication.publication_contract_json(restored.run_definition),
    @publication.publication_contract_json(definition),
  )
}

///|
fn assert_terminal_model_content_input_evidence(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  model : ClientInferPlanGraph,
) -> Unit raise {
  guard issue_client_task_compiled_run(
      prepared,
      compilation,
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "2099-01-01T00:00:00.000Z",
    )
    is Ok(run) else {
    fail("authorize the checked terminal Model and Content")
  }
  let content = compilation.serialization.unwrap()
  let barrier = content.barrier
  let receiver = @lower.serialization_owner(barrier)
  let limits = client_standard_values_sequence_limits()
  let registry = @execution.admit_relation_registry(
    parse_plan_identity_value(
      compiler_registered_body_wire(),
      100000,
      10000,
      100,
    ).unwrap(),
    parse_plan_identity_value(
      compiler_registered_values_wire(),
      100000,
      10000,
      100,
    ).unwrap(),
    { max_body_bytes: 100000, max_body_nodes: 10000, max_body_depth: 100, },
  ).unwrap()
  let semantic = @lower.prepare_sequence_with_infer_boundary(
    receiver,
    model.source_ordinal,
    limits,
    serialization=Some(content.step),
  ).unwrap()
  let prepare = (semantic, step) => {
    let node = @lower.node_at(@lower.bound_preparation(receiver), step).unwrap()
    guard @execution.prepare_generated_sequence(
        registry,
        semantic,
        [],
        [@lower.node_id(node)],
        100000,
        10000,
      )
      is Ok(generated) else {
      fail("prepare the checked terminal Model or sort")
    }
    @execution.select_generated_sequence_step(generated, step).unwrap()
  }
  let model_sequence = prepare(semantic, model.source_ordinal)
  let target = @pipeline.Step(model.source_ordinal)
  let value_limits : @execution.ValueLimits = {
    max_nodes: 1000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 10000,
  }
  let admitted = @execution.prepare_admitted_output(
    receiver, target, 1, value_limits,
  ).unwrap()
  let rows = @execution.finish_admitted_output(admitted).unwrap()
  // A trusted empty Model relation exercises the same occurrence and checked
  // sort ports without issuing an unrelated provider request for this proof.
  let live = Ref(true)
  guard @execution.prepare_trusted_output_port(
      @execution.generated_completion_preparation(model_sequence),
      target,
      1000,
      10000,
      (_ : Unit) => if live.val { Some(rows) } else { None },
    )
    is Ok(port) else {
    fail("open the checked Model output port")
  }
  let output = @execution.complete_trusted_output(port, ()).unwrap()
  let other = @execution.complete_trusted_output(port, ()).unwrap()
  guard @execution.prepare_producer_read(
      receiver,
      @execution.bind_completed_operation_input(
        receiver,
        content.step,
        0,
        receiver,
        output,
      ).unwrap(),
      1000,
      10000,
    )
    is Ok(producer) else {
    fail("borrow the original Model output at Serialize")
  }
  let sort = prepare(
    @lower.prepare_serialization_input_sequence(
      barrier,
      limits,
      producer=client_serialization_relation_producer(
        model.owner.graph,
        content.task,
        barrier,
      ).map(producer => producer.1),
    ).unwrap(),
    content.step,
  )
  guard @execution.start_bounded_binding_rows(
      @bounded.control(),
      sort,
      producer,
      1,
      value_limits,
      value_limits,
      10000,
      100,
      10000,
      10000,
    )
    is Ok(work) else {
    fail("start the checked sort over the borrowed Model output")
  }
  let mut sorted = None
  for _ in 0..<1000 {
    match @execution.advance_bounded_binding_rows(work, 16).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(result, ..) => {
        sorted = Some(result)
        break
      }
      _ => fail("terminal Content sort did not complete")
    }
  }
  let encoder = start_client_serialization_encoder(
    barrier,
    max_rows=1,
    max_bytes=128,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  defer @publication.cancel_content_byte_encoder(encoder)
  guard bind_client_serialization_completed_input(
      barrier,
      sorted.unwrap(),
      encoder,
      producer=Some(producer),
    )
    is Ok(input) else {
    fail("admit the sorted Model output for serialization")
  }
  let receipt = serialization_generation_test_input_receipt(input)
  defer @execution.cancel_completed_relation_export_receipt(receipt)
  assert_true(
    bind_client_serialization_input_identity(
      run, input, receipt, 16384, 256, 16,
    )
    is Err(_),
  )
  let original : ClientSerializationInputOriginal = ModelOutput(output)
  // The artifact codec still measures the borrowed row independently of
  // the scheduler proof required at the public binding.
  let bind_artifact = nodes => {
    bind_client_serialization_input_identity_owned(
      run, input, receipt, 16384, nodes, 16, original,
    )
  }
  assert_true(bind_artifact(8) is Err(@publication.RunEvidenceEncoding))
  let (ledger, frame) = logical_cleanup_ledger(
    () => (),
    initial_payload=4000L,
    acquired_payload=30000L,
  )
  let captured = @strategy.open_multi_captured_dag(
    prepared.graph,
    [],
    ledger,
    pending_acquisitions=true,
  ).unwrap()
  let bind = output => {
    bind_client_model_serialization_input_identity(
      run, model, output, input, receipt, captured, 16384, 256, 16,
    )
  }
  assert_true(
    bind(other)
    is Err(@publication.RunEvidenceReferenceMismatch("content_model_output")),
  )
  assert_true(
    bind(output)
    is Err(@publication.RunEvidenceReferenceMismatch("content_model_output")),
  )
  @strategy.stop_captured_dag(captured)
  @resources.stop_imported_child_ledger(frame).unwrap()
  let evidence = bind_artifact(256).unwrap()
  assert_true(evidence.original.current())
  live.val = false
  assert_false(evidence.original.current())
  assert_true(
    bind(output)
    is Err(@publication.RunEvidenceReferenceMismatch("content_model_output")),
  )
}

///|
fn assert_terminal_model_content_edge(
  prepared : PreparedClientProgram,
  model_step : Int32,
  captured_prefix : Int32,
) -> Unit raise {
  let graph = prepared.graph
  let content_step = model_step + 1
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  assert_eq(@strategy.graph_captured_prefix(graph), captured_prefix)
  assert_eq(client_infer_occurrence_coordinates(occurrence), (0, 0, model_step))
  assert_eq(client_infer_occurrence_output_step(occurrence), Some(model_step))
  assert_eq(prepared_client_serialization_occurrences(prepared), [
    (1, content_step),
  ])
  assert_eq(@strategy.graph_task_count(graph), 2)
  assert_eq(@strategy.graph_task_input_count(graph, 1), Some(1))
  assert_eq(@strategy.graph_data_count(graph), 1)
  let input = @strategy.graph_data_at(graph, 0).unwrap()
  assert_eq(@strategy.data_edge_producer(input), 0)
  assert_eq(@strategy.data_edge_consumer(input), 1)
  assert_eq(@strategy.data_edge_target(input), @pipeline.Step(model_step))
  assert_eq(@strategy.data_edge_operation_input(input), Some((content_step, 0)))
  assert_eq(@strategy.graph_result_count(graph), 1)
  assert_eq(@strategy.graph_result_task(graph, 0), Some(1))
  let barrier = prepare_client_serialization(
    prepared,
    1,
    content_step,
    max_work=10000,
  ).unwrap()
  let sequence = @lower.prepare_sequence_with_infer_boundary(
    @lower.serialization_owner(barrier),
    model_step,
    client_standard_values_sequence_limits(),
    serialization=Some(content_step),
  ).unwrap()
  assert_true(
    @lower.sequence_step(sequence, model_step) is Some(@lower.InferBoundary(_)),
  )
  assert_true(
    @lower.sequence_step(sequence, content_step)
    is Some(@lower.SerializationBoundary(_)),
  )
  let order = @lower.prepare_serialization_input_sequence(
    barrier,
    client_standard_values_sequence_limits(),
    producer=client_serialization_relation_producer(
      occurrence.owner.graph,
      1,
      barrier,
    ).map(producer => producer.1),
  ).unwrap()
  assert_true(@lower.sequence_matches_serialization_sort(order, barrier))
  for index in 0..<=model_step {
    assert_true(
      @lower.sequence_step(order, index)
      is Some(@lower.CompletedProducerBoundary(selected)) &&
      selected == index,
    )
  }
}

///|
test "Model construction geometry covers original prefix request barrier and complete Result graph without issuer mutation" {
  let prepared = client_infer_prefix_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let before = prepared.task_pipeline_inputs.length()
  let geometry = measure_installed_client_composed_infer_graph_construction(
    occurrence,
    execution,
    client_standard_values_sequence_limits(),
    100000,
    10000,
    100,
  ).unwrap()
  assert_eq(prepared.task_pipeline_inputs.length(), before)
  let issued = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    client_standard_values_sequence_limits(),
    100000,
    10000,
    100,
  ).unwrap()
  for
    (wire, upper) in [
      (issued.input.wire, geometry.fragments[0].fragment),
      (issued.request_wire, geometry.request),
      (issued.output.wire, geometry.node),
      (issued.graph.wire, geometry.graph),
    ] {
    let actual = content_construction_geometry(wire)
    assert_true(
      actual.0 <= upper.0 && actual.1 <= upper.1 && actual.2 <= upper.2,
    )
  }
  let other = client_infer_prefix_test_program()
  let foreign = client_infer_graph_test_execution(other)
  assert_true(
    measure_installed_client_composed_infer_graph_construction(
      occurrence,
      foreign,
      client_standard_values_sequence_limits(),
      100000,
      10000,
      100,
    )
    is Err(ForeignExecution),
  )
  assert_true(client_infer_plan_graph_matches(issued, prepared, execution))
}

///|
test "Model Graph consumes the same constructed mappings and lowered Fragments without entering input preparation again" {
  let prepared = client_infer_prefix_test_program()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let limits = client_standard_values_sequence_limits()
  let construction = measure_installed_client_composed_infer_graph_construction(
    occurrence, execution, limits, 100000, 10000, 100,
  ).unwrap()
  let mappings = construction.mappings
  let input = construction.pipeline_inputs[0]
  let emission = input.emission.unwrap()
  let calls = Ref(0)
  let graph = issue_client_infer_plan_graph_for_occurrence(
    occurrence,
    execution,
    prepared_client_check_environment_cid(prepared),
    @environment.model_task_identity(
      @environment.model_execution_task(execution),
    ).2,
    limits,
    100000,
    10000,
    100,
    1000000,
    false,
    construction=Some(construction),
    prepare_mappings=(infer, parameters, selected) => {
      calls.val += 1
      @lower.prepare_infer_inputs(infer, parameters, selected)
    },
  ).unwrap()
  assert_eq(calls.val, 0)
  assert_true(physical_equal(construction.mappings, mappings))
  assert_true(physical_equal(input.emission.unwrap(), emission))
  let original = issue_installed_client_composed_infer_plan_graph(
    occurrence, execution, limits, 100000, 10000, 100,
  ).unwrap()
  assert_eq(graph.graph.wire, original.graph.wire)
  assert_eq(graph.request_wire, original.request_wire)
  assert_eq(graph.input.wire, original.input.wire)
  assert_eq(graph.output.wire, original.output.wire)
  assert_true(
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      execution,
      { ..limits, expressions: { ..limits.expressions, max_work: 0, }, },
      100000,
      10000,
      100,
      construction=Some(construction),
    )
    is Err(UnsupportedProgram),
  )
  let other = client_infer_prefix_test_program()
  let foreign = prepared_client_composed_infer_occurrence(other).unwrap()
  assert_true(
    issue_installed_client_composed_infer_plan_graph(
      foreign,
      execution,
      limits,
      100000,
      10000,
      100,
      construction=Some(construction),
    )
    is Err(UnsupportedProgram),
  )
}

///|
test "Model Graph keeps its original post-Infer lowering through measured suffix issuance" {
  let (_, environment) = client_infer_prefix_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"infer-original-suffix","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"input"},{"assert_rows":{"unique_by":["id"]},"as":"unique"},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"captured"},{"select":["id","outcome","value"],"as":"selected"}],"results":{"captured":{"from":"selected","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"captured"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let limits = client_standard_values_sequence_limits()
  let construction = measure_installed_client_composed_infer_graph_construction(
    occurrence, execution, limits, 100000, 10000, 100,
  ).unwrap()
  assert_eq(construction.pipeline_inputs.length(), 2)
  let suffix = construction.pipeline_inputs[1]
  let emission = suffix.emission.unwrap()
  let graph = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    limits,
    100000,
    10000,
    100,
    construction=Some(construction),
  ).unwrap()
  assert_true(physical_equal(suffix.emission.unwrap(), emission))
  let original = issue_installed_client_composed_infer_plan_graph(
    occurrence, execution, limits, 100000, 10000, 100,
  ).unwrap()
  assert_eq(graph.graph.wire, original.graph.wire)
  assert_eq(graph.output.wire, original.output.wire)
  assert_eq(graph.result_producers, original.result_producers)
}

///|
fn client_request_serialized_infer_construction_fixture() -> (
  PreparedClientProgram,
  ClientInferOccurrence,
  @environment.ModelExecutionContract,
  ClientSerializationPlanGraph,
) raise {
  let (_, environment) = client_infer_prefix_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"request-serialized-model-original","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"input"},{"assert_rows":{"unique_by":["id"]},"as":"unique"},{"serialize":{"format":"jsonl","fields":["id","text"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":128}},"as":"attachment"},{"assert_rows":{"unique_by":["name"]},"as":"unique_attachment"},{"infer":{"contract":"model-task:risk-score.v1","key":"name","input":{"text":{"field":"name"}}},"as":"classified"},{"select":["name","outcome","value"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["name","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let policy = serialization_plan_test_policy()
  guard prepared_client_serialization_occurrences(prepared) is [(task, step)] else {
    fail("expected one checked Content occurrence")
  }
  assert_true(task > 0)
  assert_eq(step, 2)
  let component = issue_prepared_client_serialization_plan_component(
    prepared,
    task,
    step,
    policy,
    1,
    128,
    10000,
    client_standard_values_sequence_limits(),
    100000,
    10000,
    100,
  ).unwrap()
  (prepared, occurrence, execution, component)
}

///|
test "serialized Model construction retains the original Content producer and its lowered consumers through Graph issuance" {
  let (prepared, occurrence, execution, component) = client_request_serialized_infer_construction_fixture()
  let limits = client_standard_values_sequence_limits()
  let checked = prepared_client_graph(prepared)
  assert_true(client_infer_occurrence_terminal(occurrence))
  let original = @strategy_view.graph_model_content_input(
    checked,
    occurrence.task,
    occurrence.step,
  ).unwrap()
  assert_true(checked_client_content_producer(checked) is ModelContentInput)
  assert_eq(@strategy.data_edge_producer(original.content), component.task)
  assert_eq(
    @strategy.data_edge_target(original.content),
    @pipeline.Step(component.step),
  )
  assert_eq(
    Some(@strategy.data_edge_input(original.receiver)),
    @strategy_view.graph_task_operation_receiving_slot(
      checked,
      occurrence.task,
      occurrence.preparation,
      occurrence.step,
      0,
    ),
  )
  assert_true(
    checked.data_iter().any(edge => physical_equal(edge, original.receiver)),
  )
  assert_true(
    checked.data_iter().any(edge => physical_equal(edge, original.content)),
  )
  assert_false(physical_equal(original.receiver, original.content))
  let construction = measure_installed_client_composed_infer_graph_construction(
    occurrence,
    execution,
    limits,
    100000,
    10000,
    100,
    serialization=Some(component),
  ).unwrap()
  assert_true(physical_equal(construction.serialization.unwrap(), component))
  let original_input = construction.pipeline_inputs[0]
  assert_true(component.task < occurrence.task)
  assert_eq(
    client_infer_input_content_coordinates(occurrence),
    Some((component.task, component.step)),
  )
  guard client_infer_selected_input(occurrence) is Some((_, port)) else {
    fail("Expected the original receiving operand")
  }
  assert_eq(original_input.output, port)
  let mappings = construction.mappings
  let calls = Ref(0)
  let graph = issue_client_infer_plan_graph_for_occurrence(
    occurrence,
    execution,
    prepared_client_check_environment_cid(prepared),
    @environment.model_task_identity(
      @environment.model_execution_task(execution),
    ).2,
    limits,
    100000,
    10000,
    100,
    1000000,
    true,
    serialization=Some(component),
    construction=Some(construction),
    prepare_mappings=(infer, parameters, selected) => {
      calls.val += 1
      @lower.prepare_infer_inputs(infer, parameters, selected)
    },
  ).unwrap()
  assert_eq(calls.val, 0)
  assert_true(physical_equal(construction.mappings, mappings))
  assert_eq(graph.input.node_id, client_infer_input_fragment_id(occurrence))
  assert_true(physical_equal(graph.serialization.unwrap(), component))
  let original = issue_prepared_client_serialized_infer_plan_graph(
    occurrence, component, execution, limits, 100000, 10000, 100,
  ).unwrap()
  assert_eq(graph.graph.wire, original.graph.wire)
  assert_eq(graph.request_wire, original.request_wire)
  for
    (wire, upper) in [
      (graph.request_wire, construction.request),
      (graph.input.wire, construction.fragments[0].fragment),
      (graph.output.wire, construction.node),
      (graph.graph.wire, construction.graph),
    ] {
    let actual = content_construction_geometry(wire)
    assert_true(
      actual.0 <= upper.0 && actual.1 <= upper.1 && actual.2 <= upper.2,
    )
  }
}

///|
test "serialized Model construction rejects a foreign Content owner or a substituted equal component before issuance" {
  let (prepared, occurrence, execution, component) = client_request_serialized_infer_construction_fixture()
  let (_, _, _, foreign) = client_request_serialized_infer_construction_fixture()
  let limits = client_standard_values_sequence_limits()
  assert_true(
    measure_installed_client_composed_infer_graph_construction(
      occurrence,
      execution,
      limits,
      100000,
      10000,
      100,
      serialization=Some(foreign),
    )
    is Err(UnsupportedProgram),
  )
  assert_true(
    prepared_client_infer_graph_measurement_storage(
      occurrence,
      serialization=Some(foreign),
    )
    is None,
  )
  assert_true(
    prepared_client_infer_graph_measurement_storage(
      occurrence,
      serialization=Some(component),
    )
    is Some(_),
  )
  let equal = issue_prepared_client_serialization_plan_component(
    prepared,
    component.task,
    component.step,
    component.policy,
    1,
    128,
    10000,
    limits,
    100000,
    10000,
    100,
  ).unwrap()
  assert_eq(equal.graph.wire, component.graph.wire)
  let construction = measure_installed_client_composed_infer_graph_construction(
    occurrence,
    execution,
    limits,
    100000,
    10000,
    100,
    serialization=Some(component),
  ).unwrap()
  assert_true(
    issue_prepared_client_serialized_infer_plan_graph(
      occurrence,
      foreign,
      execution,
      limits,
      100000,
      10000,
      100,
      construction=Some(construction),
    )
    is Err(UnsupportedProgram),
  )
  assert_true(
    issue_prepared_client_serialized_infer_plan_graph(
      occurrence,
      equal,
      execution,
      limits,
      100000,
      10000,
      100,
      construction=Some(construction),
    )
    is Err(UnsupportedProgram),
  )
  assert_true(
    issue_prepared_client_serialized_infer_plan_graph(
      occurrence,
      component,
      execution,
      { ..limits, expressions: { ..limits.expressions, max_work: 0, }, },
      100000,
      10000,
      100,
      construction=Some(construction),
    )
    is Err(UnsupportedProgram),
  )
}
