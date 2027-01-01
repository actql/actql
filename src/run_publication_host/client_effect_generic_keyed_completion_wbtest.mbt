///|
fn generic_keyed_retention_fixture(
  ceiling~ : String = "2099-01-02T12:00:00.000Z",
) -> @publication.PublicationContract {
  @publication.seal_publication_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\"," +
    "\"retention_contract_cid\":\"sha256:" +
    "d".repeat(64) +
    "\"," +
    "\"effective_data_policy_cid\":\"sha256:" +
    "a".repeat(64) +
    "\"," +
    "\"available_until\":\"2099-01-01T00:00:00.000Z\"," +
    "\"delete_by\":\"2099-01-02T00:00:00.000Z\"," +
    "\"extension_ceiling_at\":\"" +
    ceiling +
    "\"," +
    "\"metadata_retention_policy_cid\":\"sha256:" +
    "e".repeat(64) +
    "\"," +
    "\"metadata_delete_by\":\"2099-01-03T00:00:00.000Z\"," +
    "\"clock_contract_cid\":\"sha256:" +
    "f".repeat(64) +
    "\"}",
    8192,
    128,
    8,
  ).unwrap()
}

///|
// Genuine common Whole RowRun, original source/input custody, actual empty
// typed key set and lookup holding. This component fixture has no physical
// provider/Store IO and claims no Native transport or durable ACK.
test "generic Whole lookup freezes its genuine empty response closure before holding and retires once" {
  run_original_source_completion(false)
  run_original_source_completion(false, listing_extent=true)
}

///|
test "a completed zero-row Lookup retains its original acquisition observation" {
  run_original_source_completion(false)
}

///|
test "installed identity RowSource retains the full lookup witness closure and refuses missing work" {
  // resource-case-id: installed_row_lookup_full_closure
  run_original_source_completion(true)
}

///|
test "installed identity RowSource retains distinct Whole and keyed static request originals" {
  run_original_source_completion(true, distinct_requests=true)
}

///|
test "bound Source-only Effect retains its failed lookup start without another reservation" {
  run_original_source_completion(false, refuse_start=true)
}

///|
fn run_original_source_completion(
  installed_rows : Bool,
  distinct_requests~ : Bool = false,
  listing_extent~ : Bool = false,
  refuse_start~ : Bool = false,
) -> Unit raise {
  let (prepared, keyed, declaration) = generic_file_effect_fixture(
    whole=true,
    installed_rows~,
    whole_request=distinct_requests,
  )
  let measured = measure_client_effect_generic_keyed_plan_construction(
    prepared,
    keyed,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let graph = issue_client_effect_keyed_plan_graph(
    measured, 1000000, 100000, 100,
  ).unwrap()
  let generated = keyed_work_original_sequence(prepared, graph)
  let limits = run_materials_limits()
  let compilation = issue_prepared_client_effect_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "generic-scope", "generic-original", "2026-11-15T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let compiled = client_effect_allowed_keyed_run(allowed, graph, definition).unwrap()
  let request = prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "c".repeat(64),
    "generic-whole",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 100,
    holdings: 100,
    transfer_bytes: 1000000L,
    retained_bytes: 67108864L,
    execution_bytes: 67108864L,
  }).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 100000L, 100000L).unwrap()
  let inventory = @resources.begin_original_ledger_inventory(
    ledger, bootstrap, 50, 50, 0,
  ).unwrap()
  let parent = bind_client_effect_keyed_original(
    prepared, compilation, compiled, definition, request, graph, keyed, ledger, inventory,
  ).unwrap()
  let original = prepare_client_effect_source_acquisition(prepared, 0, 0).unwrap()
  let owner = @strategy.graph_task_owner(
    @strategy.checked_effect_computation_graph(prepared.graph),
    0,
  ).unwrap()
  let sequence = @lower.prepare_sequence_prefix(owner, 0, limits.sequence).unwrap()
  let selected = @row_host.prepare_row_input_acquisition(
    original,
    @checked.source_identity(
      @strategy.graph_program(
        @strategy.checked_effect_computation_graph(prepared.graph),
      ),
    ),
    sequence,
    whole_source_capture_contracts(),
    declaration,
    {
      max_rows: 1,
      page: { max_bytes: 4096, max_nodes: 1000, max_depth: 20, max_rows: 1, },
      retention: {
        max_nodes: 10000,
        max_text_bytes: 10000,
        max_depth: 20,
        max_work: 1000000,
      },
      wire: {
        max_columns: 10,
        max_order_work: 10000,
        max_bytes: 20000,
        max_nodes: 10000,
        max_depth: 20,
      },
    },
  ).unwrap()
  let settled = Ref(false)
  let stopped = Ref(false)
  let run = @row_host.start_accounted_row_input_acquisition(
    selected,
    None,
    "generic-source",
    _ => settled.val,
    ledger,
    4096L,
    4096L,
  ).unwrap()
  @row_host.begin_row_run_with_page_limits(
    run,
    { max_bytes: 4096, max_nodes: 1000, max_depth: 20, max_rows: 1, },
    1,
  ).unwrap()
  let responses = @row_host.borrow_row_input_run_responses(run, selected).unwrap()
  @row_host.bind_row_run_response_borrow_cleanup(responses, () => stopped.val).unwrap()
  let bytes = @utf8.encode("[]")
  let charge = @row_host.charge_row_run_page(run, bytes).unwrap()
  assert_eq(
    @row_host.accept_charged_row_run_page(run, charge, bytes).unwrap(),
    0,
  )
  @row_host.finish_row_run(run).unwrap()
  settled.val = true
  assert_true(whole_row_validate(run))
  let capture = @row_host.capture_row_run(run).unwrap()
  let source = @row_host.row_capture_source(capture).unwrap()
  let rows = @row_host.row_capture_input(capture).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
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
      max_text_bytes: 20000,
      max_depth: 20,
      max_work: 1000000,
    },
    wire,
    wire,
    { max_fields: 10, max_bytes: 20000, max_nodes: 10000, max_depth: 20, },
    20000,
    retain_body_bytes=20000,
  ).unwrap()
  let logical = issue_captured_whole_source_input_logical(
    @strategy.checked_effect_computation_graph(prepared.graph),
    source,
    identity,
    original,
    task=0,
  ).unwrap()
  let observation = @row_host.issue_row_input_source_evidence(
    selected,
    capture,
    identity,
    logical,
    client_request_authority_scope_cid(request),
    @planning.source_acquisition_evidence_facts(original).unwrap().source_data_policy_cid,
    "2026-11-15T00:00:01.000Z",
  ).unwrap()
  let (left, host) = prepare_keyed_work_bound_left(
    parent, allowed, original, rows, generated,
  )
  let dag = @strategy.captured_effect_run_dag(host)
  if refuse_start {
    let before = @resources.ledger_usage(ledger)
    assert_true(
      start_client_effect_keyed_prefix_lookup_input(parent, left, 0, 100, 100)
      is Err(Assembly(_)),
    )
    assert_true(parent.started)
    assert_true(
      client_effect_keyed_capture_start_construction_inventory(parent, 1)
      is None,
    )
    assert_true(
      start_client_effect_keyed_prefix_lookup_input(
        parent, left, 4096, 100, 100,
      )
      is Err(ForeignLeft),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    assert_true(@query.captured_source_available(source))
    @strategy.stop_captured_dag(dag)
    assert_true(@strategy.retire_captured_task_outputs(dag))
    stopped.val = true
    @row_host.close_accounted_row_run(run).unwrap()
    assert_true(
      @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
    )
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    return
  }
  let lookup = start_client_effect_keyed_prefix_lookup_input(
    parent, left, 1000000, 1000000, 1000000,
  ).unwrap()
  assert_true(client_keyed_left_source_matches(lookup.left, source))
  assert_true(client_effect_keyed_lookup_matches_parent(lookup, parent, ledger))
  guard lookup.left.composed is Some(composed) else {
    fail("same Source-only composed original")
  }
  // A genuine other capture is not this listing, even while both originals
  // are live. No File IO or replacement Source is performed by the matcher.
  let (_, _, foreign_selected) = whole_row_selection()
  let foreign_settled = Ref(true)
  let foreign_stopped = Ref(false)
  let (foreign_run, foreign_ledger) = whole_row_run(
    foreign_selected, foreign_settled, foreign_stopped,
  )
  let foreign_bytes = @utf8.encode("[]")
  let foreign_charge = @row_host.charge_row_run_page(foreign_run, foreign_bytes).unwrap()
  @row_host.accept_charged_row_run_page(
    foreign_run, foreign_charge, foreign_bytes,
  ).unwrap()
  |> ignore
  @row_host.finish_row_run(foreign_run).unwrap()
  assert_true(whole_row_validate(foreign_run))
  let foreign_capture = @row_host.capture_row_run(foreign_run).unwrap()
  let foreign_source = @row_host.row_capture_source(foreign_capture).unwrap()
  assert_false(client_keyed_left_source_matches(lookup.left, foreign_source))
  assert_false(
    client_keyed_left_source_matches({ ..lookup.left, composed: None, }, source),
  )
  assert_false(
    client_keyed_left_source_matches(
      { ..lookup.left, source: Some(foreign_source), },
      source,
    ),
  )
  assert_false(
    client_keyed_left_source_matches(
      { ..lookup.left, acquisition: { ..keyed, }, },
      source,
    ),
  )
  assert_false(
    client_keyed_left_source_matches(
      {
        ..lookup.left,
        composed: Some({ ..composed, sources: [source, source], }),
      },
      source,
    ),
  )
  let (model_scope, model_compiled, model_definition, model_plan) = model_read_frame_scope_fixture()
  assert_false(
    client_keyed_left_source_matches(
      {
        ..lookup.left,
        composed: Some({
          ..composed,
          origin: ModelOrigin(model_scope, model_plan),
        }),
      },
      source,
    ),
  )
  assert_true(
    finish_client_model_read_scope(
      model_scope, model_compiled, model_definition, model_plan, true,
    ).unwrap(),
  )
  foreign_stopped.val = true
  @row_host.close_accounted_row_run(foreign_run).unwrap()
  assert_eq(@resources.ledger_usage(foreign_ledger).held_bytes, 0L)
  let retention = generic_keyed_retention_fixture()
  let source_evidence = if listing_extent {
    original_source_listing_fixture(observation, logical)
  } else {
    observation
  }
  let bounds = if listing_extent { (16384, 1024) } else { (1000000, 100000) }
  let needed = client_invocation_source_metadata_growth(
    [source_evidence],
    bounds.0,
    bounds.1,
  ).unwrap()
  let issue = (evidence, retained) => {
    prepare_client_effect_keyed_generic_source_metadata(
      parent,
      lookup,
      identity,
      logical,
      evidence,
      retention,
      bounds.0,
      bounds.1,
      100,
      retained_source_metadata=retained,
    )
  }
  if listing_extent {
    let before = @resources.ledger_usage(ledger)
    assert_true(needed > 0L)
    assert_true(
      issue(source_evidence, needed - 1L)
      is Err(Assembly("generic_source_metadata_capacity")),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    let foreign = original_source_listing_fixture(
      observation,
      logical,
      authority_scope_cid="sha256:" + "d".repeat(64),
    )
    assert_true(
      issue(foreign, needed)
      is Err(Assembly("foreign_generic_source_observation")),
    )
  }
  match issue(source_evidence, needed) {
    Ok(value) =>
      assert_true(@publication.result_retention_bounds_equal(value, retention))
    Err(Assembly(reason)) => fail("generic metadata: " + reason)
    Err(_) => fail("generic metadata: typed refusal")
  }
  if listing_extent {
    assert_true(
      physical_equal(
        parent.generic.unwrap().sources[0].observation,
        source_evidence,
      ),
    )
    stop_client_keyed_lookup_input(lookup)
    let mut cleaned = false
    for _ in 0..<10000 {
      if cleanup_client_keyed_lookup_input(lookup, 64).unwrap() {
        cleaned = true
        break
      }
    }
    assert_true(cleaned)
    assert_true(parent.generic is None)
    @strategy.stop_captured_dag(dag)
    assert_true(@strategy.retire_captured_task_outputs(dag))
    stopped.val = true
    @row_host.close_accounted_row_run(run).unwrap()
    assert_true(
      @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
    )
    assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
    assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
    return
  }
  assert_true(
    client_effect_keyed_cached_dependency_bodies(parent, lookup, retention)
    is None,
  )
  assert_true(client_keyed_preview_provenance(lookup, retention) is None)
  let before_invalid = @resources.ledger_usage(ledger)
  assert_true(
    finish_client_effect_keyed_generic_publication_input(
      parent, lookup, "not-a-time", 1000000, 100000, 100,
    )
    is Err(Assembly("foreign_generic_completion")),
  )
  assert_eq(@resources.ledger_usage(ledger), before_invalid)
  let read = match
    finish_client_effect_keyed_generic_publication_input(
      parent, lookup, "2026-11-15T00:00:02.000Z", 1000000, 100000, 100,
    ) {
    Ok(value) => value
    Err(Assembly(reason)) => fail("generic completion: " + reason)
    Err(LookupLimit(reason)) => fail("generic completion limit: " + reason)
    Err(Dependency(Dependency(issue))) =>
      fail("generic dependency admission: " + @debug.to_string(issue))
    Err(Dependency(Static(issue))) =>
      fail("generic dependency catalog: " + @debug.to_string(issue))
    Err(Dependency(ForeignInput)) => fail("generic dependency foreign input")
    Err(Dependency(ConstructionRefused)) =>
      fail("generic dependency construction refused")
    Err(Dependency(_)) => fail("generic completion dependency")
    Err(_) => fail("generic completion: typed refusal")
  }
  assert_true(@execution.supplied_relation_read_available(read))
  assert_eq(@execution.supplied_relation_read_row_count(read), 0)
  let observed = issue_client_keyed_lookup_observation(
    lookup,
    client_request_authority_scope_cid(request),
    "2026-11-15T00:00:02.000Z",
  ).unwrap()
  assert_true(
    parent.generic is Some(state) &&
    state.completed is Some(completed) &&
    physical_equal(observed, completed.observation),
  )
  let bodies = client_effect_keyed_cached_dependency_bodies(
    parent, lookup, retention,
  ).unwrap()
  assert_true(bodies.length() > 0)
  guard client_keyed_preview_provenance(lookup, retention)
    is Some(GenericBarrierObservation(barrier, observation)) else {
    fail("original generic Preview provenance")
  }
  let has_body = (kind, cid) => {
    bodies.any(body => {
      @publication.captured_effect_dependency_body_kind(body) == kind &&
      @publication.captured_effect_dependency_body_cid(body) == cid
    })
  }
  assert_true(has_body("lookup_barrier", barrier))
  assert_true(has_body("source_evidence", observation))
  assert_eq(
    observation,
    @publication.run_evidence_value_identity(observed.source),
  )
  guard parent.generic is Some(state) &&
    state.sources is [left] &&
    state.completed is Some(completed) else {
    fail("original generic lookup completion")
  }
  let relation_cid = @publication.publication_contract_identity(
    completed.lookup_relation,
  )
  let derivation = @publication.result_ordering_derivation_contract(
    completed.lookup_ordering,
  )
  let derivation_cid = @publication.publication_contract_identity(derivation)
  assert_true(has_body("acquisition_relation", relation_cid))
  let retained_derivation = bodies
    .iter()
    .find_first(body => {
      @publication.captured_effect_dependency_body_kind(body) ==
      "derivation_evidence" &&
      @publication.captured_effect_dependency_body_cid(body) == derivation_cid
    })
    .unwrap()
  let references = @publication.captured_effect_dependency_body_references(
    retained_derivation, 65536,
  ).unwrap()
  assert_true(references.contains(("relation_computation", barrier)))
  assert_true(
    references.contains(
      (
        "acquisition_scope",
        @publication.publication_contract_identity(completed.scope),
      ),
    ),
  )
  for input in [left.relation, completed.relation] {
    let cid = @publication.publication_contract_identity(input)
    assert_true(references.contains(("acquisition_relation", cid)))
    assert_true(has_body("acquisition_relation", cid))
  }
  assert_true(
    client_keyed_preview_provenance(
      lookup,
      generic_keyed_retention_fixture(ceiling="2099-01-03T00:00:00.000Z"),
    )
    is None,
  )
  if distinct_requests {
    let identity = lookup.publication_identity.unwrap()
    assert_true(left.request_cid != identity.static_request_cid)
    assert_eq(identity.static_request, "{}")
    assert_true(has_body("request_values", identity.static_request_cid))
    assert_true(has_body("request_values", left.request_cid))
  }
  let before_cached = @resources.ledger_usage(ledger)
  assert_true(
    physical_equal(
      bodies,
      client_effect_keyed_cached_dependency_bodies(parent, lookup, retention).unwrap(),
    ),
  )
  assert_true(
    client_effect_keyed_cached_dependency_bodies(
      parent,
      lookup,
      generic_keyed_retention_fixture(ceiling="2099-01-03T00:00:00.000Z"),
    )
    is None,
  )
  assert_true(
    physical_equal(
      read,
      finish_client_effect_keyed_generic_publication_input(
        parent, lookup, "2026-11-15T00:00:02.000Z", 1000000, 100000, 100,
      ).unwrap(),
    ),
  )
  assert_eq(@resources.ledger_usage(ledger), before_cached)
  assert_true(
    issue_client_keyed_lookup_observation(
      lookup,
      "sha256:" + "9".repeat(64),
      "2026-11-15T00:00:02.000Z",
    )
    is Err(Assembly("foreign_generic_observation_authority")),
  )
  for body in bodies {
    let kind = @publication.captured_effect_dependency_body_kind(body)
    assert_false(kind.has_prefix("native_file_"))
    assert_false(kind == "acquisition_attempt_receipt")
  }
  stop_client_keyed_lookup_input(lookup)
  let before_cleanup = @resources.ledger_usage(ledger)
  assert_false(cleanup_client_keyed_lookup_input(lookup, 0).unwrap())
  assert_eq(@resources.ledger_usage(ledger), before_cleanup)
  assert_true(@row_host.row_capture_source(capture) is Ok(_))
  assert_true(client_keyed_preview_provenance(lookup, retention) is None)
  assert_true(
    client_effect_keyed_cached_dependency_bodies(parent, lookup, retention)
    is None,
  )
  let mut cleaned = false
  for _ in 0..<10000 {
    if cleanup_client_keyed_lookup_input(lookup, 64).unwrap() {
      cleaned = true
      break
    }
  }
  assert_true(cleaned)
  assert_true(parent.generic is None)
  assert_false(@execution.supplied_relation_read_available(read))
  let returned = @resources.ledger_usage(ledger)
  assert_eq(returned.attempts, before_cleanup.attempts)
  assert_true(returned.holdings > 0)
  assert_true(@row_host.row_capture_source(capture) is Ok(_))
  @strategy.stop_captured_dag(dag)
  assert_true(@strategy.retire_captured_task_outputs(dag))
  stopped.val = true
  @row_host.close_accounted_row_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).holdings, 0)
  assert_true(@row_host.row_capture_source(capture) is Err(_))
  assert_false(client_keyed_left_source_matches(lookup.left, source))
  assert_true(
    @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
  )
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
}
