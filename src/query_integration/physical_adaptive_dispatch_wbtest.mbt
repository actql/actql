///|
fn adaptive_profiles() -> Array[@dbhost.DispatchEstimateProfile] {
  Array::makei(3, index => {
    local_rates: [
      {
        work_slots: [0, 1, 2, 3, 4],
        fixed_ms: Some(if index == 2 { 0L } else { 1L }),
        per_row_ms: Some(if index == 2 { 2L } else { 0L }),
        per_wire_byte_ms: Some(0L),
        per_pair_ms: Some(0L),
      },
    ],
    native_rates: [
      {
        work_slots: [0, 1, 2, 3, 4, 5, 6, 7],
        fixed_ms: Some(if index == 2 { 3L } else { 100L }),
        per_row_ms: Some(0L),
        per_wire_byte_ms: Some(0L),
        per_pair_ms: Some(0L),
      },
    ],
    native_capacity: {
      transfer_bytes: 100000L,
      retained_bytes: 100L,
      execution_bytes: 134217728L,
    },
    output_rows_per_mille: Some(1000),
  })
}

///|
fn adaptive_host(
  run : @strategy.CapturedDAG,
  registry : @connector.CapabilityRegistry,
) -> @dbhost.StrategyHostDispatch raise {
  @dbhost.configure_strategy_dispatch(
    run,
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    @connector.capability_registration_at(registry, 1).unwrap(),
    dispatch_test_generated(run),
    dispatch_test_limits(),
  ).unwrap()
}

///|
test "default Local offer funds the actual materializer before starting without a transfer policy" {
  for pressured in [true, false] {
    let (run, issuer) = captured_graph_fixture()
    let registry = search_registry()
    let host = adaptive_host(run, registry)
    @dbhost.configure_dispatch_estimates(host, adaptive_profiles(), {
      max_offers: 6,
      max_strategies: 8,
      max_work: 1000,
      max_revisions: 3,
    }).unwrap()
    let task = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
    assert_eq(@dbhost.dispatch_task(task), 1)
    let selected = @strategy.strategy_task_envelope(run, 1).unwrap()
    let local_module = @builtin.configured_local_module(
      @builtin.configured_host_modules(@dbhost.dispatch_installation(host)),
    ).unwrap()
    let planned = @local_driver.local_dispatch_preparation_task_capacity(
      @local_driver.local_dispatch_original_preparation(local_module).unwrap(),
      1,
    ).unwrap()
    assert_eq(selected, planned)
    let ledger = @strategy.captured_dag_ledger(run)
    let before = @resources.ledger_usage(ledger)
    let pressure = if pressured {
      let available = @resources.ledger_admission_limits(ledger).execution_bytes -
        before.reserved_execution_bytes
      assert_true(
        selected.execution_bytes > 0L && selected.execution_bytes <= available,
      )
      Some(
        @resources.reserve_capacity(
          ledger,
          0L,
          available - selected.execution_bytes + 1L,
        ).unwrap(),
      )
    } else {
      None
    }
    if pressured {
      let pending = @resources.ledger_usage(ledger)
      assert_true(
        @dbhost.take_local_dispatch(task) is Err(Run(Physical(ExecutionLimit))),
      )
      assert_eq(@resources.ledger_usage(ledger), pending)
      assert_eq(pending.attempts, before.attempts)
      assert_eq(pending.planning_work, before.planning_work)
      assert_eq(pending.held_bytes, before.held_bytes)
      assert_false(@strategy.captured_task_completed(run, 1))
      assert_true(@strategy.captured_task_output(run, 1, Step(1)) is None)
    } else {
      let operations = @dbhost.take_local_dispatch(task).unwrap()
      assert_eq(operations.inputs.length(), 0)
      assert_true(operations.output is None)
      let started = @resources.ledger_usage(ledger)
      // Measure the actual original reservation, rather than reproducing its
      // formula or treating the task's retained backing as execution scratch.
      assert_eq(
        started.reserved_execution_bytes - before.reserved_execution_bytes,
        selected.execution_bytes,
      )
      assert_eq(
        started.reserved_retention_bytes - before.reserved_retention_bytes,
        selected.retained_bytes,
      )
      assert_eq(started.attempts, before.attempts)
      assert_eq(started.planning_work, before.planning_work)
      (operations.execute)().unwrap()
      assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts + 1)
      (operations.settle)().unwrap()
      (operations.complete)().unwrap()
      let output = @strategy.captured_task_output(run, 1, Step(1)).unwrap()
      assert_eq(@execution.completed_row_count(output), 1)
      assert_true(@execution.completed_cell(output, 0, 0) is Some(Number(3)))
    }
    @dbhost.stop_strategy_dispatch(host)
    for task in 0..<4 {
      @strategy.close_captured_task_output(run, task)
    }
    if pressure is Some(reservation) {
      @resources.settle_capacity(ledger, reservation).unwrap()
    }
    @mock.close_mock_query_issuer(issuer)
    let closed = @resources.ledger_usage(ledger)
    assert_eq(closed.held_bytes, 0L)
    assert_eq(closed.reserved_retention_bytes, 0L)
    assert_eq(closed.reserved_execution_bytes, 0L)
    assert_eq(closed.reserved_transfer_bytes, 0L)
  }
}

///|
test "standard Host commits an authenticated external policy before dispatch" {
  let (run, issuer) = captured_graph_fixture()
  let registry = search_registry()
  let host = adaptive_host(run, registry)
  @dbhost.configure_dispatch_estimates(host, adaptive_profiles(), {
    max_offers: 6,
    max_strategies: 8,
    max_work: 1000,
    max_revisions: 2,
  }).unwrap()
  assert_true(@dbhost.prepare_dispatch_policy_choice(host).unwrap())
  assert_true(@dbhost.prepare_next_dispatch(host) is Err(NoStrategy))
  let request = @dbhost.prepare_dispatch_policy_request(
    host, "request-1", "run-1", "authority-1", 100L, 0L,
  ).unwrap()
  let candidates = @dbhost.dispatch_policy_candidates(host).unwrap()
  assert_eq(candidates.cid, request.candidate_set_cid)
  assert_true(!candidates.canonical_json.is_empty())
  let wire = "{\"authority\":\"authority-1\",\"candidate_set_cid\":\"" +
    request.candidate_set_cid +
    "\",\"deadline_ms\":\"100\",\"explanation\":\"configured placement\",\"generation\":" +
    request.generation.to_string() +
    ",\"policy_id\":\"placement-service\",\"policy_revision\":\"r1\",\"position\":0,\"request_id\":\"request-1\",\"revision\":" +
    request.revision.to_string() +
    ",\"run_identity\":\"run-1\",\"version\":\"actql-placement-policy/0.1\"}"
  let ledger = @strategy.captured_dag_ledger(run)
  let before_response = @resources.ledger_usage(ledger)
  for
    (body, peer, now) in [
      (wire, "other-service", 1L),
      (wire, "placement-service", 101L),
      (
        wire.replace_all(old="run-1", new="foreign-run"),
        "placement-service",
        1L,
      ),
      (
        wire.replace_all(old="authority-1", new="foreign-authority"),
        "placement-service",
        1L,
      ),
      (
        wire.replace_all(old="\"position\":0", new="\"position\":8"),
        "placement-service",
        1L,
      ),
    ] {
    assert_true(
      @dbhost.commit_dispatch_policy_response_json(
        host, request, body, peer, now,
      )
      is Err(Search(InvalidPreference)),
    )
    assert_true(@strategy.captured_dag_strategy(run) is None)
    assert_eq(@strategy.strategy_history_count(run), 0)
    assert_true(@dbhost.prepare_next_dispatch(host) is Err(NoStrategy))
    assert_false(@strategy.captured_task_completed(run, 1))
    assert_true(@strategy.captured_task_output(run, 1, Step(1)) is None)
    assert_eq(@resources.ledger_usage(ledger), before_response)
  }
  @dbhost.commit_dispatch_policy_response_json(
    host, request, wire, "placement-service", 1L,
  ).unwrap()
  assert_true(@strategy.captured_dag_strategy(run) is Some(_))
  assert_true(
    @dbhost.commit_dispatch_policy_response_json(
      host, request, wire, "placement-service", 2L,
    )
    is Err(_),
  )
  let prepared = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
  assert_eq(@dbhost.dispatch_task(prepared), 1)
  assert_true(
    physical_equal(
      @dbhost.dispatch_registration(prepared).unwrap(),
      @dbhost.dispatch_local_registration(host),
    ),
  )
  @dbhost.execute_synchronous_dispatch(prepared).unwrap()
  let output = @strategy.captured_task_output(run, 1, Step(1)).unwrap()
  assert_eq(@execution.completed_row_count(output), 1)
  assert_true(@execution.completed_cell(output, 0, 0) is Some(Number(3.0)))
  assert_eq(
    @resources.ledger_usage(ledger).attempts,
    before_response.attempts + 1,
  )
  // Close the actual dispatch and output owners; selection alone is not cleanup.
  @dbhost.stop_strategy_dispatch(host)
  for task in 0..<4 {
    @strategy.close_captured_task_output(run, task)
  }
  @mock.close_mock_query_issuer(issuer)
  let closed = @resources.ledger_usage(ledger)
  assert_eq(closed.held_bytes, 0L)
  assert_eq(closed.reserved_execution_bytes, 0L)
  assert_eq(closed.reserved_retention_bytes, 0L)
  assert_eq(closed.reserved_transfer_bytes, 0L)
  @dbhost.stop_strategy_dispatch(host)
  assert_eq(@resources.ledger_usage(ledger), closed)
}

///|
test "native standard Host consults mTLS policy and retains a failed choice" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(http_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_URL") is Some(origin) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT") is Some(cert) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY") is Some(key) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(sqlite_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_POLICY_CLOCK") is Some(clock_path) else {
    return
  }
  let http = @native_http.load_library(http_path).unwrap()
  let client = http.create_client(ca, cert, key, 4096L, 2000, 5000).unwrap()
  let sqlite = @native_sqlite.load_library(sqlite_path).unwrap()
  let clock = @native_clock.open(
    sqlite, clock_path, "placement-policy-test", "coordinator",
  ).unwrap()
  let (run, _) = captured_graph_fixture()
  let host = adaptive_host(run, search_registry())
  @dbhost.configure_dispatch_estimates(host, adaptive_profiles(), {
    max_offers: 6,
    max_strategies: 8,
    max_work: 1000,
    max_revisions: 2,
  }).unwrap()
  let now = clock.observe().unwrap()
  let consultation = @native_host.prepare_native_standard_policy_consultation(
      host,
      client,
      clock,
      origin + "/placement-policy/choose",
      "configured-policy",
      "native-policy-request",
      "native-policy-run",
      "native-coordinator",
      now + 5000L,
      65536,
      (_, _) => true,
    )
    .unwrap()
    .unwrap()
  assert_true(@dbhost.prepare_next_dispatch(host) is Err(NoStrategy))
  @native_host.consult_native_standard_policy(consultation).unwrap()
  assert_true(
    @native_host.consult_native_standard_policy(consultation)
    is Err(@native_host.AlreadyCommitted),
  )
  assert_eq(
    @dbhost.dispatch_task(@dbhost.prepare_next_dispatch(host).unwrap().unwrap()),
    1,
  )
  let (retry_run, _) = captured_graph_fixture()
  let retry_host = adaptive_host(retry_run, search_registry())
  @dbhost.configure_dispatch_estimates(retry_host, adaptive_profiles(), {
    max_offers: 6,
    max_strategies: 8,
    max_work: 1000,
    max_revisions: 2,
  }).unwrap()
  let retry = @native_host.prepare_native_standard_policy_consultation(
      retry_host,
      client,
      clock,
      origin + "/placement-policy/flaky",
      "configured-policy",
      "native-retry-request",
      "native-retry-run",
      "native-coordinator",
      clock.observe().unwrap() + 5000L,
      65536,
      (_, _) => true,
    )
    .unwrap()
    .unwrap()
  assert_true(
    @native_host.consult_native_standard_policy(retry)
    is Err(@native_host.Transport(_)),
  )
  assert_true(@dbhost.prepare_next_dispatch(retry_host) is Err(NoStrategy))
  @native_host.consult_native_standard_policy(retry).unwrap()
  assert_eq(
    @dbhost.dispatch_task(
      @dbhost.prepare_next_dispatch(retry_host).unwrap().unwrap(),
    ),
    1,
  )
  let routes = [
    "/disconnect", "/placement-policy/foreign", "/placement-policy/late",
  ]
  for index = 0; index < routes.length(); index = index + 1 {
    let route = routes[index]
    let (other_run, _) = captured_graph_fixture()
    let other = adaptive_host(other_run, search_registry())
    @dbhost.configure_dispatch_estimates(other, adaptive_profiles(), {
      max_offers: 6,
      max_strategies: 8,
      max_work: 1000,
      max_revisions: 2,
    }).unwrap()
    let duration = if index == 2 { 2000L } else { 5000L }
    let consultation = @native_host.prepare_native_standard_policy_consultation(
        other,
        client,
        clock,
        origin + route,
        "configured-policy",
        "native-failure-" + index.to_string(),
        "native-failure-run-" + index.to_string(),
        "native-coordinator",
        clock.observe().unwrap() + duration,
        65536,
        (_, _) => true,
      )
      .unwrap()
      .unwrap()
    assert_true(
      @native_host.consult_native_standard_policy(consultation) is Err(_),
    )
    assert_true(@dbhost.prepare_next_dispatch(other) is Err(NoStrategy))
    assert_true(@strategy.captured_dag_strategy(other_run) is None)
  }
  let (denied_run, _) = captured_graph_fixture()
  let denied_host = adaptive_host(denied_run, search_registry())
  @dbhost.configure_dispatch_estimates(denied_host, adaptive_profiles(), {
    max_offers: 6,
    max_strategies: 8,
    max_work: 1000,
    max_revisions: 2,
  }).unwrap()
  let denied = @native_host.prepare_native_standard_policy_consultation(
      denied_host,
      client,
      clock,
      origin + "/placement-policy/choose",
      "configured-policy",
      "native-denied-request",
      "native-denied-run",
      "native-coordinator",
      clock.observe().unwrap() + 5000L,
      65536,
      (_, _) => false,
    )
    .unwrap()
    .unwrap()
  assert_true(
    @native_host.consult_native_standard_policy(denied)
    is Err(@native_host.DisclosureDenied),
  )
  assert_true(@dbhost.prepare_next_dispatch(denied_host) is Err(NoStrategy))
  assert_true(clock.close())
  assert_true(client.close())
}

///|
test "a fixed dispatch registration fits one actual offer per task without a duration estimate" {
  let (run, issuer) = captured_graph_fixture()
  let registry = search_registry()
  let host = adaptive_host(run, registry)
  let local_registration = @dbhost.dispatch_local_registration(host)
  let profiles = adaptive_profiles().map(profile => {
    ..profile,
    local_rates: [],
  })
  @dbhost.configure_dispatch_estimates(
    host,
    profiles,
    {
      max_offers: profiles.length(),
      max_strategies: 8,
      max_work: 1000,
      max_revisions: 3,
    },
    selected_registration=Some(
      @connector.capability_registration_selection_key(local_registration),
    ),
  ).unwrap()
  let task = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
  assert_true(
    physical_equal(
      @dbhost.dispatch_registration(task).unwrap(),
      local_registration,
    ),
  )
  let selected = @strategy.strategy_history_at(run, 0).unwrap()
  for index in 1..<=profiles.length() {
    assert_true(
      physical_equal(
        @strategy.strategy_registration(selected, index).unwrap(),
        local_registration,
      ),
    )
  }
  @dbhost.stop_strategy_dispatch(host)
  @strategy.close_captured_task_output(run, 0)
  @mock.close_mock_query_issuer(issuer)
}

///|
test "observed completion revises only the unstarted suffix without resetting resources" {
  let (run, _) = captured_graph_fixture()
  let registry = search_registry()
  let host = adaptive_host(run, registry)
  let profiles = adaptive_profiles()
  @dbhost.configure_dispatch_estimates(host, profiles, {
    max_offers: 6,
    max_strategies: 8,
    max_work: 1000,
    max_revisions: 3,
  }).unwrap()
  // The installed policy owns its nested arrays, not the caller's mutations.
  profiles[0].local_rates[0].work_slots[0] = 99
  @dbhost.refresh_dispatch_estimates(host).unwrap()
  let first = @strategy.strategy_history_at(run, 0).unwrap()
  let native_reg = @connector.capability_registration_at(registry, 1).unwrap()
  let local_reg = @connector.capability_registration_at(registry, 0).unwrap()
  assert_true(
    physical_equal(
      @strategy.strategy_registration(first, 3).unwrap(),
      native_reg,
    ),
  )
  let ledger = @strategy.captured_dag_ledger(run)
  let before = @resources.ledger_usage(ledger)
  @dbhost.refresh_dispatch_estimates(host).unwrap()
  assert_eq(@resources.ledger_usage(ledger), before)
  let a = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
  @dbhost.execute_synchronous_dispatch(a).unwrap()
  let after_a = @resources.ledger_usage(ledger)
  let b = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
  let second = @strategy.strategy_history_at(run, 1).unwrap()
  // A really produced one row: C's estimate falls from 4 to 2, below native 3.
  assert_true(
    physical_equal(
      @strategy.strategy_registration(second, 3).unwrap(),
      local_reg,
    ),
  )
  assert_true(
    physical_equal(
      @strategy.strategy_registration(second, 1).unwrap(),
      local_reg,
    ),
  )
  let revised = @resources.ledger_usage(ledger)
  assert_eq({ ..revised, planning_work: 0, }, { ..after_a, planning_work: 0, })
  assert_true(revised.planning_work > after_a.planning_work)
  @dbhost.execute_synchronous_dispatch(b).unwrap()
  let c = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
  assert_true(
    physical_equal(
      @dbhost.dispatch_registration(c).unwrap(),
      @dbhost.dispatch_local_registration(host),
    ),
  )
  @dbhost.execute_synchronous_dispatch(c).unwrap()
  assert_true(@dbhost.prepare_next_dispatch(host) is Ok(None))
  assert_eq(@strategy.strategy_history_count(run), 3)
}

///|
test "unknown downstream size defers and cannot fall through to an old selection" {
  let (run, _) = captured_graph_fixture()
  let host = adaptive_host(run, search_registry())
  let profiles = adaptive_profiles()
  profiles[2].local_rates[0] = {
    ..profiles[2].local_rates[0],
    per_wire_byte_ms: Some(1L),
  }
  @dbhost.configure_dispatch_estimates(host, profiles, {
    max_offers: 6,
    max_strategies: 8,
    max_work: 1000,
    max_revisions: 3,
  }).unwrap()
  assert_true(@dbhost.prepare_next_dispatch(host) is Err(NoStrategy))
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.attempts, 0)
  assert_true(@dbhost.prepare_next_dispatch(host) is Err(NoStrategy))
  assert_eq(@resources.ledger_usage(@strategy.captured_dag_ledger(run)), usage)
}

///|
test "adaptive estimate overflow and revision exhaustion do not start more work" {
  for overflow in [true, false] {
    let (run, _) = captured_graph_fixture()
    let host = adaptive_host(run, search_registry())
    let profiles = adaptive_profiles()
    if overflow {
      profiles[0].local_rates[0] = {
        ..profiles[0].local_rates[0],
        per_row_ms: Some(9223372036854775807L),
      }
    }
    @dbhost.configure_dispatch_estimates(host, profiles, {
      max_offers: 6,
      max_strategies: 8,
      max_work: 1000,
      max_revisions: 1,
    }).unwrap()
    if overflow {
      assert_true(@dbhost.prepare_next_dispatch(host) is Err(EstimateOverflow))
    } else {
      let first = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
      @dbhost.execute_synchronous_dispatch(first).unwrap()
      assert_true(
        @dbhost.prepare_next_dispatch(host) is Err(Search(RevisionLimit)),
      )
      assert_true(@strategy.captured_task_output(run, 1, Step(1)) is Some(_))
    }
    let before = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
    assert_true(@dbhost.prepare_next_dispatch(host) is Err(_))
    assert_eq(
      @resources.ledger_usage(@strategy.captured_dag_ledger(run)),
      before,
    )
    assert_false(@strategy.captured_task_completed(run, 2))
  }
}
