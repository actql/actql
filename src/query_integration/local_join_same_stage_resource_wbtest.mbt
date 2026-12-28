///|
/// Run the same-stage full join fixture with the given execution work and
/// operation-entry limits; branches complete, then the join task (5) runs at
/// quantum one. Returns "complete", or the limit issue ("input_limit" or
/// "row_limit") that stopped the join, with the work the join charged.
fn run_same_stage_join_budget(
  max_work : Int32,
  max_entries : Int32,
  physical_work? : Int32,
) -> (String, Int64) raise {
  let ledger_limits : @resources.LedgerLimits = {
    planning_work: 10000,
    attempts: 20,
    holdings: 20,
    transfer_bytes: 300000L,
    retained_bytes: 134217728L,
    execution_bytes: 536870912L,
  }
  let (run, issuer) = captured_graph_fixture(
    local_values_join_chain=true,
    local_values_join_kind="full",
    ledger_limits=Some(ledger_limits),
  )
  let registry = search_registry()
  let defaults = dispatch_test_limits()
  let execution : @execution.SequenceExecutionLimits = {
    rows: { ..defaults.local_execution.rows, operation_entries: max_entries, },
    max_work,
    max_frames: defaults.local_execution.max_frames,
  }
  let installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    dispatch_test_generated(run),
    execution,
    defaults.guards,
    defaults.candidate_work,
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: execution.rows.input_values,
      wire: {
        ..retained_attempt_wire_limits(),
        max_bytes: 1000,
        max_nodes: 200,
        max_columns: 4,
      },
      row: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
      max_batch_bytes: 256,
    },
    None,
  ).unwrap()
  let ops : Array[@local_driver.LocalManagedDispatchOperations[Int32]] = []
  let outputs : Array[@execution.ManagedCompletedOutput[Int32]] = []
  let rows : Array[Array[String]] = []
  let lives : Array[Ref[Bool]] = []
  for task in 1..<5 {
    let sources = match task {
      1 | 3 => []
      2 => [0]
      _ => [2]
    }
    let live = Ref(true)
    let (operations, output) = run_local_managed_test_task(
      installed,
      run,
      task,
      sources.map(index => outputs[index]),
      sources.map(index => rows[index]),
      task,
      live,
      execution_quantum=1,
      require_provider=true,
    )
    ops.push(operations)
    outputs.push(output)
    rows.push(local_managed_test_rows(operations))
    lives.push(live)
  }
  let join = start_local_managed_test_task_operations(
    installed,
    run,
    5,
    [outputs[1], outputs[3]],
    [rows[1], rows[3]],
    require_provider=true,
  )
  let mut outcome = ""
  let mut charged = 0L
  if physical_work is Some(exact) {
    let partial = (join.advance)(exact - 1).unwrap()
    assert_eq(partial.work, (exact - 1).to_int64())
    assert_false(partial.complete)
    assert_true((join.output_row)(0) is Err(_))
    assert_false(@strategy.captured_task_completed(run, 5))
    charged = partial.work
  }
  while outcome == "" {
    match (join.advance)(1) {
      Ok(observation) => {
        assert_true(observation.work <= 1L)
        charged += observation.work
        if observation.complete {
          outcome = "complete"
        }
      }
      Err(
        @local_driver.Configuration(@connector.Execution(@execution.InputLimit)),
      ) => outcome = "input_limit"
      Err(
        @local_driver.Configuration(
          @connector.Execution(@execution.Rows(_, @execution.RowLimit)),
        ),
      ) => outcome = "row_limit"
      Err(_) => outcome = "other"
    }
  }
  if outcome == "complete" {
    if physical_work is Some(exact) {
      assert_eq(charged, exact.to_int64())
    }
    assert_eq(local_managed_test_rows(join), [
      "{\"id\":1,\"l\":\"l1\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l1\",\"r\":\"r2\"}",
      "{\"id\":1,\"l\":\"l2\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l2\",\"r\":\"r2\"}",
      "{\"id\":2,\"l\":\"l3\",\"r\":null}", "{\"id\":null,\"l\":null,\"r\":\"r3\"}",
      "{\"id\":null,\"l\":null,\"r\":\"r4\"}",
    ])
    let live = Ref(true)
    (join.prepare_finalization)(5, join.storage_bytes, fn() { live.val }).unwrap()
    while !(join.advance_finalization)(1).unwrap().complete {

    }
    (join.settle)().unwrap()
    let output = (join.complete)(5, join.storage_bytes, fn() { live.val }).unwrap()
    assert_true(@execution.managed_completed_output_available(output))
    assert_true(@strategy.captured_task_completed(run, 5))
    live.val = false
    @strategy.close_captured_task_output(run, 5)
    (join.close)()
    (join.cleanup_refresh)() |> ignore
  } else {
    assert_true((join.output_row)(0) is Err(_))
    assert_false(@strategy.captured_task_completed(run, 5))
    (join.settle)().unwrap()
    (join.close)()
    assert_true((join.cleanup_refresh)())
  }
  for output in outputs {
    assert_true(@execution.managed_completed_output_available(output))
  }
  for offset in 0..<4 {
    let index = 3 - offset
    lives[index].val = false
    @strategy.close_captured_task_output(run, index + 1)
    (ops[index].close)()
    assert_true((ops[index].cleanup_refresh)())
  }
  @strategy.stop_captured_dag(run)
  for task in 0..<10 {
    @strategy.close_captured_task_output(run, task)
  }
  @strategy.refresh_captured_retention(run)
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.held_bytes, 0L)
  @mock.close_mock_query_issuer(issuer)
  (outcome, charged)
}

///|
test "same-stage full join admits exact work and one-short limits" {
  let allowance = 100000
  let entries = 10000
  let (outcome, physical) = run_same_stage_join_budget(allowance, entries)
  assert_eq(outcome, "complete")
  assert_true(physical > 1L && physical < allowance.to_int64())

  // Measure the smallest accepted logical allowance on the same task at
  // quantum one. The measured physical loan has a separate unit.
  let mut refused = 0
  let mut accepted = allowance
  while accepted - refused > 1 {
    let probe = refused + (accepted - refused) / 2
    let (outcome, observed) = run_same_stage_join_budget(probe, entries)
    if outcome == "complete" {
      assert_eq(observed, physical)
      accepted = probe
    } else {
      assert_eq(outcome, "row_limit")
      refused = probe
    }
  }
  assert_true(accepted > 1)
  assert_eq(
    run_same_stage_join_budget(
      accepted,
      entries,
      physical_work=physical.to_int(),
    ),
    ("complete", physical),
  )
  assert_eq(run_same_stage_join_budget(accepted - 1, entries).0, "row_limit")
  println(
    "same-stage full JOIN work: logical=\{accepted}, physical=\{physical}",
  )
}

///|
test "same-stage full join admits exact workspace and one-short limit" {
  // Three base roots, the immutable comparison source header/three fields,
  // one key/order tuple, and three projection slots per output column coexist.
  let controls = 3 + 4 + 3 + 3 * 3
  // Three left NULL flags and four right NULL/match flags survive ordering.
  let flags = 3 + 2 * 4
  let right_rows = 4
  // The two sort index arrays precede output. Its retained index then overlaps
  // two row handles, three cells and two value/name measurement frames.
  let sorting = controls + flags + 2 * right_rows
  let output = controls + flags + right_rows + 2 + 3 + 2
  assert_true(sorting < output)
  // The numeric join never caches Text operands. Both completed branch owners
  // remain available under either limit; only the final join needs this peak.
  assert_eq(run_same_stage_join_budget(100000, output).0, "complete")
  assert_eq(run_same_stage_join_budget(100000, output - 1).0, "row_limit")
}
