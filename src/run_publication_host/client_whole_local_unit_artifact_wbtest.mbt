///|
test "ordinary Whole Local Unit issues its complete Manifest from the actual managed export" {
  check_ordinary_whole_local_unit_handoff(fanout_first_import=true)
}

///|
test "an unopened later Source does not prevent the first Result loan" {
  let later_source =
    #|{"id":"later","inputs":{"fresh":{"connector":"crm/main","resource":"r","view":"v"}},"steps":[{"from":"fresh","select":["id"],"as":"chosen"}],"results":{"rows":{"from":"chosen","fields":["id"]}}}
  check_ordinary_whole_local_unit_handoff(later_source=Some(later_source))
}

///|
fn check_ordinary_whole_local_unit_handoff(
  later_source~ : String? = None,
  fanout_first_import~ : Bool = false,
) -> Unit raise {
  let prepared = client_composed_whole_sibling_test_program(
    project_second_model=true,
    later_source~,
    fanout_first_import~,
  )
  let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
  let plans = occurrences.map(occurrence => {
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
  let compilation = issue_prepared_client_multi_infer_compilation(
    prepared,
    plans,
    run_materials_manifests(),
    run_materials_limits().sequence,
    1000,
    1000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "fixture", "whole-ordinary-unit", "2026-11-12T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = prepare_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "whole-unit",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let left = mixed_whole_infer_capture(prepared, 0, Ref(true))
  let right = mixed_whole_infer_capture(prepared, 1, Ref(true))
  let first : ClientInferSourceReceipt = {
    source: left.0,
    identity: left.1,
    original: Whole(left.2),
    logical: left.3,
    evidence: left.4,
  }
  let second : ClientInferSourceReceipt = {
    source: right.0,
    identity: right.1,
    original: Whole(right.2),
    logical: right.3,
    evidence: right.4,
  }
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 32,
    holdings: 32,
    transfer_bytes: 2000000L,
    retained_bytes: 200000000L,
    execution_bytes: 268435456L,
  }).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 1000000L, 1000000L).unwrap()
  let scope = begin_client_model_read_scope(
    compiled,
    definition,
    plans[0],
    ledger,
    bootstrap,
    32,
    32,
    8,
  ).unwrap()
  let acquisitions = [left.2, right.2]
  if later_source is Some(_) {
    acquisitions.push(
      prepare_client_source_acquisition(prepared, 3, 0).unwrap(),
    )
  }
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  assert_eq(
    client_direct_acquisition_occurrence_count(direct),
    acquisitions.length(),
  )
  let sequence = run_materials_limits().sequence
  let reads = acquisitions.mapi((slot, acquisition) => {
    let (_, _, task) = client_direct_acquisition_occurrence_at(direct, slot).unwrap()
    let assessment = @planning.assess_checked_source_pushdown(
      WholeInputRoute(acquisition),
      @strategy.graph_task_owner(prepared.graph, task).unwrap(),
      None,
      {
        work: 1000000,
        bindings: sequence.max_bindings,
        name_bytes: sequence.max_name_bytes,
        expression: sequence.expressions,
      },
    ).unwrap()
    @strategy_view.OriginalRead(acquisition, assessment)
  })
  let graph = plan_client_source_decisions(direct, reads[:], 1000000)
    .unwrap()
    .bind()
    .unwrap()
  let run = @strategy.open_pending_source_inputs_dag(graph, ledger).unwrap()
  let decisions = graph.bound_source_decisions().unwrap()
  let sources = admit_client_infer_source_receipts(
    occurrences[0],
    decisions,
    { 0: first, 1: second },
    client_request_authority_scope_cid(request),
    "2026-11-12T00:00:00.000Z",
    "2026-11-12T00:00:02.000Z",
  ).unwrap()
  for slot, source in [left.0, right.0] {
    let (ordinal, decision) = decisions.direct_entry(slot).unwrap()
    guard decision.delivery is @strategy_view.Supply([port]) else {
      fail("the fixture must retain the checked Whole receiving port")
    }
    @strategy.complete_planned_captured_source(
      run,
      port.consumer,
      ordinal,
      source,
      order_residual=None,
    ).unwrap()
  }
  let later_task = if later_source is Some(_) {
    let (ordinal, decision) = decisions.direct_entry(2).unwrap()
    assert_eq(
      decision.occurrence_address(),
      @strategy_view.DirectInput(stage=3, input=0),
    )
    let task = @strategy.graph_stage_operation_task(graph, 3, 0).unwrap()
    assert_true(
      graph
      .task_source_decisions(task)
      .unwrap()
      .iter()
      .any(value => value == ordinal),
    )
    assert_false(
      @strategy.captured_task_has_prepared_supplied_input(run, task, 0),
    )
    Some(task)
  } else {
    None
  }
  let fragment = Some(product_test_fragment_wire())
  let ordered = Some(compiler_registered_ordered_wire())
  assert_true(client_infer_composed_whole_sources_match_run(sources, run))
  assert_false(
    client_infer_composed_whole_sources_match_run(
      sources,
      run,
      after_completion=true,
    ),
  )
  let contracts = @local_query_time.prepare_installed_sequence_contracts(
    compiler_registered_body_wire(),
    compiler_registered_values_wire(),
    fragment,
    ordered,
  ).unwrap()
  let sequences = @local_query_time.prepare_client_local_sequences(
    prepared,
    contracts,
    compiler_registered_values_wire(),
    fragment,
    ordered,
  ).unwrap()
  assert_eq(sequences.length(), @strategy.graph_task_count(graph))
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let execution = string_try_number_execution_limits()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let row : @execution.RetainedRowDecodeLimits = {
    max_bytes: 1024,
    max_nodes: 32,
    max_depth: 6,
    max_text_bytes: 1024,
  }
  // The fixture executes the relational producer and the Result receivers.
  // Register the two exact Model intervals for preparation, while leaving
  // their input and publication checks on the original captured Run.
  let model_starts = Ref(0)
  let model_capacity = @execution.execution_capacity(0L, 0L)
  let model_providers = occurrences.map(occurrence => {
    @local.managed_provider_with_inputs(
      sequence => client_infer_boundary_sequence_matches(occurrence, sequence),
      _ => model_capacity,
      (_, _, _, _, _) => {
        model_starts.val += 1
        Err(@connector.ComputeUnsupported)
      },
    )
  })
  let installed = @local_driver.configure_local_compute(
    @host_driver.open_dispatch_driver(run),
    registry,
    registration,
    {
      sequences,
      managed_providers: model_providers,
      managed_capacity: {
        contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
        max_rows: 100,
        max_value_bytes: 10000,
        common_fragment: None,
      },
      execution,
      measurement: {
        max_work: 10000,
        max_bytes: 20000,
        max_nodes: 10000,
        max_depth: 20,
      },
      max_work: 100000,
    },
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: execution.rows.input_values,
      wire,
      row,
      max_batch_bytes: 256,
    },
    None,
  ).unwrap()
  let owner = @strategy.graph_task_owner(graph, 0).unwrap()
  let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed,
      [
        @local_driver.local_managed_supplied_relation_input(),
        @local_driver.local_managed_supplied_relation_input(),
      ],
      @execution.process_managed_obligations(owner),
      0L,
    )
    .unwrap()
    .unwrap()
  @strategy.select_captured_managed_registration(run, 0, registration).unwrap()
  let operations = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
  (operations.execute)().unwrap()
  let producer_available = Ref(true)
  (operations.prepare_finalization)(0, operations.storage_bytes, () => {
    producer_available.val
  }).unwrap()
  for _ in 0..<100 {
    if (operations.advance_finalization)(64).unwrap().complete {
      break
    }
  }
  assert_true((operations.settle)().unwrap() is InputsReturned)
  let completed = (operations.complete)(0, operations.storage_bytes, () => {
    producer_available.val
  }).unwrap()
  assert_eq((operations.output_rows)(), 1)
  let results = @strategy.pin_captured_completed_unit_results(run, 0, 1, 2).unwrap()
  assert_true(
    client_model_read_scope_live(scope, compiled, definition, plans[0]),
  )
  assert_false(client_infer_composed_whole_sources_match_run(sources, run))
  assert_true(
    client_infer_composed_whole_sources_match_run(
      sources,
      run,
      after_completion=true,
    ),
  )
  assert_true(
    client_whole_local_unit_owners_match(scope, definition, run, 0, results),
  )
  fn issue(receipts) {
    prepare_client_whole_local_unit_invocation(
      scope,
      definition,
      request,
      run,
      results,
      Some((receipts, ("2026-11-12T00:00:00.000Z", "2026-11-12T00:00:02.000Z"))),
      0,
      65536,
      8192,
      64,
      count => count == 2,
      (label, geometry) => label == "local_computation" && geometry.bytes > 0,
      imports=[],
    )
  }
  assert_true(issue({ 0: first }) is Err(ForeignCapturedInput))
  assert_true(issue({ 0: first, 1: first }) is Err(ForeignCapturedInput))
  let invocation = match issue({ 0: first, 1: second }) {
    Ok(value) => value
    Err(issue) => fail("Whole producer Invocation: " + @debug.to_string(issue))
  }
  assert_true(
    client_whole_local_unit_invocation_matches(
      invocation, compiled, definition, request, run,
    ),
  )
  let retention = @publication.seal_publication_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\",\"retention_contract_cid\":\"sha256:" +
    "8".repeat(64) +
    "\",\"effective_data_policy_cid\":\"sha256:" +
    "7".repeat(64) +
    "\",\"available_until\":\"2099-01-01T00:00:00.000Z\",\"delete_by\":\"2099-01-02T00:00:00.000Z\",\"extension_ceiling_at\":\"2099-01-03T00:00:00.000Z\",\"metadata_retention_policy_cid\":\"sha256:" +
    "9".repeat(64) +
    "\",\"metadata_delete_by\":\"2099-01-04T00:00:00.000Z\",\"clock_contract_cid\":\"sha256:" +
    "a".repeat(64) +
    "\"}",
    65536,
    8192,
    64,
  ).unwrap()
  let unit = match
    prepare_client_whole_local_unit_publication(
      invocation,
      retention,
      65536,
      8192,
      64,
      count => count == 2,
      (_, geometry) => geometry.bytes > 0,
    ) {
    Ok(value) => value
    Err(issue) =>
      fail("Whole producer Source metadata: " + @debug.to_string(issue))
  }
  let borrow = @strategy.captured_completed_unit_result_at(results, 0).unwrap()
  let bridge = @execution.prepare_managed_publication_bridge(
    completed,
    (operations.material)().unwrap(),
    10,
    execution.rows.input_values,
    100,
    10000,
  ).unwrap()
  let original_row = (operations.output_row)(0).unwrap()
  @execution.append_managed_publication_bridge_wire(bridge, original_row, row).unwrap()
  let output = @execution.finish_managed_publication_bridge(bridge).unwrap()
  let preparation = @execution.start_completed_result_relation_export(
    output,
    @strategy.captured_any_result_borrow_occurrence(borrow),
    {
      max_fields: 10,
      max_mapping_work: 100,
      max_order_work: 100,
      max_workspace_entries: 100,
    },
    10,
    execution.rows.input_values,
    wire,
    wire,
    { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    256,
  ).unwrap()
  for _ in 0..<100 {
    if @execution.advance_completed_result_relation_export(preparation, 64).unwrap().0 {
      break
    }
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
    preparation,
  ).unwrap()
  assert_eq(
    @execution.next_completed_output_export(stream).unwrap(),
    Some("[{\"amount\":7,\"id\":1}"),
  )
  assert_true(@execution.next_completed_output_export(stream).unwrap() is None)
  let (receipt, tail) = @execution.finish_completed_relation_export(stream).unwrap()
  assert_eq(tail, "]")
  let handoff = @strategy.prepare_captured_completed_unit_result_handoff(
    results,
    0,
    @strategy.ResidentUnitResultExport(completed, bridge),
    preparation,
    receipt,
  ).unwrap()
  let unexpected_funding = Ref(0)
  assert_true(
    issue_client_whole_local_result_artifact(
      unit,
      1,
      handoff,
      100000,
      65536,
      8192,
      64,
      () => {
        unexpected_funding.val += 1
        false
      },
      (_, _) => false,
    )
    is Err(ForeignExport),
  )
  let artifact = issue_client_whole_local_result_artifact(
    unit,
    0,
    handoff,
    100000,
    65536,
    8192,
    64,
    () => true,
    (_, geometry) => geometry.bytes > 0,
  ).unwrap()
  assert_true(physical_equal(artifact.export_receipt, receipt))
  let (checked_port, _) = @strategy.captured_completed_unit_result_export_original(
    handoff, results, 0,
  ).unwrap()
  let (producer_policy, _) = @checked.prepare_local_result_source_policy(
    @strategy.graph_program(prepared.graph),
    0,
    checked_port,
    100000,
    65536,
    8192,
    64,
  ).unwrap()
  assert_true(
    @publication.publication_contract_json(artifact.artifact).contains(
      "\"effective_data_policy_cid\":\"" + producer_policy.cid + "\"",
    ),
  )
  assert_true(
    prepared_client_publication_data_policy_cid(prepared) !=
    Some(producer_policy.cid),
  )
  assert_true(
    @publication.result_retention_bounds_equal(artifact.retention, retention),
  )
  assert_true(
    @publication.publication_contract_identity(artifact.retention) !=
    @publication.publication_contract_identity(retention),
  )
  assert_true(
    issue_client_whole_local_result_manifest(
      unit,
      [],
      65536,
      8192,
      64,
      _ => {
        unexpected_funding.val += 1
        false
      },
      _ => false,
    )
    is Err(IncompleteResults),
  )
  assert_eq(unexpected_funding.val, 0)
  let manifest = issue_client_whole_local_result_manifest(
    unit,
    [artifact],
    65536,
    8192,
    64,
    count => count == 1,
    geometry => geometry.bytes > 0,
  ).unwrap()
  assert_true(client_whole_local_result_manifest_matches(manifest, artifact))
  assert_true(
    client_whole_local_result_manifest_json(manifest).contains(
      "\"rows\":\"" + client_whole_local_result_artifact_cid(artifact) + "\"",
    ),
  )
  let manifest_preimage = "{\"local_invocation_cid\":\"" +
    invocation.cid +
    "\",\"results\":{\"rows\":\"" +
    client_whole_local_result_artifact_cid(artifact) +
    "\"},\"unit_definition_cid\":\"" +
    invocation.unit_definition_cid +
    "\",\"version\":\"actql-local-result-manifest/0.1\"}"
  assert_eq(
    client_whole_local_result_manifest_cid(manifest),
    "sha256:" + @sha.text_hex(manifest_preimage).unwrap(),
  )
  let occurrence = occurrences[0]
  let sibling = occurrences[1]
  let plan = plans[0]
  let original = occurrence.input.provenance
  let imported_edge = original.result_imports()[0]
  let sibling_edge = sibling.input.provenance.result_imports()[0]
  assert_eq(original.result_imports().length(), 1)
  assert_eq(imported_edge.ordinal, 0)
  assert_true(physical_equal(imported_edge.port, checked_port))
  assert_true(physical_equal(sibling_edge.port, checked_port))
  assert_true(imported_edge.edge_index != sibling_edge.edge_index)
  let receiver = @strategy.data_edge_consumer(imported_edge.receiver)
  let sibling_receiver = @strategy.data_edge_consumer(sibling_edge.receiver)
  assert_true(receiver != occurrence.task)
  assert_true(sibling_receiver != sibling.task)
  let run_graph = @strategy.captured_dag_graph(run)
  let first_export = whole_fixture_result_index(
    run_graph,
    occurrence.stage,
    "a",
  )
  let sibling_export = whole_fixture_result_index(run_graph, sibling.stage, "b")
  let sibling_result_task = @strategy.graph_result_task(
    run_graph, sibling_export,
  ).unwrap()
  assert_eq(
    @strategy.graph_task_unit_index(run_graph, sibling_result_task),
    Some(sibling.stage),
  )
  assert_true(sibling_result_task > sibling.task)
  let sibling_consumes_model = for
    index in 0..<@strategy.graph_data_count(run_graph) {
    let edge = @strategy.graph_data_at(run_graph, index).unwrap()
    if @strategy.data_edge_producer(edge) == sibling.task &&
      @strategy.data_edge_consumer(edge) == sibling_result_task &&
      @strategy.data_edge_target(edge) == @pipeline.Step(sibling.step) {
      break true
    }
  } nobreak {
    false
  }
  assert_true(sibling_consumes_model)
  assert_eq(
    @strategy.graph_task_unit_index(run_graph, receiver),
    Some(occurrence.stage),
  )
  assert_eq(
    @strategy.graph_task_unit_index(run_graph, sibling_receiver),
    Some(sibling.stage),
  )
  assert_true(
    @strategy.retain_captured_completed_unit_result_input(
      handoff,
      sibling_edge.edge_index,
      10000,
      20000,
    )
    is Err(_),
  )
  let fanout = []
  let fanout_outputs = []
  if fanout_first_import {
    for step in 0..<2 {
      let task = @strategy.graph_stage_operation_task(
        run_graph,
        occurrence.stage,
        step,
      ).unwrap()
      assert_eq(@strategy.next_captured_task(run), Some(task))
      assert_true(task != receiver)
      let edge = client_whole_unit_result_import_edge(run, task, 0).unwrap()
      assert_true(edge != imported_edge.edge_index)
      assert_true(
        physical_equal(
          @strategy_view.graph_result_input_port(run_graph, edge)
          .unwrap()
          .unwrap(),
          checked_port,
        ),
      )
      let (_, read) = @strategy.retain_captured_completed_unit_result_input(
        handoff, edge, 10000, 20000,
      ).unwrap()
      fanout.push(
        prepare_client_whole_unit_result_input(
          task, 0, artifact, manifest, read,
        ).unwrap(),
      )
      let (projection, _, available) = finish_whole_fixture_import_task(
        run, installed, registration, task,
      )
      assert_eq((projection.output_rows)(), 1)
      fanout_outputs.push((task, projection, available))
    }
    assert_true(fanout[0].edge != fanout[1].edge)
    assert_false(physical_equal(fanout[0].read, fanout[1].read))
  }
  let (_, current_read) = @strategy.retain_captured_completed_unit_result_input(
    handoff,
    imported_edge.edge_index,
    10000,
    20000,
  ).unwrap()
  if later_task is Some(task) {
    assert_false(@strategy.captured_task_completed(run, task))
    assert_false(
      @strategy.captured_task_has_prepared_supplied_input(run, task, 0),
    )
  }
  let imported = prepare_client_whole_unit_result_input(
    receiver, 0, artifact, manifest, current_read,
  ).unwrap()
  assert_eq(imported.edge, imported_edge.edge_index)
  assert_true(physical_equal(imported.interface, imported_edge.interface))
  assert_true(
    prepare_client_whole_unit_result_input(
      receiver, 1, artifact, manifest, current_read,
    )
    is None,
  )
  assert_true(
    prepare_client_whole_unit_result_input(
      sibling_receiver, 0, artifact, manifest, current_read,
    )
    is None,
  )
  assert_true(
    prepare_client_whole_unit_result_input(
      receiver,
      0,
      { ..artifact, },
      manifest,
      current_read,
    )
    is None,
  )
  let rebound = @execution.rebind_producer_representation(
    current_read,
    @strategy.captured_completed_unit_result_input_original(handoff).unwrap(),
  ).unwrap()
  assert_true(@execution.producer_read_same_binding(current_read, rebound))
  assert_true(
    prepare_client_whole_unit_result_input(
      receiver, 0, artifact, manifest, rebound,
    )
    is None,
  )
  assert_true(
    retain_client_infer_whole_result_reader(sibling, imported) is None,
  )

  // ASSERT owns the imported Reader. INFER takes only ASSERT's exact completed output.
  let (assertion, assertion_completed, assertion_available) = finish_whole_fixture_import_task(
    run, installed, registration, receiver,
  )
  if fanout_first_import {
    fanout.push(imported)
    for input in fanout {
      assert_true(
        @strategy.captured_completed_unit_result_input_retained(
          handoff,
          input.edge,
          input.read,
        ),
      )
    }
    let evidence = fanout.copy()
    assert_true(coalesce_client_whole_unit_result_inputs(evidence))
    assert_eq(evidence.length(), 1)
    assert_true(physical_equal(evidence[0].artifact, artifact))
    assert_true(physical_equal(evidence[0].manifest, manifest))
    assert_true(physical_equal(evidence[0].interface, imported.interface))
    assert_eq(evidence[0].edge, imported.edge)
    assert_false(
      coalesce_client_whole_unit_result_inputs([
        imported,
        { ..fanout[0], artifact: { ..artifact, }, },
      ]),
    )
    assert_false(
      coalesce_client_whole_unit_result_inputs([
        imported,
        { ..fanout[0], manifest: { ..manifest, }, },
      ]),
    )
  }
  assert_eq((assertion.output_rows)(), 1)
  let assertion_bridge = @execution.prepare_managed_publication_bridge(
    assertion_completed,
    (assertion.material)().unwrap(),
    10,
    execution.rows.input_values,
    100,
    10000,
  ).unwrap()
  @execution.append_managed_publication_bridge_wire(
    assertion_bridge,
    (assertion.output_row)(0).unwrap(),
    row,
  ).unwrap()
  let assertion_output = @execution.finish_managed_publication_bridge(
    assertion_bridge,
  ).unwrap()
  let operand_edge = original.operand_edge(run_graph, occurrence.task).unwrap()
  let operand = @strategy.graph_data_at(run_graph, operand_edge).unwrap()
  assert_eq(@strategy.data_edge_producer(operand), receiver)
  let model_read = @strategy.captured_task_input(
    run,
    occurrence.task,
    10000,
    20000,
    input_index=@strategy.data_edge_input(operand),
    data_index=operand_edge,
    borrow_managed=Some(task => {
      if task == receiver {
        Some((assertion_completed, assertion_output))
      } else {
        None
      }
    }),
  ).unwrap()
  let reader_original = retain_client_infer_whole_result_reader(
    occurrence, imported,
  ).unwrap()
  assert_true(client_infer_whole_result_reader_retained(reader_original))
  assert_true(
    client_infer_whole_result_sources_match(
      artifact,
      manifest,
      reader_original,
      Some(sources),
    ),
  )
  let aliases = []
  for (slot, name) in sources.ports {
    aliases.push((slot, name))
    aliases.push((slot, name + "_alias"))
  }
  let aliased_sources = { ..sources, ports: aliases, }
  assert_true(
    client_infer_whole_result_sources_match(
      artifact,
      manifest,
      reader_original,
      Some(aliased_sources),
    ),
  )
  let left_aliases = aliases.filter(port => port.0 == 0)
  assert_false(
    client_infer_whole_result_sources_match(
      artifact,
      manifest,
      reader_original,
      Some({ ..aliased_sources, ports: left_aliases, }),
    ),
  )
  let only_left : Map[Int32, ClientInferSourceInput] = Map([])
  only_left[0] = sources.inputs[0]
  assert_false(
    client_infer_whole_result_sources_match(
      artifact,
      manifest,
      reader_original,
      Some({ ..aliased_sources, inputs: only_left, }),
    ),
  )
  let swapped : Map[Int32, ClientInferSourceInput] = Map([])
  swapped[0] = sources.inputs[1]
  swapped[1] = sources.inputs[0]
  assert_false(
    client_infer_whole_result_sources_match(
      artifact,
      manifest,
      reader_original,
      Some({ ..aliased_sources, inputs: swapped, }),
    ),
  )
  let (prefix, suffix) = @local_query_time.select_installed_model_component(
    sequences[occurrence.task],
    occurrence,
  ).unwrap()
  assert_true(suffix is None)
  let child = @local_query_time.start_client_composed_infer_input(
    occurrence,
    prefix,
    [@local.managed_provider_relation_input(model_read)],
    execution,
    { max_work: 100000, max_bytes: 20000, max_nodes: 10000, max_depth: 20, },
    {
      max_items: 100,
      max_work: 100000,
      max_frames: 100,
      max_workspace_slots: 10000,
      values: { max_nodes: 10000, max_depth: 64, max_text_bytes: 20000, },
      logical: {
        max_input_rows: 100L,
        max_value_bytes: 20000L,
        max_live_value_bytes: 100000L,
        max_work: 100000L,
      },
    },
  ).unwrap()
  let prepared_rows = for _ in 0..<1000 {
    match @local_query_time.advance_client_infer_input(child, 32).unwrap() {
      @local_query_time.Complete(rows, ..) => break rows
      @local_query_time.Continue(..) => ()
      _ => fail("original Whole Model operand")
    }
  } nobreak {
    fail("original Whole Model operand did not complete")
  }
  guard @execution.prepared_infer_rows_producer_read(prepared_rows)
    is Some(mapped_read) else {
    fail("missing original Model operand")
  }
  assert_true(physical_equal(mapped_read, model_read))
  assert_true(
    client_infer_whole_result_matches_mapped_input(
      reader_original, occurrence, prepared_rows,
    ),
  )
  assert_false(
    client_infer_whole_result_matches_mapped_input(
      reader_original, sibling, prepared_rows,
    ),
  )
  assert_false(
    client_infer_whole_result_matches_mapped_input(
      { ..reader_original, edge: -1, },
      occurrence,
      prepared_rows,
    ),
  )
  let input = @local_query_time.client_infer_completed_input(child).unwrap()
  assert_true(
    prepare_client_infer_retained_whole_result_artifact_input(
      occurrence,
      plan,
      0,
      @strategy.captured_completed_unit_result_input_original(handoff).unwrap(),
      artifact,
      manifest,
      reader_original,
    )
    is Err(ForeignInput),
  )
  let original = prepare_client_infer_retained_whole_result_artifact_input(
    occurrence, plan, 0, input, artifact, manifest, reader_original,
  ).unwrap()
  assert_eq(
    client_infer_result_artifact_input_binding(original, occurrence, input).unwrap(),
    ("rows", client_whole_local_result_artifact_cid(artifact)),
  )
  assert_true(
    client_infer_result_artifact_input_binding(original, sibling, input)
    is Err(ForeignInput),
  )
  let scan = @execution.start_completed_relation_identity_scan(
    input,
    10,
    execution.rows.input_values,
    wire,
    wire,
    { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    1000000,
    100000,
    incremental_metadata=true,
  ).unwrap()
  for _ in 0..<1000 {
    if @execution.advance_completed_relation_identity_scan(scan, 32).unwrap().0 {
      break
    }
  }
  let model_receipt = @execution.finish_completed_relation_identity_scan(scan).unwrap()
  assert_true(
    issue_client_infer_occurrence_call_scope(
      occurrence,
      plan,
      input,
      model_receipt,
      100000,
      10000,
      100,
      result_inputs=[original],
    )
    is Err(ForeignInput),
  )
  let call_scope = issue_client_infer_occurrence_call_scope(
    occurrence,
    plan,
    input,
    model_receipt,
    100000,
    10000,
    100,
    sources=Some(sources),
    result_inputs=[original],
  ).unwrap()
  assert_true(
    client_infer_call_scope_matches_whole_result_reader(
      call_scope, reader_original,
    ),
  )
  call_scope.result_inputs[0] = { ..original, }
  assert_false(client_infer_result_input_inventory_current(call_scope))
  assert_false(
    client_infer_call_scope_matches_whole_result_reader(
      call_scope, reader_original,
    ),
  )
  call_scope.result_inputs[0] = original
  let first_observation = call_scope.sources[0]
  call_scope.sources[0] = call_scope.sources[1]
  assert_false(client_infer_call_scope_generation_available(call_scope))
  call_scope.sources[0] = first_observation
  assert_true(client_infer_call_scope_generation_available(call_scope))
  whole_model_recorded_outcome_control(
    compiled,
    definition,
    call_scope,
    prepared_rows,
    sequences[occurrence.task],
    model_receipt,
    execution,
    wire,
    (
      @strategy.graph_result_occurrence(run_graph, first_export).unwrap(),
      @strategy.graph_result_occurrence(run_graph, sibling_export).unwrap(),
    ),
  )
  assert_eq(call_scope.sources.length(), 2)
  for source_index in 0..<2 {
    assert_true(
      physical_equal(
        call_scope.sources[source_index],
        sources.inputs[source_index].observation,
      ),
    )
  }
  let program = @strategy.graph_program(prepared.graph)
  let key_extent : Ref[(Int32, Int32)?] = Ref(None)
  let observes = issue_original_scope_result_import_observations(
    program,
    call_scope,
    WholeScope(run, request, definition),
    65536,
    8192,
    64,
    before_body=Some((label, geometry, source) => {
      guard source is MeasuredKeys(keys, largest) else { return false }
      key_extent.val = Some((keys, largest))
      label == "result_import_observation" && geometry.bytes > 0
    }),
  ).unwrap()
  assert_eq(observes.length(), 1)
  assert_true(physical_equal(observes[0].input, original))
  let (_, keys, largest) = @source.preflight_json_source_with_key_extent(
    observes[0].wire,
    { max_input_bytes: 65536, max_nodes: 8192, max_depth: 64, },
  ).unwrap()
  assert_eq(key_extent.val, Some((keys, largest)))
  assert_true(largest > 0 && keys < @utf8.encode(observes[0].wire).length())
  let imported = [(original.interface, artifact, manifest)]
  let derived = client_whole_model_import_relations(imported, 65536, 8192, 64, (
    label,
    shape,
  ) => label == "acquisition_relation" && shape.bytes > 0).unwrap()
  assert_eq(derived.length(), 1)
  assert_true(physical_equal(derived[0].0, artifact.scope.unwrap()))
  let relation = @publication.publication_contract_json(derived[0].1)
  assert_true(relation.contains("\"kind\":\"derivation\""))
  assert_true(relation.contains("\"actual_row_count\":1"))
  assert_true(
    relation.contains(
      "\"effective_data_policy_cid\":\"" + producer_policy.cid + "\"",
    ),
  )
  assert_true(
    relation.contains(
      "\"effective_retention_policy_cid\":\"" +
      @publication.publication_contract_identity(artifact.retention) +
      "\"",
    ),
  )
  assert_true(
    client_whole_model_import_relations(
      [(original.interface, { ..artifact, }, manifest)],
      65536,
      8192,
      64,
      (_, _) => false,
    )
    is Err(Invocation(ForeignResultImport)),
  )
  fn modeled_policy(unit : Int32, result : Int32) raise {
    let selected = @strategy.graph_result_occurrence(run_graph, result).unwrap()
    let port = @execution.managed_result_occurrence_port(selected)
    @checked.prepare_local_result_source_policy(
      program, unit, port, 100000, 65536, 8192, 64,
    ).unwrap()
  }
  let (policy, remaining_work) = modeled_policy(occurrence.stage, first_export)
  assert_eq(
    client_whole_local_imported_result_policy(
      Some(call_scope),
      occurrence.stage,
      sources.inputs,
      imported,
      policy,
      program,
      remaining_work,
    ).unwrap(),
    (policy.cid, true),
  )
  // This Unit has no direct Source slot. The exact imported Result proves
  // both upstream Source observations through the original Artifact.
  assert_eq(@checked.publication_policy_source_count(policy), 2)
  assert_eq(@checked.publication_policy_import_count(policy), 1)
  assert_eq(
    client_whole_local_imported_result_policy(
      Some(call_scope),
      occurrence.stage,
      Map([]),
      imported,
      policy,
      program,
      2,
    ).unwrap(),
    (policy.cid, true),
  )
  assert_true(
    client_whole_local_imported_result_policy(
      Some(call_scope),
      occurrence.stage,
      Map([]),
      imported,
      policy,
      program,
      1,
    )
    is Err(ForeignDefinition),
  )
  assert_true(
    client_whole_local_imported_result_policy(
      Some(call_scope),
      occurrence.stage,
      Map([]),
      [],
      policy,
      program,
      remaining_work,
    )
    is Err(ForeignDefinition),
  )
  assert_true(
    client_whole_local_imported_result_policy(
      Some(call_scope),
      occurrence.stage,
      Map([]),
      [(sibling_edge.interface, artifact, manifest)],
      policy,
      program,
      remaining_work,
    )
    is Err(ForeignDefinition),
  )
  let foreign_definition = {
    ..artifact,
    invocation: {
      ..artifact.invocation,
      unit_definition_cid: @checked.unit_definition_cid(
        program,
        occurrence.stage,
      ).unwrap(),
    },
  }
  assert_true(
    client_whole_local_imported_result_policy(
      Some(call_scope),
      occurrence.stage,
      Map([]),
      [(original.interface, foreign_definition, manifest)],
      policy,
      program,
      remaining_work,
    )
    is Err(ForeignDefinition),
  )
  assert_true(
    client_whole_local_imported_result_policy(
      Some(call_scope),
      occurrence.stage,
      sources.inputs,
      imported,
      modeled_policy(sibling.stage, sibling_export).0,
      program,
      remaining_work,
    )
    is Err(ForeignDefinition),
  )
  let preimage = "{\"consumer_unit_definition_cid\":\"" +
    call_scope.unit_definition_cid +
    "\",\"import_interface_cid\":\"" +
    original.interface.cid +
    "\",\"input_name\":\"rows\",\"producer_local_manifest_cid\":\"" +
    manifest.cid +
    "\",\"result_artifact_cid\":\"" +
    client_whole_local_result_artifact_cid(artifact) +
    "\",\"version\":\"actql-result-import-observation/0.1\"}"
  assert_eq(observes[0].cid, "sha256:" + @sha.text_hex(preimage).unwrap())
  assert_eq(
    observes[0].wire,
    preimage.replace(
      old=",\"version\":",
      new=",\"self_cid\":\"" + observes[0].cid + "\",\"version\":",
    ),
  )
  let funding = Ref(0)
  let equal_foreign = prepare_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "whole-unit",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  assert_eq(equal_foreign, request)
  assert_true(
    issue_original_scope_result_import_observations(
      program,
      call_scope,
      WholeScope(run, equal_foreign, definition),
      65536,
      8192,
      64,
      before_body=Some((_, _, _) => {
        funding.val += 1
        true
      }),
    )
    is Err(ForeignResultImport),
  )
  assert_eq(funding.val, 0)
  assert_true(
    issue_original_scope_result_import_observations(
      program,
      call_scope,
      WholeScope(run, request, definition),
      65536,
      8192,
      64,
      before_body=Some((_, _, _) => {
        funding.val += 1
        call_scope.result_inputs.clear()
        true
      }),
    )
    is Err(ForeignResultImport),
  )
  assert_eq(funding.val, 1)
  call_scope.result_inputs.push(original)
  let snapshot = client_infer_call_scope_snapshot(call_scope).unwrap()
  let retained = Ref(true)
  let saved = read_client_infer_saved_call_scope(
    compiled,
    definition,
    occurrence,
    plan,
    snapshot,
    client_request_authority_scope_cid(request),
    () => retained.val,
  ).unwrap()
  assert_eq(saved.result_inputs, [
    ("rows", client_whole_local_result_artifact_cid(artifact), manifest.cid),
  ])
  let rebind = restore_whole_result_artifact_input(
    saved, input, 0, artifact, manifest, reader_original,
  ).unwrap()
  check_restored_result_port_owner(
    saved,
    snapshot,
    client_request_authority_scope_cid(request),
    model_receipt,
    Some(sources),
    original,
    rebind,
  )
  let restored = restore_client_infer_call_scope(
    saved,
    input,
    model_receipt,
    sources=Some(sources),
    result_inputs=[rebind],
  ).unwrap()
  assert_true(saved_model_imported_scope_matches(compiled, restored, saved))
  assert_eq(client_infer_call_scope_snapshot(restored).unwrap(), snapshot)
  assert_true(
    client_infer_call_scope_matches_whole_result_reader(
      restored, reader_original,
    ),
  )
  assert_true(claim_original_whole_model_terminal(restored) is Ok(Some(_)))
  assert_true(
    claim_original_whole_model_terminal(restored) is Err(ForeignInput),
  )
  assert_true(
    restore_whole_result_artifact_input(
      saved, input, 1, artifact, manifest, reader_original,
    )
    is Err(ForeignInput),
  )
  assert_true(
    restore_whole_result_artifact_input(saved, input, 0, artifact, manifest, {
      ..reader_original,
      occurrence: sibling,
    })
    is Err(ForeignInput),
  )
  assert_true(
    restore_client_infer_call_scope(
      saved,
      input,
      model_receipt,
      sources=Some(sources),
    )
    is Err(ForeignInput),
  )
  assert_true(
    restore_client_infer_call_scope(
      saved,
      input,
      model_receipt,
      sources=Some(swap_infer_source_receipt_slots(sources)),
      result_inputs=[rebind],
    )
    is Err(ForeignInput),
  )
  let snapshot_value = parse_plan_identity_value(snapshot, 1000000, 100000, 100).unwrap()
  let empty_sources = parse_plan_identity_value("[]", 10, 10, 10).unwrap()
  let without_sources = @canonical.object_with_replaced_fields(snapshot_value, [
    ("sources", empty_sources),
  ]).unwrap()
  let missing = read_client_infer_saved_call_scope(
    compiled,
    definition,
    occurrence,
    plan,
    @canonical.stringify_value(without_sources, 1000000, 100000, 100),
    client_request_authority_scope_cid(request),
    () => retained.val,
  ).unwrap()
  let missing_port = restore_whole_result_artifact_input(
    missing, input, 0, artifact, manifest, reader_original,
  ).unwrap()
  assert_false(missing_port.matches_producer_sources(None))
  assert_true(
    restore_client_infer_call_scope(missing, input, model_receipt, result_inputs=[
      missing_port,
    ])
    is Err(ForeignInput),
  )
  retained.val = false
  assert_true(client_infer_call_scope_snapshot(restored) is Err(ForeignInput))
  assert_false(saved_model_imported_scope_matches(compiled, restored, saved))
  @execution.cancel_completed_relation_export_receipt(model_receipt)
  assert_true(@local_query_time.cleanup_client_infer_input(child).unwrap())
  @execution.cancel_completed_relation_export_receipt(receipt)
  assert_false(client_whole_local_result_manifest_matches(manifest, artifact))
  assert_false(client_infer_whole_result_reader_retained(reader_original))
  assert_true(@strategy.release_captured_completed_unit_results(results))
  @execution.close_managed_publication_bridge(bridge)
  producer_available.val = false
  (operations.close)()
  @execution.close_managed_publication_bridge(assertion_bridge)
  assertion_available.val = false
  (assertion.close)()
  for (_, projection, available) in fanout_outputs {
    available.val = false
    (projection.close)()
  }
  @strategy.stop_captured_dag(run)
  for (task, projection, _) in fanout_outputs {
    @strategy.close_captured_task_output(run, task)
    assert_true((projection.execution_stopped)())
    assert_true((projection.cleanup_refresh)())
  }
  for input in fanout {
    assert_false(
      @strategy.captured_completed_unit_result_input_retained(
        handoff,
        input.edge,
        input.read,
      ),
    )
  }
  @strategy.close_captured_task_output(run, receiver)
  assert_true((assertion.execution_stopped)())
  assert_true((assertion.cleanup_refresh)())
  @strategy.close_captured_task_output(run, 0)
  @strategy.refresh_captured_retention(run)
  assert_true((operations.execution_stopped)())
  assert_true((operations.cleanup_refresh)())
  assert_true(
    finish_client_model_read_scope(scope, compiled, definition, plans[0], true).unwrap(),
  )
  let settled_usage = @resources.ledger_usage(ledger)
  assert_eq(settled_usage.held_bytes, 0L)
  assert_eq(settled_usage.reserved_execution_bytes, 0L)
  assert_eq(settled_usage.reserved_retention_bytes, 0L)
  assert_eq(model_starts.val, 0)
}

///|
fn finish_whole_fixture_import_task(
  run : @strategy.CapturedDAG,
  installed : @local_driver.LocalDispatchModule,
  registration : @connector.CapabilityRegistration,
  task : Int32,
) -> (
  @local_driver.LocalManagedDispatchOperations[Int32],
  @execution.ManagedCompletedOutput[Int32],
  Ref[Bool],
) raise {
  let owner = @strategy.graph_task_owner(
    @strategy.captured_dag_graph(run),
    task,
  ).unwrap()
  let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed,
      [@local_driver.local_managed_captured_relation_input()],
      @execution.process_managed_obligations(owner),
      0L,
    )
    .unwrap()
    .unwrap()
  @strategy.select_captured_managed_registration(run, task, registration).unwrap()
  let operation = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
  (operation.execute)().unwrap()
  let available = Ref(true)
  let keep_available = () => available.val
  (operation.prepare_finalization)(
    task,
    operation.storage_bytes,
    keep_available,
  ).unwrap()
  for _ in 0..<100 {
    if (operation.advance_finalization)(64).unwrap().complete {
      break
    }
  }
  assert_true((operation.settle)().unwrap() is InputsReturned)
  let completed = (operation.complete)(
    task,
    operation.storage_bytes,
    keep_available,
  ).unwrap()
  (operation, completed, available)
}

///|
fn whole_fixture_result_index(
  graph : @strategy_view.CheckedDAG,
  unit : Int32,
  name : String,
) -> Int32 raise {
  let port = @strategy_view.checked_unit_result_port(graph, unit, "rows").unwrap()
  let matches = []
  for index in 0..<@strategy.graph_result_count(graph) {
    if @strategy.graph_result_name(graph, index) == Some(name) {
      matches.push(index)
    }
  }
  assert_eq(matches.length(), 1)
  let index = matches[0]
  let occurrence = @strategy.graph_result_occurrence(graph, index).unwrap()
  assert_true(
    physical_equal(@execution.managed_result_occurrence_port(occurrence), port),
  )
  index
}

///|
// The fixture uses real nominal typed completions at the checked Model port
// with explicitly admitted empty rows. It exercises the lower Read/Outcome
// handoff and receipt controls without invoking a provider.
fn whole_model_recorded_outcome_control(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  scope : ClientInferCallScope,
  rows : @execution.PreparedInferRows,
  sequence : @execution.GeneratedSequence,
  input_receipt : @execution.CompletedRelationExportReceipt,
  execution : @execution.SequenceExecutionLimits,
  wire : @execution.RowWireLimits,
  results : (
    @execution.ManagedResultOccurrence,
    @execution.ManagedResultOccurrence,
  ),
) -> Unit raise {
  let values = execution.rows.input_values
  let plan = scope.plan
  let occurrence = plan.occurrence
  let target = @pipeline.Step(occurrence.step)
  let step = @execution.select_generated_sequence_step(
    sequence,
    occurrence.step,
  ).unwrap()
  fn prepare_materialization() raise {
    let admitted = @execution.prepare_admitted_output(
      occurrence.preparation,
      target,
      10,
      values,
    ).unwrap()
    let materialization = @execution.start_admitted_output_preparation(
      admitted,
      0,
      10000,
      10000,
      (_, _) => None,
    ).unwrap()
    assert_true(
      @execution.advance_admitted_output_preparation(materialization, 1000).unwrap()
      is @execution.AdmittedOutputComplete(_, ..),
    )
    materialization
  }
  let materialization = prepare_materialization()
  let other_materialization = prepare_materialization()
  let live = Ref(true)
  let completion = @execution.generated_completion_preparation(step)
  let (independent, foreign_issuer) = @execution.prepare_infer_outcome_handoff(
    rows,
  )
  let foreign_port = @execution.prepare_bound_infer_outcome_port(
    foreign_issuer,
    completion,
    rows,
    other_materialization,
    () => live.val,
  ).unwrap()
  let foreign = @execution.complete_bound_infer_outcome_port(
    foreign_port, independent,
  ).unwrap()
  assert_true(scope.custody is PendingWholeOutcome)
  let terminal = claim_original_whole_model_terminal(scope).unwrap().unwrap()
  assert_eq(terminal.step, occurrence.step)
  assert_true(claim_original_whole_model_terminal(scope) is Err(ForeignInput))
  assert_false(
    record_original_whole_model_terminal(terminal, foreign, foreign, () => true),
  )
  assert_false(client_whole_model_outcome_matches(scope, input_receipt))
  let (read_scope, _, consumer) = client_resource_park_test_scope(
    compiled, definition, plan,
  )
  enter_client_model_read_consumer(consumer, compiled, definition, plan, 7L, 5L).unwrap()
  let (ledger, capacity, original) = handoff_original_provider_input_capacity(
    consumer, compiled, definition, plan, scope, rows, 7L, 5L,
  ).unwrap()
  let (owner, issuer) = original.unwrap()
  let usage = @resources.ledger_usage(ledger)
  assert_true(
    handoff_original_provider_input_capacity(
      consumer, compiled, definition, plan, scope, rows, 7L, 5L,
    )
    is Err(ForeignInput),
  )
  assert_eq(@resources.ledger_usage(ledger), usage)
  assert_true(scope.custody is ArmedWholeOutcome)
  assert_true(
    complete_original_whole_model_outcome(owner, foreign_port) is None,
  )
  assert_true(scope.custody is ArmedWholeOutcome)
  assert_eq(@resources.ledger_usage(ledger), usage)
  let selected : Ref[@execution.InferOutcomePort?] = Ref(None)
  let reentered : Ref[Bool?] = Ref(None)
  let port = @execution.prepare_bound_infer_outcome_port(
    issuer,
    completion,
    rows,
    materialization,
    () => {
      if reentered.val is None && selected.val is Some(port) {
        reentered.val = Some(false)
        reentered.val = Some(
          complete_original_whole_model_outcome(owner, port) is None,
        )
      }
      live.val
    },
  ).unwrap()
  assert_true(
    @execution.prepare_bound_infer_outcome_port(
      issuer,
      completion,
      rows,
      other_materialization,
      () => live.val,
    )
    is Err(@execution.ForeignOutput),
  )
  selected.val = Some(port)
  let output = complete_original_whole_model_outcome(owner, port).unwrap()
  assert_true(reentered.val == Some(true))
  selected.val = None
  assert_true(complete_original_whole_model_outcome(owner, port) is None)
  fn export_original(value) {
    let scan = @execution.start_completed_relation_identity_scan(
      value,
      10,
      values,
      wire,
      wire,
      { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
      1000000,
      100000,
      incremental_metadata=true,
    ).unwrap()
    while !@execution.advance_completed_relation_identity_scan(scan, 32).unwrap().0 {
      ()
    }
    @execution.finish_completed_relation_identity_scan(scan).unwrap()
  }
  let receipt = export_original(output)
  let different_receipt = export_original(foreign)
  assert_false(client_whole_model_terminal_matches(scope, receipt))
  assert_false(client_whole_model_terminal_output_matches(scope, output))
  assert_false(
    record_original_whole_model_terminal(terminal, output, foreign, () => true),
  )
  assert_false(
    record_original_whole_model_terminal(terminal, foreign, output, () => true),
  )
  assert_false(
    record_original_whole_model_terminal(terminal, output, output, () => false),
  )
  let original_import = scope.result_inputs[0]
  assert_false(
    record_original_whole_model_terminal(terminal, output, output, () => {
      scope.result_inputs[0] = { ..original_import, }
      true
    }),
  )
  scope.result_inputs[0] = original_import
  let entered = Ref(false)
  assert_true(
    record_original_whole_model_terminal(terminal, output, output, () => {
      entered.val = true
      !record_original_whole_model_terminal(terminal, output, output, () => true)
    }),
  )
  assert_true(entered.val)
  assert_true(client_whole_model_terminal_matches(scope, receipt))
  assert_true(client_whole_model_terminal_output_matches(scope, output))
  assert_false(client_whole_model_terminal_output_matches(scope, foreign))
  assert_false(client_whole_model_terminal_matches(scope, different_receipt))
  assert_false(
    record_original_whole_model_terminal(terminal, output, output, () => true),
  )
  let (result_port, sibling_result) = results
  assert_true(
    @execution.prepare_completed_result_relation_export(
      output,
      sibling_result,
      {
        max_fields: 10,
        max_mapping_work: 100,
        max_order_work: 100,
        max_workspace_entries: 100,
      },
      10,
      values,
      wire,
      wire,
      { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
      256,
    )
    is Err(ResultView(ForeignOccurrence)),
  )
  let view = @execution.prepare_completed_result_relation_export(
    output,
    result_port,
    {
      max_fields: 10,
      max_mapping_work: 100,
      max_order_work: 100,
      max_workspace_entries: 100,
    },
    10,
    values,
    wire,
    wire,
    { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    256,
  ).unwrap()
  while @execution.next_completed_output_export(view).unwrap() is Some(_) {
    ()
  }
  let (result_receipt, _) = @execution.finish_completed_relation_export(view).unwrap()
  assert_true(
    @execution.completed_relation_export_matches_output(result_receipt, output),
  )
  assert_false(client_whole_model_outcome_matches(scope, result_receipt))
  let logical = @execution.logical_relation_cid(
    @execution.completed_relation_export_identity(receipt),
  )
  let schema = @execution.relation_schema_cid(
    @execution.completed_relation_export_schema_identity(receipt),
  )
  assert_eq(
    @execution.logical_relation_cid(
      @execution.completed_relation_export_identity(different_receipt),
    ),
    logical,
  )
  let (input_logical, input_schema) = @publication.model_input_artifact_relation_identities(
    scope.artifact,
  ).unwrap()
  fn observation(outcome_cid : String) {
    let preimage = "{\"input_logical_relation_cid\":\"" +
      input_logical +
      "\",\"input_relation_schema_cid\":\"" +
      input_schema +
      "\",\"outcome_logical_relation_cid\":\"" +
      outcome_cid +
      "\",\"outcome_relation_schema_cid\":\"" +
      schema +
      "\",\"source_ordinal\":" +
      scope.source_ordinal.to_string() +
      ",\"unit_definition_cid\":\"" +
      scope.unit_definition_cid +
      "\",\"version\":\"actql-local-model-observation/0.1\"}"
    let cid = "sha256:" + @sha.text_hex(preimage).unwrap()
    @publication.admit_local_effect_dependency_body(
      "local_model_observation",
      preimage.replace(
        old=",\"source_ordinal\":",
        new=",\"self_cid\":\"" + cid + "\",\"source_ordinal\":",
      ),
      10000,
      1000,
      20,
    ).unwrap()
  }
  let exact = observation(logical)
  let substituted = observation("sha256:" + "9".repeat(64))
  assert_true(client_whole_model_observation_matches(scope, exact, receipt))
  assert_false(
    client_whole_model_observation_matches(scope, exact, different_receipt),
  )
  assert_true(
    @publication.local_model_observation_matches_input(
      substituted,
      scope.unit_definition_cid,
      scope.source_ordinal,
      scope.artifact,
    ),
  )
  assert_false(
    client_whole_model_observation_matches(scope, substituted, receipt),
  )
  assert_true(client_whole_model_terminal_matches(scope, result_receipt))
  retire_original_whole_model_terminal(terminal)
  assert_false(client_whole_model_terminal_matches(scope, receipt))
  assert_false(
    record_original_whole_model_terminal(terminal, output, output, () => true),
  )
  @execution.cancel_completed_relation_export_receipt(different_receipt)
  @execution.cancel_completed_relation_export_receipt(result_receipt)
  @execution.cancel_completed_relation_export_receipt(receipt)
  live.val = false
  assert_false(@execution.completed_output_available(output))
  assert_false(client_whole_model_observation_matches(scope, exact, receipt))
  assert_true(complete_original_whole_model_outcome(owner, port) is None)
  assert_true(
    @execution.cleanup_admitted_output_preparation(materialization).unwrap(),
  )
  assert_true(
    @execution.cleanup_admitted_output_preparation(other_materialization).unwrap(),
  )
  settle_client_model_read_consumer(consumer, true).unwrap()
  @resources.settle_capacity(ledger, capacity).unwrap()
  assert_true(
    finish_client_model_read_scope(read_scope, compiled, definition, plan, true).unwrap(),
  )
}

///|
test "one of two same-schema Unit Results requires only its checked Source receipt" {
  let program =
    #|{"version":"actql/0.1","id":"model-one-selected-unit-result","stages":[{"id":"source","inputs":{"left":{"connector":"crm/main","resource":"r","view":"v"},"right":{"connector":"crm/right","resource":"r","view":"v"}},"steps":[{"from":"left","select":["id","amount"],"as":"left_projection"},{"from":"right","select":["id","amount"],"as":"right_projection"}],"results":{"a_right":{"from":"right_projection","fields":["id","amount"]},"z_left":{"from":"left_projection","fields":["id","amount"]}}},{"id":"model","inputs":{"rows":{"result":{"stage":"source","result":"z_left"}}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"answer"}],"results":{"rows":{"from":"answer","fields":["id","outcome","value"]}}}],"results":{"rows":{"from":{"stage":"model","result":"rows"}}}}
  let prepared = client_composed_whole_sibling_test_program(
    authored=Some(program),
  )
  let graph = prepared_client_graph(prepared)
  let selected = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(selected.length(), 1)
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  assert_eq(direct.checks.length(), 2)
  let left_address = @strategy_view.checked_source_occurrence_address(
    direct.checks[0],
  ).unwrap()
  let right_address = @strategy_view.checked_source_occurrence_address(
    direct.checks[1],
  ).unwrap()
  assert_true(left_address != right_address)
  for (name, expected) in [("z_left", left_address), ("a_right", right_address)] {
    let port = @strategy_view.checked_unit_result_port(graph, 0, name).unwrap()
    let task = @strategy.graph_stage_target_task(
      graph,
      0,
      @results.port_target(port),
    ).unwrap()
    let owner = @strategy.graph_task_owner(graph, task).unwrap()
    let result = @execution.bind_managed_result_occurrence(owner, name, port).unwrap()
    let provenance = @strategy_view.checked_result_provenance(
      graph, task, result,
    ).unwrap()
    let receipts = @strategy_view.checked_operand_source_receipts(provenance).unwrap()
    assert_eq(receipts.length(), 1)
    assert_true(receipts.contains(expected))
  }
  let model_receipts = client_infer_occurrence_source_receipts(selected[0]).unwrap()
  assert_eq(model_receipts.length(), 1)
  assert_true(model_receipts.contains(left_address))
}
