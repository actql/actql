///|
// Existing ordinary managed Root with explicit no-I/O current/cleanup ports.
// This is a source-component connection, not an installed artifact, physical
// backing, Account/Effect grant or successful provider operation.
// Preserve the original Array FFI/input boundary under this declaration only.
#warnings("-deprecated")
extern "js" fn effect_wrong_purpose_test_original(
  loader : PublicationTestLoader,
  plan : ClientInstalledEffectManagedPlan,
  quote : FixedArray[Int64],
  current : () -> Unit,
) -> @resources.OriginalNodeManagedRunReference =
  #|(loader,plan,quote,current) => loader('../../../../../adapters/host-node/ordinary-node-resource-runtime.cjs').retainOrdinaryManagedRun(plan,{planningWork:Number(quote[0]),attempts:Number(quote[1]),holdings:Number(quote[2]),transferBytes:quote[3],retainedBytes:quote[4],executionBytes:quote[5]},current,()=>false)

///|
fn effect_wrong_purpose_test_admission(
  plan : ClientInstalledEffectManagedPlan,
  quote : Array[Int64],
  current~ : () -> Unit = () => (),
) -> @resources.NodeManagedRunAdmission[ClientInstalledEffectManagedPlan] {
  let original = effect_wrong_purpose_test_original(
    publication_test_loader(publication_test_url()),
    plan,
    FixedArray::from_array(quote),
    current,
  )
  @resources.prepare_node_managed_run_admission(original, plan).unwrap()
}

///|
// Adopt the original initial input and staged Plan through the production
// preparation-owned entry. The existing 10-byte component carrier remains
// live beside the Plan, not complete ordinary constructor funding.
fn effect_parent_test_preparation(
  plan : ClientInstalledEffectManagedPlan,
  quote : Array[Int64],
  current~ : () -> Unit = () => (),
) -> (
  Array[Int32],
  @resources.NodePreparationAdmission[Array[Int32]],
  @resources.Ledger,
  @resources.PreparationCapacity[Array[Int32], ClientInstalledEffectManagedPlan],
) {
  let original = quote.copy()
  original[4] += 10L
  original[5] += 10L
  effect_preparation_test_capacity(plan, original, current~)
}

///|
test "initial preparation adopts one original Effect plan and same Ledger through retirement" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  assert_true(
    physical_equal(
      installed_effect_managed_operation_plan(run, prepared, request).unwrap(),
      plan,
    ),
  )
  let ledger = prepare_installed_effect_managed_run_ledger(
    run,
    prepared,
    request,
    [],
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  assert_eq(@resources.ledger_limits(ledger), {
    ..plan.limits,
    retained_bytes: plan.limits.retained_bytes + 10L,
    execution_bytes: plan.limits.execution_bytes + 10L,
  })
  let copied_request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "effect-operation-plan",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  assert_true(copied_request == request)
  assert_true(
    check_installed_effect_managed_run(run, prepared, copied_request)
    is Err(ForeignOriginal),
  )
  assert_true(
    prepare_installed_effect_managed_run_ledger(
      run,
      prepared,
      copied_request,
      [],
      [],
      [],
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    )
    is Err(ForeignOriginal),
  )
  let foreign_contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  assert_true(
    prepare_installed_effect_managed_run_ledger(
      run,
      prepared,
      request,
      [],
      [],
      [],
      foreign_contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    physical_equal(
      prepare_installed_effect_managed_run_ledger(
        run,
        prepared,
        request,
        [],
        [],
        [],
        contracts,
        source_query_original_values,
        Some(source_query_original_fragment),
        None,
      ).unwrap(),
      ledger,
    ),
  )
  retire_installed_managed_run(run).unwrap()
  assert_true(run.preparation is None)
  assert_true(require_installed_managed_run(run) is Err(Retired))
  assert_eq(
    @resources.cleanup_node_preparation_admission(initial),
    Err(@resources.AlreadyConsumed),
  )
}

///|
test "admission for an equal-quote different Effect plan cannot begin this plan" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let foreign = effect_operation_plan_fixture(prepared, request, contracts)
  assert_eq(
    prepared_installed_effect_managed_requirements(plan),
    prepared_installed_effect_managed_requirements(foreign),
  )
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  assert_true(
    begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, foreign,
    )
    is Err(Resource(ForeignOriginal)),
  )
  // Refusing the foreign plan did not start/consume a different original.
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  retire_installed_managed_run(run).unwrap()
}

///|
test "one-short actual Effect operation refuses before allocation and retains its original cleanup" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  for field in [1, 3, 4, 5] {
    let quote = prepared_installed_effect_managed_requirements(plan)
    // First member: one physical attempt, 17 transfer bytes, 100 retained
    // bytes and 200 execution bytes. Fixed controls/body coexist separately.
    quote[field] = match field {
      1 => 0L
      3 => 16L
      4 =>
        10L +
        @execution.execution_capacity_retained_bytes(
          plan.operation_control_capacity,
        ) +
        100L -
        1L
      _ => plan.operation_control_idle_execution + 200L - 1L
    }
    let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
      plan, quote,
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, plan,
    ).unwrap()
    retain_installed_effect_operation_controls_before_construction(
      owner, prepared, request, plan,
    ).unwrap()
    |> ignore
    let before = @resources.ledger_usage(ledger)
    let refused = borrow_installed_effect_operation(
      owner, prepared, request, plan, 0, false, 0, 0, "operation",
    )
    match field {
      1 => assert_true(refused is Err(Ledger(AttemptLimit)))
      3 => assert_true(refused is Err(Ledger(TransferLimit)))
      4 => assert_true(refused is Err(Ledger(RetentionLimit)))
      _ => assert_true(refused is Err(Ledger(ExecutionLimit)))
    }
    assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts)
    assert_eq(
      @resources.ledger_usage(ledger).transferred_bytes,
      before.transferred_bytes,
    )
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    assert_eq(
      @resources.cleanup_node_preparation_admission(initial),
      Err(@resources.AlreadyConsumed),
    )
  }
}

///|
test "same Effect parent retains pending operation budget and never refunds consumed Starts" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  let ledger = prepare_installed_effect_managed_run_ledger(
    run,
    prepared,
    request,
    [],
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  // One explicit resource use/cleanup port; no real send or ACK is implied.
  let reservation = @resources.reserve_attempt(ledger, 13L, 300L, 500L).unwrap()
  @resources.consume_reserved_attempt(ledger, reservation).unwrap()
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(
    physical_equal(
      installed_effect_managed_operation_plan(run, prepared, request).unwrap(),
      plan,
    ),
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  @resources.settle_reservation(ledger, reservation).unwrap()
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_eq(@resources.ledger_usage(ledger).reserved_attempts, 0)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_true(run.preparation is None)
}

///|
test "planned Source parent consumes only the original quoted acquisition and capacity" {
  let plan = effect_operation_source_plan_fixture()
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let (declaration, requirement, acquisition, capacity) = prepared_installed_effect_managed_source(
    plan, 0,
  ).unwrap()
  let read = begin_installed_managed_run_source_read(run, 0).unwrap()
  attach_installed_source_read_acquisition(
    read, declaration, requirement, acquisition, 0, 0,
  ).unwrap()
  let ledger = prepare_installed_effect_managed_run_ledger(
    run,
    plan.prepared,
    plan.request,
    [capacity],
    plan.transport_bytes,
    plan.transport_execution_bytes,
    plan.installed_contracts,
    plan.values_body,
    plan.fragment_body,
    plan.ordered_body,
  ).unwrap()
  let copied = { ..capacity, }
  assert_true(
    prepare_installed_effect_managed_run_ledger(
      run,
      plan.prepared,
      plan.request,
      [copied],
      plan.transport_bytes,
      plan.transport_execution_bytes,
      plan.installed_contracts,
      plan.values_body,
      plan.fragment_body,
      plan.ordered_body,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    physical_equal(require_installed_managed_run(run).unwrap(), ledger),
  )
  // No Source start occurred; retire only these original unstarted aliases.
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(run).unwrap()
}

///|
test "physical extent membership retains original identity without another current callback" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let current_calls = Ref(0)
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
    current=() => current_calls.val += 1,
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  let physical = prepared_installed_effect_managed_operation(
    plan, 0, true, 0, "operation",
  ).unwrap()
  let pure = prepared_installed_effect_managed_operation(
    plan, 0, true, 2, "operation",
  ).unwrap()
  let before = current_calls.val
  check_installed_effect_operation_extent(run, physical).unwrap()
  assert_true(
    check_installed_effect_operation_extent(run, pure) is Err(Unsupported),
  )
  let copied = { ..physical, }
  assert_true(
    check_installed_effect_operation_extent(run, copied) is Err(ForeignOriginal),
  )
  assert_eq(current_calls.val, before)
  retire_installed_managed_run(run).unwrap()
  assert_true(
    check_installed_effect_operation_extent(run, physical)
    is Err(ForeignOriginal),
  )
}

///|
// Real checked compilation and nominal Run binding, with explicit in-memory
// publication Allow DATA. This is not actual Account/Journal admission.
fn effect_parent_bound_run(
  prepared : @publication_host.PreparedClientEffectComputation,
) -> @publication_host.PreparedClientEffectRun {
  effect_parent_bound_compilation(prepared).1
}

///|
fn effect_parent_bound_compilation(
  prepared : @publication_host.PreparedClientEffectComputation,
  normalization~ : @publication_host.ClientEffectNormalization? = None,
) -> (
  @publication_host.ClientEffectCompilation,
  @publication_host.PreparedClientEffectRun,
) {
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
  let compiled = @publication_host.issue_prepared_client_effect_compilation(
    prepared,
    manifests,
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    10000,
    1000000,
    100000,
    100,
    normalization~,
    source_free_policy=None,
  ).unwrap()
  let allowed = @publication_host.issue_client_effect_allowed_run(
    compiled,
    "sha256:" + "c".repeat(64),
    "sha256:" + "d".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_effect_run_definition(
    allowed, "scope", "planned-effect-compute", "2026-10-25T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let bound = @publication_host.bind_client_effect_compiled_run(
    prepared, allowed, definition,
  ).unwrap()
  (compiled, bound)
}

///|
test "Effect Debug preflights the original managed Plan before any Compute attempt" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let (compiled, bound) = effect_parent_bound_compilation(prepared)
  let quote = prepared_installed_effect_managed_requirements(plan)
  let wire = @publication_host.client_effect_static_computation_plan_view(
    prepared, compiled, 65536, 4096, 64,
  ).unwrap()
  let view = @publication.parse_interactive_run_control_shape(
    "plan_view", wire, 65536, 4096, 64,
  ).unwrap()
  let original = @identity.object_field(view, "logical_map").unwrap()
  let map = @publication.admit_interactive_run_evidence_value(
    "logical_map", original, 65536, 4096, 64,
  ).unwrap()
  let map_cid = @publication.run_evidence_value_identity(map)
  guard @identity.object_field(original, "steps")
    is Some(@identity.Array(steps)) &&
    @identity.object_field(@identity.array_at(steps, 0).unwrap(), "step_id")
    is Some(@identity.String(entry)) else {
    fail("the actual compiler's Map includes its entry Step")
  }
  let work = 13
  assert_eq(@identity.array_count(steps), 1)
  assert_eq(@strategy.graph_task_count(plan.graph), 1)
  assert_eq(@strategy.graph_data_count(plan.graph), 0)
  assert_eq(@strategy.graph_control_count(plan.graph), 0)
  quote[0] += work.to_int64()
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan, quote,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    preflight_installed_effect_compute_steps(
      owner,
      bound,
      request,
      map,
      map_cid,
      work - 1,
    )
    is Err(Ledger(PlanningLimit)),
  )
  assert_true(
    preflight_installed_effect_compute_steps(
      owner,
      bound,
      request,
      map,
      "sha256:" + "f".repeat(64),
      work,
    )
    is Err(ForeignOriginal),
  )
  let copied_request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "effect-operation-plan",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  assert_true(copied_request == request)
  assert_true(
    preflight_installed_effect_compute_steps(
      owner, bound, copied_request, map, map_cid, work,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(ledger).planning_work, before.planning_work)
  assert_eq(
    preflight_installed_effect_compute_steps(
      owner, bound, request, map, map_cid, work,
    ).unwrap(),
    Some(entry),
  )
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.planning_work, before.planning_work + work)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_false(owner.source_free_opening)
  assert_true(owner.source_free_captured is None)
  retire_installed_managed_run(owner).unwrap()
}

///|
test "planned Effect Compute executes retained sequence on the original managed parent Ledger" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let factories = Ref(0)
  let plan = effect_operation_plan_fixture(prepared, request, contracts, provider_factory=_ => {
    factories.val += 1
    []
  })
  assert_eq(factories.val, 1)
  let bound = effect_parent_bound_run(prepared)
  // The selected original has one actual row. A theoretical whole-Run
  // maximum is not a startup allocation; retain a genuinely smaller policy.
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[0] -= 1L
  // The preparation fixture adds its existing ten-byte input carrier.
  quote[5] -= 11L
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan, quote,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  let ledger = require_installed_managed_run(owner).unwrap()
  assert_false(
    installed_effect_limits_fit(plan.limits, @resources.ledger_limits(ledger)),
  )
  let (host, captured, sequences) = open_installed_effect_managed_host(
      owner,
      bound,
      [],
    )
    .unwrap()
    .unwrap()
  assert_eq(factories.val, 1)
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(host),
  ).unwrap()
  assert_true(
    physical_equal(
      @local_driver.local_dispatch_original_preparation(installed).unwrap(),
      plan.configuration.dispatch,
    ),
  )
  let dag = @strategy.captured_effect_run_dag(captured)
  assert_true(physical_equal(@strategy.captured_dag_ledger(dag), ledger))
  assert_true(
    physical_equal(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(host)),
      dag,
    ),
  )
  assert_true(physical_equal(sequences, plan.sequences))
  assert_true(physical_equal(sequences[0], plan.compute_sequences[0]))
  assert_true(physical_equal(owner.source_free_captured.unwrap(), dag))
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  assert_true(
    open_installed_effect_managed_host(owner, bound, []) is Err(AlreadyBound),
  )
  let execution = open_retained_effect_local_tasks_guarded(
      host,
      captured,
      64,
      10000,
      () => true,
      receive_input=(_, _, _, _) => Err(UnsupportedGraph),
    )
    .bind(drive_local_task_execution_scope)
    .unwrap()
  assert_eq(execution.rows().unwrap(), ["{\"id\":1}"])
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_true(execution.close())
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_true(owner.source_free_captured is None)
}

///|
test "mapped CREATE pins the selected Values Unit across a distinct earlier Result with the same name" {
  assert_mapped_create_values_unit_with_earlier_result(imported=false)
}

///|
test "mapped CREATE borrows the original Values Result at its checked receiving port" {
  assert_mapped_create_values_unit_with_earlier_result(imported=true)
}

///|
fn assert_mapped_create_values_unit_with_earlier_result(
  imported~ : Bool,
) -> Unit raise {
  let document =
    #|{"version":"actql/0.1","id":"mapped-values-units","stages":[{"id":"prelude","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":9}]},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["id"]}}},{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["id"]}},"effects":{"first":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"}}},"second":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"}}}}}],"results":{"rows":{"from":{"stage":"main","result":"rows"}}}}
  let document = if imported {
    let independent =
      #|"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"seed"}]
    let dependent =
      #|"id":"main","inputs":{"prior":{"result":{"stage":"prelude","result":"rows"}}},"from":"prior","steps":[{"select":["id"],"as":"seed"}]
    document.replace(old=independent, new=dependent)
  } else {
    document
  }
  // The existing CRM test mapping is UPDATE-only. Pin an independent
  // CREATE permission rule and its original mapping and environment CIDs.
  let bundle_cid = "sha256:3c291e337104d6a4a8be962da2b424e67f8aa666253f441ab11f13b248c89aca"
  let bundle = source_query_original_environment
    .replace(
      old="\"effect_kind\":\"update\",\"permissions\":[\"scope:update\"],\"selector_class\":\"id\"",
      new="\"effect_kind\":\"create\",\"permissions\":[\"scope:create\"],\"selector_class\":\"none\"",
    )
    .replace(
      old="sha256:6b7f55c5a13eb57ce8c6b54d8b77abd5854b47ec29c461530bd0ad4274d097d8",
      new="sha256:c7428d35dab84b097b949cc391dbec04a20b976062889a5a6cba796b72a88572",
    )
    .replace(
      old="sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
      new=bundle_cid,
    )
  let environment = @publication_host.admit_client_check_environment(
    bundle,
    bundle_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let prepare = () => {
    @publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      @publication_host.client_standard_effect_computation_limits(),
    ).unwrap()
  }
  let owner = prepare()
  let proof = @publication_host.issue_prepared_client_effect_selected_normalization(
    owner,
  ).unwrap()
  let request = @publication_host.prepare_client_effect_request_identity(
    owner,
    "sha256:" + "a".repeat(64),
    "two-create",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let extent = prepare_installed_effect_operation_extent(
    "operation",
    @execution.execution_capacity(4L, 8L).unwrap(),
    3L,
    true,
  ).unwrap()
  let members = ["first", "second"].map(name => {
    prepare_installed_effect_operation_demand(owner, 1, name, [extent], [extent]).unwrap()
  })
  let plan = prepare_installed_effect_managed_source_plan(
    owner,
    request,
    [],
    "",
    "",
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    members,
    provider_factory=_ => [],
  ).unwrap()
  let bound = effect_parent_bound_compilation(owner, normalization=Some(proof)).1
  let quote = prepared_installed_effect_managed_requirements(plan)
  // Same parent as the dependency pin fixture, with the original input
  // carrier held beside the live operation controls.
  quote[4] = 536870912L - 10L
  quote[5] = 536870912L - 10L
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan, quote,
  )
  let parent = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, owner, request, plan,
  ).unwrap()
  let ledger = require_installed_managed_run(parent).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    parent, owner, request, plan,
  ).unwrap()
  |> ignore
  let (host, captured, sequences) = open_installed_effect_managed_host(
      parent,
      bound,
      [],
    )
    .unwrap()
    .unwrap()
  assert_eq(sequences.length(), 2)
  let execution = open_retained_effect_local_tasks_guarded(
      host,
      captured,
      64,
      10000,
      () => true,
      receive_input=(_, _, _, _) => Err(UnsupportedGraph),
    )
    .bind(drive_local_task_execution_scope)
    .unwrap()
  let row = if imported { "{\"id\":9}" } else { "{\"id\":1}" }
  assert_eq(execution.rows().unwrap(), [row])
  let pins = pin_installed_effect_sources(
    parent, owner, request, plan, captured, 2,
  ).unwrap()
  assert_eq(@strategy.captured_effect_inputs_count(pins), 2)
  let issue = fn(prepared, index) {
    guard @strategy.captured_effect_inputs_match_captured_run(
        pins,
        @strategy.captured_effect_run_dag(captured),
      ) &&
      @strategy.captured_effect_inputs_match_computation(
        pins,
        @publication_host.prepared_client_effect_computation_graph(prepared),
      ) else {
      return Err(
        @publication_host.ClientEffectLocalInvocationIssue::ForeignCapturedInput,
      )
    }
    guard @strategy.captured_effect_input_at(pins, index) is Some(source) else {
      return Err(
        @publication_host.ClientEffectLocalInvocationIssue::MissingCapturedInput,
      )
    }
    let stage = @strategy.captured_effect_input_stage(source)
    let retention = original_retention_test_contract("sha256:" + "4".repeat(64))
    match
      @publication_host.issue_completed_client_effect_unit_evidence(
        @publication_host.CapturedPreview(
          prepared,
          pins,
          captured,
          stage,
          [],
          None,
          None,
        ),
        retention,
        16384,
        1024,
        20,
        (_, _) => true,
      ) {
      Ok((invocation, None)) => Ok(invocation)
      Ok((_, Some(_))) => Err(@publication_host.NotSourceFree)
      Err(Invocation(issue)) => Err(issue)
      Err(_) => Err(@publication_host.Encoding)
    }
  }
  for index in 0..<2 {
    let input = @strategy.captured_effect_input_at(pins, index).unwrap()
    assert_eq(@strategy.captured_effect_input_stage(input), 1)
    if imported {
      assert_true(issue(owner, index) is Err(NotSourceFree))
      continue
    }
    let invocation = match issue(owner, index) {
      Ok(value) => value
      Err(reason) => fail(@debug.to_string(reason))
    }
    assert_true(
      @publication_host.client_effect_local_invocation_matches(
        invocation, owner, 1,
      ),
    )
    assert_false(
      @publication_host.client_effect_local_invocation_matches(
        invocation, owner, 0,
      ),
    )
  }
  assert_true(issue(owner, 2) is Err(MissingCapturedInput))
  let foreign = prepare()
  assert_true(issue(foreign, 0) is Err(ForeignCapturedInput))
  if imported {
    let edge = @strategy.capture_effect_result_import(pins, 1, 0, 10000).unwrap()
    let stage = @strategy.captured_effect_local_result_stage(
      @strategy.captured_effect_result_import_producer(edge),
    )
    let issue_original = prepared => {
      @publication_host.issue_completed_client_effect_unit_evidence(
        @publication_host.CapturedPreview(
          prepared,
          pins,
          captured,
          stage,
          [],
          None,
          None,
        ),
        original_retention_test_contract("sha256:" + "4".repeat(64)),
        16384,
        1024,
        20,
        (_, _) => true,
      )
    }
    let (original, evidence) = issue_original(owner).unwrap()
    assert_true(evidence is None)
    assert_true(
      @publication_host.client_effect_local_invocation_matches(
        original, owner, 0,
      ),
    )
    assert_false(
      @publication_host.client_effect_local_invocation_matches(
        original, owner, 1,
      ),
    )
    assert_true(
      issue_original(foreign) is Err(Invocation(ForeignCapturedInput)),
    )
  }
  assert_true(@strategy.release_captured_effect_inputs(pins))
  assert_true(issue(owner, 0) is Err(ForeignCapturedInput))
  assert_true(execution.close())
  retire_installed_managed_run(parent).unwrap()
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts, 2)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
test "Effect Debug rejects a foreign physical start during an actual later Compute pause" {
  let (check_parent, child, _, _) = request_effect_fixture()
  finish_effect_program_check_preparation(child) |> ignore
  let prepared = compile_effect_program_check_preparation(
    child,
    EffectProgram(Unsubmitted),
    execution_profile=Debug,
  )
  let request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "same-effect-debug",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let bound = effect_parent_bound_run(prepared)
  let tasks = @strategy.graph_task_count(plan.graph)
  assert_eq(tasks, 2)
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[0] += tasks.to_int64() *
    (
      7L +
      @strategy.graph_data_count(plan.graph).to_int64() +
      @strategy.graph_control_count(plan.graph).to_int64()
    )
  let control_bytes = @strategy.captured_task_control_construction_bytes(tasks)
  quote[4] += control_bytes
  quote[5] += control_bytes
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan, quote,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  let (host, captured, _) = open_installed_effect_managed_host(owner, bound, [])
    .unwrap()
    .unwrap()
  let dag = @strategy.captured_effect_run_dag(captured)
  let hooks = @strategy.prepare_captured_task_boundary_hooks(
    dag,
    plan.graph,
    @strategy.captured_dag_strategy_revision(dag),
  ).unwrap()
  let account = @authorization.admit_account_configuration({
    account_id: "effect-compute-debug",
    entries: [
      {
        entry_id: "debug-control",
        outcome: Allow,
        scope: {
          principal: All,
          connection: All,
          resource: All,
          operation: AnyOf(["pause", "resume"]),
        },
        exclusions: [],
      },
    ],
    bootstrap: None,
  }).unwrap()
  let original = @strategy.captured_effect_run_owner(captured)
  let subject = @publication.publication_contract_identity(
    @effect_binding.effect_program_run_definition(original),
  )
  let context = @publication.run_publication_execution_context(
    @effect_binding.effect_program_run_admission(original),
  )
  let pause : @authorization.AccessTuple = {
    principal: "user",
    connection: "local",
    resource: "run",
    operation: "pause",
  }
  let resume_tuple = { ..pause, operation: "resume", }
  let permit = fn(tuple) {
    @authorization.bind_dispatch_authorization(
      account,
      tuple,
      Activation,
      subject,
      context,
    ).unwrap()
  }
  assert_eq(
    @strategy.prepare_captured_task_control(
      dag,
      hooks,
      permit(pause),
      account,
      pause,
      subject,
      context,
    ),
    Err(BoundaryUnavailable(0)),
  )
  @strategy.prepare_captured_effect_task_control(
    captured,
    hooks,
    permit(pause),
    account,
    pause,
  ).unwrap()
  assert_eq(@strategy.captured_task_control_entry_task(dag, hooks), Some(0))
  assert_eq(@strategy.next_captured_task(dag), None)
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  assert_eq(
    @strategy.acknowledge_captured_relation_sample_start(
      dag, hooks, subject, context, 4,
    ),
    Err(NotPrepared),
  )
  let step = fn(start_revision, revision) {
    @strategy.command_captured_effect_task_control(
      captured,
      hooks,
      start_revision,
      revision,
      ResumeStep,
      permit(resume_tuple),
      account,
      resume_tuple,
    )
  }
  assert_eq(step(0, 0), Err(StaleRevision))
  assert_eq(
    @strategy.command_captured_task_control(
      dag,
      hooks,
      0,
      ResumeStep,
      permit(resume_tuple),
      account,
      resume_tuple,
      subject,
      context,
    ),
    Err(ForeignOwner),
  )
  // This component supplies a selected revision at the Common boundary.
  // The Node Journal receiver independently proves the numeric revision.
  step(4, 0).unwrap()
  assert_eq(
    @strategy.captured_task_control_state(dag, hooks),
    Ok((1, Stepping(0))),
  )
  assert_false(@strategy.captured_relation_sample_start_selected(dag))
  guard @strategy.captured_effect_run_members(captured).get(0)
    is Some({ input: @graph.ResultPort(effect_input), .. }) else {
    fail("missing original Effect Result port")
  }
  let effect_task = @strategy.checked_effect_source_task(effect_input)
  assert_eq(effect_task, 1)
  let later_pause = Ref(None)
  let executed = open_retained_effect_local_tasks_guarded(
    host,
    captured,
    64,
    10000,
    () => {
      if later_pause.val is None &&
        @strategy.captured_task_control_state(dag, hooks) is Ok((2, Paused)) {
        let generation = @strategy.captured_dag_generation(dag)
        let boundary = @strategy.captured_task_control_paused_task(dag, hooks)
        let ready = @strategy.next_captured_task(dag)
        let attempts = @resources.ledger_usage(ledger).attempts
        let input_complete = @strategy.captured_task_completed(dag, effect_task)
        let wrong_start = step(5, 2)
        let unchanged = @strategy.captured_task_control_state(dag, hooks)
        let unchanged_generation = @strategy.captured_dag_generation(dag)
        let resumed = step(4, 2)
        later_pause.val = Some(
          (
            generation, boundary, ready, attempts, input_complete, wrong_start, unchanged,
            unchanged_generation, resumed,
          ),
        )
        return resumed is Ok(_)
      }
      true
    },
    receive_input=(_, _, _, _) => Err(UnsupportedGraph),
  ).bind(drive_local_task_execution_scope)
  guard later_pause.val
    is Some(
      (
        generation,
        boundary,
        ready,
        attempts,
        input_complete,
        wrong_start,
        unchanged,
        unchanged_generation,
        resumed,
      ),
    ) else {
    fail("The first physical Compute did not reach the later pause")
  }
  assert_eq(boundary, Ok((2, 0, Some(1), generation)))
  assert_eq(ready, None)
  assert_eq(attempts, 1)
  assert_false(input_complete)
  assert_eq(wrong_start, Err(StaleRevision))
  assert_eq(unchanged, Ok((2, Paused)))
  assert_eq(unchanged_generation, generation)
  assert_eq(resumed, Ok(()))
  let execution = executed.unwrap()
  assert_eq(
    @strategy.captured_task_control_state(dag, hooks),
    Ok((4, Completed)),
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 2)
  assert_eq(execution.rows().unwrap(), ["{\"amount\":10,\"id\":1}"])
  assert_false(@strategy.captured_relation_sample_start_selected(dag))
  assert_true(execution.close())
  retire_installed_managed_run(owner).unwrap()
  clear_program_check_preparation(child)
  abort_request_preparation_after_cleanup(check_parent).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "captured JOIN row ceiling does not prepay future operation controls on the same finite parent" {
  let per_row = @execution.execution_capacity(67108864L, 67112960L).unwrap()
  let plan = effect_operation_source_plan_fixture(
    additional_source=true,
    controls_per_row=Some(per_row),
  )
  assert_eq(plan.rows, Some(10))
  assert_eq(plan.held_children, Some(11))
  let quote = prepared_installed_effect_managed_requirements(plan)
  // Preserve the ordinary 512 MiB policy and existing ten-byte input carrier.
  // The checked JOIN ceiling is not ten already resident control payloads.
  quote[4] = 536870902L
  quote[5] = 536870902L
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan, quote,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    owner,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  |> ignore
  assert_true(plan.closed_rows is None)
  let control = owner.effect_operation_controls.unwrap()
  let token = control.reservation
  assert_true(
    @resources.ledger_usage(ledger).reserved_retention_bytes < 67108864L,
  )
  let preparation = owner.preparation.unwrap()
  let admission = match preparation {
    PlannedEffectManaged(admission, original) => {
      assert_true(physical_equal(original, plan))
      admission
    }
    _ => fail("fixture must retain original Effect preparation")
  }
  // Explicit inventory port for this Resource component only. The ordinary
  // caller must supply the existing original captured-input/Preview witness.
  retain_installed_effect_control_row_inventory(
    owner,
    preparation,
    admission,
    plan,
    ledger,
    control,
    2,
    () => {
      check_installed_effect_operation_original(
        owner,
        ledger,
        preparation,
        Some(control),
      )
    },
  ).unwrap()
  assert_true(physical_equal(control.reservation, token))
  assert_eq(control.captured_rows, Some(2))
  assert_true(
    @resources.ledger_usage(ledger).reserved_retention_bytes >= 134217728L,
  )
  assert_eq(@resources.ledger_limits(ledger).retained_bytes, 536870912L)
  assert_eq(@resources.ledger_limits(ledger).execution_bytes, 536870912L)
  assert_eq(plan.rows, Some(10))
  assert_true(
    retain_installed_effect_control_row_inventory(
      owner,
      preparation,
      admission,
      plan,
      ledger,
      control,
      11,
      () => Ok(()),
    )
    is Err(InsufficientCapacity),
  )
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "unknown Effect capture grows its same control from completed original rows before child construction" {
  unknown_effect_capture_controls(effect_operation_source_plan_fixture())
}

///|
test "acquired Unit pins its computed original Result target" {
  unknown_effect_capture_controls(
    effect_operation_source_plan_fixture(same_unit_results=true),
    same_unit_results=true,
  )
}

///|
test "computed Effect Result is not a physical Source completion" {
  unknown_effect_capture_controls(
    effect_operation_source_plan_fixture(same_unit_results=true),
    same_unit_results=true,
    check_acquired_evidence=true,
  )
}

///|
test "captured Effect Result retains its original acquired Unit provenance" {
  unknown_effect_capture_controls(
    effect_operation_source_plan_fixture(),
    check_acquired_evidence=true,
  )
}

///|
test "acquired provenance refuses another capture of the SAME Prepared with equal rows" {
  let plan = effect_operation_source_plan_fixture(same_unit_results=true)
  let previous = Ref(None)
  for _ in 0..<2 {
    unknown_effect_capture_controls(
      plan,
      same_unit_results=true,
      check_acquired_evidence=true,
      source_identity_history=Some(previous),
    )
  }
}

///|
test "captured Effect Result accepts its original Query receipt and refuses equal rows from another capture" {
  let plan = effect_operation_source_plan_fixture()
  let previous = Ref(None)
  for _ in 0..<2 {
    unknown_effect_capture_controls(
      plan,
      check_acquired_evidence=true,
      source_identity_history=Some(previous),
    )
  }
}

///|
test "Ledger codec uses the same grown original unknown-row controls instead of the initial zero-row quote" {
  let original = effect_operation_source_plan_fixture()
  let before = original.operations[0]
  let controls = standard_create_saved_control_capacity(1000000, 64, 4).unwrap()
  let demand = prepare_installed_effect_operation_demand_with_controls(
    original.prepared,
    before.stage_index,
    before.effect_id,
    before.member_extents,
    before.row_extents,
    controls,
  ).unwrap()
  let plan = prepare_installed_effect_managed_source_plan(
    original.prepared,
    original.request,
    original.declarations.map(declaration => {
      prepare_installed_effect_row_source_input(declaration, NoRowCapacity).unwrap()
    }),
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    original.transport_bytes,
    original.transport_execution_bytes,
    original.installed_contracts,
    original.values_body,
    original.fragment_body,
    original.ordered_body,
    [demand],
    provider_factory=_ => [],
  ).unwrap()
  unknown_effect_capture_controls(plan, check_codec=true)
}

///|
fn unknown_effect_capture_controls(
  plan : ClientInstalledEffectManagedPlan,
  check_codec~ : Bool = false,
  same_unit_results~ : Bool = false,
  check_acquired_evidence~ : Bool = false,
  source_identity_history~ : Ref[@query.CapturedSourceRelationIdentity?]? = None,
) -> Unit raise {
  assert_true(plan.closed_rows is None)
  // Existing fixed policy and explicit transport/current ports. This does not
  // establish normal Account/SDK/Journal funding or provider acceptance.
  let quote = prepared_installed_effect_managed_requirements(plan)
  // Known and unknown inputs share this same grow-before-use route. The
  // actual two rows below need less work than the theoretical whole-Run max.
  quote[0] -= 1L
  quote[1] += 2L
  quote[3] += 14L
  // The existing preparation fixture adds its original ten-byte carrier.
  // Keep the actual admitted policy at exactly 512 MiB, including that input.
  quote[4] = 536870902L
  quote[5] = 536870902L
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan, quote,
  )
  assert_eq(@resources.ledger_limits(ledger).retained_bytes, 536870912L)
  assert_eq(@resources.ledger_limits(ledger).execution_bytes, 536870912L)
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    owner,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  |> ignore
  let control = owner.effect_operation_controls.unwrap()
  let token = control.reservation
  let (read, _, acquisition, _) = begin_installed_effect_managed_source_read(
    owner,
    plan.declarations[0],
    0,
  ).unwrap()
  let rows = start_component_query_rows(
    read,
    acquisition,
    "unknown-effect-original-rows",
    _ => true,
    1024L,
    2048L,
  ).unwrap()
  @row_source_host.begin_row_run(rows, 128, 3, 3).unwrap()
  // This declared record view has the ordinary rows protocol, not a Files
  // listing profile. Charge/admit its one original page through that owner.
  assert_eq(
    @row_source_host.accept_row_run_page(
      rows,
      @utf8.encode("[{\"id\":3},{\"id\":5}]"),
    ).unwrap(),
    2,
  )
  @row_source_host.finish_row_run(rows).unwrap()
  @row_source_host.begin_row_capture(rows).unwrap()
  let mut captured_source = false
  for _ in 0..<10000 {
    if @row_source_host.advance_row_capture(rows, 256).unwrap().0 {
      captured_source = true
      break
    }
  }
  assert_true(captured_source)
  let source = @row_source_host.capture_row_run(rows).unwrap()
  let captured_input = @row_source_host.row_capture_source(source).unwrap()
  let source_identity = if check_acquired_evidence {
    let limits = original_keyed_content_workspace().export_limits
    Some(
      @query.identify_captured_source_relation(
        captured_input,
        128,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        limits.max_batch_bytes,
      ).unwrap(),
    )
  } else {
    None
  }
  let bound = effect_parent_bound_run(plan.prepared)
  let (host, captured, _) = open_installed_effect_managed_host(owner, bound, [
      captured_input,
    ])
    .unwrap()
    .unwrap()
  let dag = @strategy.captured_effect_run_dag(captured)
  @row_source_host.retain_row_capture_task(source, dag, 0).unwrap()
  let graph = @strategy.captured_dag_graph(dag)
  let output_live = Ref(true)
  let completed_operations : Array[
    @local_driver.LocalManagedDispatchOperations[Int32],
  ] = []
  let mut available : Array[@local_driver.LocalManagedAvailableOutput[Int32]] = [
    @local_driver.local_managed_captured_relation_input(),
  ]
  let tasks = @strategy.graph_task_count(graph) - 1
  assert_eq(tasks, if same_unit_results { 3 } else { 1 })
  for ordinal in 0..<tasks {
    let task = @strategy.next_captured_task(dag).unwrap()
    assert_eq(task, ordinal + 1)
    let installed = @builtin.configured_local_module(
      @builtin.configured_host_modules(host),
    ).unwrap()
    // The predecessor is the already captured Source, not a managed output
    // supplied by this fixture. Select that existing typed input alternative.
    let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed,
        available,
        @execution.process_managed_obligations(
          @strategy.graph_task_owner(graph, task).unwrap(),
        ),
        0L,
      )
      .unwrap()
      .unwrap()
    // Preparation is side-effect free. The common Host must select the SAME
    // original registration before that candidate may enter the Run lifecycle.
    @strategy.select_captured_managed_registration(
      dag,
      task,
      @local_driver.local_dispatch_registration(installed),
    ).unwrap()
    let operations = match
      @local_driver.start_local_managed_dispatch_node(dispatch) {
      Ok(value) => value
      Err(Execution(Physical(issue))) =>
        fail("UnknownEffectOriginalComputePhysical: " + @debug.to_string(issue))
      Err(Execution(ActivationNotAuthorized)) =>
        fail("UnknownEffectOriginalComputeActivationNotAuthorized")
      Err(Execution(ForeignCandidate)) =>
        fail("UnknownEffectOriginalComputeForeignCandidate")
      Err(Execution(ForeignCapture)) =>
        fail("UnknownEffectOriginalComputeForeignCapture")
      Err(Execution(NotReady)) => fail("UnknownEffectOriginalComputeNotReady")
      Err(Execution(Stopped)) => fail("UnknownEffectOriginalComputeStopped")
      Err(Execution(UnsupportedGraph)) =>
        fail("UnknownEffectOriginalComputeUnsupportedGraph")
      Err(Execution(PreviewWorkLimit)) =>
        fail("UnknownEffectOriginalComputePreviewWorkLimit")
      Err(Execution(MissingOutput)) =>
        fail("UnknownEffectOriginalComputeMissingOutput")
      Err(Execution(Capture(_))) => fail("UnknownEffectOriginalComputeCapture")
      Err(Execution(Binding(_))) => fail("UnknownEffectOriginalComputeBinding")
      Err(Execution(Read(_))) => fail("UnknownEffectOriginalComputeRead")
      Err(Execution(Compute(_))) =>
        fail("UnknownEffectOriginalComputeCandidate")
      Err(Execution(Implementation(_))) =>
        fail("UnknownEffectOriginalComputeImplementation")
      Err(Configuration(CommonInputRows)) =>
        fail("UnknownEffectOriginalComputeCommonInputRows")
      Err(Configuration(_)) => fail("UnknownEffectOriginalComputeConfiguration")
      Err(_) => fail("UnknownEffectOriginalComputeOther")
    }
    if ordinal == 0 {
      assert_true(operations.inputs.is_empty())
    } else {
      assert_eq(operations.inputs.length(), 1)
      let previous = completed_operations[ordinal - 1]
      for transfer in operations.inputs {
        for row in 0..<2 {
          (transfer.append)((previous.output_row)(row).unwrap()).unwrap()
        }
        (transfer.finish)().unwrap()
      }
    }
    (operations.execute)().unwrap()
    (operations.prepare_finalization)(task, operations.storage_bytes, () => {
      output_live.val
    }).unwrap()
    let mut finalized = false
    for _ in 0..<10000 {
      if (operations.advance_finalization)(256).unwrap().complete {
        finalized = true
        break
      }
    }
    assert_true(finalized)
    let _ = (operations.settle)().unwrap()
    let completed = (operations.complete)(task, operations.storage_bytes, () => {
      output_live.val
    }).unwrap()
    assert_eq(@execution.managed_completed_output_row_count(completed), 2)
    completed_operations.push(operations)
    available = [@local_driver.local_managed_relation_output(completed)]
  }
  for task in 1..<=tasks {
    assert_true(
      @strategy.captured_task_completed(dag, task),
      msg="original compute must be completed before pin",
    )
  }
  if same_unit_results {
    for index in 0..<@strategy.graph_result_count(graph) {
      let task = @strategy.graph_result_task(graph, index).unwrap()
      let occurrence = @strategy.graph_result_occurrence(graph, index).unwrap()
      let pins = match
        @strategy.pin_captured_any_result_output_set(
          dag,
          [(task, occurrence)],
          2,
        ) {
        Ok(value) => value
        Err(_) =>
          fail("Original root Result unavailable at task " + task.to_string())
      }
      assert_true(@strategy.release_captured_any_result_output_set(pins))
    }
  }
  let inputs = match @strategy.pin_captured_effect_sources(captured, 2) {
    Ok(value) => value
    Err(ForeignCandidate) =>
      fail("Effect original Result target was routed to a foreign task")
    Err(UnsupportedGraph) =>
      fail("Effect original Result pin: UnsupportedGraph")
    Err(ForeignCapture) => fail("Effect original Result pin: ForeignCapture")
    Err(NotReady) => fail("Effect original Result pin: NotReady")
    Err(Stopped) => fail("Effect original Result pin: Stopped")
    Err(PreviewWorkLimit) =>
      fail("Effect original Result pin: PreviewWorkLimit")
    Err(MissingOutput) => fail("Effect original Result pin: MissingOutput")
    Err(Capture(_)) => fail("Effect original Result pin: Capture")
    Err(Binding(_)) => fail("Effect original Result pin: Binding")
    Err(Read(_)) => fail("Effect original Result pin: Read")
    Err(Compute(_)) => fail("Effect original Result pin: Compute")
    Err(Implementation(_)) => fail("Effect original Result pin: Implementation")
    Err(Physical(_)) => fail("Effect original Result pin: Physical")
    Err(ActivationNotAuthorized) =>
      fail("Effect original Result pin: ActivationNotAuthorized")
  }
  assert_eq(
    @strategy.captured_effect_inputs_row_inventory(inputs, plan.rows),
    Some(2),
  )
  if source_identity is Some(identity) {
    let original = @strategy.captured_effect_local_result_at(inputs, 0).unwrap()
    assert_eq(@strategy.captured_effect_local_result_stage(original), 0)
    assert_eq(
      @strategy.captured_effect_local_result_matches_source(
        inputs, original, identity,
      ),
      !same_unit_results,
      msg="computed Result custody is distinct from the physical Source completion",
    )
    assert_true(
      @strategy.captured_effect_inputs_acquired_source_matches(
        inputs, 0, identity,
      ),
    )
    assert_false(
      @strategy.captured_effect_inputs_acquired_source_matches(
        inputs, -1, identity,
      ),
    )
    assert_false(
      @strategy.captured_effect_inputs_acquired_source_matches(
        inputs, 1, identity,
      ),
    )
    let producer_pins = @strategy.pin_captured_completed_unit_results(
      @strategy.captured_effect_run_dag(captured), 0, 2, 65536,
    ).unwrap()
    let unit_inputs = @strategy.borrow_captured_effect_acquired_unit_results(
      captured, 0, producer_pins, 2,
    ).unwrap()
    let unit_result = @strategy.captured_effect_local_unit_result_at(
      unit_inputs, 0,
    ).unwrap()
    assert_false(
      @strategy.captured_effect_local_result_matches_source(
        inputs, unit_result, identity,
      ),
    )
    assert_false(
      @strategy.captured_effect_local_unit_result_matches_source(
        unit_inputs, original, identity,
      ),
    )
    assert_eq(
      @strategy.captured_effect_local_unit_result_matches_source(
        unit_inputs, unit_result, identity,
      ),
      !same_unit_results,
    )
    if source_identity_history is Some(history) {
      if history.val is Some(foreign_identity) {
        assert_eq(
          @query.captured_source_relation_logical_cid(foreign_identity),
          @query.captured_source_relation_logical_cid(identity),
        )
        assert_false(
          @strategy.captured_effect_inputs_acquired_source_matches(
            inputs, 0, foreign_identity,
          ),
        )
        assert_false(
          @strategy.captured_effect_local_unit_acquired_source_matches(
            unit_inputs, foreign_identity,
          ),
        )
        if !same_unit_results {
          let limits = original_keyed_content_workspace().export_limits
          let view : @execution.CompletedResultViewLimits = {
            max_fields: limits.max_result_fields,
            max_mapping_work: limits.max_result_mapping_work,
            max_order_work: limits.max_result_order_work,
            max_workspace_entries: limits.max_result_workspace_entries,
          }
          let unit_export = @strategy.start_captured_effect_local_unit_result_export(
            unit_inputs,
            0,
            view,
            limits.max_rows,
            limits.values,
            limits.payload_wire,
            limits.logical_wire,
            limits.schema,
            limits.max_batch_bytes,
          ).unwrap()
          let effect_export = @strategy.start_captured_effect_local_result_export(
            inputs,
            0,
            view,
            limits.max_rows,
            limits.values,
            limits.payload_wire,
            limits.logical_wire,
            limits.schema,
            limits.max_batch_bytes,
          ).unwrap()
          let computation = @publication_host.prepared_client_effect_computation_graph(
            plan.prepared,
          )
          for exported in [unit_export, effect_export] {
            let preparation = @strategy.captured_effect_local_result_export_preparation(
              exported,
            )
            let mut finished = false
            for _ in 0..<100 {
              if @execution.advance_completed_result_relation_export(
                  preparation, 64,
                ).unwrap().0 {
                finished = true
                break
              }
            }
            assert_true(finished)
            let stream = @execution.finish_completed_result_relation_export_preparation(
              preparation,
            ).unwrap()
            while @execution.next_completed_output_export(stream).unwrap()
                  is Some(_) {
              ()
            }
            let (receipt, _) = @execution.finish_completed_relation_export(
              stream,
            ).unwrap()
            assert_eq(
              @strategy.captured_effect_local_unit_result_export_matches_receipt(
                unit_inputs, exported, receipt,
              ),
              physical_equal(exported, unit_export),
            )
            assert_eq(
              @strategy.captured_effect_local_result_export_matches_receipt(
                inputs, exported, receipt,
              ),
              physical_equal(exported, effect_export),
            )
            assert_true(
              @strategy.captured_effect_local_result_export_origin(
                exported,
                computation,
                0,
                [identity].iter(),
              )
              is Some(OriginalSourceResult),
            )
            assert_true(
              @strategy.captured_effect_local_result_export_origin(
                exported,
                computation,
                0,
                [foreign_identity].iter(),
              )
              is None,
            )
            @execution.cancel_completed_relation_export_receipt(receipt)
          }
        }
      }
      history.val = Some(identity)
    }
    assert_true(
      @strategy.captured_effect_local_unit_acquired_source_matches(
        unit_inputs, identity,
      ),
    )
    assert_true(
      @strategy.release_captured_effect_local_unit_inputs(unit_inputs),
    )
    assert_true(@strategy.release_captured_completed_unit_results(producer_pins))
    assert_false(
      @strategy.captured_effect_local_unit_acquired_source_matches(
        unit_inputs, identity,
      ),
    )
    assert_true(
      @strategy.captured_effect_inputs_acquired_source_matches(
        inputs, 0, identity,
      ),
    )
    assert_false(
      @strategy.captured_effect_local_unit_result_matches_source(
        unit_inputs, unit_result, identity,
      ),
    )
    assert_eq(
      @strategy.captured_effect_local_result_matches_source(
        inputs, original, identity,
      ),
      !same_unit_results,
    )
  }
  let before = @resources.ledger_usage(ledger)
  let copied = { ..plan, rows: plan.rows, }
  assert_true(
    retain_installed_effect_captured_input_inventory(
      owner,
      plan.prepared,
      plan.request,
      copied,
      inputs,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  // Actual input metadata is still retained by these same producer pins.
  // Exhaust remaining retention before growing the original control token;
  // refusal cannot publish row inventory or release any source/output owner.
  let limits = @resources.ledger_limits(ledger)
  let blocker = @resources.reserve_capacity(
    ledger,
    limits.retained_bytes - before.held_bytes - before.reserved_retention_bytes,
    0L,
  ).unwrap()
  let blocked = @resources.ledger_usage(ledger)
  assert_true(
    retain_installed_effect_captured_input_inventory(
      owner,
      plan.prepared,
      plan.request,
      plan,
      inputs,
    )
    is Err(Ledger(RetentionLimit)),
  )
  // The actual two-entry dependency walk happened before the row-control
  // grow refused. Keep that spent work while preserving every physical debit.
  assert_eq(@resources.ledger_usage(ledger), {
    ..blocked,
    planning_work: blocked.planning_work + 2,
  })
  assert_true(control.captured_rows is None)
  assert_true(physical_equal(control.reservation, token))
  @resources.settle_capacity(ledger, blocker).unwrap()
  retain_installed_effect_captured_input_inventory(
    owner,
    plan.prepared,
    plan.request,
    plan,
    inputs,
  ).unwrap()
  assert_true(physical_equal(owner.effect_operation_controls.unwrap(), control))
  assert_true(physical_equal(control.reservation, token))
  assert_eq(control.captured_rows, Some(2))
  if check_codec {
    // The retained original two-row inventory has already grown this SAME
    // reservation. No Host input forest or unrelated spare capacity backs it.
    let original_reservation = control.reservation
    begin_installed_effect_operation_control_construction(
      owner,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let held = @resources.ledger_usage(ledger)
    begin_installed_effect_operation_ledger_codec(
      owner,
      plan.prepared,
      plan.request,
      plan,
      None,
      64,
      4,
    ).unwrap()
    assert_true(physical_equal(control.reservation, original_reservation))
    // The next decoder coexists with the already grown two-row controls.
    // Its complete retained tree is additive until this exact codec finishes.
    let next_codec = installed_effect_contract_response_construction_capacity(
      installed_effect_control_wire_bound(1, 1000000).unwrap(),
      64,
      4,
    ).unwrap()
    assert_eq(
      @resources.ledger_usage(ledger).reserved_retention_bytes,
      held.reserved_retention_bytes +
      @execution.execution_capacity_retained_bytes(next_codec),
    )
    assert_eq(@resources.ledger_usage(ledger).attempts, held.attempts)
    assert_eq(
      @resources.ledger_usage(ledger).transferred_bytes,
      held.transferred_bytes,
    )
    complete_installed_effect_operation_ledger_codec(
      owner,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    assert_eq(@resources.ledger_usage(ledger), held)
    complete_installed_effect_operation_control_construction(
      owner,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
  }
  let grown = @resources.ledger_usage(ledger)
  assert_true(grown.reserved_retention_bytes > before.reserved_retention_bytes)
  assert_eq(grown.attempts, before.attempts)
  assert_eq(grown.transferred_bytes, before.transferred_bytes)
  for index in 0..<2 {
    let child = borrow_installed_effect_operation(
      owner,
      plan.prepared,
      plan.request,
      plan,
      0,
      true,
      0,
      index,
      "operation",
    ).unwrap()
    start_installed_effect_operation(child).unwrap()
    assert_false(retire_installed_effect_operation(child, false).unwrap())
    assert_true(retire_installed_effect_operation(child, true).unwrap())
  }
  assert_true(
    borrow_installed_effect_operation(
      owner,
      plan.prepared,
      plan.request,
      plan,
      0,
      true,
      0,
      2,
      "operation",
    )
    is Err(InsufficientCapacity),
  )
  assert_true(@strategy.release_captured_effect_inputs(inputs))
  assert_eq(
    @strategy.captured_effect_inputs_row_inventory(inputs, plan.rows),
    None,
  )
  // Revoke the same publication witness after its last original input pin.
  // A permanently true witness correctly keeps the managed snapshot alive.
  output_live.val = false
  for operations in completed_operations {
    (operations.close)()
  }
  @strategy.stop_captured_dag(dag)
  for task in 1..<=tasks {
    @strategy.close_captured_task_output(dag, task)
  }
  @strategy.close_captured_task_output(dag, 0)
  retire_installed_source_read(read).unwrap()
  @strategy.refresh_captured_retention(dag)
  // Logical close/stop is not the managed output's physical cleanup ACK.
  // Drive the original bounded disposal before returning the parent holder.
  let mut cleaned = false
  for _ in 0..<10000 {
    let mut stopped = true
    let mut released = true
    for operations in completed_operations {
      let original_stopped = (operations.execution_stopped)()
      let original_released = (operations.cleanup_refresh)()
      stopped = stopped && original_stopped
      released = released && original_released
    }
    @strategy.refresh_captured_retention(dag)
    if stopped && released {
      cleaned = true
      break
    }
  }
  assert_true(cleaned)
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
}

///|
test "planned Effect Compute rejects foreign bound Run and fences same-parent callback reentry" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let bound = effect_parent_bound_run(prepared)
  let foreign = effect_parent_bound_run(installed_effect_managed_fixture())
  let called = Ref(0)
  let reentry_refused = Ref(false)
  let retirement_pending = Ref(false)
  let armed = Ref(false)
  let selected : Ref[ClientInstalledManagedRun?] = Ref(None)
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
    current=() => {
      if armed.val && selected.val is Some(owner) {
        armed.val = false
        called.val += 1
        reentry_refused.val = open_installed_effect_managed_host(owner, bound, [])
          is Err(AlreadyBound)
        retirement_pending.val = retire_installed_managed_run(owner)
          is Err(CleanupPending)
      }
    },
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  selected.val = Some(owner)
  assert_true(
    open_installed_effect_managed_host(owner, foreign, [])
    is Err(ForeignOriginal),
  )
  assert_true(owner.source_free_captured is None)
  armed.val = true
  let (host, captured, _) = open_installed_effect_managed_host(owner, bound, [])
    .unwrap()
    .unwrap()
  assert_eq(called.val, 1)
  assert_true(reentry_refused.val)
  assert_true(retirement_pending.val)
  assert_true(
    physical_equal(
      owner.source_free_captured.unwrap(),
      @strategy.captured_effect_run_dag(captured),
    ),
  )
  let execution = open_retained_effect_local_tasks_guarded(
      host,
      captured,
      64,
      10000,
      () => true,
      receive_input=(_, _, _, _) => Err(UnsupportedGraph),
    )
    .bind(drive_local_task_execution_scope)
    .unwrap()
  assert_true(execution.close())
  retire_installed_managed_run(owner).unwrap()
}

///|
extern "js" fn effect_parent_test_require_current(available : Bool) -> Unit =
  #|available => {if (!available) throw new Error('explicit test current loss');}

///|
test "planned Effect callback current loss retains original DAG cleanup and starts no task" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let bound = effect_parent_bound_run(prepared)
  let available = Ref(true)
  let selected : Ref[ClientInstalledManagedRun?] = Ref(None)
  let armed = Ref(false)
  let post_dag_current_calls = Ref(0)
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
    current=() => {
      if armed.val &&
        selected.val is Some(owner) &&
        owner.source_free_captured is Some(_) {
        post_dag_current_calls.val += 1
        available.val = false
      }
      effect_parent_test_require_current(available.val)
    },
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  let ledger = require_installed_managed_run(owner).unwrap()
  selected.val = Some(owner)
  armed.val = true
  let outcome = open_installed_effect_managed_host(owner, bound, [])
  assert_false(available.val)
  // Source-free configuration no longer performs a speculative strategy
  // search. This first actual admission-current loss closes its original
  // reservation; Unavailable would describe a later already-stopping check.
  assert_true(outcome is Err(Resource(Resource(ClosedReservation))))
  assert_eq(post_dag_current_calls.val, 1)
  assert_false(owner.source_free_opening)
  guard owner.source_free_captured is Some(dag) else {
    fail("failed configuration must retain its original cleanup DAG")
  }
  assert_true(physical_equal(@strategy.captured_dag_ledger(dag), ledger))
  assert_false(@strategy.captured_task_completed(dag, 0))
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  assert_true(
    open_installed_effect_managed_host(owner, bound, []) is Err(AlreadyBound),
  )
  retire_installed_managed_run(owner).unwrap()
  assert_true(owner.source_free_captured is None)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
}

///|
fn effect_parent_temporal_inputs() -> (
  @publication_host.PreparedClientEffectComputation,
  @publication_host.ClientRequestIdentity,
  ClientInstalledSequenceContracts,
) {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"planned-effect-query-time","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"seed"},{"from":"seed","derive":{"stamp":"current_timestamp()"},"as":"clock"}],"results":{"rows":{"from":"clock","fields":["id","stamp"]}},"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"},"id":"id","set":{"Name":{"field":"id"}}}}}}],"results":{"rows":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = @publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    @publication_host.client_standard_effect_computation_limits(),
  ).unwrap()
  let request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "effect-temporal-parent",
    @publication_host.source_free_caller_input_intent_cid(),
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  (prepared, request, contracts)
}

///|
test "temporal planned Effect executes the original sampled timestamp on the same quoted sequences and Ledger" {
  let (prepared, request, contracts) = effect_parent_temporal_inputs()
  assert_true(
    @publication_host.prepared_client_effect_requires_query_time(
      prepared, 100000, 100000,
    ).unwrap(),
  )
  let (bound, original) = effect_operation_time_run(
    prepared, request, "2026-10-25T01:02:03.123Z",
  )
  let plan = effect_operation_plan_fixture(
    prepared,
    request,
    contracts,
    query_time=Some(original),
  )
  assert_true(plan.query_time is Some(value) && physical_equal(value, original))
  let context = @publication_host.client_query_time_preparation_context(
    original,
  ).unwrap()
  for sequence in plan.sequences {
    assert_true(
      @execution.generated_sequence_query_time(sequence) is Some(value) &&
      physical_equal(value, context),
    )
  }
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  let ledger = require_installed_managed_run(owner).unwrap()
  let (foreign, other_time) = effect_operation_time_run(
    prepared, request, "2026-10-25T01:02:03.123Z",
  )
  let other_context = @publication_host.client_query_time_preparation_context(
    other_time,
  ).unwrap()
  let original_definition = @publication.query_evaluation_time_definition(
    context,
  )
  let other_definition = @publication.query_evaluation_time_definition(
    other_context,
  )
  assert_eq(
    @publication.publication_contract_identity(original_definition),
    @publication.publication_contract_identity(other_definition),
  )
  assert_false(physical_equal(original_definition, other_definition))
  assert_true(
    open_installed_effect_managed_host(owner, foreign, [])
    is Err(ForeignOriginal),
  )
  assert_true(owner.source_free_captured is None)
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  let (host, captured, sequences) = open_installed_effect_managed_host(
      owner,
      bound,
      [],
    )
    .unwrap()
    .unwrap()
  assert_true(physical_equal(sequences, plan.sequences))
  assert_true(
    physical_equal(
      @strategy.captured_dag_ledger(@strategy.captured_effect_run_dag(captured)),
      ledger,
    ),
  )
  assert_eq(plan.sequences.length(), 1)
  let execution = open_retained_effect_local_tasks_guarded(
      host,
      captured,
      64,
      10000,
      () => true,
      receive_input=(_, _, _, _) => Err(UnsupportedGraph),
    )
    .bind(drive_local_task_execution_scope)
    .unwrap()
  assert_eq(execution.rows().unwrap(), [
    "{\"id\":1,\"stamp\":\"2026-10-25T01:02:03.123Z\"}",
  ])
  assert_eq(@resources.ledger_usage(ledger).attempts, plan.sequences.length())
  assert_true(execution.close())
  retire_installed_managed_run(owner).unwrap()
  assert_true(owner.preparation is None)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
}

///|
test "temporal plan refuses an unbound context and copied request without a second admission" {
  let (prepared, request, contracts) = effect_parent_temporal_inputs()
  let (_, original) = effect_operation_time_run(
    prepared, request, "2026-10-25T01:02:03.123Z",
  )
  let plan = effect_operation_plan_fixture(
    prepared,
    request,
    contracts,
    query_time=Some(original),
  )
  let unbound = @publication_host.prepare_client_effect_query_time(
    prepared, request, "2026-10-25T01:02:03.123Z",
  ).unwrap()
  assert_true(
    prepare_installed_effect_managed_source_plan(
      prepared,
      request,
      [],
      "",
      "",
      [],
      [],
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
      plan.operations,
      query_time=Some(unbound),
      provider_factory=_ => [],
    )
    is Err(Unsupported),
  )
  let copied_request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "effect-temporal-parent",
    @publication_host.source_free_caller_input_intent_cid(),
  ).unwrap()
  assert_true(request == copied_request)
  assert_false(physical_equal(request, copied_request))
  assert_true(
    prepare_installed_effect_managed_source_plan(
      prepared,
      copied_request,
      [],
      "",
      "",
      [],
      [],
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
      plan.operations,
      query_time=Some(original),
      provider_factory=_ => [],
    )
    is Err(Unsupported),
  )
}

///|
extern "js" fn effect_preparation_test_original(
  loader : PublicationTestLoader,
  input : () -> Array[Int32],
  quote : FixedArray[Int64],
  current : () -> Unit,
) -> @resources.OriginalNodeManagedRunReference =
  #|(loader,input,quote,current) => loader('../../../../../adapters/host-node/ordinary-node-resource-runtime.cjs').retainOrdinaryManagedRun(input(),{planningWork:Number(quote[0]),attempts:Number(quote[1]),holdings:Number(quote[2]),transferBytes:quote[3],retainedBytes:quote[4],executionBytes:quote[5]},current,()=>false,'local-preparation')

///|
// This supplies actual original resource ports and a checked Effect plan, not
// a physical initial-family backing recipe. Tiny fixture charges deliberately
// prove transfer/borrow accounting only, not complete constructor funding.
fn effect_preparation_test_capacity(
  plan : ClientInstalledEffectManagedPlan,
  quote : Array[Int64],
  max_borrowers~ : Int32 = 3,
  current~ : () -> Unit = () => (),
) -> (
  Array[Int32],
  @resources.NodePreparationAdmission[Array[Int32]],
  @resources.Ledger,
  @resources.PreparationCapacity[Array[Int32], ClientInstalledEffectManagedPlan],
) {
  let input = [17]
  let original = effect_preparation_test_original(
    publication_test_loader(publication_test_url()),
    () => input,
    FixedArray::from_array(quote),
    current,
  )
  let initial = @resources.prepare_node_local_preparation_admission(
    original, input,
  ).unwrap()
  let ledger = @resources.start_node_preparation_admission(initial).unwrap()
  let capacity : @resources.PreparationCapacity[
    Array[Int32],
    ClientInstalledEffectManagedPlan,
  ] = @resources.reserve_preparation_capacity(
    ledger,
    input,
    10L,
    10L,
    max_borrowers~,
  ).unwrap()
  @resources.complete_preparation_capacity(capacity, input, plan, 10L, 0L).unwrap()
  (input, initial, ledger, capacity)
}

///|
test "staged Effect plan adopts one Ledger and retains a publication body loan" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] += 10L
  quote[5] += 10L
  let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
    plan, quote,
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  assert_true(
    physical_equal(
      installed_effect_managed_operation_plan(run, prepared, request).unwrap(),
      plan,
    ),
  )
  assert_true(
    physical_equal(require_installed_managed_run(run).unwrap(), ledger),
  )
  assert_true(
    @resources.start_node_preparation_admission(initial)
    is Err(@resources.AlreadyConsumed),
  )
  assert_true(
    physical_equal(
      prepare_installed_effect_managed_run_ledger(
        run,
        prepared,
        request,
        [],
        [],
        [],
        contracts,
        source_query_original_values,
        Some(source_query_original_fragment),
        None,
      ).unwrap(),
      ledger,
    ),
  )
  let original = effect_unit_publication_body(run, plan, request).unwrap()
  let holder = @resources.borrow_preparation_body_sibling(original).unwrap()
  assert_true(
    physical_equal(
      @resources.preparation_body_borrow_value(holder).unwrap(),
      plan,
    ),
  )
  assert_true(
    @resources.borrow_preparation_body_sibling(original)
    is Err(@resources.InvalidExtent),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 10L)
  assert_true(installed_preparation_payload_severed(run, request))
  assert_true(
    effect_unit_publication_body(run, plan, request) is Err(ForeignOriginal),
  )
  assert_true(@resources.return_preparation_body_borrow(holder).unwrap())
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
}

///|
test "staged Effect plan refuses foreign original input plan and request before losing cleanup" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let copied_plan = effect_operation_plan_fixture(prepared, request, contracts)
  let copied_request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "effect-operation-plan",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] += 10L
  quote[5] += 10L
  let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
    plan, quote,
  )
  assert_true(
    begin_preparation_owned_installed_effect_managed_run(
      initial,
      [17],
      capacity,
      prepared,
      request,
      plan,
    )
    is Err(Resource(@resources.ForeignOriginal)),
  )
  assert_true(
    begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, copied_request, plan,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, copied_plan,
    )
    is Err(Resource(@resources.ForeignOriginal)),
  )
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 10L)
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  assert_true(
    effect_unit_publication_body(run, copied_plan, request)
    is Err(ForeignOriginal),
  )
  assert_true(
    effect_unit_publication_body(run, plan, copied_request)
    is Err(ForeignOriginal),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
}

///|
test "staged Effect control one-short allocation and insufficient live borrower slots keep original cleanup" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  for field in [4, 5] {
    let quote = prepared_installed_effect_managed_requirements(plan)
    quote[field] = if field == 4 {
      10L +
      @execution.execution_capacity_retained_bytes(
        plan.operation_control_capacity,
      ) -
      1L
    } else {
      @execution.execution_capacity_execution_bytes(
        plan.operation_control_capacity,
      ) -
      1L
    }
    let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
      plan, quote,
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, plan,
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let refused = begin_installed_effect_operation_controls(
      owner, prepared, request, plan,
    )
    if field == 4 {
      assert_true(refused is Err(Ledger(RetentionLimit)))
    } else {
      assert_true(refused is Err(Ledger(ExecutionLimit)))
    }
    assert_eq(@resources.ledger_usage(ledger), before)
    retire_installed_managed_run(owner).unwrap()
    assert_eq(
      @resources.cleanup_node_preparation_admission(initial),
      Err(@resources.AlreadyConsumed),
    )
    assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  }
  let quote = prepared_installed_effect_managed_requirements(plan)
  let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
    plan,
    quote,
    max_borrowers=1,
  )
  assert_true(
    begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, plan,
    )
    is Err(Resource(@resources.Unavailable)),
  )
  assert_true(@resources.retire_preparation_capacity(capacity).unwrap())
  @resources.cleanup_node_preparation_admission(initial).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
}

///|
test "staged Source Effect keeps original captures and final plan on the initial Ledger" {
  let plan = effect_operation_source_plan_fixture(
    provider=Some(@execution.execution_capacity(17L, 19L).unwrap()),
  )
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] += 10L
  quote[5] += 10L
  let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
    plan, quote,
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let (read, _, _, capture) = begin_installed_effect_managed_source_read(
    run,
    plan.declarations[0],
    0,
  ).unwrap()
  assert_true(physical_equal(capture, plan.captures[0]))
  assert_true(
    physical_equal(
      prepare_installed_effect_managed_run_ledger(
        run,
        plan.prepared,
        plan.request,
        [capture],
        plan.transport_bytes,
        plan.transport_execution_bytes,
        plan.installed_contracts,
        plan.values_body,
        plan.fragment_body,
        plan.ordered_body,
      ).unwrap(),
      ledger,
    ),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
}

///|
test "pure staged preparation retains its original publication body during retirement" {
  let prepared = single_source_free_capacity_prepared()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "pure-staged-retirement",
  ).unwrap()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let source_free = prepare_installed_managed_source_free_with_contracts(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=_ => [],
  ).unwrap()
  let input = [17]
  let quote = installed_effect_requirements(source_free.limits)
  quote[4] += 10L
  quote[5] += 10L
  let original = effect_preparation_test_original(
    publication_test_loader(publication_test_url()),
    () => input,
    FixedArray::from_array(quote),
    () => (),
  )
  let initial = @resources.prepare_node_local_preparation_admission(
    original, input,
  ).unwrap()
  let ledger = @resources.start_node_preparation_admission(initial).unwrap()
  let capacity : @resources.PreparationCapacity[
    Array[Int32],
    @publication_host.PreparedClientProgram,
  ] = @resources.reserve_preparation_capacity(
    ledger,
    input,
    10L,
    10L,
    max_borrowers=3,
  ).unwrap()
  @resources.complete_preparation_capacity(capacity, input, prepared, 10L, 0L).unwrap()
  let run = begin_preparation_owned_installed_managed_run(
    initial, input, capacity, prepared, request, source_free,
  ).unwrap()
  let original = managed_run_publication_body(run, prepared).unwrap()
  let holder = @resources.borrow_preparation_body_sibling(original).unwrap()
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(@resources.return_preparation_body_borrow(holder).unwrap())
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
}

///|
// Actual fixed purpose/parent ports, with no physical Model/Source supplier.
extern "js" fn effect_model_parent_test_original(
  loader : PublicationTestLoader,
  plan : ClientInstalledEffectManagedPlan,
  quote : FixedArray[Int64],
) -> @resources.OriginalNodeManagedRunReference =
  #|(loader,plan,quote) => loader('../../../../../adapters/host-node/ordinary-node-resource-runtime.cjs').retainOrdinaryManagedRun(plan,{planningWork:Number(quote[0]),attempts:Number(quote[1]),holdings:Number(quote[2]),transferBytes:quote[3],retainedBytes:quote[4],executionBytes:quote[5]},()=>{},()=>false,'local-mock-model')

///|
fn effect_model_parent_test_admission(
  plan : ClientInstalledEffectManagedPlan,
  quote : Array[Int64],
) -> @resources.NodeManagedRunAdmission[ClientInstalledEffectManagedPlan] {
  let original = effect_model_parent_test_original(
    publication_test_loader(publication_test_url()),
    plan,
    FixedArray::from_array(quote),
  )
  @resources.prepare_node_local_mock_model_run_admission(original, plan).unwrap()
}

///|
test "planned Model begins same original Scope before children and retains pending read cleanup" {
  let (prepared, request, contracts, model) = effect_model_plan_inputs()
  let calls = Ref(0)
  let plan = effect_model_plan_fixture(
    prepared, request, contracts, model, calls,
  )
  // Preserve the former ordinary-entry refusal on the new same-initial
  // path. A complete Model Plan still requires its separately selected Scope.
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] += 10L
  quote[5] += 10L
  let (input, initial, _, capacity) = effect_preparation_test_capacity(
    plan, quote,
  )
  assert_true(
    begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, plan,
    )
    is Err(Unsupported),
  )
  assert_true(@resources.retire_preparation_capacity(capacity).unwrap())
  @resources.cleanup_node_preparation_admission(initial).unwrap()
  let admission = effect_model_parent_test_admission(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let (run, scope) = begin_prepared_installed_effect_mock_model_managed_run(
    admission, prepared, request, plan,
  ).unwrap()
  assert_eq(calls.val, 1)
  assert_true(
    physical_equal(
      installed_effect_managed_operation_plan(run, prepared, request).unwrap(),
      plan,
    ),
  )
  assert_true(
    @publication_host.client_model_read_scope_live(
      scope,
      model.compiled,
      model.definition,
      model.graph,
    ),
  )
  let ledger = prepare_installed_effect_managed_run_ledger(
    run,
    prepared,
    request,
    [],
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  assert_true(
    physical_equal(require_installed_managed_run(run).unwrap(), ledger),
  )
  let read = @publication_host.prepare_client_model_read(scope, 100L, 200L).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 600L)
  assert_true(retire_installed_managed_run(run) is Err(Resource(Unavailable)))
  assert_true(
    @publication_host.settle_client_model_read(read, false)
    is Err(Resource(@resources.CleanupPending)),
  )
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 600L)
  @publication_host.settle_client_model_read(read, true).unwrap()
  retire_installed_managed_run(run).unwrap()
  assert_true(
    !@publication_host.client_model_read_scope_live(
      scope,
      model.compiled,
      model.definition,
      model.graph,
    ),
  )
  assert_true(
    begin_prepared_installed_effect_mock_model_managed_run(
      admission, prepared, request, plan,
    )
    is Err(Resource(AlreadyConsumed)),
  )
  assert_eq(calls.val, 1)
}

///|
test "planned Model refuses wrong purpose foreign original and short envelope with original cleanup" {
  let (prepared, request, contracts, model) = effect_model_plan_inputs()
  let calls = Ref(0)
  let plan = effect_model_plan_fixture(
    prepared, request, contracts, model, calls,
  )
  let wrong = effect_wrong_purpose_test_admission(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  assert_true(
    begin_prepared_installed_effect_mock_model_managed_run(
      wrong, prepared, request, plan,
    )
    is Err(Resource(Unavailable)),
  )
  @resources.cleanup_node_managed_run_admission(wrong).unwrap()
  let foreign = effect_model_plan_fixture(
    prepared, request, contracts, model, calls,
  )
  let admitted = effect_model_parent_test_admission(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  assert_true(
    begin_prepared_installed_effect_mock_model_managed_run(
      admitted, prepared, request, foreign,
    )
    is Err(Resource(ForeignOriginal)),
  )
  let (run, _) = begin_prepared_installed_effect_mock_model_managed_run(
    admitted, prepared, request, plan,
  ).unwrap()
  retire_installed_managed_run(run).unwrap()
  for field in [0, 1, 2, 3, 4, 5] {
    let quote = prepared_installed_effect_managed_requirements(plan)
    quote[field] -= 1L
    let short = effect_model_parent_test_admission(plan, quote)
    assert_true(
      begin_prepared_installed_effect_mock_model_managed_run(
        short, prepared, request, plan,
      )
      is Err(InsufficientCapacity),
    )
    @resources.cleanup_node_managed_run_admission(short).unwrap()
  }
  assert_eq(calls.val, 2)
}

///|
test "same original planned parent lookup observes physical current once" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let calls = Ref(0)
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
    current=() => calls.val += 1,
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  calls.val = 0
  let ledger = require_installed_managed_run(run).unwrap()
  assert_true(physical_equal(run.ledger.unwrap(), ledger))
  // Count the actual original physical-owner callback, not a Result unwrap,
  // function entry, Plan getter hit or another compilation/capacity quote.
  assert_eq(calls.val, 1)
  retire_installed_managed_run(run).unwrap()
}

///|
test "original Plan metadata keeps current fences when real constructor execution is exhausted" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let baseline = effect_operation_plan_fixture(prepared, request, contracts)
  let plan = effect_operation_plan_with_control_fixture(
    prepared,
    request,
    contracts,
    baseline,
    @execution.execution_capacity(7L, 47L).unwrap(),
  ).unwrap()
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] = 536870902L
  quote[5] = 536870902L
  let calls = Ref(0)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    quote,
    current=() => calls.val += 1,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    owner, prepared, request, plan,
  ).unwrap()
  |> ignore
  let limits = @resources.ledger_limits(ledger)
  assert_eq(limits.execution_bytes, 536870912L)
  let before = @resources.ledger_usage(ledger)
  let blocker = @resources.reserve_capacity(
    ledger,
    0L,
    limits.execution_bytes - before.reserved_execution_bytes,
  ).unwrap()
  let blocked = @resources.ledger_usage(ledger)
  calls.val = 0
  let original = installed_effect_managed_operation_plan(
    owner, prepared, request,
  ).unwrap()
  assert_true(physical_equal(original, plan))
  assert_eq(
    prepared_installed_effect_managed_shape(original),
    (Some(1), 1, plan.held_children),
  )
  assert_true(
    physical_equal(
      installed_effect_managed_operation_plan(owner, prepared, request).unwrap(),
      plan,
    ),
  )
  assert_eq(calls.val, 2)
  assert_eq(@resources.ledger_usage(ledger), blocked)
  assert_true(
    begin_installed_effect_operation_control_construction(
      owner, prepared, request, plan,
    )
    is Err(Ledger(ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), blocked)
  @resources.settle_capacity(ledger, blocker).unwrap()
  begin_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  assert_eq(
    @resources.ledger_usage(ledger).reserved_execution_bytes,
    before.reserved_execution_bytes,
  )
  retire_installed_managed_run(owner).unwrap()
  assert_true(
    installed_effect_managed_operation_plan(owner, prepared, request)
    is Err(Unsupported),
  )
}

///|
test "bound Plan getter checks exact immutable originals and calls current once" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let calls = Ref(0)
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
    current=() => calls.val += 1,
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  calls.val = 0
  let original = installed_effect_managed_operation_plan(run, prepared, request).unwrap()
  assert_true(physical_equal(original, plan))
  assert_eq(calls.val, 1)
  let copy = { ..run, }
  let equal_request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "effect-operation-plan",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  assert_true(equal_request == request)
  calls.val = 0
  assert_true(
    installed_effect_managed_operation_plan(copy, prepared, request)
    is Err(ForeignOriginal),
  )
  assert_true(
    installed_effect_managed_operation_plan(run, prepared, equal_request)
    is Err(ForeignOriginal),
  )
  assert_true(
    installed_effect_managed_operation_plan(
      run,
      installed_effect_managed_fixture(),
      request,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(calls.val, 0)
  retire_installed_managed_run(run).unwrap()
  assert_true(
    installed_effect_managed_operation_plan(run, prepared, request)
    is Err(Unsupported),
  )
}

///|
test "one current callback cannot retire or replace the original planned Run tuple" {
  for replace in [false, true] {
    let (prepared, request, contracts) = effect_operation_plan_inputs()
    let plan = effect_operation_plan_fixture(prepared, request, contracts)
    let foreign_plan = effect_operation_plan_fixture(
      prepared, request, contracts,
    )
    let selected : Ref[ClientInstalledManagedRun?] = Ref(None)
    let original : Ref[ClientInstalledManagedRunOriginal?] = Ref(None)
    let calls = Ref(0)
    let armed = Ref(false)
    let (input, initial, _, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
      current=() => {
        calls.val += 1
        if armed.val && selected.val is Some(run) {
          armed.val = false
          if replace && original.val is Some(PlannedEffectManaged(a, _)) {
            run.preparation = Some(PlannedEffectManaged(a, foreign_plan))
          } else {
            run.preparation = None
          }
        }
      },
    )
    let run = begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, plan,
    ).unwrap()
    selected.val = Some(run)
    original.val = run.preparation
    calls.val = 0
    armed.val = true
    assert_true(
      installed_effect_managed_operation_plan(run, prepared, request)
      is Err(Retired),
    )
    assert_eq(calls.val, 1)
    // Restore only this private test's artificial tuple mutation so the
    // original admission owns its actual normal cleanup; no new Run/owner.
    run.preparation = original.val
    retire_installed_managed_run(run).unwrap()
  }
}

///|
test "cold inventory grows original symbolic member backing without opening or refunding physical work" {
  let original = effect_operation_source_plan_fixture()
  let fixed = @execution.execution_capacity(13L, 17L).unwrap()
  let per_row = @execution.execution_capacity(37L, 61L).unwrap()
  let recovery_extent = prepare_installed_effect_capture_extent(
    "recovery", fixed, per_row,
  ).unwrap()
  let demand = prepare_installed_effect_operation_demand(
    original.prepared,
    original.operations[0].stage_index,
    original.operations[0].effect_id,
    [recovery_extent],
    original.operations[0].row_extents,
  ).unwrap()
  let plan = prepare_installed_effect_managed_source_plan(
    original.prepared,
    original.request,
    original.declarations.map(declaration => {
      prepare_installed_effect_row_source_input(declaration, NoRowCapacity).unwrap()
    }),
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    original.transport_bytes,
    original.transport_execution_bytes,
    original.installed_contracts,
    original.values_body,
    original.fragment_body,
    original.ordered_body,
    [demand],
    provider_factory=_ => [],
  ).unwrap()
  assert_true(plan.closed_rows is None)
  let quote = prepared_installed_effect_managed_requirements(plan)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan, quote,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    owner,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  |> ignore
  let control = owner.effect_operation_controls.unwrap()
  let reservation = control.reservation
  assert_true(owner.source_free_captured is None)
  assert_true(
    retain_installed_effect_operation_construction(
      owner,
      plan.prepared,
      plan.request,
      plan,
      0,
      false,
      0,
      0,
      "recovery",
    )
    is Err(InsufficientCapacity),
  )
  let before = @resources.ledger_usage(ledger)
  let limits = @resources.ledger_limits(ledger)
  let blocker = @resources.reserve_capacity(
    ledger,
    limits.retained_bytes - before.held_bytes - before.reserved_retention_bytes,
    0L,
  ).unwrap()
  let blocked = @resources.ledger_usage(ledger)
  let preparation = owner.preparation.unwrap()
  let admission = match preparation {
    PlannedEffectManaged(admission, _) => admission
    _ => fail("expected original Effect Plan")
  }
  assert_true(
    retain_installed_effect_control_row_inventory(
      owner,
      preparation,
      admission,
      plan,
      ledger,
      control,
      2,
      () => Ok(()),
    )
    is Err(Ledger(RetentionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), blocked)
  assert_true(control.captured_rows is None)
  assert_true(physical_equal(control.reservation, reservation))
  @resources.settle_capacity(ledger, blocker).unwrap()
  retain_installed_effect_control_row_inventory(
    owner,
    preparation,
    admission,
    plan,
    ledger,
    control,
    2,
    () => Ok(()),
  ).unwrap()
  assert_eq(control.captured_rows, Some(2))
  assert_true(physical_equal(control.reservation, reservation))
  let child = retain_installed_effect_operation_construction(
    owner,
    plan.prepared,
    plan.request,
    plan,
    0,
    false,
    0,
    0,
    "recovery",
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(child.extent.unwrap().capacity),
    87L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(
      child.extent.unwrap().capacity,
    ),
    139L,
  )
  begin_installed_effect_operation_construction(child).unwrap()
  complete_installed_effect_operation_construction(child).unwrap()
  assert_true(retire_installed_effect_operation(child, true).unwrap())
  assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts)
  assert_eq(
    @resources.ledger_usage(ledger).transferred_bytes,
    before.transferred_bytes,
  )
  retire_installed_managed_run(owner).unwrap()
}

///|
// Actual original preparation/Ledger and row operation bounds. Provider
// authorization, HTTP dispatch and physical ACK are not supplied by this case.
test "managed row ceiling above a provider batch remains the same finite parent budget" {
  let rows = "[" +
    Array::makei(60, index => "{\"id\":" + index.to_string() + "}").join(",") +
    "]"
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let effect =
    #|{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"},"id":"id","set":{"Name":{"field":"id"}}}}
  let document =
    #|{"version":"actql/0.1","id":"bounded-two-members","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":ROWS},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["id"]}},"effects":{"first":EFFECT,"second":EFFECT}}],"results":{"rows":{"from":{"stage":"main","result":"rows"}}}}
  let document = document
    .replace(old="ROWS", new=rows)
    .replace_all(old="EFFECT", new=effect)
  let prepared = @publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    @publication_host.client_standard_effect_computation_limits(),
  ).unwrap()
  let request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "bounded-two-members",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let metadata = prepare_installed_effect_operation_extent(
    "operation",
    @execution.execution_capacity(100L, 200L).unwrap(),
    17L,
    true,
  ).unwrap()
  let send = prepare_installed_effect_operation_extent(
    "operation",
    @execution.execution_capacity(300L, 500L).unwrap(),
    13L,
    true,
  ).unwrap()
  let capture = prepare_installed_effect_operation_extent(
    "operation",
    @execution.execution_capacity(50L, 70L).unwrap(),
    0L,
    false,
  ).unwrap()
  let demands = ["first", "second"].map(effect_id => {
    prepare_installed_effect_operation_demand(
      prepared,
      0,
      effect_id,
      [metadata],
      [send, send, capture],
    ).unwrap()
  })
  let plan = match
    prepare_installed_effect_managed_source_plan(
      prepared,
      request,
      [],
      "",
      "",
      [],
      [],
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
      demands,
      provider_factory=_ => [],
    ) {
    Ok(value) => value
    Err(issue) => {
      let label = match issue {
        Unsupported => "Unsupported"
        ForeignOriginal => "ForeignOriginal"
        InsufficientCapacity => "InsufficientCapacity"
        MetadataCapacityUnavailable => "MetadataCapacityUnavailable"
        ComputeStartup(_) => "ComputeStartup"
        Sequence(_) => "Sequence"
        _ => "Other"
      }
      fail("Original120TargetPlan: " + label)
    }
  }
  assert_eq(prepared_installed_effect_managed_shape(plan).0, Some(60))
  assert_eq(prepared_installed_effect_managed_shape(plan).1, 2)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    run, prepared, request, plan,
  ).unwrap()
  |> ignore
  let mut completed = 0
  for member_index in 0..<2 {
    for row in 0..<60 {
      let original = borrow_installed_effect_operation(
        run, prepared, request, plan, member_index, true, 2, row, "operation",
      ).unwrap()
      complete_installed_effect_operation_construction(original).unwrap()
      assert_true(retire_installed_effect_operation(original, true).unwrap())
      completed += 1
    }
  }
  assert_eq(completed, 120)
  let before = @resources.ledger_usage(ledger)
  assert_true(
    borrow_installed_effect_operation(
      run, prepared, request, plan, 0, true, 2, 60, "operation",
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_true(require_installed_managed_run(run) is Err(Retired))
  // One missing transfer byte still refuses the actual physical extent before
  // a Start; row count cannot create budget or turn unknown cleanup into ACK.
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[3] = 16L
  let (input, initial, ledger, capacity) = effect_preparation_test_capacity(
    plan, quote,
  )
  let run = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    run, prepared, request, plan,
  ).unwrap()
  |> ignore
  assert_true(
    borrow_installed_effect_operation(
      run, prepared, request, plan, 0, false, 0, 0, "operation",
    )
    is Err(Ledger(TransferLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "original Grant constructor keeps retained outputs without reserving unrelated Receipt scratch" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let baseline = effect_operation_plan_fixture(prepared, request, contracts)
  let full = standard_create_saved_control_capacity(1000000, 512, 16).unwrap()
  let grant = standard_create_grant_capacity().unwrap()
  let plan = effect_operation_plan_with_control_fixture(
    prepared, request, contracts, baseline, full,
  ).unwrap()
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] = 536870902L
  quote[5] = 536870902L
  let calls = Ref(0)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    quote,
    current=() => calls.val += 1,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    owner, prepared, request, plan,
  ).unwrap()
  |> ignore
  let control = owner.effect_operation_controls.unwrap()
  let token = control.reservation
  let idle = @resources.ledger_usage(ledger)
  assert_eq(@resources.ledger_limits(ledger).execution_bytes, 536870912L)
  // Leave enough for this original issuer, but not the future Receipt family.
  let workspace = @execution.execution_capacity_execution_bytes(grant) -
    @execution.execution_capacity_retained_bytes(grant)
  let remaining = @resources.ledger_limits(ledger).execution_bytes -
    idle.reserved_execution_bytes
  let increment = Int64::max(
    0L,
    workspace -
    (
      plan.operation_control_idle_execution -
      @execution.execution_capacity_retained_bytes(
        plan.operation_control_capacity,
      )
    ),
  )
  let pressure = @resources.reserve_capacity(ledger, 0L, remaining - increment).unwrap()
  let occupied = @resources.ledger_usage(ledger)
  assert_true(
    begin_installed_effect_operation_control_construction(
      owner, prepared, request, plan,
    )
    is Err(Ledger(ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), occupied)
  let last_byte = @resources.reserve_capacity(ledger, 0L, 1L).unwrap()
  let exhausted = @resources.ledger_usage(ledger)
  assert_true(
    begin_installed_effect_operation_grant_construction(
      owner, prepared, request, plan,
    )
    is Err(Ledger(ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), exhausted)
  assert_false(control.construction_active)
  @resources.settle_capacity(ledger, last_byte).unwrap()
  calls.val = 0
  begin_installed_effect_operation_grant_construction(
    owner, prepared, request, plan,
  ).unwrap()
  assert_true(calls.val > 0)
  let active = @resources.ledger_usage(ledger)
  assert_eq(active.reserved_retention_bytes, occupied.reserved_retention_bytes)
  assert_eq(
    active.reserved_execution_bytes,
    occupied.reserved_execution_bytes + increment,
  )
  assert_true(physical_equal(control.reservation, token))
  let (same, _) = installed_effect_control_capacity(Some(control), plan).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(same),
    @execution.execution_capacity_retained_bytes(
      plan.operation_control_capacity,
    ),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(same) <
    @execution.execution_capacity_execution_bytes(
      plan.operation_control_capacity,
    ),
  )
  // The original synchronous caller has not reported success yet. Reentry,
  // foreign owners and a different nested codec cannot return its prefix.
  assert_true(
    begin_installed_effect_operation_grant_construction(
      owner, prepared, request, plan,
    )
    is Err(AlreadyBound),
  )
  let foreign = { ..owner, }
  assert_true(
    complete_installed_effect_operation_control_construction(
      foreign, prepared, request, plan,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    begin_installed_effect_operation_ledger_codec(
      owner,
      prepared,
      request,
      plan,
      Some("{}"),
      512,
      16,
    )
    is Err(AlreadyBound),
  )
  assert_eq(@resources.ledger_usage(ledger), active)
  complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  assert_eq(@resources.ledger_usage(ledger), occupied)
  assert_true(control.constructor_frame is None)
  // A second, distinct issuer is admitted afresh; it is not a cached Allow.
  begin_installed_effect_operation_grant_construction(
    owner, prepared, request, plan,
  ).unwrap()
  complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  assert_true(
    begin_installed_effect_operation_control_construction(
      owner, prepared, request, plan,
    )
    is Err(Ledger(ExecutionLimit)),
  )
  @resources.settle_capacity(ledger, pressure).unwrap()
  begin_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  retire_installed_managed_run(owner).unwrap()
}

///|
test "completed original request projection selects its constructor on the same real Ledger control" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let baseline = effect_operation_plan_fixture(prepared, request, contracts)
  // Authored production HubSpot body/request/read constructor limits. No
  // metadata, permission, HTTP or mock reservation replaces this real quote.
  let request_capacity = @hubspot_catalog.effect_request_construction_capacity(
    {
      max_input_bytes: 8192,
      max_nodes: 2000,
      max_depth: 24,
      max_fields: 100,
      max_name_bytes: 256,
      max_value_nodes: 2000,
      max_value_text_bytes: 8192,
      max_comparison_work: 20000,
      max_output_bytes: 8192,
      max_output_nodes: 2000,
      max_output_depth: 24,
    },
    {
      max_rows: 100,
      max_properties: 100,
      max_trace_bytes: 128,
      max_body_bytes: 20000,
      max_body_nodes: 3000,
      max_body_depth: 24,
    },
    {
      max_rows: 1,
      max_properties: 100,
      max_columns: 100,
      max_request_bytes: 20000,
      max_request_nodes: 3000,
      max_request_depth: 24,
    },
    2,
    64,
    512,
  ).unwrap()
  let rows = baseline.operations[0].row_extents.copy()
  rows[2] = prepare_installed_effect_operation_extent(
    "request", request_capacity, 0L, false,
  ).unwrap()
  let demand = prepare_installed_effect_operation_demand_with_controls(
    prepared,
    0,
    "save",
    baseline.operations[0].member_extents,
    rows,
    standard_create_saved_control_capacity(1000000, 512, 16).unwrap(),
  ).unwrap()
  let plan = prepare_installed_effect_managed_source_plan(
    prepared,
    request,
    [],
    "",
    "",
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    [demand],
    provider_factory=_ => [],
  ).unwrap()
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] = 536870902L
  quote[5] = 536870902L
  let calls = Ref(0)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    quote,
    current=() => calls.val += 1,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    owner, prepared, request, plan,
  ).unwrap()
  |> ignore
  let child = retain_installed_effect_operation_construction(
    owner, prepared, request, plan, 0, true, 2, 0, "request",
  ).unwrap()
  // A held or failed/incomplete constructor cannot select the later frame.
  assert_true(
    begin_installed_effect_operation_request_projection(
      owner, prepared, request, plan, 0, 2, 0,
    )
    is Err(_),
  )
  begin_installed_effect_operation_construction(child).unwrap()
  assert_true(
    begin_installed_effect_operation_request_projection(
      owner, prepared, request, plan, 0, 2, 0,
    )
    is Err(_),
  )
  complete_installed_effect_operation_construction(child).unwrap()
  let control = owner.effect_operation_controls.unwrap()
  let token = control.reservation
  let idle = @resources.ledger_usage(ledger)
  let remaining = @resources.ledger_limits(ledger).execution_bytes -
    idle.reserved_execution_bytes
  // Same observed current remaining E; the surrounding business state is
  // represented only by independent real reservations, never reopened.
  let pressure = @resources.reserve_capacity(ledger, 0L, remaining - 60375362L).unwrap()
  let occupied = @resources.ledger_usage(ledger)
  assert_true(
    begin_installed_effect_operation_control_construction(
      owner, prepared, request, plan,
    )
    is Err(Ledger(ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), occupied)
  assert_true(
    begin_installed_effect_operation_request_projection(
      owner, prepared, request, plan, 0, 2, 1,
    )
    is Err(_),
  )
  assert_true(
    begin_installed_effect_operation_request_projection(
      { ..owner, },
      prepared,
      request,
      plan,
      0,
      2,
      0,
    )
    is Err(ForeignOriginal),
  )
  calls.val = 0
  begin_installed_effect_operation_request_projection(
    owner, prepared, request, plan, 0, 2, 0,
  ).unwrap()
  assert_true(calls.val > 0)
  let active = @resources.ledger_usage(ledger)
  let increment = active.reserved_execution_bytes -
    occupied.reserved_execution_bytes
  assert_true(increment > 0L && increment < 60375362L)
  println(
    "Request projection component: constructor R=\{@execution.execution_capacity_retained_bytes(request_capacity)} E=\{@execution.execution_capacity_execution_bytes(request_capacity)}; control R=\{@execution.execution_capacity_retained_bytes(plan.operation_control_capacity)}; admitted increment E=\{increment}; independently available E=60375362",
  )
  assert_eq(active.reserved_retention_bytes, occupied.reserved_retention_bytes)
  assert_eq(active.held_bytes, occupied.held_bytes)
  assert_eq(active.planning_work, occupied.planning_work)
  assert_eq(active.transferred_bytes, occupied.transferred_bytes)
  assert_true(physical_equal(control.reservation, token))
  assert_true(
    control.constructor_frame is Some(Fixed(_, Some(original))) &&
    physical_equal(original, child),
  )
  assert_true(
    begin_installed_effect_operation_request_projection(
      owner, prepared, request, plan, 0, 2, 0,
    )
    is Err(AlreadyBound),
  )
  assert_true(
    begin_installed_effect_operation_ledger_codec(
      owner,
      prepared,
      request,
      plan,
      Some("{}"),
      512,
      16,
    )
    is Err(AlreadyBound),
  )
  let (same, _) = installed_effect_control_capacity(Some(control), plan).unwrap()
  assert_eq(
    @execution.execution_capacity_execution_bytes(same),
    @execution.execution_capacity_retained_bytes(same) +
    @execution.execution_capacity_execution_bytes(request_capacity) -
    @execution.execution_capacity_retained_bytes(request_capacity),
  )
  assert_eq(@resources.ledger_usage(ledger), active)
  complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  assert_eq(@resources.ledger_usage(ledger), occupied)
  assert_true(control.constructor_frame is None)
  // Independently leave exactly one byte too little for this SAME request.
  let one_short = @resources.reserve_capacity(
    ledger,
    0L,
    60375362L - increment + 1L,
  ).unwrap()
  let before_refusal = @resources.ledger_usage(ledger)
  assert_true(
    begin_installed_effect_operation_request_projection(
      owner, prepared, request, plan, 0, 2, 0,
    )
    is Err(Ledger(ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), before_refusal)
  assert_false(control.construction_active)
  @resources.settle_capacity(ledger, one_short).unwrap()
  @resources.settle_capacity(ledger, pressure).unwrap()
  retire_installed_effect_operation(child, true).unwrap() |> ignore
  assert_true(
    begin_installed_effect_operation_request_projection(
      owner, prepared, request, plan, 0, 2, 0,
    )
    is Err(_),
  )
  begin_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "request projection current retirement keeps failed control scratch until original cleanup" {
  let (prepared, request, contracts) = effect_operation_plan_inputs(
    rows="[{\"id\":1},{\"id\":2}]",
  )
  let plan = effect_operation_plan_fixture(prepared, request, contracts)
  let quote = prepared_installed_effect_managed_requirements(plan)
  let retiring : Ref[ClientInstalledEffectOperationBorrow?] = Ref(None)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    quote,
    current=() => {
      if retiring.val is Some(child) {
        retiring.val = None
        retire_installed_effect_operation(child, true).unwrap() |> ignore
      }
    },
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    owner, prepared, request, plan,
  ).unwrap()
  |> ignore
  let control = owner.effect_operation_controls.unwrap()
  let first = retain_installed_effect_operation_construction(
    owner, prepared, request, plan, 0, true, 2, 0, "operation",
  ).unwrap()
  begin_installed_effect_operation_construction(first).unwrap()
  complete_installed_effect_operation_construction(first).unwrap()
  retiring.val = Some(first)
  // The Resource current retires this exact original after precheck. Its
  // old coordinate must not fund any post-current Host parsing callback.
  assert_true(
    begin_installed_effect_operation_request_projection(
      owner, prepared, request, plan, 0, 2, 0,
    )
    is Err(Retired),
  )
  assert_false(control.construction_active)
  assert_true(control.constructor_frame is None)
  let second = retain_installed_effect_operation_construction(
    owner, prepared, request, plan, 0, true, 2, 1, "operation",
  ).unwrap()
  begin_installed_effect_operation_construction(second).unwrap()
  complete_installed_effect_operation_construction(second).unwrap()
  begin_installed_effect_operation_request_projection(
    owner, prepared, request, plan, 0, 2, 1,
  ).unwrap()
  let (active, _) = installed_effect_control_capacity(Some(control), plan).unwrap()
  assert_false(retire_installed_effect_operation(second, false).unwrap())
  assert_true(
    begin_installed_effect_operation_control_construction(
      owner, prepared, request, plan,
    )
    is Err(AlreadyBound),
  )
  retiring.val = Some(second)
  // Completion also observes current. Losing that child cannot certify
  // synchronous success or return the active/failed projection's scratch.
  assert_true(
    complete_installed_effect_operation_control_construction(
      owner, prepared, request, plan,
    )
    is Err(Retired),
  )
  assert_true(control.construction_active)
  assert_true(
    control.constructor_frame is Some(Fixed(_, Some(original))) &&
    physical_equal(original, second),
  )
  let (failed, _) = installed_effect_control_capacity(Some(control), plan).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(active),
    @execution.execution_capacity_retained_bytes(failed),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(active),
    @execution.execution_capacity_execution_bytes(failed),
  )
  // Only actual existing Run retirement after every original child cleanup
  // settles the failed frame. A source component has no physical ACK to issue.
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
fn effect_opaque_footprint_plan(
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  contracts : ClientInstalledSequenceContracts,
  footprint : ClientInstalledEffectOperationExtent,
) -> ClientInstalledEffectManagedPlan {
  let baseline = effect_operation_plan_fixture(prepared, request, contracts)
  let members = baseline.operations[0].member_extents.copy()
  members.push(footprint)
  let demand = prepare_installed_effect_operation_demand_with_controls(
    prepared,
    0,
    "save",
    members,
    baseline.operations[0].row_extents,
    standard_create_saved_control_capacity(1000000, 512, 16).unwrap(),
  ).unwrap()
  prepare_installed_effect_managed_source_plan(
    prepared,
    request,
    [],
    "",
    "",
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    [demand],
    provider_factory=_ => [],
  ).unwrap()
}

///|
test "opaque footprint uses original member scratch on same real Ledger with full retained floor" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let footprint = installed_effect_opaque_boundary_footprint_capacity(
    "https://hubspot.invalid", "7", 64,
  ).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(footprint), 0L)
  let workspace = @execution.execution_capacity_execution_bytes(footprint)
  assert_true(workspace > 0L)
  let plan = effect_opaque_footprint_plan(
    prepared,
    request,
    contracts,
    prepare_installed_effect_operation_extent(
      "save.footprint", footprint, 0L, false,
    ).unwrap(),
  )
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] = 536870902L
  quote[5] = 536870902L
  let calls = Ref(0)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    quote,
    current=() => calls.val += 1,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial, input, capacity, prepared, request, plan,
  ).unwrap()
  retain_installed_effect_operation_controls_before_construction(
    owner, prepared, request, plan,
  ).unwrap()
  |> ignore
  let control = owner.effect_operation_controls.unwrap()
  let token = control.reservation
  let idle = @resources.ledger_usage(ledger)
  let available = workspace * 2L
  let remaining = @resources.ledger_limits(ledger).execution_bytes -
    idle.reserved_execution_bytes
  let pressure = @resources.reserve_capacity(ledger, 0L, remaining - available).unwrap()
  let occupied = @resources.ledger_usage(ledger)
  assert_true(
    begin_installed_effect_operation_control_construction(
      owner, prepared, request, plan,
    )
    is Err(Ledger(ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), occupied)
  assert_true(
    begin_installed_effect_operation_footprint_construction(
      owner, prepared, request, plan, 0, 0,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    begin_installed_effect_operation_footprint_construction(
      owner, prepared, request, plan, 1, 1,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    begin_installed_effect_operation_footprint_construction(
      { ..owner, },
      prepared,
      request,
      plan,
      0,
      1,
    )
    is Err(ForeignOriginal),
  )
  calls.val = 0
  begin_installed_effect_operation_footprint_construction(
    owner, prepared, request, plan, 0, 1,
  ).unwrap()
  assert_true(calls.val > 0)
  let active = @resources.ledger_usage(ledger)
  let increment = active.reserved_execution_bytes -
    occupied.reserved_execution_bytes
  // The idle control already owns its fixed current/quantity scratch. The
  // constructor replaces that workspace; it is not added a second time.
  assert_eq(
    increment,
    Int64::max(
      plan.operation_control_idle_execution,
      @execution.execution_capacity_retained_bytes(
        plan.operation_control_capacity,
      ) +
      workspace,
    ) -
    plan.operation_control_idle_execution,
  )
  assert_eq(active.reserved_retention_bytes, occupied.reserved_retention_bytes)
  assert_eq(active.held_bytes, occupied.held_bytes)
  assert_eq(active.transferred_bytes, occupied.transferred_bytes)
  assert_true(physical_equal(control.reservation, token))
  assert_true(control.constructor_frame is Some(Fixed(_, None)))
  assert_true(
    begin_installed_effect_operation_footprint_construction(
      owner, prepared, request, plan, 0, 1,
    )
    is Err(AlreadyBound),
  )
  // A failed callback has not completed this frame; repeated current checks
  // cannot shrink its scratch before the original cleanup completes.
  check_installed_effect_managed_run(owner, prepared, request).unwrap()
  assert_eq(@resources.ledger_usage(ledger), active)
  complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  assert_eq(@resources.ledger_usage(ledger), occupied)
  assert_true(control.constructor_frame is None)
  let one_short = @resources.reserve_capacity(
    ledger,
    0L,
    available - increment + 1L,
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    begin_installed_effect_operation_footprint_construction(
      owner, prepared, request, plan, 0, 1,
    )
    is Err(Ledger(ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_false(control.construction_active)
  @resources.settle_capacity(ledger, one_short).unwrap()
  @resources.settle_capacity(ledger, pressure).unwrap()
  begin_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  ).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_true(
    begin_installed_effect_operation_footprint_construction(
      owner, prepared, request, plan, 0, 1,
    )
    is Err(Retired),
  )
}

///|
test "opaque footprint refuses retained physical and staged members without widening original duty" {
  let (prepared, request, contracts) = effect_operation_plan_inputs()
  let scratch = installed_effect_opaque_boundary_footprint_capacity(
    "https://hubspot.invalid", "7", 64,
  ).unwrap()
  let plain = prepare_installed_effect_operation_extent(
    "save.footprint", scratch, 0L, false,
  ).unwrap()
  let invalid = [
    prepare_installed_effect_operation_extent("save", scratch, 0L, false).unwrap(),
    prepare_installed_effect_operation_extent(
      "save.footprint", scratch, 1L, true,
    ).unwrap(),
    prepare_installed_effect_operation_extent(
      "save.footprint",
      @execution.execution_capacity(1L, 2L).unwrap(),
      0L,
      false,
    ).unwrap(),
    prepare_installed_effect_staged_extent(plain, plain).unwrap(),
  ]
  for extent in invalid {
    let plan = effect_opaque_footprint_plan(
      prepared, request, contracts, extent,
    )
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, plan,
    ).unwrap()
    retain_installed_effect_operation_controls_before_construction(
      owner, prepared, request, plan,
    ).unwrap()
    |> ignore
    let before = @resources.ledger_usage(ledger)
    assert_true(
      begin_installed_effect_operation_footprint_construction(
        owner, prepared, request, plan, 0, 1,
      )
      is Err(ForeignOriginal),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
  assert_true(
    installed_effect_opaque_boundary_footprint_capacity("", "7", 64) is None,
  )
  assert_true(
    installed_effect_opaque_boundary_footprint_capacity(
      "https://hubspot.invalid", "7", 0,
    )
    is None,
  )
  let escaped = installed_effect_opaque_boundary_footprint_capacity(
    "https://hubspot.invalid", "\"\\\n", 128,
  ).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(escaped) >
    @execution.execution_capacity_execution_bytes(scratch),
  )
}
