///|
fn content_construction_geometry(wire : String) -> (Int32, Int32, Int32) {
  let value = parse_plan_identity_value(wire, 1000000, 100000, 100).unwrap()
  let writer = @encode.measuring_writer(1000000, 100000, 100) catch {
    _ => abort("fixture writer")
  }
  @canonical.emit_value(value, writer) catch {
    _ => abort("fixture measurement")
  }
  @encode.finish_measurement_usage(writer) catch {
    _ => abort("fixture measurement")
  }
}

///|
test "Content input constructor sizing follows same earlier input sort and empty originals" {
  for
    (detour, ordered, empty) in [
      (false, false, false),
      (true, false, false),
      (false, true, false),
      (false, false, true),
    ] {
    let owner = serialization_preparation_test_program(
      detour~,
      ordered~,
      empty~,
    )
    let (task, step) = prepared_client_serialization_occurrences(owner)[0]
    assert_eq(step, if detour { 2 } else { 1 })
    let barrier = prepare_client_serialization(
      owner,
      task,
      step,
      max_work=10000,
    ).unwrap()
    let producer = @strategy.graph_stage_operation_task(owner.graph, 0, 0).unwrap()
    assert_eq(
      client_serialization_original_input(owner.graph, task, barrier),
      Some((@pipeline.Step(0), Some((producer, 0)))),
    )
    let sequence = run_materials_limits().sequence
    let retained = owner.task_pipeline_inputs.length()
    let measured = measure_prepared_client_serialization_prefix_construction(
      owner, task, step, 10000, sequence, 1000000, 100000, 100,
    ).unwrap()
    let original = issue_prepared_client_serialization_prefix_fragment(
      owner, task, step, 10000, sequence, 1000000, 100000, 100,
    ).unwrap()
    let actual = content_construction_geometry(original.wire)
    assert_true(actual.0 <= measured.fragment.0)
    assert_eq(actual.1, measured.fragment.1)
    assert_eq(actual.2, measured.fragment.2)
    assert_eq(
      (original.node_id, original.output_port, original.output_carrier),
      (measured.node_id, measured.output_port, measured.output_carrier),
    )
    assert_eq(owner.task_pipeline_inputs.length(), retained)
  }
}

///|
test "Content graph sizing uses original emitters and complete possible Result inventory" {
  for
    (detour, ordered, projected, empty) in [
      (false, false, false, false),
      (true, false, true, false),
      (false, true, true, false),
      (false, false, true, true),
    ] {
    let owner = serialization_preparation_test_program(
      detour~,
      ordered~,
      projected~,
      empty~,
    )
    let (task, step) = prepared_client_serialization_occurrences(owner)[0]
    assert_eq(step, if detour { 2 } else { 1 })
    let sequence = run_materials_limits().sequence
    let measured = measure_prepared_client_serialization_graph_construction(
      owner, task, step, 100, 1000, 10000, sequence, 1000000, 100000, 100,
    ).unwrap()
    // Measuring creates no component/identity. Only this existing issuer
    // selects the real policy/producer/Result branch and constructs its wire.
    let original = issue_prepared_client_serialization_plan_graph(
      owner,
      task,
      step,
      serialization_plan_test_policy(),
      100,
      1000,
      10000,
      sequence,
      1000000,
      100000,
      100,
    ).unwrap()
    assert_eq(
      content_construction_geometry(original.output.wire),
      measured.node,
    )
    let actual = content_construction_geometry(original.graph.wire)
    assert_true(actual.0 <= measured.graph.0)
    assert_true(actual.1 <= measured.graph.1)
    assert_true(actual.2 <= measured.graph.2)
    assert_eq(
      measured.results.length(),
      @strategy.graph_result_count(owner.graph),
    )
    assert_eq(measured.projections.length(), measured.results.length())
    let (input, producer) = client_serialization_original_input(
      owner.graph,
      task,
      original.barrier,
    ).unwrap()
    let original_task = @strategy.graph_stage_operation_task(owner.graph, 0, 0).unwrap()
    assert_eq((input, producer), (@pipeline.Step(0), Some((original_task, 0))))
    assert_eq(measured.prefix is Some(_), ordered)
    assert_eq(measured.input_contract is Some(_), !ordered)
  }
}

///|
test "first-step Content borrows its checked Result port for empty and populated inputs" {
  let environment = admit_client_check_environment(
    run_materials_environment_wire,
    run_materials_environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"serialize-checked-result","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[]},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["id"]}}},{"id":"sink","inputs":{"prior":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"prior","serialize":{"format":"jsonl","fields":["id"],"name":"rows.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":32}},"as":"attachment"}],"results":{"content":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"sink","result":"content"}}}}
  let sequence = run_materials_limits().sequence
  for rows in ["[]", "[{\"id\":1}]"] {
    let source = document.replace(old="\"rows\":[]", new="\"rows\":" + rows)
    let owner = prepare_effect_free_client_program(
      source,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ).unwrap()
    let (task, step) = prepared_client_serialization_occurrences(owner)[0]
    assert_eq(step, 0)
    assert_eq(@strategy.graph_data_count(owner.graph), 1)
    assert_true(
      @strategy_view.graph_result_input_port(owner.graph, 0) is Ok(Some(_)),
    )
    let barrier = prepare_client_serialization(
      owner,
      task,
      step,
      max_work=10000,
    ).unwrap()
    assert_eq(
      client_serialization_original_input(owner.graph, task, barrier),
      Some((@pipeline.Input(0), None)),
    )
    assert_true(
      client_serialization_original_input(owner.graph, 0, barrier) is None,
    )
    let original = issue_prepared_client_serialization_plan_graph(
      owner,
      task,
      step,
      serialization_plan_test_policy(),
      100,
      1000,
      10000,
      sequence,
      1000000,
      100000,
      100,
    ).unwrap()
    let measured = measure_prepared_client_serialization_graph_construction(
      owner, task, step, 100, 1000, 10000, sequence, 1000000, 100000, 100,
    ).unwrap()
    assert_true(measured.prefix is None)
    assert_true(measured.input_contract is Some(_))
    assert_eq(
      content_construction_geometry(original.output.wire),
      measured.node,
    )
    assert_eq((original.max_rows, original.max_bytes), (1, 32))
  }
}

///|
test "Content sizing keeps declared codec refusals and intermediate root ownership separate" {
  let owner = serialization_preparation_test_program()
  let (task, step) = prepared_client_serialization_occurrences(owner)[0]
  let limits = run_materials_limits().sequence
  for (b, n, d) in [(0, 100000, 100), (1000000, 0, 100), (1000000, 100000, 0)] {
    assert_true(
      measure_prepared_client_serialization_graph_construction(
        owner, task, step, 100, 1000, 10000, limits, b, n, d,
      )
      is Err(InvalidLimits),
    )
  }
  let intermediate = measure_prepared_client_serialization_graph_construction(
    owner,
    task,
    step,
    100,
    1000,
    10000,
    limits,
    1000000,
    100000,
    100,
    include_results=false,
  ).unwrap()
  assert_true(
    intermediate.results.is_empty() &&
    intermediate.projections.is_empty() &&
    intermediate.roots.is_empty(),
  )
  // A geometry does not validate a policy or mint an actual component.
  assert_true(
    issue_prepared_client_serialization_plan_graph(
      owner,
      task,
      step,
      serialization_plan_test_policy(),
      100,
      1000,
      0,
      limits,
      1000000,
      100000,
      100,
    )
    is Err(_),
  )
}
