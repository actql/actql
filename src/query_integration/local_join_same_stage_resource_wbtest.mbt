///|
/// Exercise the checked producer of the JOIN Result at the given limits.
/// The authored same-stage chain and the imported JOIN have the same
/// expected rows. Only the imported JOIN isolates its own logical workspace.
fn run_same_stage_join_budget(
  max_work : Int32,
  max_entries : Int32,
  physical_work? : Int32,
  imported~ : Bool = false,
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
    local_values_join_imported_full=imported,
    ledger_limits=Some(ledger_limits),
  )
  let registry = search_registry()
  let defaults = dispatch_test_limits()
  let execution : @execution.SequenceExecutionLimits = {
    rows: { ..defaults.local_execution.rows, operation_entries: max_entries, },
    max_work,
    max_frames: defaults.local_execution.max_frames,
  }
  let generated = dispatch_test_generated(run)
  fn install(
    execution : @execution.SequenceExecutionLimits,
  ) -> @local_driver.LocalDispatchModule {
    let installed = @local_driver.prepare_local_dispatch_module(
      @host_driver.open_dispatch_driver(run),
      registry,
      @connector.capability_registration_at(registry, 0).unwrap(),
      generated,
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
        row: {
          max_bytes: 100,
          max_nodes: 20,
          max_depth: 4,
          max_text_bytes: 100,
        },
        max_batch_bytes: 256,
      },
      None,
    ).unwrap()
    installed
  }
  let installed = install(execution)
  let prefix = install(defaults.local_execution)
  let graph = @strategy.captured_dag_graph(run)
  let (join_task, target) = local_managed_graph_test_result(
    graph, "joined", "r",
  )
  let outcome = Ref("")
  let charged = Ref(0L)
  walk_local_managed_test_graph(run, (task, inputs) => {
    let output = inputs.map(input => input.output)
    let rows = inputs.map(input => input.rows)
    let live = Ref(true)
    if task != join_task {
      let (operations, output) = run_local_managed_test_task(
        prefix, run, task, output, rows, task, live,
      )
      return Some({
        operations,
        output,
        rows: local_managed_test_rows(operations),
        live,
      })
    }
    assert_eq(inputs.length(), if imported { 2 } else { 0 })
    let join = start_local_managed_test_task_operations(
      installed,
      run,
      task,
      output,
      rows,
      require_provider=true,
    )
    let mut polls = 0
    if physical_work is Some(exact) {
      let before_final_work = (exact - 1).to_int64()
      while charged.val < before_final_work && polls < 10000 {
        let remaining = before_final_work - charged.val
        let partial = (join.advance)(remaining.to_int()).unwrap()
        assert_true(partial.work >= 0L && partial.work <= remaining)
        assert_false(partial.complete)
        charged.val += partial.work
        polls += 1
      }
      assert_eq(charged.val, before_final_work)
      assert_eq((join.output_rows)(), 0)
      assert_true((join.output_row)(0) is Err(_))
      assert_false(@strategy.captured_task_completed(run, task))
    }
    while outcome.val == "" && polls < 10000 {
      polls += 1
      match (join.advance)(1) {
        Ok(observation) => {
          assert_true(observation.work >= 0L && observation.work <= 1L)
          charged.val += observation.work
          if observation.complete {
            outcome.val = "complete"
          }
        }
        Err(
          @local_driver.Configuration(
            @connector.Execution(@execution.InputLimit),
          ),
        ) => outcome.val = "input_limit"
        Err(
          @local_driver.Configuration(
            @connector.Execution(@execution.Rows(_, @execution.RowLimit)),
          ),
        ) => outcome.val = "row_limit"
        Err(_) => fail("unexpected FULL JOIN execution issue")
      }
    }
    assert_false(outcome.val == "")
    if outcome.val == "complete" {
      if physical_work is Some(exact) {
        assert_eq(charged.val, exact.to_int64())
      }
      assert_eq(local_managed_test_rows(join), [
        "{\"id\":1,\"l\":\"l1\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l1\",\"r\":\"r2\"}",
        "{\"id\":1,\"l\":\"l2\",\"r\":\"r1\"}", "{\"id\":1,\"l\":\"l2\",\"r\":\"r2\"}",
        "{\"id\":2,\"l\":\"l3\",\"r\":null}", "{\"id\":null,\"l\":null,\"r\":\"r3\"}",
        "{\"id\":null,\"l\":null,\"r\":\"r4\"}",
      ])
      (join.prepare_finalization)(task, join.storage_bytes, fn() { live.val }).unwrap()
      while !(join.advance_finalization)(1).unwrap().complete {

      }
      assert_true((join.settle)().unwrap() is InputsReturned)
      let result = (join.complete)(task, join.storage_bytes, fn() { live.val }).unwrap()
      assert_true(
        @strategy.captured_managed_task_output_matches(
          run, task, target, result,
        ),
      )
      assert_true(@strategy.captured_task_completed(run, task))
      close_retained_host_consumer(run, task, join, live, result)
    } else {
      assert_eq((join.output_rows)(), 0)
      assert_true((join.output_row)(0) is Err(_))
      assert_false(@strategy.captured_task_completed(run, task))
      assert_true((join.settle)().unwrap() is InputsRetained)
      (join.close)()
      assert_true((join.cleanup_refresh)())
    }
    for producer in output {
      assert_true(@execution.managed_completed_output_available(producer))
    }
    None
  })
  @mock.close_mock_query_issuer(issuer)
  (outcome.val, charged.val)
}

///|
test "same-stage full join admits exact work and one-short limits" {
  // Measured logical comparison work for this full JOIN.
  let exact = 236
  let entries = 10000
  // The composed Task has work beyond the JOIN itself. Keep its refusal
  // before asking the isolated operation for the exact comparison boundary.
  assert_eq(run_same_stage_join_budget(exact, entries).0, "input_limit")
  assert_eq(
    run_same_stage_join_budget(exact, entries, imported=true).0,
    "complete",
  )
  assert_eq(
    run_same_stage_join_budget(exact - 1, entries, imported=true).0,
    "row_limit",
  )
}

///|
test "same-stage full join completes at its measured physical work" {
  let allowance = 100000
  let entries = 10000
  let (outcome, physical) = run_same_stage_join_budget(allowance, entries)
  assert_eq(outcome, "complete")
  assert_true(physical > 1L && physical < allowance.to_int64())
  assert_eq(
    run_same_stage_join_budget(
      allowance,
      entries,
      physical_work=physical.to_int(),
    ),
    ("complete", physical),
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
  assert_eq(
    run_same_stage_join_budget(100000, output, imported=true).0,
    "complete",
  )
  assert_eq(
    run_same_stage_join_budget(100000, output - 1, imported=true).0,
    "row_limit",
  )
}
