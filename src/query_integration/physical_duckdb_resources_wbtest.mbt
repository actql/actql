///|
test "synchronous preparation rejection releases capacity without publishing execution" {
  let (run, _) = captured_graph_fixture()
  let (other, _) = captured_graph_fixture()
  let foreign_input = @strategy.captured_task_input(other, 1, 100, 10000).unwrap()
  let ledger = @strategy.captured_dag_ledger(run)
  let before = @resources.ledger_usage(ledger)
  assert_true(
    captured_graph_duckdb_try_start(
      run,
      1,
      { settled: None, },
      generated=query_generated(
        @execution.producer_read_receiver(foreign_input),
      ),
    )
    is Err(issue) &&
    @duckdb_driver.duckdb_compute_failure(issue) is Some(ForeignPreparation),
  )
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.reserved_attempts, before.reserved_attempts)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_eq(after.transferred_bytes, before.transferred_bytes)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_false(@strategy.captured_task_completed(run, 1))
  assert_true(@strategy.captured_task_output(run, 1, Step(1)) is None)
  assert_true(
    @strategy.captured_dag_failure(run) is Some((1, issue)) &&
    @duckdb_driver.duckdb_compute_failure(issue) is Some(ForeignPreparation),
  )
  // An accepted execution preparation failed, not a permission to retry.
  assert_true(@strategy.next_captured_task(run) is None)
}

///|
test "common native start enforces calculated capacity against selected envelope" {
  let (run, _) = captured_graph_fixture()
  let registry = search_registry()
  let host = adaptive_host(run, registry)
  @strategy.configure_strategy_search(run, {
    max_offers: 6,
    max_strategies: 8,
    max_work: 1000,
    max_revisions: 1,
  }).unwrap()
  let offers = search_offers(run, registry, [1, 2, 3], Some(1L))
  @strategy.revise_strategy(
    run,
    [offers[1], offers[3], offers[5]],
    registry,
    None,
  ).unwrap()
  |> ignore
  let dispatch = @dbhost.prepare_next_dispatch(host).unwrap().unwrap()
  let setup = @dbhost.take_native_dispatch(dispatch).unwrap()
  let before = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  // The offered 100-byte retention is below the concrete completion capacity.
  assert_true(
    @duckdb_driver.start_configured_strategy_compute_host(
      setup,
      _ => false,
      100000L,
      1000000L,
    )
    is Err(Physical(InvalidCharge)),
  )
  assert_eq(@resources.ledger_usage(@strategy.captured_dag_ledger(run)), before)
  assert_false(@strategy.captured_task_completed(run, 1))
}

///|
test "common DuckDB start cannot borrow external or exhausted reservations" {
  let (run, _) = captured_graph_fixture()
  let ledger = @strategy.captured_dag_ledger(run)
  let reserved = @resources.reserve_attempt(
    ledger, 300000L, 32000000L, 134217728L,
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  let transport : FixedComputeTestTransport = { settled: None, }
  assert_true(
    captured_graph_duckdb_try_start(run, 1, transport)
    is Err(Physical(TransferLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_false(@strategy.captured_task_completed(run, 1))
  @resources.settle_reservation(ledger, reserved).unwrap()
  let after_external_settlement = @resources.ledger_usage(ledger)
  for (transfer, execution) in [(0L, 1L), (1L, 0L), (-1L, 1L)] {
    assert_true(
      captured_graph_duckdb_try_start(
        run,
        1,
        transport,
        transfer_bytes=transfer,
        execution_bytes=execution,
      )
      is Err(Physical(InvalidLimits)),
    )
  }
  assert_eq(@resources.ledger_usage(ledger), after_external_settlement)
  let attempt = captured_graph_duckdb_start(run, 1, transport)
  assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts)
  assert_eq(
    @resources.ledger_usage(ledger).reserved_attempts,
    after_external_settlement.reserved_attempts + 1,
  )
  assert_true(@resources.ledger_usage(ledger).reserved_retention_bytes > 0L)
  // A fresh reservation is private to this exact attempt, never supplied by the
  // caller. Neither a foreign DAG nor an unrelated attempt can operate on it.
  let (other_run, _) = captured_graph_fixture()
  assert_true(
    @strategy.charge_task_execution_transfer(
      other_run,
      @duckdb_driver.captured_duckdb_execution(attempt),
      1L,
    )
    is Err(ForeignOwner),
  )
  assert_true(
    @strategy.settle_task_execution(
      other_run,
      @duckdb_driver.captured_duckdb_execution(attempt),
      true,
    )
    is Err(ForeignOwner),
  )
  let before_foreign_close = @resources.ledger_usage(ledger)
  @strategy.close_task_execution(
    other_run,
    @duckdb_driver.captured_duckdb_execution(attempt),
  )
  assert_eq(@resources.ledger_usage(ledger), before_foreign_close)
  @strategy.charge_task_execution_transfer(
    run,
    @duckdb_driver.captured_duckdb_execution(attempt),
    7L,
  ).unwrap()
  captured_graph_duckdb_receive(attempt, 1)
  transport.settled = Some(@duckdb_driver.captured_duckdb_attempt(attempt))
  assert_true(
    @duckdb_driver.complete_captured_duckdb_task(run, attempt)
    is Err(Physical(InvalidCharge)),
  )
  assert_false(@strategy.captured_task_completed(run, 1))
  @strategy.settle_task_execution(
    run,
    @duckdb_driver.captured_duckdb_execution(attempt),
    true,
  ).unwrap()
  let before_complete = @resources.ledger_usage(ledger)
  assert_true(before_complete.reserved_execution_bytes > 0L)
  let compute_attempt = @duckdb_driver.captured_duckdb_attempt(attempt)
  assert_false(@duckdb_compute.duckdb_compute_scratch_released(compute_attempt))
  @duckdb_driver.complete_captured_duckdb_task(run, attempt).unwrap()
  assert_true(@duckdb_compute.duckdb_compute_scratch_released(compute_attempt))
  // The receiver reference is gone, but the accepted rows and scalar work
  // observations remain available through their own completion ownership.
  assert_true(
    @duckdb_compute.duckdb_compute_measurement_usage(compute_attempt) is Some(_),
  )
  assert_true(
    @duckdb_compute.duckdb_compute_demand_usage(compute_attempt) is Some(_),
  )
  let completed_output = @strategy.captured_task_output(run, 1, Step(1)).unwrap()
  assert_eq(@execution.completed_row_count(completed_output), 1)
  assert_true(
    @execution.completed_cell(completed_output, 0, 0) is Some(Number(3.0)),
  )
  let complete = @resources.ledger_usage(ledger)
  assert_eq(complete.holdings, before_complete.holdings + 1)
  assert_eq(complete.held_bytes, before_complete.reserved_retention_bytes)
  assert_eq(complete.reserved_retention_bytes, 0L)
  assert_eq(complete.reserved_execution_bytes, 0L)
  assert_eq(complete.transferred_bytes, 7L)
  assert_true(
    @strategy.charge_task_execution_transfer(
      run,
      @duckdb_driver.captured_duckdb_execution(attempt),
      1L,
    )
    is Err(ClosedReservation),
  )
  // Starting B must acquire a new reservation, not reuse A's settled capacity.
  let b = captured_graph_duckdb_start(run, 2, { settled: None, })
  assert_eq(@resources.ledger_usage(ledger).attempts, complete.attempts)
  assert_eq(
    @resources.ledger_usage(ledger).reserved_attempts,
    complete.reserved_attempts + 1,
  )
  assert_true(
    @duckdb_driver.complete_captured_duckdb_task(run, attempt)
    is Err(ForeignCandidate),
  )
  @strategy.stop_captured_dag(run)
  @strategy.close_task_execution(
    run,
    @duckdb_driver.captured_duckdb_execution(b),
  )
  @strategy.settle_task_execution(
    run,
    @duckdb_driver.captured_duckdb_execution(b),
    true,
  ).unwrap()
  assert_true(@strategy.captured_task_output(run, 1, Step(1)) is Some(_))
  @strategy.close_task_execution(
    run,
    @duckdb_driver.captured_duckdb_execution(attempt),
  )
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 7L)
  let released = @resources.ledger_usage(ledger)
  // Retaining the closed bridge cannot recover its detached execution.
  assert_true(
    @strategy.charge_task_execution_transfer(
      run,
      @duckdb_driver.captured_duckdb_execution(attempt),
      0L,
    )
    is Err(ForeignOwner),
  )
  // The original owner's repeated settlement acknowledges the closed attempt.
  @strategy.settle_task_execution(
    run,
    @duckdb_driver.captured_duckdb_execution(attempt),
    true,
  ).unwrap()
  assert_eq(@resources.ledger_usage(ledger), released)
  assert_true(@duckdb_driver.captured_duckdb_query(run, attempt) is None)
  @strategy.close_task_execution(
    run,
    @duckdb_driver.captured_duckdb_execution(attempt),
  )
  assert_eq(@resources.ledger_usage(ledger), released)
}

///|
test "common native cancellation and failed completion preserve staged cleanup accounting" {
  for failed_completion in [false, true] {
    let (run, _) = captured_graph_fixture()
    let ledger = @strategy.captured_dag_ledger(run)
    let attempt = captured_graph_duckdb_start(run, 1, { settled: None, })
    @strategy.charge_task_execution_transfer(
      run,
      @duckdb_driver.captured_duckdb_execution(attempt),
      9L,
    ).unwrap()
    let active = @resources.ledger_usage(ledger)
    if failed_completion {
      @strategy.settle_task_execution(
        run,
        @duckdb_driver.captured_duckdb_execution(attempt),
        true,
      ).unwrap()
      assert_true(
        @duckdb_driver.complete_captured_duckdb_task(run, attempt) is Err(issue) &&
        @duckdb_driver.duckdb_compute_failure(issue) is Some(_),
      )
      assert_true(@resources.ledger_usage(ledger).held_bytes > 0L)
      assert_true(@resources.ledger_usage(ledger).reserved_execution_bytes > 0L)
    } else {
      @strategy.stop_captured_dag(run)
      @strategy.settle_task_execution(
        run,
        @duckdb_driver.captured_duckdb_execution(attempt),
        false,
      ).unwrap()
      @strategy.close_task_execution(
        run,
        @duckdb_driver.captured_duckdb_execution(attempt),
      )
      assert_eq(@resources.ledger_usage(ledger), active)
      @strategy.settle_task_execution(
        run,
        @duckdb_driver.captured_duckdb_execution(attempt),
        true,
      ).unwrap()
    }
    @strategy.close_task_execution(
      run,
      @duckdb_driver.captured_duckdb_execution(attempt),
    )
    let final_usage = @resources.ledger_usage(ledger)
    assert_eq(final_usage.reserved_execution_bytes, 0L)
    assert_eq(final_usage.reserved_retention_bytes, 0L)
    assert_eq(final_usage.held_bytes, 0L)
    assert_eq(final_usage.transferred_bytes, 9L)
    assert_true(@strategy.captured_task_output(run, 1, Step(1)) is None)
  }
}
