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
  guard @json.parse(assets.environment) is Object(fields) &&
    fields.get("host_policy_profile") is Some(Object(policy)) &&
    policy.get("capacity") is Some(Object(capacity)) else {
    fail("installed Graph fixture policy is missing")
  }
  ignore(fields.remove("evidence_bundle_cid"))
  capacity["max_graph_construction_input_rows"] = Json::number(8)
  capacity["max_graph_construction_nodes"] = Json::number(8)
  capacity["max_graph_construction_edges"] = Json::number(8)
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
  let text =
    #|WITH n AS (SELECT 1 AS node_key, '雪' AS p), g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Node PROPERTIES (p)))) FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.p AS value |> RESULT answer
  let input = @local_input.prepare_local_input_material(
    Aql(text),
    environment,
    None,
    Some(
      @local_input.bind_local_input_context(environment, [], "carrier.fixture").unwrap(),
    ),
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let prepared = @local_input.local_prepared_program(input)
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
    compiled, "local-test", "carrier-dag", "2026-10-10T00:00:00.000Z", until,
  ).unwrap()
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
