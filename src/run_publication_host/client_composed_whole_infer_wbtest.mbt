///|
// Actual checked mixed imported/local Source inputs. Observation metadata is
// synthetic; these component cases establish no provider or Host acceptance.
fn mixed_whole_infer_test_program(
  roots~ : String? = None,
  import_prefix_result~ : Bool = false,
) -> PreparedClientProgram raise {
  let document =
    #|{"version":"actql/0.1","id":"mixed-whole-model","stages":[{"id":"source","inputs":{"original":{"connector":"crm/main","resource":"r"}},"steps":[{"derive":{"adjusted":{"add":[{"field":"amount"},{"literal":1}]}}},{"select":["id",{"amount":"adjusted"}],"as":"rows"}],"results":{"rows":{"from":"rows","fields":["id","amount"]}}},{"id":"review","inputs":{"imported":{"result":{"stage":"source","result":"rows"}},"local":{"connector":"crm/right","resource":"r"}},"from":"imported","steps":[{"join":{"with":"local","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":2,"select":{"id":"left.id","amount":"left.amount"}}},{"derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"assessed"}],"results":{"rows":{"from":"assessed","fields":["id","outcome","value"]}}},{"id":"confirm","inputs":{"reviewed":{"result":{"stage":"review","result":"rows"}}},"steps":[{"derive":{"text":{"literal":"confirm"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"confirmed"}],"results":{"rows":{"from":"confirmed","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"confirm","result":"rows"}}}}
  let document = if import_prefix_result {
    let unnamed =
      #|"amount":"left.amount"}}},{"derive"
    let named =
      #|"amount":"left.amount"}},"as":"joined"},{"derive"
    let assessed =
      #|"rows":{"from":"assessed","fields":["id","outcome","value"]}
    let with_prefix =
      #|"rows":{"from":"assessed","fields":["id","outcome","value"]},"prefix":{"from":"joined","fields":["id","amount"]}
    let terminal =
      #|"stage":"review","result":"rows"
    let prefix =
      #|"stage":"review","result":"prefix"
    document
    .replace(old=unnamed, new=named)
    .replace(old=assessed, new=with_prefix)
    .replace(old=terminal, new=prefix)
  } else {
    document
  }
  let document = match roots {
    None => document
    Some(value) =>
      document.replace(
        old="\"results\":{\"answer\":{\"from\":{\"stage\":\"confirm\",\"result\":\"rows\"}}}}",
        new="\"results\":" + value + "}",
      )
  }
  prepare_effect_free_client_program(
    document,
    Json,
    client_composed_effect_test_environment(source_input_program_environment()),
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
}

///|
fn mixed_whole_infer_capture(
  prepared : PreparedClientProgram,
  slot : Int32,
  live : Ref[Bool],
) -> (
  @query.CapturedInputSource,
  @query.CapturedSourceRelationIdentity,
  @acquisition.SourceAcquisition,
  @publication.RunEvidenceValue,
  @publication.RunEvidenceValue,
) {
  let graph = prepared.graph
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let (stage, input, task) = client_direct_acquisition_occurrence_at(
    direct, slot,
  ).unwrap()
  let acquisition = prepare_client_source_acquisition(prepared, stage, input).unwrap()
  let owner = @strategy.graph_task_owner(graph, task).unwrap()
  let sequence = @lower.prepare_sequence_prefix(
    owner,
    0,
    run_materials_limits().sequence,
  ).unwrap()
  guard @acquisition.source_acquisition_input(acquisition)
    is @pipeline.Input(index) else {
    abort("original Whole input")
  }
  let rows = @execution.capture_input(
    owner,
    index,
    [scalar_profile_cursor("{\"amount\":7,\"id\":1}")],
    max_rows=1,
    string_try_number_execution_limits().rows.input_values,
  ).unwrap()
  let original = @execution.prepare_supplied_relation_read(owner, index, rows, () => {
    live.val
  }).unwrap()
  let proof = Ref(original)
  let port = @query.prepare_trusted_source_input_capture_port(
    whole_source_capture_contracts(),
    sequence,
    acquisition,
    @checked.source_identity(@strategy.graph_program(graph)),
    2,
    8,
    fn(actual : Ref[@execution.SuppliedRelationRead]) {
      if physical_equal(actual, proof) && live.val {
        Some((actual.val, 41))
      } else {
        None
      }
    },
  ).unwrap()
  let source = @query.capture_verified_source_input(port, proof).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 2,
    max_order_work: 10000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let identity = @query.identify_captured_source_relation(
    source,
    1,
    {
      max_nodes: 10000,
      max_text_bytes: 10000,
      max_depth: 20,
      max_work: 1000000,
    },
    wire,
    wire,
    { max_fields: 2, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    20000,
  ).unwrap()
  let logical = issue_captured_whole_source_input_logical(
    graph,
    source,
    identity,
    acquisition,
    task~,
  ).unwrap()
  let facts = @planning.source_acquisition_evidence_facts(acquisition).unwrap()
  let observation = @publication.seal_completed_source_observation({
    input: logical,
    source_ref: facts.source_ref,
    source_contract_cid: facts.source_contract_cid,
    schema_evidence_cid: facts.carrier_schema_contract_cid,
    capability_evidence_cid: "sha256:" + "b".repeat(64),
    authority_scope_cid: "sha256:" + "a".repeat(64),
    source_data_policy_cid: facts.source_data_policy_cid,
    data_classification: facts.data_classification,
    source_view_contract_cid: facts.source_view_contract_cid,
    observed_at: "2026-11-12T00:00:01.000Z",
    snapshot_ref: "fixture-snapshot",
  }).unwrap()
  (source, identity, acquisition, logical, observation)
}

///|
fn assert_whole_model_source_slot(
  direct : ClientDirectAcquisitionOccurrences,
  decisions : @strategy_view.BoundSourceDecisions,
  slot : Int32,
  original : @acquisition.SourceAcquisition,
) -> @strategy_view.SourceOccurrenceAddress raise {
  let (stage, input, task) = client_direct_acquisition_occurrence_at(
    direct, slot,
  ).unwrap()
  let (ordinal, decision) = decisions.direct_entry(slot).unwrap()
  let address = @strategy_view.DirectInput(stage~, input~)
  assert_eq(decisions.occurrences().collect()[ordinal], address)
  let ports = decision.whole_read_ports(original).unwrap()
  assert_eq(ports.length(), 1)
  let port = ports[0]
  assert_eq(port.consumer, task)
  assert_eq(
    @acquisition.source_acquisition_input(original),
    @pipeline.Input(port.source_input),
  )
  let prepared = match direct.program {
    DirectPure(program) => program
    DirectEffect(program) => client_effect_program_view(program)
  }
  assert_eq(
    @strategy.graph_task_input_origin_at(
      prepared.graph,
      port.consumer,
      port.input,
    ),
    Some(@strategy_view.local_input_slot_origin(port)),
  )
  address
}

///|
test "Whole Model siblings bind the same ordered observations at their own receiving port" {
  let prepared = client_composed_whole_sibling_test_program()
  let siblings = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(siblings.length(), 2)
  let live = Ref(true)
  let left = mixed_whole_infer_capture(prepared, 0, live)
  let right = mixed_whole_infer_capture(prepared, 1, live)
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let sequence = run_materials_limits().sequence
  let reads = [left.2, right.2].mapi((slot, acquisition) => {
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
  let decisions = graph.bound_source_decisions().unwrap()
  let first = admit_client_infer_composed_whole_sources(
    siblings[0],
    decisions,
    [left.0, right.0],
    [left.1, right.1],
    [left.2, right.2],
    [left.3, right.3],
    [left.4, right.4],
    "sha256:" + "a".repeat(64),
    "2026-11-12T00:00:00.000Z",
    "2026-11-12T00:00:02.000Z",
  ).unwrap()
  let second = bind_client_infer_composed_sibling(first, siblings[1]).unwrap()
  for _, source in first.inputs {
    assert_true(
      @publication.model_source_observation_matches_authority(
        source.observation,
        "sha256:" + "a".repeat(64),
      ),
    )
    assert_false(
      @publication.model_source_observation_matches_authority(
        source.observation,
        "sha256:" + "e".repeat(64),
      ),
    )
  }
  assert_true(client_infer_composed_sources_matches(first, siblings[0]))
  assert_true(client_infer_composed_sources_matches(second, siblings[1]))
  assert_false(client_infer_composed_whole_sources_original(first, siblings[1]))
  assert_true(client_infer_composed_whole_sources_original(second, siblings[1]))
  assert_false(physical_equal(first, second))
  fn open(
    captures : Array[@query.CapturedInputSource],
  ) -> @strategy.CapturedDAG raise {
    let ledger = @resources.create_ledger({
      planning_work: 100000,
      attempts: 10,
      holdings: 10,
      transfer_bytes: 1000000L,
      retained_bytes: 1000000L,
      execution_bytes: 1000000L,
    }).unwrap()
    let run = @strategy.open_pending_source_inputs_dag(graph, ledger).unwrap()
    for slot, source in captures {
      let (ordinal, decision) = decisions.direct_entry(slot).unwrap()
      guard decision.delivery is @strategy_view.Supply([port]) else {
        fail("the fixture must bind one receiving port per Whole Source")
      }
      @strategy.complete_planned_captured_source(
        run,
        port.consumer,
        ordinal,
        source,
        order_residual=None,
      ).unwrap()
      assert_true(
        @strategy.captured_source_input_original_matches(
          run,
          port.consumer,
          port.input,
          source,
        ),
      )
    }
    run
  }
  let run = open([left.0, right.0])
  assert_true(client_infer_composed_whole_sources_match_run(first, run))
  assert_true(client_infer_composed_whole_sources_match_run(second, run))
  let equal_left = mixed_whole_infer_capture(prepared, 0, Ref(true))
  let foreign_run = open([equal_left.0, right.0])
  assert_true(
    @query.captured_source_relation_logical_cid(equal_left.1) ==
    @query.captured_source_relation_logical_cid(left.1),
  )
  assert_false(
    client_infer_composed_whole_sources_match_run(first, foreign_run),
  )
  @strategy.stop_captured_dag(foreign_run)
  @strategy.stop_captured_dag(run)
  assert_false(client_infer_composed_whole_sources_match_run(first, run))
  assert_eq(second.ports.map(port => port.1), ["rows", "rows"])
  for index in 0..<first.inputs.length() {
    assert_true(
      physical_equal(first.inputs[index].source, second.inputs[index].source),
    )
    assert_true(
      physical_equal(
        first.inputs[index].observation,
        second.inputs[index].observation,
      ),
    )
  }
  let copied = client_composed_whole_sibling_test_program()
  let foreign = prepared_client_composed_infer_occurrences(copied).unwrap()[1]
  assert_true(client_model_sources_fit_direct_capture(siblings[:]))
  assert_false(
    client_model_sources_fit_direct_capture([siblings[0], foreign][:]),
  )
  assert_true(
    bind_client_infer_composed_sibling(first, foreign) is Err(ForeignInput),
  )
  assert_true(
    bind_client_infer_composed_sibling(first, siblings[0]) is Err(ForeignInput),
  )
}

///|
test "independent Models lend only their own checked Source receipt on live and saved scopes" {
  let early =
    #|{"id":"early","inputs":{"file":{"connector":"crm/main","resource":"r"}},"steps":[{"derive":{"adjusted":{"add":[{"field":"amount"},{"literal":1}]}}},{"select":["id",{"amount":"adjusted"}],"as":"rows"}],"results":{"rows":{"from":"rows","fields":["id","amount"]}}}
  let first =
    #|{"id":"first","inputs":{"earlier":{"result":{"stage":"early","result":"rows"}}},"steps":[{"derive":{"text":{"literal":"first"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"assessed"}],"results":{"rows":{"from":"assessed","fields":["id","outcome","value"]}}}
  let late = early
    .replace(old="early", new="late")
    .replace(old="crm/main", new="crm/right")
  let second = first
    .replace(old="first", new="second")
    .replace(old="earlier", new="later")
    .replace(old="early", new="late")
  let prefix =
    #|{"version":"actql/0.1","id":"independent-model-source-ports","stages":[
  let suffix =
    #|],"results":{"earlier":{"from":{"stage":"first","result":"rows"}},"later":{"from":{"stage":"second","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    prefix + [early, first, late, second].join(",") + suffix,
    Json,
    client_composed_effect_test_environment(source_input_program_environment()),
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let models = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(models.length(), 2)
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let live = Ref(true)
  let left = mixed_whole_infer_capture(prepared, 0, live)
  let right = mixed_whole_infer_capture(prepared, 1, live)
  let issued = test_admit_client_infer_composed_whole_sources(
    models[0],
    [left.0, right.0],
    [left.1, right.1],
    [left.2, right.2],
    [left.3, right.3],
    [left.4, right.4],
    "sha256:" + "a".repeat(64),
    "2026-11-12T00:00:00.000Z",
    "2026-11-12T00:00:02.000Z",
  ).unwrap()
  let sibling = bind_client_infer_composed_sibling(issued, models[1]).unwrap()
  assert_true(physical_equal(issued.inputs, sibling.inputs))
  assert_eq(issued.ports, [(0, "earlier")])
  assert_eq(sibling.ports, [(1, "later")])
  for index, scope in [issued, sibling] {
    let expected = infer_scope_expected_direct_sources(models[index], direct).unwrap()
    let admitted = client_infer_composed_named_source_observations(scope)
    assert_eq(admitted.map(port => port.0), expected.map(port => port.0))
    assert_eq(admitted.length(), 1)
    assert_true(physical_equal(admitted[0].1, issued.inputs[index].observation))
  }
  assert_false(client_infer_composed_sources_matches(issued, models[1]))
  let left_receipt : ClientInferSourceReceipt = {
    source: left.0,
    identity: left.1,
    original: Whole(left.2),
    logical: left.3,
    evidence: left.4,
  }
  let right_receipt : ClientInferSourceReceipt = {
    source: right.0,
    identity: right.1,
    original: Whole(right.2),
    logical: right.3,
    evidence: right.4,
  }
  fn admit(model, receipts) {
    admit_client_infer_source_receipts(
      model,
      issued.decisions,
      receipts,
      "sha256:" + "a".repeat(64),
      "2026-11-12T00:00:00.000Z",
      "2026-11-12T00:00:02.000Z",
    )
  }
  let first_only = admit(models[0], { 0: left_receipt }).unwrap()
  assert_true(client_infer_composed_sources_matches(first_only, models[0]))
  assert_true(client_infer_composed_sources_original(first_only, models[0]))
  assert_false(client_infer_composed_sources_original(first_only, models[1]))
  assert_false(
    client_infer_composed_sources_original(
      { ..first_only, inputs: Map([]), },
      models[0],
    ),
  )
  assert_eq(
    client_infer_composed_named_source_observations(first_only).length(),
    1,
  )
  let borrowed_again = admit_client_infer_source_receipts(
    models[0],
    issued.decisions,
    { 0: left_receipt },
    "sha256:" + "a".repeat(64),
    "2026-11-12T00:00:00.000Z",
    "2026-11-12T00:00:03.000Z",
  ).unwrap()
  assert_true(
    same_effect_model_source_original(
      first_only.inputs[0].observation,
      borrowed_again.inputs[0].observation,
    ),
  )
  assert_eq(
    @publication.model_source_observation_fields(
      first_only.inputs[0].observation,
    ).2,
    "2026-11-12T00:00:01.000Z",
  )
  assert_true(
    admit_client_infer_source_receipts(
      models[0],
      issued.decisions,
      { 0: left_receipt },
      "sha256:" + "a".repeat(64),
      "2026-11-12T00:00:00.000Z",
      "2026-11-12T00:00:00.999Z",
    )
    is Err(Evidence(_)),
  )
  assert_true(admit(models[1], { 0: left_receipt }) is Err(ForeignInput))
  assert_true(admit(models[1], { 1: left_receipt }) is Err(ForeignInput))
  let second_only = admit(models[1], { 1: right_receipt }).unwrap()
  assert_true(client_infer_composed_sources_matches(second_only, models[1]))
  assert_eq(second_only.ports, [(1, "later")])
  assert_true(
    client_infer_composed_named_source_observations(second_only).length() == 1,
  )
  assert_true(physical_equal(first_only.inputs[0].source, left.0))
  assert_true(physical_equal(second_only.inputs[1].source, right.0))
  let decisions = issued.decisions
  let left_address = assert_whole_model_source_slot(
    direct,
    decisions,
    0,
    left.2,
  )
  let right_address = assert_whole_model_source_slot(
    direct,
    decisions,
    1,
    right.2,
  )
  let first_required = client_infer_occurrence_source_receipts(models[0]).unwrap()
  let second_required = client_infer_occurrence_source_receipts(models[1]).unwrap()
  assert_eq(first_required.iter().collect(), [left_address])
  assert_eq(second_required.iter().collect(), [right_address])
  let left_cid = @publication.run_evidence_value_identity(left.4)
  let right_cid = @publication.run_evidence_value_identity(right.4)
  assert_true(left_cid != right_cid)
  let fund = (_, _, _) => true
  let pending = { ..journal_encoding_original(), dispatch_reserved: true, }
  let progress = read_client_run_source_progress(
    pending.initial_source_progress(Some(decisions), 1024, 64, fund).unwrap(),
    decisions,
    1024,
    64,
    fund,
  ).unwrap()
  let first_ack = progress
    .start(left_address, 7L)
    .unwrap()
    .receive(left_address, 7L, Some(left_cid), 8L)
    .unwrap()
  let saved_first = read_client_run_source_progress(
    first_ack.journal_wire(1024, 64, fund).unwrap(),
    decisions,
    1024,
    64,
    fund,
  ).unwrap()
  assert_eq(saved_first.verify_receipts(first_required), Ok(()))
  assert_eq(
    saved_first.verify_receipts(second_required),
    Err(RequiredSourceUnavailable),
  )
  assert_eq(saved_first.observe(right_address), Ok(NotStarted))
  let both_ack = saved_first
    .start(right_address, 9L)
    .unwrap()
    .receive(right_address, 9L, Some(right_cid), 10L)
    .unwrap()
  let saved_both = read_client_run_source_progress(
    both_ack.journal_wire(1024, 64, fund).unwrap(),
    decisions,
    1024,
    64,
    fund,
  ).unwrap()
  assert_eq(saved_both.verify_receipts(first_required), Ok(()))
  assert_eq(saved_both.verify_receipts(second_required), Ok(()))
  assert_eq(
    saved_both.verify_receipt_bodies(
      [(left_address, left_cid), (right_address, right_cid)].iter(),
    ),
    Ok(()),
  )
  assert_eq(
    saved_both.verify_receipt_bodies(
      [(left_address, right_cid), (right_address, left_cid)].iter(),
    ),
    Err(UnexpectedReceipt),
  )
  assert_eq(
    saved_both.verify_receipt_bodies([(left_address, left_cid)].iter()),
    Err(MissingReceipt),
  )
  assert_true(saved_both.start(left_address, 11L) is Err(ForeignStart))
  assert_true(saved_both.start(right_address, 11L) is Err(ForeignStart))
  live.val = false
  assert_false(client_infer_composed_sources_matches(second_only, models[1]))
}

///|
test "mixed Whole Model sources retain imported producer and local ordinal through downstream Model" {
  let prepared = mixed_whole_infer_test_program()
  let models = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(models.length(), 2)
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(models[0]),
  )
  assert_true(
    client_infer_occurrences_share_model_execution(
      models[0],
      models[1],
      execution,
    ),
  )
  let other = mixed_whole_infer_test_program()
  let foreign = prepared_client_composed_infer_occurrences(other).unwrap()[1]
  assert_eq(
    client_infer_occurrence_model_task_cid(foreign),
    client_infer_occurrence_model_task_cid(models[1]),
  )
  assert_false(
    client_infer_occurrences_share_model_execution(
      models[0],
      foreign,
      execution,
    ),
  )
  let foreign_execution = client_infer_graph_test_execution(
    other,
    occurrence=Some(foreign),
  )
  assert_false(
    client_infer_occurrences_share_model_execution(
      models[0],
      models[1],
      foreign_execution,
    ),
  )
  let live = Ref(true)
  let left = mixed_whole_infer_capture(prepared, 0, live)
  let right = mixed_whole_infer_capture(prepared, 1, live)
  let sources = test_admit_client_infer_composed_whole_sources(
    models[0],
    [left.0, right.0],
    [left.1, right.1],
    [left.2, right.2],
    [left.3, right.3],
    [left.4, right.4],
    "sha256:" + "a".repeat(64),
    "2026-11-12T00:00:00.000Z",
    "2026-11-12T00:00:02.000Z",
  ).unwrap()
  assert_eq(sources.ports.map(port => port.1), ["imported", "local"])
  assert_true(client_infer_composed_whole_sources_original(sources, models[0]))
  assert_false(client_infer_composed_whole_sources_original(sources, models[1]))
  assert_false(client_infer_composed_whole_sources_original(sources, foreign))
  assert_true(client_infer_composed_sources_matches(sources, models[0]))
  assert_true(client_infer_composed_sources_matches(sources, models[1]))
  let expected = infer_scope_expected_sources(models[1]).unwrap()
  assert_eq(expected.map(entry => entry.0), ["imported", "local"])
  live.val = false
  assert_false(client_infer_composed_sources_matches(sources, models[0]))
  assert_false(client_infer_composed_sources_matches(sources, models[1]))
}

///|
test "a Result from the same Task cannot lend a different Model step" {
  let prepared = mixed_whole_infer_test_program(import_prefix_result=true)
  let models = prepared_client_composed_infer_occurrences(prepared).unwrap()
  let earlier = models[0]
  let later = models[1]
  let graph = prepared.graph
  let producer = @strategy_view.graph_stage_operation_task(
    graph,
    earlier.stage,
    0,
  ).unwrap()
  let mut imported = None
  for index, edge in graph.data_iter() {
    if @strategy.graph_task_unit_index(graph, edge.consumer) ==
      Some(later.stage) &&
      edge.producer == producer &&
      @strategy_view.graph_result_input_port(graph, index) is Ok(Some(_)) {
      imported = Some(edge)
      break
    }
  }
  let edge = imported.unwrap()
  assert_eq(edge.target, @pipeline.Step(0))
  assert_not_eq(edge.producer, earlier.task)
  assert_not_eq(edge.target, @pipeline.Step(earlier.step))
  let checked = graph
    .checked_source_lineage(later.stage, @pipeline.Step(later.step), 1000000)
    .unwrap()
  assert_true(checked.reaches_step(earlier.stage, 0))
  assert_false(checked.reaches_step(earlier.stage, earlier.step))
  assert_true(client_infer_requires_result_handoff(earlier) is Ok(false))
  guard client_infer_composed_source_origin(later) is Some(origin) else {
    fail("the later Model has its own checked source boundary")
  }
  assert_eq(
    client_infer_occurrence_coordinates(origin),
    client_infer_occurrence_coordinates(later),
  )
  let inherited = mixed_whole_infer_test_program()
  let first = prepared_client_composed_infer_occurrences(inherited).unwrap()[0]
  assert_true(client_infer_requires_result_handoff(first) is Ok(true))
}

///|
test "mixed Whole Model sources reject equal foreign Plan and swapped or missing original captures" {
  let prepared = mixed_whole_infer_test_program()
  let models = prepared_client_composed_infer_occurrences(prepared).unwrap()
  let left = mixed_whole_infer_capture(prepared, 0, Ref(true))
  let right = mixed_whole_infer_capture(prepared, 1, Ref(true))
  let foreign = mixed_whole_infer_test_program()
  let other = mixed_whole_infer_capture(foreign, 0, Ref(true))
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let planned : Array[ClientInferSourceOriginal] = [
    Whole(left.2),
    Whole(right.2),
  ]
  let decided = test_bound_source_receivers(direct, slot => planned.get(slot))
  let left_address = assert_whole_model_source_slot(direct, decided, 0, left.2)
  let right_address = assert_whole_model_source_slot(
    direct,
    decided,
    1,
    right.2,
  )
  assert_true(left_address != right_address)
  assert_true(decided.direct(0).unwrap().whole_read_ports(other.2) is None)
  assert_true(decided.direct(0).unwrap().whole_read_ports(right.2) is None)
  let admit = (captures, identities, originals, logicals, evidence) => {
    admit_client_infer_composed_whole_sources(
      models[0],
      decided,
      captures,
      identities,
      originals,
      logicals,
      evidence,
      "sha256:" + "a".repeat(64),
      "2026-11-12T00:00:00.000Z",
      "2026-11-12T00:00:02.000Z",
    )
  }
  assert_true(
    admit(
      [left.0, right.0],
      [left.1, right.1],
      [left.2, right.2],
      [left.3, right.3],
      [left.4, right.4],
    )
    is Ok(_),
  )
  for
    (captures, identities, originals, logicals, evidence) in [
      (
        [right.0, left.0],
        [right.1, left.1],
        [right.2, left.2],
        [right.3, left.3],
        [right.4, left.4],
      ),
      (
        [other.0, right.0],
        [other.1, right.1],
        [other.2, right.2],
        [other.3, right.3],
        [other.4, right.4],
      ),
      ([left.0], [left.1], [left.2], [left.3], [left.4]),
    ] {
    assert_true(
      admit(captures, identities, originals, logicals, evidence)
      is Err(ForeignInput),
    )
  }
}

///|
fn mixed_whole_infer_execute(
  sequence : @lower.PreparedSequence,
  inputs : Array[@execution.ProducerRead],
) -> @execution.CompletedOutput raise {
  let generated = local_group_generated(sequence)
  let execution = string_try_number_execution_limits()
  let provider = @local.local_bounded_relation_provider(
    execution,
    { max_work: 100000, max_bytes: 20000, max_nodes: 10000, max_depth: 20, },
    generated,
  ).unwrap()
  let child = @local.start_managed_provider_with_inputs_and_execution(
    provider,
    generated,
    inputs.map(@local.managed_provider_relation_input),
    100,
    20000,
    execution,
  ).unwrap()
  for _ in 0..<10000 {
    match @local.advance_managed_provider(child, 31).unwrap() {
      @local.Complete(output, ..) => return output
      @local.Continue(..) | @local.Settling(_, ..) => ()
      _ => fail("original mixed prefix must complete")
    }
  }
  fail("bounded original mixed prefix")
}

///|
fn mixed_whole_infer_completed_prefix(
  prepared : PreparedClientProgram,
  captures : Array[@query.CapturedInputSource],
) -> @execution.CompletedOutput raise {
  let models = prepared_client_composed_infer_occurrences(prepared).unwrap()
  let root = @strategy.graph_task_owner(prepared.graph, 0).unwrap()
  let source_sequence = @lower.prepare_sequence(
    root,
    run_materials_limits().sequence,
  ).unwrap()
  let source_read = @execution.prepare_producer_read(
    root,
    @query.bind_captured_source_operation(captures[0], root, 0, 0).unwrap(),
    10000,
    20000,
  ).unwrap()
  let completed_source = mixed_whole_infer_execute(source_sequence, [
    source_read,
  ])
  let consumer = models[0].preparation
  let prefix = @lower.prepare_sequence_prefix(
    consumer,
    models[0].step - 1,
    run_materials_limits().sequence,
  ).unwrap()
  let imported = @execution.prepare_producer_read(
    consumer,
    @execution.bind_completed_input(consumer, 0, root, completed_source).unwrap(),
    10000,
    20000,
  ).unwrap()
  let local_read = @execution.prepare_producer_read(
    consumer,
    @query.bind_captured_source_operation(captures[1], consumer, 0, 1).unwrap(),
    10000,
    20000,
  ).unwrap()
  mixed_whole_infer_execute(prefix, [imported, local_read])
}

///|
fn mixed_whole_infer_receipt(
  output : @execution.CompletedOutput,
) -> @execution.CompletedRelationExportReceipt {
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 20000,
    max_nodes: 10000,
    max_depth: 20,
  }
  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 10000,
    max_depth: 20,
    max_work: 1000000,
  }
  let workspace = @execution.completed_relation_identity_scan_workspace_slots(
    output, values, wire, wire,
  ).unwrap()
  let scan = @execution.start_completed_relation_identity_scan(
    output,
    10,
    values,
    wire,
    wire,
    { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    20000,
    workspace,
  ).unwrap()
  for _ in 0..<10000 {
    if @execution.advance_completed_relation_identity_scan(scan, 31).unwrap().0 {
      return @execution.finish_completed_relation_identity_scan(scan).unwrap()
    }
  }
  abort("bounded original prefix identity")
}

///|
test "mixed Whole Model transformed completion refuses equal foreign completion receipt and coordinate" {
  let prepared = mixed_whole_infer_test_program()
  let models = prepared_client_composed_infer_occurrences(prepared).unwrap()
  let left = mixed_whole_infer_capture(prepared, 0, Ref(true))
  let right = mixed_whole_infer_capture(prepared, 1, Ref(true))
  let sources = test_admit_client_infer_composed_whole_sources(
    models[0],
    [left.0, right.0],
    [left.1, right.1],
    [left.2, right.2],
    [left.3, right.3],
    [left.4, right.4],
    "sha256:" + "a".repeat(64),
    "2026-11-12T00:00:00.000Z",
    "2026-11-12T00:00:02.000Z",
  ).unwrap()
  let output = mixed_whole_infer_completed_prefix(prepared, [left.0, right.0])
  let mut amount = -1
  for index in 0..<@execution.completed_column_count(output) {
    if @execution.completed_column_name(output, index) == Some("amount") {
      amount = index
    }
  }
  assert_true(amount >= 0)
  assert_true(@execution.completed_cell(output, 0, amount) is Some(Number(8.0)))
  let receipt = mixed_whole_infer_receipt(output)
  let graph = issue_prepared_client_composed_infer_plan_graph(
    models[0],
    client_infer_graph_test_execution(prepared, occurrence=Some(models[0])),
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    run_materials_limits().sequence,
    100000,
    10000,
    100,
    include_results=false,
  ).unwrap()
  assert_true(
    issue_client_infer_occurrence_call_scope(
      models[0],
      graph,
      output,
      receipt,
      100000,
      10000,
      100,
      sources=Some(sources),
    )
    is Ok(_),
  )
  // The producer's Result comes from slot 0. Slot 1 is this receiver's
  // own Source, so only the actual Model receiver can reject its swap.
  let replacement = mixed_whole_infer_capture(prepared, 1, Ref(true))
  assert_eq(
    @query.captured_source_relation_logical_cid(right.1),
    @query.captured_source_relation_logical_cid(replacement.1),
  )
  assert_false(physical_equal(right.0, replacement.0))
  let substituted = sources.inputs.copy()
  substituted[1] = { ..sources.inputs[1], source: replacement.0, }
  assert_true(
    issue_client_infer_occurrence_call_scope(
      models[0],
      graph,
      output,
      receipt,
      100000,
      10000,
      100,
      sources=Some({ ..sources, inputs: substituted, }),
    )
    is Err(ForeignInput),
  )
  let foreign = mixed_whole_infer_test_program()
  let other_left = mixed_whole_infer_capture(foreign, 0, Ref(true))
  let other_right = mixed_whole_infer_capture(foreign, 1, Ref(true))
  let other_output = mixed_whole_infer_completed_prefix(foreign, [
    other_left.0,
    other_right.0,
  ])
  let other_receipt = mixed_whole_infer_receipt(other_output)
  assert_true(
    @execution.completed_cell(other_output, 0, amount) is Some(Number(8.0)),
  )
  assert_true(
    issue_client_infer_occurrence_call_scope(
      models[0],
      graph,
      other_output,
      other_receipt,
      100000,
      10000,
      100,
      sources=Some(sources),
    )
    is Err(ForeignInput),
  )
  assert_true(
    issue_client_infer_occurrence_call_scope(
      models[0],
      graph,
      output,
      other_receipt,
      100000,
      10000,
      100,
      sources=Some(sources),
    )
    is Err(ForeignInput),
  )
  let changed = { ..models[0], task: 0, }
  assert_false(client_infer_composed_sources_matches(sources, changed))
  assert_true(
    test_admit_client_infer_composed_whole_sources(
      changed,
      [left.0, right.0],
      [left.1, right.1],
      [left.2, right.2],
      [left.3, right.3],
      [left.4, right.4],
      "sha256:" + "a".repeat(64),
      "2026-11-12T00:00:00.000Z",
      "2026-11-12T00:00:02.000Z",
    )
    is Err(ForeignInput),
  )
}

///|
// The Model's direct Whole sibling belongs to its own receiving task. The
// preceding Unit contributes another Source, not a Query capture for it.
test "preconsumer Whole evidence follows the exact task outside the captured Query prefix" {
  let prepared = mixed_whole_infer_test_program()
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let policy = prepared_client_publication_data_policy_cid(prepared).unwrap()
  let live = Ref(true)
  let left = mixed_whole_infer_capture(prepared, 0, Ref(true))
  let right = mixed_whole_infer_capture(prepared, 1, live)
  let (_, _, task) = client_direct_acquisition_occurrence_at(direct, 1).unwrap()
  assert_true(task >= prepared_client_captured_prefix_count(prepared))
  assert_false(
    prepared_client_captured_task_source_matches(prepared, right.0, task),
  )
  let prepare = fn(first, second, identity, authority, cid) {
    prepare_client_direct_source_inputs(
      prepared,
      direct,
      [first, second],
      [left.1, identity],
      [WholeSourceOriginal(left.2), WholeSourceOriginal(right.2)],
      [left.4, right.4],
      [left.3, right.3],
      authority,
      cid,
      100000,
      10000,
      100,
      preconsumer=true,
      retained_source_metadata=0L,
    )
  }
  let authority = "sha256:" + "a".repeat(64)
  assert_true(prepare(left.0, right.0, right.1, authority, policy) is Ok(_))
  let other = mixed_whole_infer_capture(
    mixed_whole_infer_test_program(),
    1,
    Ref(true),
  )
  assert_true(prepare(left.0, other.0, other.1, authority, policy) is Err(_))
  assert_true(prepare(right.0, left.0, left.1, authority, policy) is Err(_))
  assert_true(prepare(left.0, right.0, other.1, authority, policy) is Err(_))
  assert_true(prepare(left.0, right.0, right.1, policy, policy) is Err(_))
  assert_true(prepare(left.0, right.0, right.1, authority, authority) is Err(_))
  live.val = false
  assert_true(prepare(left.0, right.0, right.1, authority, policy) is Err(_))
}

///|
fn swap_infer_source_receipt_slots(
  value : ClientInferComposedSources,
) -> ClientInferComposedSources {
  let slots = value.inputs.iter().map(entry => entry.0).collect()
  let inputs = Map::from_array(
    slots.mapi((index, slot) => {
      (slot, value.inputs[slots[slots.length() - 1 - index]])
    }),
  )
  { ..value, inputs, }
}

///|
test "one checked Source lends one receipt to both receiving Result aliases" {
  let producer =
    #|{"id":"source","inputs":{"original":{"connector":"crm/main","resource":"r"}},"steps":[{"derive":{"adjusted":{"add":[{"field":"amount"},{"literal":1}]}}},{"select":["id",{"amount":"adjusted"}],"as":"rows"}],"results":{"rows":{"from":"rows","fields":["id","amount"]}}}
  let consumer =
    #|{"id":"review","inputs":{"left_rows":{"result":{"stage":"source","result":"rows"}},"right_rows":{"result":{"stage":"RIGHT","result":"rows"}}},"from":"left_rows","steps":[{"join":{"with":"right_rows","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":2,"select":{"id":"left.id","amount":"right.amount"}}},{"derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"assessed"}],"results":{"rows":{"from":"assessed","fields":["id","outcome","value"]}}}
  let separate = producer
    .replace(old="\"id\":\"source\"", new="\"id\":\"foreign\"")
    .replace(old="crm/main", new="crm/right")
  fn prepare(producers, right) raise {
    let prefix =
      #|{"version":"actql/0.1","id":"whole-model-fan-in","stages":[
    let suffix =
      #|],"results":{"answer":{"from":{"stage":"review","result":"rows"}}}}
    let doc = prefix +
      producers +
      "," +
      consumer.replace(old="RIGHT", new=right) +
      suffix
    prepare_effect_free_client_program(
      doc,
      Json,
      client_composed_effect_test_environment(
        source_input_program_environment(),
      ),
      None,
      client_standard_program_preparation_limits(),
    ).unwrap()
  }
  let prepared = prepare(producer, "source")
  let occurrence = prepared_client_composed_infer_occurrences(prepared).unwrap()[0]
  let inventory = select_client_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(inventory.checks.length(), 1)
  guard client_infer_checked_source_receivers(occurrence, inventory.checks[0])
    is Some([ImportedResult(left), ImportedResult(right)]) else {
    fail("two checked receiving Result interfaces")
  }
  assert_false(physical_equal(left, right))
  assert_eq(
    left.producer_unit_definition_cid,
    right.producer_unit_definition_cid,
  )
  assert_eq(left.result_name, right.result_name)
  assert_eq(client_infer_direct_source_ports(occurrence, inventory).unwrap(), [
    (0, "left_rows"),
    (0, "right_rows"),
  ])
  assert_eq(client_infer_required_direct_source_slots(occurrence).unwrap(), [0])
  let (source, identity, original, logical, evidence) = mixed_whole_infer_capture(
    prepared,
    0,
    Ref(true),
  )
  let captured = test_admit_client_infer_composed_whole_sources(
    occurrence,
    [source],
    [identity],
    [original],
    [logical],
    [evidence],
    "sha256:" + "a".repeat(64),
    "2026-11-12T00:00:00.000Z",
    "2026-11-12T00:00:02.000Z",
  ).unwrap()
  assert_eq(captured.inputs.length(), 1)
  let observations = client_infer_composed_named_source_observations(captured)
  assert_eq(observations.map(port => port.0), ["left_rows", "right_rows"])
  assert_true(physical_equal(observations[0].1, observations[1].1))

  let foreign = prepare(producer + "," + separate, "foreign")
  let other = prepared_client_composed_infer_occurrences(foreign).unwrap()[0]
  let other_inventory = select_client_direct_acquisition_occurrences(
    foreign, 1000000,
  ).unwrap()
  assert_true(
    client_infer_checked_source_receivers(other, inventory.checks[0]) is None,
  )
  assert_eq(client_infer_direct_source_ports(other, other_inventory).unwrap(), [
    (0, "left_rows"),
    (1, "right_rows"),
  ])
  assert_eq(client_infer_required_direct_source_slots(other).unwrap(), [0, 1])
  guard client_infer_checked_source_receivers(other, other_inventory.checks[0])
    is Some([ImportedResult(left_only)]) else {
    fail(
      "the equal name of a different Result does not give it the first Source",
    )
  }
  assert_eq(left_only.input_name, "left_rows")
  let (left_source, left_identity, left_original, left_logical, left_evidence) = mixed_whole_infer_capture(
    foreign,
    0,
    Ref(true),
  )
  assert_true(
    test_admit_client_infer_composed_whole_sources(
      other,
      [left_source],
      [left_identity],
      [left_original],
      [left_logical],
      [left_evidence],
      "sha256:" + "a".repeat(64),
      "2026-11-12T00:00:00.000Z",
      "2026-11-12T00:00:02.000Z",
    )
    is Err(ForeignInput),
  )
}
