///|
fn request_model_fixture_task(
  graph : @strategy.CheckedDAG,
  occurrence : @publication_host.ClientInferOccurrence,
  step : Int32,
) -> Int32 raise {
  let owner = @publication_host.client_infer_occurrence_preparation(occurrence)
  let matches = []
  for task in 0..<@strategy.graph_task_count(graph) {
    if @strategy.graph_task_interval(graph, task) is Some(interval) &&
      interval.first <= step &&
      step < interval.end &&
      @strategy.graph_task_owner(graph, task) is Some(selected) &&
      physical_equal(selected, owner) {
      matches.push(task)
    }
  }
  guard matches is [task] else {
    fail("expected one checked task for the original step")
  }
  task
}

///|
test "Whole Model suffix consumes the admitted Compute row domain" {
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    nonterminal=true,
    authored=Some(whole_model_filter_document()),
  )
  let (_, selected, has_query) = reserve_request_model_file_source_inputs(
    f.parent,
    f.input,
    f.request,
    requirement_for=(_, _) => Some(CompleteInput),
  )
  guard !has_query && selected is [@sourceviews.WholeInputRoute(acquisition)] else {
    fail("expected the checked Whole input")
  }
  let source = prepare_installed_whole_source_capacity(
    f.prepared,
    acquisition,
    f.declaration.unwrap(),
    f.contracts,
    installed_row_input_policy(101, 4096, 1000, 20, 101),
    None,
    input_only=true,
  ).unwrap()
  let views = Ref(None)
  let plan = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    { queries: [], whole: [source], },
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=record_model_input_fixture(views),
  )
  let (prefix, _) = views.val.unwrap()
  let (task, _, infer) = @publication_host.client_infer_occurrence_coordinates(
    f.occurrence,
  )
  let graph = @publication_host.prepared_client_graph(f.prepared)
  let source_task = request_model_fixture_task(graph, f.occurrence, 0)
  let outcome_task = request_model_fixture_task(graph, f.occurrence, infer + 1)
  let baseline = prepare_client_local_sequences_owned(
      Pure(f.prepared),
      f.contracts,
      f.contracts.original.values_body,
      f.contracts.original.fragment_body,
      f.contracts.original.ordered_body,
      selected_task=Some(outcome_task),
      complete_input_rows=None,
    ).unwrap()[0]
  let baseline_layout = @execution.generated_sequence_requirements(
    baseline, 100,
  ).unwrap()
  let baseline_filter = @lower.sequence_requirements_fragment_for_step(
    baseline_layout,
    infer + 1,
  ).unwrap()
  assert_eq(baseline_filter.logical.max_input_rows, 100L)
  let ledger = f.parent.ledger
  let before_workspace = @resources.ledger_usage(ledger)
  let workspace_growth = Ref(0L)
  let working = fn(sequence) {
    @execution.bind_generated_workspace_growth(
      sequence,
      plan.capacity_plan.execution,
      @resources.ledger_admission_limits(ledger).execution_bytes,
      bytes => {
        workspace_growth.val += bytes
        Ok(())
      },
    ).unwrap()
  }
  assert_true(
    @execution.borrow_generated_component_workspace(
      working(plan.sequences[task]),
      prefix,
    )
    is Some(_),
  )
  let suffix = plan.sequences[outcome_task]
  assert_true(
    @execution.borrow_generated_component_workspace(working(suffix), suffix)
    is Some(_),
  )
  let prefix_layout = @execution.generated_sequence_requirements(
    plan.sequences[source_task],
    100,
  ).unwrap()
  let source_filter = @lower.sequence_requirements_fragment_for_step(
    prefix_layout, 0,
  ).unwrap()
  assert_eq(source_filter.logical.max_input_rows, 101L)
  let suffix_layout = @execution.generated_sequence_requirements(suffix, 100).unwrap()
  let outcome_filter = @lower.sequence_requirements_fragment_for_step(
    suffix_layout,
    infer + 1,
  ).unwrap()
  assert_true(outcome_filter.logical.max_input_rows >= 101L)
  assert_true(
    outcome_filter.logical.max_input_rows >
    baseline_filter.logical.max_input_rows,
  )
  assert_eq(plan.capacity_plan.publication.unwrap().rows, 101)
  assert_eq(workspace_growth.val, 0L)
  assert_eq(@resources.ledger_usage(ledger), before_workspace)
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "Query Model suffix keeps the admitted Compute domain and the original Source guard" {
  let loader = publication_test_loader(publication_test_url())
  let query = capture_parent_contract(loader, "actql-query-acquisition.json")
  let evidence = capture_parent_contract(
    loader, "actql-query-process-evidence.json",
  )
  for bound in [101, 32] {
    let f = request_serialized_model_fixture(
      single_capture=true,
      serialized=false,
      nonterminal=true,
      authored=Some(whole_model_filter_document()),
    )
    let registration = registered_query_source_fixture(
      f.declaration.unwrap().views[0].source_ref,
      query,
      evidence,
    )
    let views = Ref(None)
    let original = prepare_request_model_capture_module(
      f.parent,
      f.input,
      f.request,
      f.compiled,
      f.definition,
      f.compilation,
      model_module_fixture_sources(
        f.parent,
        f.input,
        f.contracts,
        [],
        query,
        evidence,
        None,
        Some({
          ..registration,
          rows: { ..registration.rows, max_rows: bound, },
        }),
        [],
      ),
      [4096L],
      [2048L],
      f.contracts,
      true,
      0,
      _ => [],
      components_factory=record_model_input_fixture(views),
    )
    guard original.captures is [capture] else {
      fail("expected the original Query capture")
    }
    assert_eq(
      @planning.query_requirement_guards(capture.requirement).max_rows,
      bound,
    )
    let source_sequence = @planning.query_material_owner(
      @planning.query_requirement_material(capture.requirement),
    )
    let query = @query.query_sequence_requirement(source_sequence)
    let decision = original.graph.direct_source_decision(0).unwrap()
    guard decision.matches_query_read(query) &&
      decision.delivery is @graph.Completed(port, prefix) else {
      fail("the capture and the receiving task must share the admitted Query")
    }
    assert_eq(@sourceviews.query_acquisition_capture(query), port.target)
    assert_eq(port.target, @pipeline.Step(prefix.at_receipt))
    assert_true(views.val is Some(_))
    let (_, _, infer) = @publication_host.client_infer_occurrence_coordinates(
      f.occurrence,
    )
    let graph = @publication_host.prepared_client_graph(f.prepared)
    let task = request_model_fixture_task(graph, f.occurrence, infer + 1)
    let suffix = original.sequences[task]
    let requirements = @execution.generated_sequence_requirements(suffix, 100).unwrap()
    let outcome_filter = @lower.sequence_requirements_fragment_for_step(
      requirements,
      infer + 1,
    ).unwrap()
    if bound == 101 {
      assert_eq(Int64::min(outcome_filter.logical.max_input_rows, 101L), 101L)
    }
    assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
    abort_request_preparation_after_cleanup(f.parent).unwrap()
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  }
}
