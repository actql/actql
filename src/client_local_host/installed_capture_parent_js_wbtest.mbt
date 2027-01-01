///|
fn capture_parent_receive_limits() -> @duckdb_host.ClientQueryReceiveLimits {
  @duckdb_host.ClientQueryReceiveLimits::from_source(
    1000,
    { max_rows: 1000, max_cells: 1000, max_nodes: 1000, max_text_bytes: 10000, },
    {
      max_rows: 1000,
      max_bytes: 100000,
      max_nodes: 10000,
      max_text_bytes: 100000,
    },
    {
      max_nodes: 10000,
      max_text_bytes: 100000,
      max_depth: 100,
      max_work: 1000000,
    },
  )
}

///|
// Actual ordinary Root import with no physical Source opened. This tests the
// existing admission/Ledger consumer, not native backing or a database read.
// Preserve the original Array FFI/input boundary under this declaration only.
#warnings("-deprecated")
extern "js" fn capture_parent_original(
  loader : PublicationTestLoader,
  prepared : @publication_host.PreparedClientProgram,
  quote : FixedArray[Int64],
) -> @resources.OriginalNodeManagedRunReference =
  #|(loader,prepared,quote) => loader('../../../../../adapters/host-node/ordinary-node-resource-runtime.cjs').retainOrdinaryManagedRun(prepared,{planningWork:Number(quote[0]),attempts:Number(quote[1]),holdings:Number(quote[2]),transferBytes:quote[3],retainedBytes:quote[4],executionBytes:quote[5]},()=>{},()=>false)

///|
extern "js" fn capture_parent_contract(
  loader : PublicationTestLoader,
  name : String,
) -> String =
  #|(loader,name) => loader('node:fs').readFileSync(loader.resolve('../../../../../spec/contracts/'+name),'utf8')

///|
test "ordinary DuckDB capture demand uses the same admitted parent Ledger and refuses one-short capacity" {
  let prepared = installed_source_read_prepared_fixture()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let (source_ref, _) = @planning.query_requirement_source(
    original_row_requirement(prepared),
  )
  let requirement = prepare_local_query_requirement(
    prepared,
    0,
    0,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    registered_rows=Some({
      source_ref,
      max_rows: capture_parent_receive_limits().max_rows,
    }),
  ).unwrap()
  let loader = publication_test_loader(publication_test_url())
  let pending = @duckdb_host.prepare_client_duckdb_capture_capacity(
    requirement,
    "main",
    "records",
    capture_parent_contract(loader, "actql-query-acquisition.json"),
    capture_parent_contract(loader, "actql-query-process-evidence.json"),
    receive=capture_parent_receive_limits(),
  ).unwrap()
  let capacity = installed_pending_query_fixture(pending)
  let quote = installed_managed_capture_run_requirements(
    prepared,
    [capacity],
    [4096L],
    [2048L],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let request = @publication_host.prepare_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "capture-parent",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let original = capture_parent_original(
    loader,
    prepared,
    FixedArray::from_array(quote),
  )
  let admission = @resources.prepare_node_managed_run_admission(
    original, prepared,
  ).unwrap()
  let run = begin_installed_managed_run(admission, prepared, request).unwrap()
  let ledger = prepare_installed_managed_run_ledger(
    run,
    prepared,
    request,
    [capacity],
    [4096L],
    [2048L],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  assert_true(
    physical_equal(ledger, require_installed_managed_run(run).unwrap()),
  )
  let foreign_request = @publication_host.prepare_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "capture-parent-other",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  assert_true(
    check_installed_managed_run(run, prepared, foreign_request)
    is Err(ForeignOriginal),
  )
  assert_true(
    check_installed_managed_run(
      run,
      installed_source_read_prepared_fixture(),
      request,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  retire_installed_managed_run(run).unwrap()
  assert_true(require_installed_managed_run(run) is Err(Retired))
  let short_quote = quote.map(value => value)
  short_quote[4] -= 1L
  let short_original = capture_parent_original(
    loader,
    prepared,
    FixedArray::from_array(short_quote),
  )
  let short_admission = @resources.prepare_node_managed_run_admission(
    short_original, prepared,
  ).unwrap()
  let short_run = begin_installed_managed_run(
    short_admission, prepared, request,
  ).unwrap()
  assert_true(
    prepare_installed_managed_run_ledger(
      short_run,
      prepared,
      request,
      [capacity],
      [4096L],
      [2048L],
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    )
    is Err(InsufficientCapacity),
  )
  retire_installed_managed_run(short_run).unwrap()
}

///|
test "ordinary captured parent preserves RowSource binding and pending-child retirement" {
  let prepared = installed_source_read_prepared_fixture()
  let capacity = installed_row_capture_capacity(
    original_row_acquisition_fixture(original_row_requirement(prepared)),
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let quote = installed_managed_capture_run_requirements(
    prepared,
    [capacity],
    [4096L],
    [2048L],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let request = @publication_host.prepare_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "row-parent",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let original = capture_parent_original(
    publication_test_loader(publication_test_url()),
    prepared,
    FixedArray::from_array(quote),
  )
  let admission = @resources.prepare_node_managed_run_admission(
    original, prepared,
  ).unwrap()
  let run = begin_installed_managed_run(admission, prepared, request).unwrap()
  assert_true(
    prepare_installed_managed_run_ledger(
      run,
      prepared,
      request,
      [capacity],
      [4096L],
      [2048L],
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    )
    is Err(ForeignOriginal),
  )
  let read = begin_installed_managed_run_source_read(run, 0).unwrap()
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(run).unwrap()
  assert_true(require_installed_managed_run(run) is Err(Retired))
}

///|
test "DuckDB capture borrows the same Request Plan requirement and envelope once" {
  let calls = Ref(0)
  let (parent, input, prepared) = request_capture_fixture(current=() => {
    calls.val += 1
    true
  })
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let requirement = prepare_local_query_requirement(
    prepared,
    0,
    0,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let loader = publication_test_loader(publication_test_url())
  let pending = @duckdb_host.prepare_client_duckdb_capture_capacity(
    requirement,
    "main",
    "records",
    capture_parent_contract(loader, "actql-query-acquisition.json"),
    capture_parent_contract(loader, "actql-query-process-evidence.json"),
    receive=capture_parent_receive_limits(),
  ).unwrap()
  let capacity = installed_pending_query_fixture(pending)
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "same-DuckDB-plan",
  ).unwrap()
  let plan = prepare_installed_managed_capture_plan(
    prepared,
    request,
    [capacity],
    [4096L],
    [2048L],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    retained_output=true,
    provider_factory=_ => [],
    compute_engine=Some(@builtin.duckdb_compute_capability),
  ).unwrap()
  complete_request_capture_preparation(parent, input, plan).unwrap()
  let run = begin_request_capture_managed_run(parent, request).unwrap()
  let before = calls.val
  let (original_requirement, original_capacity) = installed_managed_pending_catalog_query(
    run, prepared, request, 0,
  ).unwrap()
  assert_eq(calls.val - before, 1)
  assert_true(physical_equal(original_requirement, requirement))
  assert_true(physical_equal(original_capacity, capacity))
  let before_projection = calls.val
  let capture_plan = installed_managed_catalog_query_plan_original(
    run, prepared, request,
  ).unwrap()
  assert_true(physical_equal(capture_plan, plan))
  let checked = @publication_host.prepared_client_graph(prepared)
  assert_false(physical_equal(capture_plan.graph, checked))
  assert_true(
    physical_equal(
      @strategy.graph_program(capture_plan.graph),
      @strategy.graph_program(checked),
    ),
  )
  assert_true(capture_plan.graph.bound_source_decisions() is Ok(_))
  // A cold receiver binds the original envelope in this plan, even when
  // another pending envelope carries the same checked request and amounts.
  let repeated = installed_pending_query_fixture(pending)
  assert_true(physical_equal(repeated.requirement, requirement))
  assert_eq(
    installed_capture_capacity_values(repeated),
    installed_capture_capacity_values(capacity),
  )
  assert_true(
    prepared_installed_restored_query_matches(capture_plan, 0, capacity),
  )
  assert_false(
    prepared_installed_restored_query_matches(capture_plan, 0, repeated),
  )
  assert_false(
    prepared_installed_restored_query_matches(capture_plan, 1, capacity),
  )
  assert_true(
    prepared_installed_catalog_query_capacity(capture_plan, 0) is None,
  )
  let (inputs, sequences) = prepared_installed_catalog_query_inputs(
    capture_plan, prepared, contracts, source_query_original_values, source_query_original_fragment,
  ).unwrap()
  assert_eq(calls.val, before_projection)
  assert_eq(inputs.length(), 1)
  assert_eq(sequences.length(), plan.sequences.length())
  for index, sequence in sequences {
    assert_true(physical_equal(sequence, plan.sequences[index]))
  }
  sequences.clear()
  assert_true(!plan.sequences.is_empty())
  assert_true(
    prepared_installed_catalog_query_inputs(
      capture_plan, prepared, contracts, source_query_original_values, "other fragment",
    )
    is None,
  )
  let (selected, envelope, scratch) = inputs[0]
  assert_true(physical_equal(selected, requirement))
  assert_true(physical_equal(envelope, capacity))
  assert_eq(scratch, 2048L)
  let foreign_prepared = installed_source_read_prepared_fixture()
  assert_eq(
    @publication_host.prepared_client_identity(foreign_prepared),
    @publication_host.prepared_client_identity(prepared),
  )
  assert_false(physical_equal(foreign_prepared, prepared))
  assert_true(
    prepared_installed_catalog_query_inputs(
      capture_plan, foreign_prepared, contracts, source_query_original_values, source_query_original_fragment,
    )
    is None,
  )
  let unbound = { ..capture_plan, graph: checked, }
  assert_true(
    prepared_installed_catalog_query_inputs(
      unbound, prepared, contracts, source_query_original_values, source_query_original_fragment,
    )
    is None,
  )
  let foreign_plan = { ..capture_plan, captures: [capacity], }
  assert_true(
    installed_managed_catalog_query_ledger(run, prepared, request, foreign_plan)
    is Err(ForeignOriginal),
  )
  let same_request_data = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    @publication_host.client_request_authority_scope_cid(request),
    @publication_host.client_request_caller_id(request),
  ).unwrap()
  assert_true(
    @publication_host.client_request_identity_relation(
      same_request_data, request,
    )
    is SameRequest,
  )
  assert_false(physical_equal(same_request_data, request))
  assert_true(
    installed_managed_catalog_query_plan_original(
      run, prepared, same_request_data,
    )
    is None,
  )
  let ledger = installed_managed_catalog_query_ledger(
    run, prepared, request, capture_plan,
  ).unwrap()
  assert_true(physical_equal(ledger, parent.ledger))
  let before = @resources.ledger_usage(parent.ledger)
  let reservation = @resources.reserve_attempt(ledger, 0L, 64L, 32L).unwrap()
  @resources.consume_reserved_attempt(ledger, reservation).unwrap()
  let allocation = @resources.retain_allocation(ledger, reservation, 64L).unwrap()
  let active = @resources.ledger_usage(parent.ledger)
  assert_eq(active.attempts, before.attempts + 1)
  assert_eq(active.held_bytes, before.held_bytes + 64L)
  assert_eq(
    active.reserved_execution_bytes,
    before.reserved_execution_bytes + 32L,
  )
  @resources.release_allocation(ledger, allocation).unwrap()
  @resources.settle_reservation(ledger, reservation).unwrap()
  let returned = @resources.ledger_usage(parent.ledger)
  assert_eq(returned.attempts, active.attempts)
  assert_eq(returned.held_bytes, before.held_bytes)
  assert_eq(returned.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_eq(returned.live_reservations, before.live_reservations)
  assert_true(
    installed_managed_pending_catalog_query(run, prepared, request, 1)
    is Err(ForeignOriginal),
  )
  let foreign = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "other-DuckDB-plan",
  ).unwrap()
  assert_true(
    installed_managed_pending_catalog_query(run, prepared, foreign, 0)
    is Err(ForeignOriginal),
  )
  assert_true(
    installed_managed_catalog_query_plan_original(run, prepared, foreign)
    is None,
  )
  assert_true(
    installed_managed_catalog_query_ledger(run, prepared, foreign, capture_plan)
    is Err(ForeignOriginal),
  )
  retire_installed_managed_run(run).unwrap()
  assert_true(
    installed_managed_pending_catalog_query(run, prepared, request, 0)
    is Err(Retired),
  )
  assert_true(
    installed_managed_catalog_query_plan_original(run, prepared, request)
    is None,
  )
  assert_true(
    installed_managed_catalog_query_ledger(run, prepared, request, capture_plan)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "installed DuckDB priority selects either eligible provider for the same checked requirement" {
  let requirement = original_row_requirement(
    installed_source_read_prepared_fixture(),
  )
  let loader = publication_test_loader(publication_test_url())
  let query = capture_parent_contract(loader, "actql-query-acquisition.json")
  let evidence = capture_parent_contract(
    loader, "actql-query-process-evidence.json",
  )
  let profile : @duckdb_host.ClientInstalledDuckDBProfile = {
    database_schema: "main",
    table: "records",
    query_contract_body: query,
    evidence_contract_body: evidence,
  }
  let (source_ref, _) = @planning.query_requirement_source(requirement)
  for
    (first, second) in [
      ("nativeQuery", "broadQuery"),
      ("broadQuery", "nativeQuery"),
    ] {
    let policy : Json = { "policy": "priority", "priority": [first, second] }
    let planning = @duckdb_host.check_installed_duckdb_planning(policy).unwrap()
    let chosen = @duckdb_host.select_installed_duckdb_acquisition(
      requirement,
      "records.duckdb",
      "main",
      "records",
      source_ref,
      query,
      evidence,
      Some(planning),
      receive=capture_parent_receive_limits(),
    ).unwrap()
    guard @json.parse(@duckdb_host.installed_duckdb_selection_document(chosen))
      is Object(fields) else {
      fail("missing planning diagnostics")
    }
    assert_eq(fields.get("status"), Some(Json::string("selected")))
    assert_eq(fields.get("selectedCandidate"), Some(Json::string(first)))
    assert_eq(
      fields.get("selectionBasis"),
      Some(Json::string("explicitPriority")),
    )
    assert_eq(fields.get("nativeSupported"), Some(Json::boolean(true)))
    assert_eq(fields.get("broadSupported"), Some(Json::boolean(true)))
    let installed = @duckdb_host.prepare_client_resident_duckdb_acquisition(
      requirement,
      profile,
      installed_planning=("records.duckdb", planning),
      receive=capture_parent_receive_limits(),
    ).unwrap()
    match @duckdb_host.configured_capture_owner(installed) {
      Native(_) => assert_eq(first, "nativeQuery")
      Broad(_) => assert_eq(first, "broadQuery")
    }
  }
}

///|
test "installed DuckDB estimates select exact providers and retain evidence for deferred acquisition" {
  let requirement = original_row_requirement(
    installed_source_read_prepared_fixture(),
  )
  let loader = publication_test_loader(publication_test_url())
  let query = capture_parent_contract(loader, "actql-query-acquisition.json")
  let evidence = capture_parent_contract(
    loader, "actql-query-process-evidence.json",
  )
  let requirement_cid = @planning.query_requirement_cid(requirement)
  let (source_ref, _) = @planning.query_requirement_source(requirement)
  let estimate = fn(
    database : String,
    input_cid : String,
    work_slots : Array[Int32],
    duration : Json,
    transfer : Int32,
    retained : Int32,
  ) -> Json {
    {
      "inputConditions": {
        "requirementCid": input_cid,
        "source": {
          "database": database,
          "schema": "main",
          "sourceRef": source_ref,
          "table": "records",
        },
      },
      "unit": "milliseconds",
      "basis": "Independent fixture estimate",
      "estimates": [{ "workSlots": work_slots, "milliseconds": duration }],
      "quantities": {
        "transferBytes": transfer,
        "retainedBytes": retained,
        "moneyUnits": Json::null(),
      },
    }
  }
  let broad = estimate(
    "records.duckdb",
    requirement_cid,
    Array::makei(8, index => index),
    Json::number(20.0),
    421,
    303,
  )
  for
    (milliseconds, expected, index) in [
      (Json::number(10.0), "nativeQuery", 0),
      (Json::number(20.0), "nativeQuery", 0),
      (Json::number(30.0), "broadQuery", 1),
      (Json::null(), "", -1),
    ] {
    let native = estimate(
      "records.duckdb",
      requirement_cid,
      Array::makei(7, offset => offset),
      milliseconds,
      137,
      103,
    )
    let candidates : Json = { "nativeQuery": native, "broadQuery": broad }
    let policy = @duckdb_host.check_installed_duckdb_planning({
      "policy": "estimatedLatency",
      "candidates": candidates,
    }).unwrap()
    let selected = @duckdb_host.select_installed_duckdb_acquisition(
      requirement,
      "records.duckdb",
      "main",
      "records",
      source_ref,
      query,
      evidence,
      Some(policy),
      receive=capture_parent_receive_limits(),
    ).unwrap()
    guard @json.parse(
        @duckdb_host.installed_duckdb_selection_document(selected),
      )
      is Object(fields) else {
      fail("missing planning diagnostics")
    }
    assert_eq(fields["requirementCid"], Json::string(requirement_cid))
    assert_eq(fields["policy"], Json::string("estimatedLatency"))
    assert_eq(fields["selectionBasis"], Json::string("estimatedLatency"))
    assert_eq(fields["evidence"], candidates)
    assert_eq(fields["nativeSupported"], Json::boolean(true))
    assert_eq(fields["broadSupported"], Json::boolean(true))
    guard fields["candidates"] is Array([Object(native), Object(broad)]) else {
      fail("missing candidate diagnostics")
    }
    assert_eq(native["candidate"], Json::string("nativeQuery"))
    assert_eq(broad["candidate"], Json::string("broadQuery"))
    assert_eq(native["transferBytes"], Json::string("137"))
    assert_eq(broad["retainedBytes"], Json::string("303"))
    if index < 0 {
      assert_eq(fields["status"], Json::string("deferred"))
      assert_eq(fields["reason"], Json::string("Deferred"))
      assert_eq(fields["selectedCandidate"], Json::null())
      assert_true(@duckdb_host.installed_duckdb_dispatch(selected) is Deferred)
      guard fields["missing"] is Array(missing) else {
        fail("missing estimate gaps")
      }
      assert_eq(
        missing,
        Array::makei(7, slot => {
          Json::string(
            "nativeQuery.workSlots[" + slot.to_string() + "].milliseconds",
          )
        }),
      )
    } else {
      assert_eq(fields["status"], Json::string("selected"))
      assert_eq(fields["reason"], Json::string("EstimatedFastest"))
      assert_eq(fields["selectedCandidate"], Json::string(expected))
      assert_eq(fields["selectedIndex"], Json::number(index.to_double()))
      assert_eq(fields["missing"], Json::array([]))
      assert_true(
        if index == 0 {
          @duckdb_host.installed_duckdb_dispatch(selected) is Native(_)
        } else {
          @duckdb_host.installed_duckdb_dispatch(selected) is Broad(_)
        },
      )
    }
  }
  let foreign = estimate(
    "unrelated.duckdb",
    "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    Array::makei(7, offset => offset),
    Json::number(1.0),
    137,
    103,
  )
  for
    (candidates, gaps) in [
      (Json::empty_object(), ["nativeQuery.evidence", "broadQuery.evidence"]),
      (
        { "nativeQuery": foreign, "broadQuery": broad },
        [
          "nativeQuery.inputConditions.requirementCid", "nativeQuery.inputConditions.source.database",
        ],
      ),
    ] {
    let policy = @duckdb_host.check_installed_duckdb_planning({
      "policy": "estimatedLatency",
      "candidates": candidates,
    }).unwrap()
    let selected = @duckdb_host.select_installed_duckdb_acquisition(
      requirement,
      "records.duckdb",
      "main",
      "records",
      source_ref,
      query,
      evidence,
      Some(policy),
      receive=capture_parent_receive_limits(),
    ).unwrap()
    assert_true(@duckdb_host.installed_duckdb_dispatch(selected) is Deferred)
    guard @json.parse(
        @duckdb_host.installed_duckdb_selection_document(selected),
      )
      is Object(fields) &&
      fields["missing"] is Array(missing) else {
      fail("missing original estimate gaps")
    }
    assert_eq(
      missing[missing.length() - gaps.length():].to_owned(),
      gaps.map(Json::string),
    )
    guard fields["evidence"] is Object(admitted) else {
      fail("missing admitted estimates")
    }
    assert_false(admitted.contains("nativeQuery"))
  }
}

///|
test "installed DuckDB envelope shares pending acceptance and rejects a short or Row budget" {
  let prepared = installed_source_read_prepared_fixture()
  let requirement = original_row_requirement(prepared)
  let loader = publication_test_loader(publication_test_url())
  let query = capture_parent_contract(loader, "actql-query-acquisition.json")
  let evidence = capture_parent_contract(
    loader, "actql-query-process-evidence.json",
  )
  let pending = @duckdb_host.prepare_client_duckdb_capture_capacity(
    requirement,
    "main",
    "records",
    query,
    evidence,
    receive=capture_parent_receive_limits(),
  ).unwrap()
  let selected = @duckdb_host.native_capture_configuration(
    @duckdb_host.prepare_client_duckdb_acquisition(
      requirement,
      "main",
      "records",
      query,
      evidence,
      receive=capture_parent_receive_limits(),
    ).unwrap(),
  )
  let original = installed_pending_query_fixture(pending)
  assert_true(
    @duckdb_host.client_duckdb_capture_capacity_accepts(pending, selected),
  )
  let accepts = envelope => {
    guard installed_query_capture_capacity_parts(envelope)
      is Some((owner, retained, execution)) else {
      return false
    }
    @duckdb_host.duckdb_capture_capacity_accepts(
      owner, retained, execution, selected,
    )
  }
  assert_true(accepts(original))
  let actual = @duckdb_host.configured_capture_capacity(selected).unwrap()
  let installed = installed_selected_query_capture_capacity(
    requirement,
    actual.retained_bytes,
    actual.execution_bytes,
    selected.query_placement().unwrap(),
  ).unwrap()
  let foreign = original_row_requirement(
    installed_source_read_prepared_fixture(),
  )
  assert_true(installed_selected_query_matches(installed, requirement))
  assert_false(installed_selected_query_matches(installed, foreign))
  assert_false(installed_selected_query_matches(original, requirement))
  let short = installed_pending_query_capture_capacity(
    requirement,
    actual.retained_bytes - 1L,
    actual.execution_bytes,
  ).unwrap()
  assert_false(accepts(short))
  let row = installed_row_capture_capacity(
    original_row_acquisition_fixture(requirement),
  ).unwrap()
  assert_false(accepts(row))
}

///|
test "installed DuckDB selects the only eligible Broad provider without estimates" {
  let prepared = single_installed_prepared(
    document=source_query_original_document.replace(
      old="id > 0",
      new="id + 1 > 2",
    ),
  )
  let requirement = original_row_requirement(prepared)
  let (source_ref, _) = @planning.query_requirement_source(requirement)
  let loader = publication_test_loader(publication_test_url())
  let planning = @duckdb_host.check_installed_duckdb_planning({
    "policy": "estimatedLatency",
    "candidates": Json::empty_object(),
  }).unwrap()
  let selected = @duckdb_host.select_installed_duckdb_acquisition(
    requirement,
    "records.duckdb",
    "main",
    "records",
    source_ref,
    capture_parent_contract(loader, "actql-query-acquisition.json"),
    capture_parent_contract(loader, "actql-query-process-evidence.json"),
    Some(planning),
    receive=capture_parent_receive_limits(),
  ).unwrap()
  guard @json.parse(@duckdb_host.installed_duckdb_selection_document(selected))
    is Object(fields) else {
    fail("missing planning diagnostics")
  }
  assert_eq(fields["policy"], Json::string("estimatedLatency"))
  assert_eq(fields["selectionBasis"], Json::string("onlyEligible"))
  assert_eq(fields["status"], Json::string("selected"))
  assert_eq(fields["selectedCandidate"], Json::string("broadQuery"))
  assert_eq(fields["selectedIndex"], Json::number(0.0))
  assert_eq(fields["nativeSupported"], Json::boolean(false))
  assert_eq(fields["broadSupported"], Json::boolean(true))
  assert_true(@duckdb_host.installed_duckdb_dispatch(selected) is Broad(_))
}

///|
test "query acquisition observation binds the checked Source and ordered output rows" {
  let requirement = original_row_requirement(
    installed_source_read_prepared_fixture(),
  )
  let (source_ref, _) = @planning.query_requirement_source(requirement)
  // Keep the received order independent of any later Compute sort.
  let rows = "[{\"id\":3},{\"id\":1},{\"id\":2}]"
  let ordered_cid = "sha256:" + @sha.text_hex(rows).unwrap()
  let received : @planning.QueryReceiptMaterial = {
    rows_cid: ordered_cid,
    rows: 3,
    bytes: rows.length(),
  }
  let artifacts = @planning.build_native_query_record_artifacts(
    requirement,
    received,
    1,
    _ => "id",
    "fixture-process",
    "1",
    {
      max_work: 4096,
      max_fields: 16,
      max_parameters: 16,
      max_bytes: 16000,
      max_nodes: 1000,
      max_depth: 16,
    },
  ).unwrap()
  let (observation, _, _, _) = @planning.build_query_observation_artifact(
    artifacts,
    { max_bytes: 16000, max_nodes: 1000, max_depth: 16, },
  ).unwrap()
  guard @json.parse(@encode.document_text(observation)) is Object(fields) &&
    fields["owner"] is Object(owner) &&
    fields["coverage"] is Object(coverage) &&
    fields["output"] is Object(output) else {
    fail("missing acquisition observation")
  }
  assert_eq(fields["version"], Json::string("actql-query-observation/0.1"))
  assert_eq(
    fields["requirement_cid"],
    Json::string(@planning.query_requirement_cid(requirement)),
  )
  assert_eq(fields["source_ref"], Json::string(source_ref))
  assert_eq(fields["retention"], Json::string("process"))
  assert_eq(owner["stage"], Json::string("acquire"))
  assert_eq(owner["input"], Json::string("remote"))
  assert_eq(coverage["complete"], Json::boolean(true))
  assert_eq(output["row_count"], Json::number(3.0))
  assert_eq(output["rows_cid"], Json::string(ordered_cid))
}
