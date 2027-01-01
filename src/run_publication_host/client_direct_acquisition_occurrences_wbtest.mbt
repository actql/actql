///|
test "Direct occurrence selection retains the original two captured tasks" {
  let prepared = multi_source_prepared(multi_source_program)
  let selected = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(selected), 2)
  assert_eq(
    client_direct_acquisition_occurrence_at(selected, 0),
    Some((0, 0, 0)),
  )
  assert_eq(
    client_direct_acquisition_occurrence_at(selected, 1),
    Some((1, 0, 1)),
  )
  assert_eq(client_direct_acquisition_occurrence_at(selected, -1), None)
  assert_eq(client_direct_acquisition_occurrence_at(selected, 2), None)
  assert_eq(
    client_direct_acquisition_task_coordinates(selected, 0),
    Some((0, 0)),
  )
  assert_eq(
    client_direct_acquisition_task_coordinates(selected, 1),
    Some((1, 0)),
  )
  assert_eq(client_direct_acquisition_task_coordinates(selected, 2), None)
  assert_eq(client_direct_acquisition_task_range(selected, -1), (0, 0))
  assert_eq(client_direct_acquisition_task_range(selected, 0), (0, 1))
  assert_eq(client_direct_acquisition_task_range(selected, 1), (1, 2))
  assert_eq(client_direct_acquisition_task_range(selected, 2), (2, 2))
  assert_true(
    client_direct_acquisition_occurrences_match_program(selected, prepared),
  )
  let foreign = multi_source_prepared(multi_source_program)
  assert_false(
    client_direct_acquisition_occurrences_match_program(selected, foreign),
  )
  assert_true(
    select_client_direct_acquisition_occurrences(prepared, -1)
    is Err(InvalidLimits),
  )
  assert_true(
    select_client_direct_acquisition_occurrences(prepared, 0) is Err(WorkLimit),
  )
  assert_true(
    select_client_direct_acquisition_occurrences(
      prepared,
      @checked.source_execution_count(@strategy.graph_program(prepared.graph)),
    )
    is Err(WorkLimit),
  )
}

///|
test "acquisition dispatch binds the Source of each original checked task" {
  let prepared = multi_source_prepared(pure_three_source_document)
  let first = prepare_client_task_input_binding(prepared, 0).unwrap()
  let second = prepare_client_task_input_binding(prepared, 1).unwrap()
  let third = prepare_client_task_input_binding(prepared, 2).unwrap()
  assert_not_eq(
    @remote.remote_input_binding_body(first),
    @remote.remote_input_binding_body(second),
  )
  assert_eq(
    @remote.remote_input_binding_body(first),
    @remote.remote_input_binding_body(third),
  )
  assert_true(
    prepare_client_task_input_binding(prepared, 3) is Err(UnsupportedTask),
  )
}

///|
test "Direct occurrence selection preserves Effect ownership without granting Pure identity" {
  let (_, _, limits) = client_composed_effect_base_fixture()
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    bound_effect_source_document,
    Json,
    source_input_program_environment(),
    None,
    [],
    limits,
  ).unwrap()
  let selected = select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(
    client_direct_acquisition_binding_at(selected, 0),
    Some(CaptureTask(0)),
  )
  assert_eq(client_direct_acquisition_occurrence_count(selected), 1)
  assert_eq(
    client_direct_acquisition_occurrence_at(selected, 0),
    Some((0, 0, 0)),
  )
  assert_true(
    client_direct_acquisition_occurrences_match_effect_program(
      selected, prepared,
    ),
  )
  assert_false(
    client_direct_acquisition_occurrences_match_program(
      selected,
      client_effect_program_view(prepared),
    ),
  )
  let foreign = prepare_client_effect_computation(
    Unsubmitted,
    bound_effect_source_document,
    Json,
    source_input_program_environment(),
    None,
    [],
    limits,
  ).unwrap()
  assert_false(
    client_direct_acquisition_occurrences_match_effect_program(
      selected, foreign,
    ),
  )
  assert_true(
    select_client_effect_direct_acquisition_occurrences(prepared, 0)
    is Err(WorkLimit),
  )
}

///|
test "Effect Direct input after Values supplies its original receiving port" {
  let values =
    #|{"id":"seed","inputs":{},"steps":[{"as":"v","values":{"schema":{"value":{"type":"number","nullable":false}},"rows":[{"value":1}]}}],"results":{"rows":{"from":"v","fields":["value"]}}},
  let authored =
    #|"id":"apply","inputs":{"input":{"result":{"stage":"source","result":"out"}}},"steps":[{"select":["value"],"as":"selected"}]
  let joined =
    #|"id":"apply","inputs":{"seed_rows":{"result":{"stage":"seed","result":"rows"}},"source_rows":{"result":{"stage":"source","result":"out"}}},"steps":[{"from":"seed_rows","as":"selected","join":{"with":"source_rows","kind":"inner","max_output_rows":10,"on":[{"left":"value","right":"value"}],"select":{"value":"right.value"}}}]
  let document = bound_effect_source_document
    .replace(old="\"stages\":[", new="\"stages\":[" + values)
    .replace(old=authored, new=joined)
  let environment = source_input_program_environment()
  let limits = client_standard_effect_computation_limits()
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let graph = client_effect_program_view(prepared).graph
  assert_eq(@strategy.graph_captured_prefix(graph), 0)
  assert_false(@strategy.graph_ordered_inputs_complete(graph))
  assert_true(@strategy_view.graph_direct_plan_inputs_complete(graph))
  let direct = select_client_effect_direct_acquisition_occurrences(
    prepared,
    limits.effects.max_work,
  ).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(direct), 1)
  assert_eq(client_direct_acquisition_occurrence_at(direct, 0), Some((1, 0, 1)))
  assert_eq(client_direct_acquisition_task_range(direct, 0), (0, 0))
  assert_eq(client_direct_acquisition_task_range(direct, 1), (0, 1))
  assert_eq(client_direct_acquisition_task_range(direct, 2), (1, 1))
  assert_eq(
    client_direct_acquisition_binding_at(direct, 0),
    Some(SupplyPort(1, 0)),
  )
  let source = prepare_client_effect_source_acquisition(prepared, 1, 0).unwrap()
  let supplied = @strategy.prepare_source_inputs_dag(graph, [source]).unwrap()
  assert_false(@strategy.source_inputs_dag_matches_original(graph, graph))
  assert_true(@strategy.graph_matches_original_source_view(graph, graph))
  assert_true(@strategy.graph_matches_original_source_view(supplied, graph))
  let foreign = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_false(
    @strategy.graph_matches_original_source_view(
      supplied,
      client_effect_program_view(foreign).graph,
    ),
  )
  assert_true(@strategy.source_inputs_dag_matches_original(supplied, graph))
  assert_true(@strategy.graph_ordered_inputs_complete(supplied))
  assert_false(supplied.is_capture_task(1))
  let assessed = @planning.assess_checked_source_pushdown(
    WholeInputRoute(source),
    @strategy.graph_task_owner(graph, 1).unwrap(),
    None,
    {
      work: 1000,
      bindings: 100,
      name_bytes: 1000,
      expression: {
        max_work: 1000,
        max_nodes: 100,
        max_depth: 10,
        max_literal_nodes: 100,
        max_literal_text_bytes: 1000,
      },
    },
  ).unwrap()
  let bound = plan_client_source_decisions(
      direct,
      [OriginalRead(source, assessed)],
      1000,
    )
    .unwrap()
    .bind()
    .unwrap()
  assert_true(bound.source_receipt_requires_body(0) is Ok(false))
  assert_true(@strategy.source_inputs_dag_matches_original(bound, graph))
  assert_true(@strategy.graph_ordered_inputs_complete(bound))
  assert_eq(bound.supplied_slots_count(), 1)
  assert_eq(bound.supplied_slots_at(0).unwrap().consumer, 1)
  assert_false(bound.is_capture_task(1))
  let bounds = run_materials_limits()
  let compiled = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=None,
  )
  match compiled {
    Ok(_) => ()
    Err(Graph(UnsupportedGraph)) =>
      fail("the checked Direct plan is incomplete")
    Err(Graph(InvalidEdge)) => fail("the checked Direct edge is invalid")
    Err(_) => fail("the checked Direct plan hit a later compilation refusal")
  }
  let foreign = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let replaced = prepare_client_effect_source_acquisition(foreign, 1, 0).unwrap()
  assert_true(@strategy.prepare_source_inputs_dag(graph, [replaced]) is Err(_))
}

///|
test "Direct occurrence selection retains unfiltered Input without manufacturing a Query capture" {
  let prepared = source_input_unfiltered_program()
  let selected = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(selected), 1)
  assert_eq(
    client_direct_acquisition_occurrence_at(selected, 0),
    Some((0, 0, 0)),
  )
  assert_eq(
    client_direct_acquisition_binding_at(selected, 0),
    Some(SupplyPort(0, 0)),
  )
  let original = prepare_client_source_acquisition(prepared, 0, 0).unwrap()
  assert_eq(@acquisition.source_acquisition_input(original), @pipeline.Input(0))
  assert_true(
    prepare_client_query_acquisition(prepared, 0, 0)
    is Err(UnsupportedAcquisition(_)),
  )
}

///|
test "Direct occurrence mapping rejects foreign checked owner and wrong checked obligation" {
  let prepared = multi_source_prepared(multi_source_program)
  let foreign = multi_source_prepared(multi_source_program)
  let selected = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  assert_true(
    client_direct_acquisition_occurrence_coordinate(
      foreign,
      selected.checks[0],
      Ref(1000000),
    )
    is Err(ForeignRequest),
  )
  let checked = @strategy.graph_program(prepared.graph)
  let mut tested = false
  for index in 0..<@checked.source_execution_count(checked) {
    let check = @checked.source_execution_at(checked, index).unwrap()
    if @checked.source_execution_kind(check) is @checked.HostCombination {
      assert_true(
        client_direct_acquisition_occurrence_coordinate(
          prepared,
          check,
          Ref(1000000),
        )
        is Err(UnsupportedShape),
      )
      tested = true
      break
    }
  }
  assert_true(tested)
  // Swapping selected checks cannot swap the original graph coordinates.
  assert_eq(
    client_direct_acquisition_occurrence_coordinate(
      prepared,
      selected.checks[1],
      Ref(1000000),
    ).unwrap(),
    CaptureTask(1),
  )
  assert_eq(
    client_direct_acquisition_occurrence_coordinate(
      prepared,
      selected.checks[0],
      Ref(1000000),
    ).unwrap(),
    CaptureTask(0),
  )
}

///|
test "Direct subject borrowing retains the filtered original across multiple obligations and foreign equal Programs" {
  let prepared = multi_source_prepared(multi_source_program)
  let selected = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let foreign_prepared = multi_source_prepared(multi_source_program)
  let foreign = select_client_direct_acquisition_occurrences(
    foreign_prepared, 1000000,
  ).unwrap()
  assert_true(
    client_direct_acquisition_occurrence_subject(selected, -1) is None,
  )
  assert_true(client_direct_acquisition_occurrence_subject(selected, 2) is None)
  let checked = @strategy.graph_program(prepared.graph)
  assert_true(@checked.source_execution_count(checked) > 2)
  for index in 0..<2 {
    let original = client_direct_acquisition_occurrence_subject(selected, index).unwrap()
    let coordinates = client_direct_acquisition_occurrence_at(selected, index).unwrap()
    assert_eq((original.stage, original.input), (coordinates.0, coordinates.1))
    assert_true(original.request is @acquisition.Direct(_, _))
    assert_true(
      physical_equal(original.owner, @checked.source_identity(checked)),
    )
    assert_true(
      physical_equal(
        original,
        @checked.source_execution_subject(selected.checks[index]),
      ),
    )
    assert_true(
      @checked.source_execution_kind(selected.checks[index])
      is @checked.CarrierResponse,
    )
    assert_false(
      physical_equal(
        original,
        client_direct_acquisition_occurrence_subject(foreign, index).unwrap(),
      ),
    )
  }
}

///|
// Actual checked two-Source producer plus correlated read and two Models.
// This is early coverage DATA only, not capture/lookup/Model completion.
test "preconsumer Direct coverage keeps original joined inputs while later keyed obligations remain open" {
  let (first, _, _) = client_keyed_plan_test_inputs(
    plural=true,
    declared=true,
    joined_producer=true,
  )
  let prepared = first.owner
  let selected = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(selected), 2)
  let checked = @strategy.graph_program(prepared.graph)
  let mut keyed = 0
  for index in 0..<@checked.source_execution_count(checked) {
    let check = @checked.source_execution_at(checked, index).unwrap()
    if @checked.source_execution_kind(check) is @checked.KeyedRequest(_) {
      keyed += 1
      let subject = @checked.source_execution_subject(check)
      let requests = @context.program_identity_stage_requests(
        subject.owner,
        subject.stage,
      ).unwrap()
      assert_true(
        @acquisition.derive_source_acquisition(requests, subject.input, 1000000)
        is Err(UnsupportedMode),
      )
      assert_true(
        @acquisition.derive_query_acquisition(requests, subject.input, 1000000)
        is Err(UnsupportedShape),
      )
    }
  }
  assert_eq(keyed, 1)
  assert_true(client_direct_source_input_coverage(prepared, selected, 2, true))
  assert_false(
    client_direct_source_input_coverage(prepared, selected, 2, false),
  )
  for count in [0, 1, 3] {
    assert_false(
      client_direct_source_input_coverage(prepared, selected, count, true),
    )
  }
  let (other, _, _) = client_keyed_plan_test_inputs(
    plural=true,
    declared=true,
    joined_producer=true,
  )
  assert_false(
    client_direct_source_input_coverage(other.owner, selected, 2, true),
  )
  assert_eq(
    prepared_client_composed_infer_occurrences(prepared).unwrap().length(),
    2,
  )
}

///|
test "Lookup uses only its checked left lineage and a projected task borrows its original decision" {
  let (first, _, _) = client_keyed_plan_test_inputs(
    declared=true,
    imported_left=true,
    lookup_dependency_fixture=true,
  )
  let direct = select_client_direct_acquisition_occurrences(
    first.owner,
    1000000,
  ).unwrap()
  let graph = first.owner.graph
  let program = @strategy.graph_program(graph)
  let inputs : Array[@strategy_view.SourceDecisionInput] = []
  let pushdown : @planning.SourcePushdownLimits = {
    work: 1000,
    bindings: 100,
    name_bytes: 1000,
    expression: {
      max_work: 1000,
      max_nodes: 100,
      max_depth: 10,
      max_literal_nodes: 100,
      max_literal_text_bytes: 1000,
    },
  }
  let mut acquisition = None
  let mut lookup = None
  let mut unrelated = None
  for occurrence in 0..<@checked.source_execution_count(program) {
    let original = @checked.source_execution_at(program, occurrence).unwrap()
    let subject = @checked.source_execution_subject(original)
    match @checked.source_execution_kind(original) {
      @checked.CarrierResponse if subject.request is @acquisition.Direct(_, _) => {
        let query = prepare_client_query_acquisition(
          first.owner,
          subject.stage,
          subject.input,
        ).unwrap()
        let task = @strategy.graph_stage_target_task(
          graph,
          subject.stage,
          @acquisition.query_acquisition_capture(query),
        ).unwrap()
        let assessment = @planning.assess_checked_source_pushdown(
          QueryRoute(query),
          @strategy.graph_task_owner(graph, task).unwrap(),
          None,
          pushdown,
        ).unwrap()
        if subject.stage == 0 {
          acquisition = Some((task, inputs.length()))
        } else {
          unrelated = Some((task, inputs.length()))
        }
        inputs.push({
          occurrence,
          original,
          read_plan: QueryRead(query, assessment, UnspecifiedQueryPlacement),
        })
      }
      @checked.KeyedRequest(binding) => {
        let task = @strategy.graph_stage_operation_task(
          graph,
          subject.stage,
          @acquisition.keyed_join_step(binding.join),
        ).unwrap()
        lookup = Some((task, inputs.length()))
        inputs.push({ occurrence, original, read_plan: KeyedRead, })
      }
      _ => ()
    }
  }
  assert_eq(inputs.length(), 3)
  let (acquisition_task, acquisition) = acquisition.unwrap()
  let (lookup_task, lookup) = lookup.unwrap()
  let (unrelated_task, unrelated) = unrelated.unwrap()
  let mut left_imports = 0
  for edge_index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, edge_index).unwrap()
    if @strategy.data_edge_producer(edge) == acquisition_task {
      guard @strategy_view.graph_result_input_port(graph, edge_index)
        is Ok(Some(port)) else {
        fail("left import must borrow the original Result port")
      }
      assert_eq(@results.port_target(port), @pipeline.Step(1))
      left_imports += 1
    }
  }
  assert_eq(left_imports, 2)
  let projected = @strategy_view.prepare_source_acquisition_task_projection(
    graph, acquisition_task,
  ).unwrap()
  assert_true(
    @strategy_view.bind_source_decisions(
      projected,
      inputs[:],
      direct.checks[:],
      1000000,
    )
    is Err(SourceProjectionCannotBind),
  )
  let reads = direct.checks.map(original => {
    inputs
    .iter()
    .find_first(input => physical_equal(input.original, original))
    .unwrap().read_plan
  })
  let bound = plan_client_source_decisions(direct, reads[:], 1000000)
    .unwrap()
    .bind()
    .unwrap()
  let decisions = bound.bound_source_decisions().unwrap()
  assert_eq(bound.task_source_decisions(acquisition_task).unwrap().to_owned(), [
    acquisition,
  ])
  assert_eq(bound.task_source_decisions(lookup_task).unwrap().to_owned(), [
    lookup,
  ])
  assert_eq(bound.task_source_decisions(unrelated_task).unwrap().to_owned(), [
    unrelated,
  ])
  let primary = decisions.at(acquisition).unwrap()
  let late = decisions.at(unrelated).unwrap()
  assert_eq(primary.direct_read_index(), Some(0))
  assert_eq(decisions.at(lookup).unwrap().direct_read_index(), None)
  assert_eq(late.direct_read_index(), Some(1))
  let lookup_decision = decisions.at(lookup).unwrap()
  assert_eq(
    decisions
    .for_subject(@checked.source_execution_subject(lookup_decision.original))
    .bind(static_source_decision_fields),
    Some(("lookup", Some("lookup_boundary"))),
  )
  assert_true(physical_equal(bound.direct_source_decision(0).unwrap(), primary))
  assert_true(physical_equal(bound.direct_source_decision(1).unwrap(), late))
  assert_true(bound.direct_source_decision(2) is Err(ForeignDirectSourceReads))
  assert_true(bound.direct_source_decision(-1) is Err(ForeignDirectSourceReads))
  let subject = @checked.source_execution_subject(primary.original)
  assert_true(physical_equal(decisions.for_subject(subject).unwrap(), primary))
  let requests = @context.program_identity_stage_requests(
    subject.owner,
    subject.stage,
  ).unwrap()
  // A projected task cannot switch to the old selector when no decision was
  // bound. A bound projection can only borrow the same original decision.
  assert_true(
    @strategy_view.select_checked_source_acquisition_route(
      projected,
      subject.stage,
      requests,
      subject.input,
      1000000,
    ).0
    is Err(@acquisition.SourceInput(UnboundRequest)),
  )
  let reversed = [late.original, primary.original]
  let remapped = @strategy_view.bind_source_decisions(
      graph,
      inputs[:],
      reversed[:],
      1000000,
    )
    .unwrap()
    .bound_source_decisions()
    .unwrap()
  assert_eq(remapped.at(unrelated).unwrap().direct_read_index(), Some(0))
  assert_eq(remapped.at(acquisition).unwrap().direct_read_index(), Some(1))
  let invalid = [primary.original, decisions.at(lookup).unwrap().original]
  assert_true(
    @strategy_view.bind_source_decisions(graph, inputs[:], invalid[:], 1000000)
    is Err(ForeignDirectSourceReads),
  )
  assert_true(decisions.lookup_left_acquisitions(acquisition) is None)
  assert_true(decisions.lookup_left_acquisitions(unrelated) is None)
  assert_eq(decisions.lookup_left_acquisitions(lookup).unwrap().to_owned(), [
    acquisition,
  ])
  let late_subject = @checked.source_execution_subject(late.original)
  let late_requests = @context.program_identity_stage_requests(
    late_subject.owner,
    late_subject.stage,
  ).unwrap()
  let (late_route, _) = @strategy.select_checked_source_acquisition_route(
    graph,
    late_subject.stage,
    late_requests,
    late_subject.input,
    1000000,
  )
  guard late_route is Ok(@acquisition.WholeInputRoute(late_read)) else {
    fail("the independent late Source must use its installed Whole port")
  }
  let late_assessment = @planning.assess_checked_source_pushdown(
    WholeInputRoute(late_read),
    @strategy.graph_task_owner(graph, unrelated_task).unwrap(),
    None,
    pushdown,
  ).unwrap()
  let installed_reads = reads.copy()
  installed_reads[late.direct_read_index().unwrap()] = OriginalRead(
    late_read, late_assessment,
  )
  let installed = plan_client_source_decisions(
      direct,
      installed_reads[:],
      1000000,
    )
    .unwrap()
    .bind()
    .unwrap()
  let decisions_with_whole = installed.bound_source_decisions().unwrap()
  let supplied = installed.direct_source_decision(1).unwrap()
  guard supplied.matches_whole_read(late_read) &&
    supplied.delivery is @strategy_view.Supply(ports) &&
    ports.iter().all(port => port.consumer == unrelated_task) &&
    ports.length() > 0 else {
    fail("the retained Whole read belongs only to its receiving task")
  }
  assert_eq(installed.task_source_decisions(lookup_task).unwrap().to_owned(), [
    lookup,
  ])
  assert_eq(
    decisions_with_whole.lookup_left_acquisitions(lookup).unwrap().to_owned(),
    [acquisition],
  )
  assert_eq(
    installed.task_source_decisions(unrelated_task).unwrap().to_owned(),
    [unrelated],
  )
  let projected = @strategy_view.prepare_source_acquisition_task_projection(
    bound, acquisition_task,
  ).unwrap()
  assert_eq(projected.task_source_decisions(0).unwrap().to_owned(), [
    acquisition,
  ])
  assert_true(
    physical_equal(projected.bound_source_decisions().unwrap(), decisions),
  )
  assert_true(
    @strategy_view.select_checked_source_acquisition_route(
      projected,
      subject.stage,
      requests,
      subject.input,
      1000000,
    ).0
    is Err(@acquisition.SourceInput(UnboundRequest)),
  )
  assert_true(
    @strategy_view.bind_source_decisions(
      projected,
      inputs[:],
      direct.checks[:],
      1000000,
    )
    is Err(SourceDecisionsAlreadyBound),
  )
}

///|
test "Direct input routes keep each receiving port distinct from query completion in either order" {
  let filter =
    #|{"as":"filtered","filter":"id >= 0"},
  let parts = multi_source_program.split(filter).to_array()
  assert_eq(parts.length(), 3)
  let mut other_original = None
  for query in 0..<2 {
    let document = parts[0].to_owned() +
      (if query == 0 { filter } else { "" }) +
      parts[1].to_owned() +
      (if query == 1 { filter } else { "" }) +
      parts[2].to_owned()
    let prepared = multi_source_prepared(document)
    let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
    assert_eq(client_direct_acquisition_occurrence_count(direct), 2)
    let whole = 1 - query
    let port = prepare_client_source_acquisition(prepared, whole, 0).unwrap()
    let capture = prepare_client_query_acquisition(prepared, query, 0).unwrap()
    let graph = @strategy.prepare_source_inputs_dag(prepared.graph, [port], captures=[
      (capture, query),
    ]).unwrap()
    assert_true(@strategy.graph_ordered_inputs_complete(graph))
    assert_true(
      @strategy.source_inputs_dag_matches_original(graph, prepared.graph),
    )
    assert_true(graph.is_capture_task(query))
    assert_false(graph.is_capture_task(whole))
    assert_true(
      graph.bound_source_decisions()
      is Err(@strategy_view.SourceProjectionCannotBind),
    )
    assert_eq(@strategy_view.graph_task_target(graph, query), None)
    assert_eq(
      @strategy_view.graph_task_original_output_target(graph, query),
      None,
    )
    assert_eq(@strategy.graph_captured_prefix(graph), whole)
    let checked = @strategy.graph_program(graph)
    let pushdown : @planning.SourcePushdownLimits = {
      work: 1000,
      bindings: 100,
      name_bytes: 1000,
      expression: {
        max_work: 1000,
        max_nodes: 100,
        max_depth: 10,
        max_literal_nodes: 100,
        max_literal_text_bytes: 1000,
      },
    }
    let query_assessment = @planning.assess_checked_source_pushdown(
      QueryRoute(capture),
      @strategy.graph_task_owner(graph, query).unwrap(),
      None,
      pushdown,
    ).unwrap()
    let whole_assessment = @planning.assess_checked_source_pushdown(
      WholeInputRoute(port),
      @strategy.graph_task_owner(graph, whole).unwrap(),
      None,
      pushdown,
    ).unwrap()
    let selections : Array[@strategy_view.SourceDecisionInput] = []
    for index in 0..<@checked.source_execution_count(checked) {
      let original = @checked.source_execution_at(checked, index).unwrap()
      if physical_equal(original, direct.checks[query]) {
        selections.push({
          occurrence: index,
          original,
          read_plan: QueryRead(capture, query_assessment, QueryAtHostPreferred),
        })
      }
      if physical_equal(original, direct.checks[whole]) {
        selections.push({
          occurrence: index,
          original,
          read_plan: OriginalRead(port, whole_assessment),
        })
      }
    }
    assert_eq(selections.length(), 2)
    assert_true(
      @strategy_view.bind_source_decisions(
        graph,
        selections[:],
        direct.checks[:],
        1000000,
      )
      is Err(@strategy_view.SourceProjectionCannotBind),
    )
    for input_order in [selections, [selections[1], selections[0]]] {
      let bound = @strategy_view.bind_source_decisions(
        prepared.graph,
        input_order[:],
        direct.checks[:],
        1000000,
      ).unwrap()
      assert_true(bound.source_receipt_requires_body(0) is Ok(false))
      assert_true(bound.source_receipt_requires_body(1) is Ok(false))
      assert_true(
        @strategy_view.graph_has_original_task_bindings(bound, prepared.graph),
      )
      assert_true(
        prepared.graph.bound_source_decisions()
        is Err(@strategy_view.SourceDecisionsNotBound),
      )
      assert_true(
        @strategy_view.bind_source_decisions(
          bound,
          input_order[:],
          direct.checks[:],
          1000000,
        )
        is Err(@strategy_view.SourceDecisionsAlreadyBound),
      )
      let decisions = bound.bound_source_decisions().unwrap()
      assert_eq(decisions.receiving(query).unwrap().to_owned(), [query])
      assert_eq(decisions.receiving(whole).unwrap().to_owned(), [whole])
      assert_true(decisions.receiving(2) is None)
      let query_plan = decisions.at(query).unwrap()
      let whole_plan = decisions.at(whole).unwrap()
      assert_eq(
        static_source_decision_fields(query_plan),
        Some(("query", Some("host_preferred"))),
      )
      assert_eq(
        static_source_decision_fields(whole_plan),
        Some(("whole", Some("implementation_unavailable"))),
      )
      if physical_equal(input_order, selections) {
        let compilation = issue_prepared_client_task_compilation(
          prepared,
          run_materials_manifests(),
          run_materials_limits().sequence,
          1000,
          1000,
          65536,
          8192,
          64,
        ).unwrap()
        let (explanation, _) = capture_client_static_pure_explanation_original(
          prepared,
          Tasks(compilation),
          65536,
          8192,
          64,
          InspectInstalled,
        ).unwrap()
        let writer = @encode.writer(65536, 8192, 64)
        write_client_static_pure_explanation_context(
          explanation,
          ProjectCheckedAcquisitions(bound),
          writer,
          10000,
        ).unwrap()
        guard @json.parse(@encode.finish(writer)) is Object(context) &&
          context.get("items") is Some(Array(items)) else {
          fail("expected the preserved Context envelope")
        }
        let acquisitions = items.filter_map(item => {
          guard item is Object(fields) &&
            fields.get("kind") is Some(String("source")) else {
            return None
          }
          Some(
            (
              fields.get("acquisition_method"),
              fields.get("not_delegated_reason"),
            ),
          )
        })
        let query_fields = (
          Some(Json::string("query")),
          Some(Json::string("host_preferred")),
        )
        let whole_fields = (
          Some(Json::string("whole")),
          Some(Json::string("implementation_unavailable")),
        )
        assert_eq(
          acquisitions,
          if query == 0 {
            [query_fields, whole_fields]
          } else {
            [whole_fields, query_fields]
          },
        )
      }
      assert_true(physical_equal(query_plan.original, direct.checks[query]))
      assert_true(physical_equal(whole_plan.original, direct.checks[whole]))
      assert_true(query_plan.matches_query_read(capture))
      assert_true(whole_plan.matches_whole_read(port))
      assert_false(whole_plan.matches_query_read(capture))
      assert_false(query_plan.matches_whole_read(port))
      assert_false(
        query_plan.matches_query_read(
          prepare_client_query_acquisition(prepared, query, 0).unwrap(),
        ),
      )
      assert_false(
        whole_plan.matches_whole_read(
          prepare_client_source_acquisition(prepared, whole, 0).unwrap(),
        ),
      )
      assert_eq(query_plan.prefilter_steps().to_array(), [])
      assert_true(
        query_plan.stopped_by is @query.Residual(ImplementationUnavailable),
      )
      assert_true(
        query_plan.delivery is @strategy_view.Completed(target, prefix) &&
        target.task == query &&
        target.target == @pipeline.Step(1) &&
        prefix.at_source is None &&
        prefix.at_receipt == 1,
      )
      assert_eq(@strategy_view.graph_task_target(bound, query), None)
      assert_eq(
        @strategy_view.graph_task_original_output_target(bound, query),
        Some(@pipeline.Step(1)),
      )
      guard bound.data_iter().find_first(edge => edge.producer == query)
        is Some(edge) else {
        fail("the acquired Query must lend its checked Result edge")
      }
      assert_true(
        @strategy_view.graph_data_producer_target_matches(bound, edge),
      )
      assert_eq(
        @strategy_view.graph_task_original_output_target(bound, whole),
        @strategy_view.graph_task_target(bound, whole),
      )
      if query == 0 {
        guard bound.data_iter().find_first(edge => edge.producer == whole)
          is Some(other) else {
          fail("the Whole receiver must also publish its checked Result edge")
        }
        other_original = Some((bound, other))
      } else {
        let (foreign_graph, foreign_edge) = other_original.unwrap()
        assert_eq(foreign_edge.producer, edge.producer)
        assert_eq(foreign_edge.target, @pipeline.Step(0))
        assert_false(
          @strategy_view.graph_has_original_task_bindings(bound, foreign_graph),
        )
        assert_false(
          @strategy_view.graph_data_producer_target_matches(bound, foreign_edge),
        )
      }
      guard whole_plan.delivery is @strategy_view.Supply(slots) else {
        fail("whole input must retain original receiving slots")
      }
      assert_eq(slots.length(), 1)
      assert_true(physical_equal(slots[0], bound.supplied_slots_at(0).unwrap()))
      let previous = graph.supplied_slots_at(0).unwrap()
      assert_eq(slots[0].consumer, previous.consumer)
      assert_eq(slots[0].input, previous.input)
      assert_eq(slots[0].source_input, previous.source_input)
      assert_eq(slots[0].operation_input, previous.operation_input)
      assert_eq(slots[0].consumer, whole)
      assert_eq(query_plan.residual_unary_steps().to_owned(), [])
      assert_eq(whole_plan.residual_unary_steps().to_owned(), [0])
    }
    assert_true(
      @strategy_view.bind_source_decisions(
        prepared.graph,
        selections[:1],
        direct.checks[:1],
        1000000,
      )
      is Err(@strategy_view.MissingSourceDecision(_)),
    )
    let query_selection = selections
      .iter()
      .find_first(entry => entry.read_plan is QueryRead(_, _, _))
      .unwrap()
    let duplicates = [query_selection, query_selection]
    assert_true(
      @strategy_view.bind_source_decisions(
        prepared.graph,
        duplicates[:],
        direct.checks[:],
        1000000,
      )
      is Err(@strategy_view.DuplicateSourceDecision(_)),
    )
    let reads = direct.checks.map(original => {
      selections
      .iter()
      .find_first(input => physical_equal(input.original, original))
      .unwrap().read_plan
    })
    let raw_bound = plan_client_source_decisions(direct, reads[:], 1000000)
      .unwrap()
      .bind()
      .unwrap()
    assert_true(
      @strategy_view.graph_has_original_task_bindings(raw_bound, prepared.graph),
    )
    assert_eq(raw_bound.task_source_decisions(whole).unwrap().to_owned(), [
      whole,
    ])
    assert_eq(@strategy.graph_captured_prefix(raw_bound), whole)
    assert_eq(raw_bound.capture_count(), 1)
    assert_true(raw_bound.is_capture_task(query))
    assert_false(raw_bound.is_capture_task(whole))
    assert_true(@strategy.graph_ordered_inputs_complete(raw_bound))
    assert_eq(raw_bound.supplied_slots_count(), 1)
    guard raw_bound.bound_source_decisions().unwrap().at(whole).unwrap().delivery
      is @strategy_view.Supply(ports) else {
      fail("the original input must retain its supplied port")
    }
    assert_true(
      physical_equal(raw_bound.supplied_slots_at(0).unwrap(), ports[0]),
    )
    assert_eq(
      raw_bound.targets_iter().to_array(),
      prepared.graph.targets_iter().to_array(),
    )
    assert_eq(
      raw_bound.captured_prefix_value(),
      prepared.graph.captured_prefix_value(),
    )
    for task in 0..<@strategy.graph_task_count(raw_bound) {
      assert_eq(
        @strategy.graph_task_target(raw_bound, task),
        @strategy.graph_task_target(graph, task),
      )
    }
    assert_true(
      @strategy_view.prepare_source_acquisition_task_projection(
        raw_bound, whole,
      )
      is Err(UnsupportedIncoming(_)),
    )
    let projected_query = @strategy_view.prepare_source_acquisition_task_projection(
      raw_bound, query,
    )
    match
      @strategy_view.prepare_source_acquisition_task_projection(
        prepared.graph,
        query,
      ) {
      Ok(original_projection) => {
        let projection = projected_query.unwrap()
        assert_true(projection.is_capture_task(0))
        assert_eq(projection.supplied_slots_count(), 0)
        assert_eq(projection.targets_at(0), original_projection.targets_at(0))
        assert_eq(
          @strategy_view.graph_task_original_output_target(projection, 0),
          Some(@pipeline.Step(1)),
        )
        assert_eq(
          @strategy_view.graph_task_original_output_target(
            original_projection, 0,
          ),
          None,
        )
        assert_true(
          physical_equal(
            projection.bound_source_decisions().unwrap(),
            raw_bound.bound_source_decisions().unwrap(),
          ),
        )
      }
      Err(UnsupportedIncoming(task)) => {
        assert_eq(task, query)
        assert_true(
          @strategy.graph_task_target(prepared.graph, query) is Some(_) ||
          prepared.graph.control_iter().any(edge => edge.consumer == query),
        )
        assert_true(
          projected_query is Err(UnsupportedIncoming(selected)) &&
          selected == query,
        )
      }
      Err(_) => fail("unexpected acquisition projection refusal")
    }
    let ledger = @resources.create_ledger({
      planning_work: 10000,
      attempts: 10,
      holdings: 10,
      transfer_bytes: 0L,
      retained_bytes: 1000000L,
      execution_bytes: 1000000L,
    }).unwrap()
    let pending = @strategy.open_pending_source_inputs_dag(raw_bound, ledger).unwrap()
    assert_eq(@strategy.next_captured_task(pending), Some(0))
    assert_false(@strategy.captured_task_completed(pending, query))
    assert_false(@strategy.captured_task_completed(pending, whole))
    @strategy.stop_captured_dag(pending)
    assert_true(@strategy.retire_captured_task_consumers(pending))
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    let foreign = multi_source_prepared(document)
    assert_true(
      @strategy_view.bind_source_decisions(
        foreign.graph,
        selections[:],
        direct.checks[:],
        1000000,
      )
      is Err(@strategy_view.ForeignSourceDecision(_)),
    )
    let wrong_kind = [{ ..selections[0], read_plan: KeyedRead, }, selections[1]]
    assert_true(
      @strategy_view.bind_source_decisions(
        prepared.graph,
        wrong_kind[:],
        direct.checks[:],
        1000000,
      )
      is Err(@strategy_view.ForeignSourcePort(_)),
    )
    let (source, identity, requirement, observation, logical) = pure_three_source_capture(
      prepared,
      query,
      Ref(true),
    )
    let mixed = issue_captured_source_input_logical(
      graph,
      source,
      identity,
      requirement,
      task=query,
    ).unwrap()
    assert_eq(
      @publication.run_evidence_value_json(mixed),
      @publication.run_evidence_value_json(logical),
    )
    let bound_evidence = issue_captured_source_input_logical(
      raw_bound,
      source,
      identity,
      requirement,
      task=query,
    ).unwrap()
    assert_eq(
      @publication.run_evidence_value_json(bound_evidence),
      @publication.run_evidence_value_json(mixed),
    )
    let observed = @publication.seal_completed_source_observation(
      pure_source_observation_fields(requirement, mixed, query),
    ).unwrap()
    assert_eq(
      @publication.run_evidence_value_json(observed),
      @publication.run_evidence_value_json(observation),
    )
    assert_true(
      issue_captured_source_input_logical(
        graph,
        source,
        identity,
        requirement,
        task=whole,
      )
      is Err(ForeignPrepared),
    )
    assert_true(
      @strategy.prepare_source_inputs_dag(prepared.graph, [port]) is Err(_),
    )
    assert_true(
      @strategy.prepare_source_inputs_dag(prepared.graph, [port], captures=[
        (capture, whole),
      ])
      is Err(_),
    )
    let other = multi_source_prepared(document)
    assert_true(
      @strategy.prepare_source_inputs_dag(
        other.graph,
        [prepare_client_source_acquisition(other, whole, 0).unwrap()],
        captures=[(capture, query)],
      )
      is Err(_),
    )
    assert_eq(
      client_direct_acquisition_occurrence_at(direct, whole),
      Some((whole, 0, whole)),
    )
    assert_eq(
      client_direct_acquisition_occurrence_at(direct, query),
      Some((query, 0, query)),
    )
    assert_eq(
      client_direct_acquisition_binding_at(direct, query),
      Some(CaptureTask(query)),
    )
    assert_eq(
      client_direct_acquisition_binding_at(direct, whole),
      Some(SupplyPort(whole, 0)),
    )
  }
}

///|
test "the source plan refuses a Lookup that needs an earlier Lookup output" {
  let (environment, _) = client_keyed_plan_test_environment(declared=true)
  let seed =
    #|{"id":"capture","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"files","filter":"id <> ''"},{"select":["id","text","mime","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","text","mime","version"]}}}
  let lookup =
    #|{"id":"DESTINATION","inputs":{"remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}},"left_rows":{"result":{"stage":"ORIGIN","result":"rows"}}},"steps":[{"from":"left_rows","join":{"with":"remote","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","text"]}}}
  let first = lookup
    .replace(old="DESTINATION", new="first")
    .replace(old="ORIGIN", new="capture")
  let second = lookup
    .replace(old="DESTINATION", new="second")
    .replace(old="ORIGIN", new="first")
  let prefix =
    #|{"version":"actql/0.1","id":"lookup-after-lookup","stages":[
  let suffix =
    #|],"results":{"answer":{"from":{"stage":"second","result":"rows"}}}}
  let document = prefix + [seed, first, second].join(",") + suffix
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let graph = prepared.graph
  let query = prepare_client_query_acquisition(prepared, 0, 0).unwrap()
  let assessment = @planning.assess_checked_source_pushdown(
    QueryRoute(query),
    @strategy.graph_task_owner(graph, 0).unwrap(),
    None,
    {
      work: 1000,
      bindings: 100,
      name_bytes: 1000,
      expression: {
        max_work: 1000,
        max_nodes: 100,
        max_depth: 10,
        max_literal_nodes: 100,
        max_literal_text_bytes: 1000,
      },
    },
  ).unwrap()
  assert_true(
    plan_client_source_decisions(
      direct,
      [QueryRead(query, assessment, UnspecifiedQueryPlacement)],
      1000000,
    ).bind(plan => plan.bind())
    is Err(UnsupportedLookupDependency(2)),
  )
}

///|
test "fused and split Units retain unused Source declarations without receiving them" {
  let (environment, _) = client_keyed_plan_test_environment()
  let program =
    #|{"version":"actql/0.1","id":"unused-source-split-model","stages":[{"id":"capture","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"files","filter":"id <> ''"},{"select":["id","text"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","text"]}}},{"id":"review","inputs":{"rows":{"result":{"stage":"capture","result":"rows"}},"a_spare":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]},"as":"unique"},{"from":"unique","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"review","result":"rows"}}}}
  let fused = program
    .replace(
      old=(
        #|"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}}
      ),
      new=(
        #|"select":["id","text"]
      ),
    )
    .replace(
      old=(
        #|"id","outcome","value"
      ),
      new=(
        #|"id","text"
      ),
    )
  for (selected_program, split) in [(program, true), (fused, false)] {
    let prepared = prepare_effect_free_client_program(
      selected_program,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ).unwrap()
    let graph = prepared.graph
    let checked = @strategy.graph_program(graph)
    let input_pipeline = @checked.unit_pipeline(checked, 1).unwrap()
    guard @pipeline.lookup(input_pipeline, "a_spare")
      is Some(@pipeline.Input(spare)) &&
      @checked.unit_input_completeness(checked, 1, spare)
      is Some({ binding: @checked.Source(declaration), .. }) else {
      fail("the checked Unit must retain the exact unused Source declaration")
    }
    assert_true(
      @strategy_view.checked_direct_source_has_no_receiving_use(
        checked, declaration,
      ),
    )
    let first = @strategy.graph_stage_operation_task(graph, 1, 0).unwrap()
    let model = @strategy.graph_stage_operation_task(graph, 1, 1).unwrap()
    assert_eq(first != model, split)
    let rows = @pipeline.lookup(input_pipeline, "rows").unwrap()
    guard rows is @pipeline.Input(rows) else {
      fail("the original imported rows must remain a declared input")
    }
    if !split {
      assert_eq(
        @strategy_view.graph_task_input_origin_at(graph, first, 0),
        Some(@execution.DeclaredInput(rows)),
      )
      assert_eq(@strategy.graph_task_input_count(graph, first), Some(1))
      assert_true(
        prepared_client_publication_data_policy_cid(prepared) is Some(_),
      )
    }
    assert_true(@strategy_view.graph_direct_plan_inputs_complete(graph))
    let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
    assert_eq(client_direct_acquisition_occurrence_count(direct), 1)
    assert_eq(
      client_direct_acquisition_occurrence_at(direct, 0),
      Some((0, 0, 0)),
    )
    let original = direct.checks[0]
    let subject = @checked.source_execution_subject(original)
    let requests = @context.program_identity_stage_requests(
      subject.owner,
      subject.stage,
    ).unwrap()
    guard @strategy_view.select_checked_source_acquisition_route(
        graph,
        subject.stage,
        requests,
        subject.input,
        1000000,
      ).0
      is Ok(@acquisition.QueryRoute(query)) else {
      fail("the used original must still select its Query receipt")
    }
    let pushdown = @planning.assess_checked_source_pushdown(
      QueryRoute(query),
      @strategy.graph_task_owner(graph, 0).unwrap(),
      None,
      {
        work: 1000,
        bindings: 100,
        name_bytes: 1000,
        expression: {
          max_work: 1000,
          max_nodes: 100,
          max_depth: 10,
          max_literal_nodes: 100,
          max_literal_text_bytes: 1000,
        },
      },
    ).unwrap()
    let bound = plan_client_source_decisions(
        direct,
        [QueryRead(query, pushdown, UnspecifiedQueryPlacement)],
        1000000,
      )
      .unwrap()
      .bind()
      .unwrap()
    let decisions = bound.bound_source_decisions().unwrap()
    assert_true(decisions.direct_entry(0) is Ok(_))
    assert_true(decisions.direct_entry(1) is Err(ForeignDirectSourceReads))
    assert_true(bound.task_source_decisions(first).unwrap().is_empty())
    assert_true(bound.task_source_decisions(model).unwrap().is_empty())
    assert_true(
      @strategy_view.bind_source_decisions(graph, [], [], 1000000)
      is Err(MissingSourceDecision(_)),
    )
  }
}

///|
test "successive Model occurrences require only their own checked Source receipts" {
  let (environment, _) = client_keyed_plan_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"direct-after-model","stages":[{"id":"review","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"one","text":"first"}]},"as":"seed"},{"from":"seed","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}},{"id":"capture","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"files","select":["id","text"],"as":"captured"},{"from":"captured","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"classification":{"from":{"stage":"review","result":"rows"}},"listing":{"from":{"stage":"capture","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let graph = prepared.graph
  let models = prepared_client_composed_infer_occurrences(prepared).unwrap()
  assert_eq(models.length(), 2)
  let model = models[0]
  let following = models[1]
  let (model_task, model_stage, model_step) = client_infer_occurrence_coordinates(
    model,
  )
  let receiving = @strategy.graph_stage_operation_task(graph, 1, 0).unwrap()
  assert_eq((model_stage, model_step), (0, 2))
  assert_true(model_task < receiving)
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(direct), 1)
  assert_eq(
    client_direct_acquisition_occurrence_at(direct, 0),
    Some((1, 0, receiving)),
  )
  let whole = prepare_client_source_acquisition(prepared, 1, 0).unwrap()
  let assessed = @planning.assess_checked_source_pushdown(
    WholeInputRoute(whole),
    @strategy.graph_task_owner(graph, receiving).unwrap(),
    None,
    {
      work: 1000,
      bindings: 100,
      name_bytes: 1000,
      expression: {
        max_work: 1000,
        max_nodes: 100,
        max_depth: 10,
        max_literal_nodes: 1000,
        max_literal_text_bytes: 1000,
      },
    },
  ).unwrap()
  let bound = plan_client_source_decisions(
      direct,
      [OriginalRead(whole, assessed)],
      1000,
    )
    .unwrap()
    .bind()
    .unwrap()
  assert_true(bound.task_source_decisions(model_task).unwrap().is_empty())
  let receipts = client_infer_occurrence_source_receipts(model).unwrap()
  assert_eq(receipts.length(), 0)
  assert_eq(bound.bound_source_decisions().unwrap().occurrences().collect(), [
    @strategy_view.DirectInput(stage=1, input=0),
  ])
  assert_true(
    @strategy_view.checked_operand_provenance(bound, receiving, model_step, 0).bind(
      @strategy_view.checked_operand_source_receipts,
    )
    is Err(@strategy_view.ForeignPort(_, _)),
  )
  let address = @strategy_view.DirectInput(stage=1, input=0)
  let original = bound.bound_source_decisions().unwrap()
  let fund = (_, _, _) => true
  let unstarted = { ..journal_encoding_original(), dispatch_reserved: true, }
  let start = unstarted
    .initial_source_progress(Some(original), 1024, 64, fund)
    .unwrap()
  let progress = read_client_run_source_progress(
    start, original, 1024, 64, fund,
  ).unwrap()
  assert_true(progress.verify_receipts(receipts) is Ok(_))
  let required = client_infer_occurrence_source_receipts(following).unwrap()
  assert_true(required.contains(address))
  assert_eq(required.length(), 1)
  assert_eq(client_infer_direct_source_ports(model, direct).unwrap(), [])
  let ports = client_infer_direct_source_ports(following, direct).unwrap()
  assert_eq(ports.length(), 1)
  assert_eq(ports[0].0, 0)
  assert_true(
    progress.verify_receipts(required) is Err(RequiredSourceUnavailable),
  )
  let started = progress.start(address, 7L).unwrap()
  assert_true(started.verify_receipts(receipts) is Ok(_))
  assert_true(
    started.verify_receipts(required) is Err(RequiredSourceUnavailable),
  )
  assert_true(started.start(address, 8L) is Err(ForeignStart))
  assert_true(bound.source_receipt_requires_body(0) is Ok(true))
  let bodyless = started.receive(address, 7L, None, 8L).unwrap()
  let restored_bodyless = read_client_run_source_progress(
    bodyless.journal_wire(1024, 64, fund).unwrap(),
    original,
    1024,
    64,
    fund,
  ).unwrap()
  assert_eq(restored_bodyless.observe(address), Ok(ReceivedWithoutBody))
  assert_true(restored_bodyless.start(address, 9L) is Err(ForeignStart))
  assert_true(
    restored_bodyless.verify_receipts(required)
    is Err(RequiredSourceUnavailable),
  )
  assert_true(restored_bodyless.verify_receipt_bodies([].iter()) is Ok(_))
  assert_eq(restored_bodyless.checkpoint_source_captures(8L, 8L), Ok([]))
  assert_true(
    restored_bodyless.checkpoint_source_captures(7L, 7L) is Err(InvalidOriginal),
  )
  let cid = "sha256:" + "1".repeat(64)
  assert_true(
    restored_bodyless.verify_receipt_bodies([(address, cid)].iter())
    is Err(UnexpectedReceipt),
  )
  let bodyless_wire = restored_bodyless.journal_wire(1024, 64, fund).unwrap()
  let before_review = read_client_effect_source_read_progress(
    bodyless_wire, original, 1024, 64, fund,
  ).unwrap()
  assert_true(
    before_review.retain_review_bodies(
      [(address, cid), (address, cid)],
      1024,
      64,
      fund,
    )
    is Err(UnexpectedReceipt),
  )
  let (review, update) = before_review
    .retain_review_bodies([(address, cid)], 1024, 64, fund)
    .unwrap()
  let update = update.unwrap()
  assert_true(update.matches_before(bodyless_wire))
  assert_false(update.matches_before(update.wire))
  assert_true(review.inventory.start(address, 10L) is Err(ForeignStart))
  assert_eq(review.inventory.checkpoint_source_captures(8L, 8L), Ok([cid]))
  assert_true(review.inventory.verify_receipts(required) is Ok(_))
  assert_true(
    before_review.retain_review_bodies([(address, cid)], 1, 64, fund)
    is Err(CapacityExceeded),
  )
  assert_true(started.receive(address, 8L, Some(cid), 9L) is Err(ForeignStart))
  let received = started.receive(address, 7L, Some(cid), 8L).unwrap()
  assert_true(received.verify_receipt_bodies([].iter()) is Err(MissingReceipt))
  let original_body = (address, cid)
  assert_true(
    progress.verify_receipt_bodies([original_body].iter())
    is Err(UnexpectedReceipt),
  )
  assert_true(received.verify_receipts(required) is Ok(_))
  let wire = received.journal_wire(1024, 64, fund).unwrap()
  let restored = read_client_run_source_progress(wire, original, 1024, 64, fund).unwrap()
  assert_true(restored.verify_receipt_bodies([original_body].iter()) is Ok(_))
  assert_true(
    restored.verify_receipt_bodies([original_body, original_body].iter())
    is Err(UnexpectedReceipt),
  )
  assert_true(
    restored.verify_receipt_bodies(
      [(address, "sha256:" + "2".repeat(64))].iter(),
    )
    is Err(UnexpectedReceipt),
  )
  assert_true(restored.verify_receipts(required) is Ok(_))
  assert_true(restored.start(address, 9L) is Err(ForeignStart))
  assert_eq(graph.source_occurrence_addresses().collect(), [address])
  assert_eq(
    read_client_run_source_progress_from_graph(wire, graph, 1024, 64, fund)
    .unwrap()
    .occurrences()
    .collect(),
    [(address, Received(cid))],
  )
  assert_true(
    read_client_run_source_progress_from_graph(
      wire.replace(old="1,0", new="2,0"),
      graph,
      1024,
      64,
      fund,
    )
    is Err(ForeignOccurrence),
  )
  assert_true(
    read_client_run_source_progress("[]", original, 1024, 64, fund)
    is Err(MissingOccurrence),
  )
  assert_true(
    read_client_run_source_progress(
      wire.replace(old="1,0", new="2,0"),
      original,
      1024,
      64,
      fund,
    )
    is Err(ForeignOccurrence),
  )
  assert_true(
    read_client_run_source_progress(wire, original, 1, 64, fund)
    is Err(CapacityExceeded),
  )
  let claimed = {
    ..unstarted,
    physical_start_claimed: true,
    source_progress: Some(start),
  }
  assert_true(
    claimed.initial_source_progress(Some(original), 1024, 64, fund)
    is Err(ForeignStart),
  )
  let observed = claimed
    .advance_source_progress(
      6L,
      original,
      EnterAcquisition(address),
      1024,
      64,
      fund,
    )
    .unwrap()
  let entered = { ..claimed, source_progress: Some(observed), }
  assert_true(
    entered.advance_source_progress(
      7L,
      original,
      EnterAcquisition(address),
      1024,
      64,
      fund,
    )
    is Err(ForeignStart),
  )
  assert_eq(
    entered.advance_source_progress(
      7L,
      original,
      SaveAcquisitionReceipt(address, 7L, Some(cid)),
      1024,
      64,
      fund,
    ),
    Ok(wire),
  )
  let selected = bound.task_source_decisions(receiving).unwrap()
  guard selected is [index] else {
    fail("the later Task must receive exactly one original Source")
  }
  let decision = bound.bound_source_decisions().unwrap().at(index).unwrap()
  assert_true(physical_equal(decision.original, direct.checks[0]))
  assert_true(decision.matches_whole_read(whole))
  assert_true(
    for index in 0..<@strategy.graph_control_count(bound) {
      let edge = @strategy.graph_control_at(bound, index).unwrap()
      if @strategy.control_edge_predecessor(edge) == model_task &&
        @strategy.control_edge_consumer(edge) == receiving {
        break true
      }
    } nobreak {
      false
    },
  )
  let bounds = run_materials_limits()
  let components = models.map(occurrence => {
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
    ).unwrap()
  })
  assert_true(
    issue_prepared_client_multi_infer_task_plan_graph(
      prepared,
      components,
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
      source_free_policy=None,
    )
    is Ok(_),
  )
}

///|
test "late Whole Source records the actual split Task and compact receiving slot" {
  let (environment, _) = client_keyed_plan_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"whole-source-after-infer","stages":[{"id":"review","inputs":{"early":{"connector":"lookup-fixture","resource":"files"},"late":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"early","select":["id","text"],"as":"original"},{"from":"original","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"assessed"},{"from":"assessed","join":{"with":"late","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":4,"select":{"id":"left.id","outcome":"left.outcome","text":"right.text"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","outcome","text"]}}}],"results":{"answer":{"from":{"stage":"review","result":"rows"}}}}
  let prepare = () => {
    prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ).unwrap()
  }
  let prepared = prepare()
  let graph = prepared.graph
  let owner = @strategy.graph_program(graph)
  let pipeline = @checked.unit_pipeline(owner, 0).unwrap()
  guard @pipeline.lookup(pipeline, "late")
    is Some(@pipeline.Input(authored_slot)) else {
    fail("the late Source must remain an authored input")
  }
  let first = @strategy.graph_stage_operation_task(graph, 0, 0).unwrap()
  let receiver = @strategy.graph_stage_operation_task(graph, 0, 3).unwrap()
  assert_not_eq(first, receiver)
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let mut late_index = None
  let limits : @planning.SourcePushdownLimits = {
    work: 1000,
    bindings: 100,
    name_bytes: 1000,
    expression: {
      max_work: 1000,
      max_nodes: 100,
      max_depth: 10,
      max_literal_nodes: 100,
      max_literal_text_bytes: 1000,
    },
  }
  let reads = direct.checks.mapi((index, checked) => {
    let subject = @checked.source_execution_subject(checked)
    let requests = @context.program_identity_stage_requests(
      subject.owner,
      subject.stage,
    ).unwrap()
    let route = @strategy.select_checked_source_acquisition_route(
      graph,
      subject.stage,
      requests,
      subject.input,
      1000000,
    ).0.unwrap()
    let task = direct.bindings[index].task()
    let assessment = @planning.assess_checked_source_pushdown(
      route,
      @strategy.graph_task_owner(graph, task).unwrap(),
      None,
      limits,
    ).unwrap()
    match route {
      @acquisition.QueryRoute(query) =>
        @strategy_view.QueryRead(query, assessment, UnspecifiedQueryPlacement)
      @acquisition.WholeInputRoute(acquisition) => {
        if @acquisition.source_acquisition_input(acquisition) ==
          @pipeline.Input(authored_slot) {
          late_index = Some((index, acquisition))
        }
        @strategy_view.OriginalRead(acquisition, assessment)
      }
    }
  })
  let (index, original) = late_index.unwrap()
  let bound = plan_client_source_decisions(direct, reads[:], 1000000)
    .unwrap()
    .bind()
    .unwrap()
  let decision = bound.direct_source_decision(index).unwrap()
  let ports = decision.whole_read_ports(original).unwrap()
  assert_eq(ports.length(), 1)
  let port = ports[0]
  assert_eq(port.consumer, receiver)
  assert_eq(port.operation_input, Some((3, 1)))
  assert_eq(
    client_direct_acquisition_binding_at(direct, index),
    Some(SupplyPort(port.consumer, port.input)),
  )
  assert_eq(
    client_direct_acquisition_occurrence_at(direct, index),
    Some((0, @acquisition.source_acquisition_source_index(original), receiver)),
  )
  assert_true(
    @strategy_view.graph_whole_source_ports(prepare().graph, original).next()
    is None,
  )
}
