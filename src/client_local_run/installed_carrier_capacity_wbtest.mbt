///|
fn check_installed_carrier_capacity(
  source : @input.LocalInput,
  expected : Array[String],
  shared_execution~ : Int64 = 0L,
) -> Unit raise {
  let assets = @host.client_local_product_assets()
  let environment = ordinary_product_test_environment(
    s7_local_memory_environment, true,
  )
  let input = @input.prepare_local_input_material(
    source,
    environment,
    None,
    Some(
      @input.bind_local_input_context(environment, [], "python.local").unwrap(),
    ),
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let plan = source_free_policy_plan(input).unwrap()
  let prepared = local_run_prepared(plan)
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let requirements = @local.prepare_source_free_runtime_requirements_result(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    graph_storage=true,
  ).unwrap()
  let setup = @local.open_source_free_local_retained_host(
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
    provider_factory=@installed_families.providers,
  ).unwrap()
  let host : LocalComputeHost = { plan, setup, publication: requirements, }
  let run = local_compute_run(host)
  @strategy.require_captured_task_activation(run)
  let ledger = @strategy.captured_dag_ledger(run)
  let limits = @resources.ledger_admission_limits(ledger)
  assert_eq(limits.retained_bytes, 536870912L)
  assert_eq(limits.execution_bytes, 536870912L)
  let sibling = if shared_execution > 0L {
    Some(@resources.reserve_shared_capacity(ledger, shared_execution).unwrap())
  } else {
    None
  }
  exercise_packaged_compute(
    host,
    plan,
    expected,
    32,
    unordered=true,
    // Use the driver's ordinary work quantum for wide intermediate rows.
    finalization_quantum=256,
  )
  if sibling is Some(reservation) {
    assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, shared_execution)
    @resources.close_shared_capacity(reservation).unwrap()
    @resources.settle_shared_capacity(reservation).unwrap()
  }
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_transfer_bytes, 0L)
}

///|
fn check_carrier_steps(
  field : String,
  steps : String,
  vector~ : Bool = false,
) -> Unit raise {
  for count in [1, 101] {
    let extra = if vector {
      ",\"v\":{\"type\":\"vector\",\"dimensions\":2,\"nullable\":false}"
    } else {
      ""
    }
    let pair = if vector { ",\"v\":[0,1]" } else { "" }
    let rows = Array::makei(count, i => "{\"\{field}\":\{i+1}\{pair}}").join(
      ",",
    )
    let program =
      $|{"version":"actql/0.1","id":"carriers","stages":[{"id":"main","inputs":{},"steps":[
      $|{"values":{"schema":{"\{field}":{"type":"number","nullable":false}\{extra}},"rows":[\{rows}]},"as":"r"},
      $|\{steps},{"select":["\{field}"],"as":"out"}],"results":{"rows":{"from":"out","fields":["\{field}"]}}}],
      $|"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    check_installed_carrier_capacity(
      Program(program),
      Array::makei(count, i => "{\"\{field}\":\{i+1}}"),
    )
  }
}

///|
test "installed Graph provider prepares and returns received nodes within the request budget" {
  let steps =
    #|{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"r","key":["person_key"],"labels":[{"name":"Node","properties":{"mode":"no_properties"}}]}],"edges":[]},"as":"g"},{"from":"g","node_rows":true}
  check_carrier_steps("person_key", steps)
}

///|
test "installed Events provider prepares and returns received events within the request budget" {
  let steps =
    #|{"from":"r","to_events":{"id":"id","time":"id"},"as":"ev"},{"from":"ev","events":true}
  check_carrier_steps("id", steps)
}

///|
test "installed Vectors provider prepares and returns received vectors within the request budget" {
  let steps =
    #|{"from":"r","to_vectors":{"id":"id","vector":"v"}},{"vectors":true}
  check_carrier_steps("id", steps, vector=true)
}

///|
test "installed Graph: graph-subtraction-nonempty-subset-and-endpoint-closure-nodes" {
  let source =
    #|WITH n AS (SELECT 7 AS part, 1 AS node_key, 7 AS p UNION ALL SELECT 7 AS part, 2 AS node_key, 9 AS p) , e AS (SELECT 7 AS part, 11 AS edge_key, 1 AS src_key, 2 AS dst_key, 5 AS w UNION ALL SELECT 7 AS part, 10 AS edge_key, 2 AS src_key, 2 AS dst_key, 2 AS w) , g AS (GRAPH (NODE TABLES (n AS N KEY (part, node_key) LABEL Person PROPERTIES (p)) EDGE TABLES (e AS E KEY (part, edge_key) SOURCE KEY (part, src_key) REFERENCES N DESTINATION KEY (part, dst_key) REFERENCES N LABEL R PROPERTIES (w)))) , selected AS (FROM g |> node_rows() |> WHERE node_key = 1 |> SELECT id) , peer AS (FROM g |> subgraph(nodes: {from: selected, id: `id`})) FROM g |> subtract_graphs(with: peer) |> node_rows() |> SELECT p, part, node_key, labels |> ORDER BY node_key |> RESULT nodes
  check_installed_carrier_capacity(Aql(source), [
    "{\"p\":9,\"part\":7,\"node_key\":2,\"labels\":[\"Person\"]}",
  ])
}

///|
test "installed Graph: subgraph-match-label-after-selection" {
  let source =
    #|WITH n AS (SELECT 2 AS node_key, 20 AS p UNION ALL SELECT 1 AS node_key, IF(TRUE, 10, CAST(NULL AS FLOAT64)) AS p) , e AS (SELECT 11 AS edge_key, 1 AS src_key, 2 AS dst_key, 20 AS w UNION ALL SELECT 10 AS edge_key, 1 AS src_key, 2 AS dst_key, 10 AS w UNION ALL SELECT 13 AS edge_key, 2 AS src_key, 2 AS dst_key, 30 AS w) , g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Node PROPERTIES (p)) EDGE TABLES (e AS E KEY (edge_key) SOURCE KEY (src_key) REFERENCES N DESTINATION KEY (dst_key) REFERENCES N LABEL R PROPERTIES (w)))) , selected AS (FROM g |> node_rows() |> WHERE node_key <= 2 |> SELECT id) FROM GRAPH g |> subgraph(nodes: {from: selected, id: `id`}) |> MATCH WALK (a:Node) |> SELECT a.p AS p |> ORDER BY p |> RESULT answer
  // Keep the ordinary 16 MiB sibling allocation live across every task.
  check_installed_carrier_capacity(Aql(source), ["{\"p\":10}", "{\"p\":20}"], shared_execution=16777216L)
}
