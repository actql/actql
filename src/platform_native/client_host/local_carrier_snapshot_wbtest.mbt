///|
#cfg(target="js")
test "Node carrier snapshot verifies frame boundaries and retains custody on stop" {
  let crypto = epoch_test_crypto()
  defer crypto.close_checked().unwrap()
  let (host, release_host) = open_publisher_test_account(
    "carrier-snapshot", true, crypto,
  )
  defer release_host()
  let store = open_node_publisher_test_store(host, "sha256:" + "b".repeat(64))
  defer store.close().unwrap() |> ignore
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let (_, _, _, run) = journal_test_run(
    "carrier-snapshot",
    "carrier-run",
    scope~,
  )
  let stage = store.prepare_carrier_snapshot_stage(run, 0, 64).unwrap()
  stage.open().unwrap()
  let original = "snapshot-é-雪"
  let body = @utf8.encode(original)
  stage.append(body).unwrap()
  stage.seal("sha256:" + @sha.hex(body), body.length()).unwrap()
  let checks = Ref(0)
  assert_eq(
    read_local_carrier_snapshot(stage, body.length(), 2, () => {
      checks.val += 1
      true
    }).unwrap(),
    original,
  )
  assert_eq(checks.val, 2)
  checks.val = 0
  let current = () => {
    checks.val += 1
    checks.val == 1
  }
  assert_true(
    read_local_carrier_snapshot(stage, body.length(), 2, current)
    is Err(@local.Fenced),
  )
  assert_false(stage.release_confirmed())
  assert_eq(
    store.capacity_usage().unwrap().reserved_bytes,
    body.length().to_int64(),
  )
  stage.release().unwrap()
  assert_true(stage.release_confirmed())
  let usage = store.capacity_usage().unwrap()
  assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
}

///|
#cfg(target="js")
fn prepare_node_graph_snapshot_fixture(
  assets : @host.ClientLocalProductAssets,
  original : @local_input.LocalInput,
  graph_limit : Double,
) -> @host.PreparedClientProgram raise {
  guard @json.parse(assets.environment) is Object(fields) &&
    fields.get("host_policy_profile") is Some(Object(policy)) &&
    policy.get("capacity") is Some(Object(capacity)) else {
    fail("installed Graph fixture policy is missing")
  }
  ignore(fields.remove("evidence_bundle_cid"))
  capacity["max_graph_construction_input_rows"] = Json::number(graph_limit)
  capacity["max_graph_construction_nodes"] = Json::number(graph_limit)
  capacity["max_graph_construction_edges"] = Json::number(graph_limit)
  let body = @canonical.from_json(Json::object(fields), 8192, 64, 65536)
  let evidence = @canonical.cid_value(body, 65536, 8192, 64)
  let wire = @canonical.stringify_value(
    @canonical.object_with_string_field(body, "evidence_bundle_cid", evidence).unwrap(),
    65536,
    8192,
    64,
  )
  let environment = @host.admit_local_relation_check_environment(
    wire,
    evidence,
    graph=true,
  ).unwrap()
  let input = @local_input.prepare_local_input_material(
    original,
    environment,
    None,
    Some(
      @local_input.bind_local_input_context(environment, [], "carrier.fixture").unwrap(),
    ),
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  @local_input.local_prepared_program(input)
}

///|
#cfg(target="js")
fn node_graph_snapshot_run(
  prepared : @host.PreparedClientProgram,
  scope : String,
  authority : String,
  namespace_id : String,
  name : String,
) -> (@host.ClientCompiledRun, @publication.PublicationContract) {
  let limits = @local_run.local_run_material_limits()
  let compilation = @host.issue_prepared_client_task_compilation(
    prepared,
    native_local_request_compilation_manifests(),
    @host.prepared_client_values_sequence_limits(prepared),
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
  ).unwrap()
  let until = "2099-01-01T00:00:00.000Z"
  let compiled = @host.issue_client_task_compiled_run(
    prepared, compilation, scope, authority, until,
  ).unwrap()
  let run = @host.issue_client_compiled_run_definition(
    compiled, namespace_id, name, "2026-10-10T00:00:00.000Z", until,
  ).unwrap()
  (compiled, run)
}

///|
#cfg(target="js")
test "Node common Graph DAG transfers a carrier through its original SQLite Store" {
  let crypto = epoch_test_crypto()
  defer crypto.close_checked().unwrap()
  let (host, release_host) = open_publisher_test_account(
    "carrier-dag", true, crypto,
  )
  defer release_host()
  let authority = "sha256:" + "b".repeat(64)
  let store = open_node_publisher_test_store(host, authority)
  defer store.close().unwrap() |> ignore
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let assets = @host.client_local_product_assets()
  let text =
    #|WITH n AS (SELECT 1 AS node_key, '雪' AS p), g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Node PROPERTIES (p)))) FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.p AS value |> RESULT answer
  let prepared = prepare_node_graph_snapshot_fixture(assets, Aql(text), 8)
  let (_, run) = node_graph_snapshot_run(
    prepared, scope, authority, "local-test", "carrier-dag",
  )
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let setup = @local.open_source_free_local_retained_host(
    prepared,
    contracts,
    assets.values,
    1L,
    0L,
    0L,
    0L,
    fragment_body=Some(assets.fragment),
    ordered_body=assets.ordered,
    provider_factory=native_local_request_provider_factory(),
  ).unwrap()
  let (storage, cleanup) = native_local_carrier_snapshot_ports(
    Some(store),
    run,
    @builtin.configured_local_module(@builtin.configured_host_modules(setup)),
    true,
    @set.Set([]),
  ).unwrap()
  let completed = Ref(false)
  let tasks = @local.open_source_free_local_tasks_guarded(
    setup,
    32,
    10000,
    () => true,
    cleanup_ready=Some(cleanup),
    carrier_storage=Some(task => {
      storage(task).map(physical => {
        ..physical,
        round_trip: (material, current) => {
          (physical.round_trip)(material, current).map(_ => completed.val = true)
        },
      })
    }),
  ).unwrap()
  let result = @local.drive_local_task_execution_scope(tasks).unwrap()
  assert_true(completed.val)
  assert_eq(result.rows().unwrap(), ["{\"value\":\"雪\"}"])
  assert_true(result.close())
  let usage = store.capacity_usage().unwrap()
  assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
}

///|
#cfg(target="js")
#external
priv type GraphSnapshotFixtureLoader

///|
#cfg(target="js")
#module("node:module")
extern "js" fn graph_snapshot_fixture_loader(
  path : String,
) -> GraphSnapshotFixtureLoader = "createRequire"

///|
#cfg(target="js")
extern "js" fn graph_snapshot_cancellation_program(
  loader : GraphSnapshotFixtureLoader,
  operation : String,
) -> String =
  #|(loader, operation) => {
  #|  const fixture = name => loader('./scripts/fixtures/graph-' + name + '-source-input.mjs');
  #|  switch (operation) {
  #|    case 'graft': return fixture('graft').graphGraftSourceSuccesses[0].text;
  #|    case 'reach': return fixture('reach').graphReachSourceSuccesses.find(
  #|      sample => sample.name === 'graph-reach-json-connected-out').text;
  #|    case 'shortest': {
  #|      const {text} = fixture('shortest').graphShortestSourceSuccesses.find(
  #|        sample => sample.name === 'graph-shortest-json-weighted-parallel-edges');
  #|      const document = JSON.parse(text);
  #|      const edges = document.stages[0].steps[1].values.rows;
  #|      for (let index = 0; index < 14; index++) {
  #|        edges.push({edge_key: 20 + index, src: 1, dst: 2, w: 3 + index});
  #|      }
  #|      return JSON.stringify(document);
  #|    }
  #|    case 'mean': return fixture('mean').graphMeanSourceOracles[0].text;
  #|    default: throw new Error('Unknown Graph cancellation fixture: ' + operation);
  #|  }
  #|}

///|
#cfg(target="js")
async fn check_graph_snapshot_cancellation(operation : String) -> Unit {
  let loader = graph_snapshot_fixture_loader(
    @env.current_dir().unwrap() + "/package.json",
  )
  let crypto = epoch_test_crypto()
  defer crypto.close_checked() |> ignore
  let fixture = "carrier-cancel-" + operation
  let (host, release_host) = open_publisher_test_account(fixture, true, crypto)
  defer release_host()
  let authority = "sha256:" + "b".repeat(64)
  let store = open_node_publisher_test_store(
    host,
    authority,
    capacity_bytes=65536L,
  )
  defer store.close().unwrap() |> ignore
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let assets = @host.client_local_product_assets()
  let prepared = prepare_node_graph_snapshot_fixture(
    assets,
    Program(graph_snapshot_cancellation_program(loader, operation)),
    1000,
  )
  let (compiled, definition) = node_graph_snapshot_run(
    prepared, scope, authority, "namespace-a", fixture,
  )
  let request = @host.prepare_source_free_client_request_identity(
    prepared, scope, fixture,
  ).unwrap()
  let journal = host.journal
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let first = claim_native_client_retained_work_first_start(journal, request, () => {
    true
  }).unwrap()
  let contracts = native_values_work_test_installed_contracts()
  guard @local.prepare_source_free_runtime_requirements_result(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      graph_storage=true,
    )
    is Ok(requirements) else {
    fail(operation + ": original Graph runtime requirements were refused")
  }
  guard @local.open_source_free_local_retained_host(
      prepared,
      contracts,
      assets.values,
      1L,
      0L,
      0L,
      0L,
      requirements=Some(requirements),
      fragment_body=Some(assets.fragment),
      ordered_body=assets.ordered,
      provider_factory=native_local_request_provider_factory(),
    )
    is Some(setup) else {
    fail(operation + ": original Graph runtime setup was refused")
  }
  let run = @driver.dispatch_driver_run(@builtin.configured_host_driver(setup))
  let snapshots = NativeLocalCarrierSnapshots::new(store, definition)
  let relations = @local.input_stage_relation_snapshot_tasks(prepared)
  let saves : Array[Int32] = []
  let cancelled = Ref(false)
  let current_after_cancel = Ref(0)
  let tasks = @local.open_source_free_local_tasks_guarded(
    setup,
    16,
    10000,
    () => {
      if cancelled.val {
        current_after_cancel.val += 1
      }
      true
    },
    cleanup_ready=Some(() => snapshots.retry_cleanup()),
    carrier_storage=Some(task => {
      let physical = snapshots.task(
        task,
        required_relation=relations.contains(task),
      )
      Some({
        ..physical,
        round_trip: (material, current) => {
          saves.push(task)
          (physical.round_trip)(material, current)
        },
        round_trip_relation: (material, current) => {
          saves.push(task)
          (physical.round_trip_relation)(material, current)
        },
      })
    }),
  ).unwrap()
  let selected : Array[Int32] = []
  let entered = Ref(0)
  let reclaimed_at_turn = Ref(false)
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = task => {
    selected.push(task)
    Ok(())
  }
  let outcome = @local.drive_scheduled_local_task_execution(
    tasks,
    1024,
    authorize,
    () => 0.0,
    () => {
      if selected.last() != Some(3) {
        return true
      }
      entered.val += 1
      guard saves == [2] &&
        snapshots.pending.is_empty() &&
        @strategy.captured_task_completed(run, 2) &&
        !@strategy.captured_task_completed(run, 3) &&
        store.capacity_usage() is Ok(usage) &&
        usage.reserved_bytes == 0L &&
        usage.reserved_objects == 0L &&
        journal.retained(request) is Ok(Some(record)) else {
        return false
      }
      reclaimed_at_turn.val = true
      journal.accept_fixture_cancellation(record)
      cancelled.val = true
      false
    },
  )
  guard outcome is Err((failure, None)) else {
    fail(operation + ": expected cancellation at the task 3 scheduler turn")
  }
  match @local.local_values_execution_failure_issue(failure) {
    Fenced => ()
    Driver(issue) =>
      fail(
        operation +
        ": " +
        @local_driver.local_managed_failure_cause(issue).unwrap_or(
          "driver refused",
        ) +
        " after slots " +
        @debug.to_string(selected) +
        " and snapshots " +
        @debug.to_string(saves),
      )
    _ => fail(operation + ": scheduler refused outside the stop boundary")
  }
  assert_eq(current_after_cancel.val, 0, msg=operation)
  assert_eq(entered.val, 1, msg=operation)
  assert_true(reclaimed_at_turn.val, msg=operation)
  assert_eq(selected, [0, 1, 2, 3], msg=operation)
  assert_false(@strategy.captured_task_completed(run, 3))
  assert_true(@local.retry_local_values_execution_failure_cleanup(failure))
  assert_true(snapshots.pending.is_empty())
  assert_false(
    @resources.ledger_usage_has_pending_resources(
      @resources.ledger_usage(@strategy.captured_dag_ledger(run)),
    ),
  )
  let usage = store.capacity_usage().unwrap()
  assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
  let stopped = journal.retained(request).unwrap().unwrap()
  assert_true(stopped.cancellation_requested())
  assert_eq(
    @publication.publication_contract_identity(stopped.definition),
    first.definition_cid,
  )
  assert_false(journal.claim_physical_start(request, true).unwrap())
  assert_eq(
    journal.retained(request).unwrap().unwrap().revision,
    stopped.revision,
  )
  assert_eq(saves, [2], msg=operation)
}

///|
#cfg(target="js")
async test "Node Graph Graft fences task 3 after reclaiming the original task 2 snapshot" {
  check_graph_snapshot_cancellation("graft")
}

///|
#cfg(target="js")
async test "Node Graph Reach fences task 3 after reclaiming the original task 2 snapshot" {
  check_graph_snapshot_cancellation("reach")
}

///|
#cfg(target="js")
async test "Node Graph Shortest fences task 3 after reclaiming the original task 2 snapshot" {
  check_graph_snapshot_cancellation("shortest")
}

///|
#cfg(target="js")
async test "Node Graph Mean fences task 3 after reclaiming the original task 2 snapshot" {
  check_graph_snapshot_cancellation("mean")
}
