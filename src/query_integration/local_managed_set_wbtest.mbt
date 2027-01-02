///|
fn assert_local_managed_set_variant(
  operation : String,
  duplicates : String,
  expected : Array[String],
  expected_reordered : Array[String],
) -> Unit raise {
  let (run, issuer) = captured_graph_fixture(
    local_values_set_operation=operation,
    local_values_set_duplicates=duplicates,
    ledger_limits=Some({
      planning_work: 10000,
      attempts: 10,
      holdings: 10,
      transfer_bytes: 300000L,
      retained_bytes: 128000000L,
      execution_bytes: 134217728L,
    }),
  )
  let registry = search_registry()
  let limits = dispatch_test_limits()
  let installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    dispatch_test_generated(run),
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: limits.local_execution.rows.input_values,
      wire: retained_attempt_wire_limits(),
      row: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
      max_batch_bytes: 64,
    },
    None,
  ).unwrap()

  check_local_managed_graph_results(installed, run, [
    ("set_rows", "r", expected, 4),
    ("consumer_a", "r", expected, 0),
    ("consumer_b", "r", expected_reordered, 0),
  ])
  @mock.close_mock_query_issuer(issuer)
}

///|
test "Local managed row sets preserve variants and two consumers" {
  assert_local_managed_set_variant(
    "except",
    "all",
    [
      "{\"id\":1,\"label\":\"a\"}", "{\"id\":2,\"label\":\"b\"}", "{\"id\":null,\"label\":\"n\"}",
    ],
    [
      "{\"label\":\"a\",\"id\":1}", "{\"label\":\"b\",\"id\":2}", "{\"label\":\"n\",\"id\":null}",
    ],
  )
  assert_local_managed_set_variant(
    "intersect",
    "all",
    ["{\"id\":1,\"label\":\"a\"}"],
    ["{\"label\":\"a\",\"id\":1}"],
  )
  assert_local_managed_set_variant(
    "except",
    "distinct",
    ["{\"id\":2,\"label\":\"b\"}", "{\"id\":null,\"label\":\"n\"}"],
    ["{\"label\":\"b\",\"id\":2}", "{\"label\":\"n\",\"id\":null}"],
  )
  assert_local_managed_set_variant(
    "intersect",
    "distinct",
    ["{\"id\":1,\"label\":\"a\"}"],
    ["{\"label\":\"a\",\"id\":1}"],
  )
}
