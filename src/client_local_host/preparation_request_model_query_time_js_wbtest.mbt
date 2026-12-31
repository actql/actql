///|
// Existing bound QueryTime, Request/compiler and fixed Model profile only.
// The initial/factory ports do not prove normal physical backing or Model IO.
test "same Request source-free Model module needs its original bound QueryTime" {
  let (parent, input, prepared) = request_model_input_fixture(
    with_query_time=true,
  )
  assert_true(
    @publication_host.prepared_client_requires_query_time(
      prepared,
      max_expressions_per_task=10000,
    ).unwrap(),
  )
  let held = borrow_request_model_plan_input(parent, input).unwrap()
  let (occurrence, graph) = request_model_graph_fixture(prepared)
  let contracts = request_program_module_contracts()
  let compilation = prepare_request_model_compilation(
    parent,
    input,
    graph,
    contracts,
    manifests=request_program_module_manifests(),
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
    model_content_policy_wire=None,
  )
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let data_cid = "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"
  let compiled = @publication_host.with_client_infer_result_policy(
    compiled, data_cid, "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}",
    65536, 8192, 64,
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "request-model-time", "original", "2026-10-31T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "request-model-time",
  ).unwrap()
  let original = @publication_host.prepare_client_query_time(
    prepared, request, "2026-10-31T00:00:00.000Z",
  ).unwrap()
  @publication_host.bind_client_query_evaluation_time(
    original, prepared, compiled, definition, request,
  ).unwrap()
  |> ignore
  // Construct once on the same Request; the wrapper retains its actual pair.
  let calls = Ref(0)
  let selected = prepare_request_model_source_free_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    contracts,
    true,
    0,
    _ => {
      calls.val += 1
      []
    },
    query_time=Some(original),
    terminal_content=None,
    components_factory=model_input_fixture_component,
  )
  assert_eq(calls.val, 1)
  let expected = @publication_host.client_query_time_preparation_context(
    original,
  ).unwrap()
  assert_false(selected.sequences.is_empty())
  for sequence in selected.sequences {
    assert_true(
      @execution.generated_sequence_query_time(sequence) is Some(actual) &&
      physical_equal(actual, expected),
    )
  }
  assert_true(
    selected._observed_query_time is Some((time, bound)) &&
    physical_equal(time, original) &&
    physical_equal(bound, request),
  )
  let copied_request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "request-model-time",
  ).unwrap()
  assert_true(
    prepare_installed_mock_model_source_free_plan(
      selected, copied_request, compiled, definition, occurrence, graph, effect_model_plan_limits,
      500L, 700L, 20, 20, 20,
    )
    is Err(ForeignOriginal),
  )
  let other_definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "request-model-time", "other", "2026-10-31T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(
    prepare_installed_mock_model_source_free_plan(
      selected, request, compiled, other_definition, occurrence, graph, effect_model_plan_limits,
      500L, 700L, 20, 20, 20,
    )
    is Err(ForeignOriginal),
  )
  let plan = prepare_installed_mock_model_source_free_plan(
    selected, request, compiled, definition, occurrence, graph, effect_model_plan_limits,
    500L, 700L, 20, 20, 20,
  ).unwrap()
  let material = issue_request_model_run_materials(
    parent, input, request, compiled, definition,
  )
  let scope = prepare_request_model_read_scope(parent, input, plan).unwrap()
  complete_request_model_preparation(parent, input, plan).unwrap()
  let run = begin_request_model_managed_run(parent, request, scope).unwrap()
  let holder = managed_run_publication_body(run, prepared).unwrap()
  let before = @resources.preparation_body_borrow_reserved_extents(holder).unwrap()
  assert_true(
    prepare_installed_node_infer_journal_materials(
      run,
      prepared,
      copied_request,
      material,
      () => true,
    )
    is Err(@publication_host.Encoding),
  )
  let limits = @resources.ledger_limits(parent.ledger)
  let usage = @resources.ledger_usage(parent.ledger)
  let blocker = @resources.reserve_capacity(
    parent.ledger,
    limits.retained_bytes - usage.held_bytes - usage.reserved_retention_bytes,
    0L,
  ).unwrap()
  assert_true(
    prepare_installed_node_infer_journal_materials(
      run,
      prepared,
      request,
      material,
      () => true,
    )
    is Err(@publication_host.CapacityExceeded),
  )
  assert_eq(
    @resources.preparation_body_borrow_reserved_extents(holder).unwrap(),
    before,
  )
  @resources.settle_capacity(parent.ledger, blocker).unwrap()
  prepare_installed_node_infer_journal_materials(
    run,
    prepared,
    request,
    material,
    () => true,
  ).unwrap()
  |> ignore
  let after = @resources.preparation_body_borrow_reserved_extents(holder).unwrap()
  assert_true(after.0 > before.0 && after.1 >= before.1)
  let retention_cid = "sha256:" + "1".repeat(64)
  let metadata_cid = "sha256:" + "2".repeat(64)
  let clock_cid = "sha256:" + "3".repeat(64)
  fn initial(subject) {
    issue_program_initial_retention(
      run, prepared, subject, retention_cid, data_cid, "2026-11-01T00:00:00.000Z",
      "2026-11-02T00:00:00.000Z", "2026-11-02T00:00:00.000Z", metadata_cid, "2026-11-07T00:00:00.000Z",
      clock_cid, 65536, 8192, 64,
    )
  }
  assert_true(initial(copied_request) is Err(ForeignOriginal))
  let retention = initial(request).unwrap()
  assert_eq(
    @publication.result_retention_capture_bounds(
      retention, retention_cid, metadata_cid, clock_cid, data_cid,
    ),
    Some(
      (
        "2026-11-01T00:00:00.000Z", "2026-11-02T00:00:00.000Z", "2026-11-02T00:00:00.000Z",
        "2026-11-07T00:00:00.000Z",
      ),
    ),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      plan.compiled,
      plan.definition,
      plan.graph,
      true,
    ).unwrap(),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  @resources.return_preparation_body_borrow(held).unwrap() |> ignore
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}
