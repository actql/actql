///|
test "confirmed retention is bounded and never substitutes for completion or cleanup" {
  for amount in [-1L, 101L, 40L] {
    let (run, _) = captured_graph_fixture()
    let (_, choice, candidate) = synchronous_test_choice(run)
    let ledger = @strategy.captured_dag_ledger(run)
    let cleaned = Ref(false)
    let finishes = Ref(0)
    let prepared = @connector.bind_prepared_materializing_execution(
      choice,
      candidate,
      {
        transfer_bytes: 100L,
        retained_bytes: 100L,
        scratch_bytes: 10L,
        execution_bytes: 100L,
      },
      [],
      fn(payload) {
        let operations : @connector.ExecutionLifecycleOperations[
          @strategy.RunIssue,
        ] = {
          cancel: fn() {  },
          dispose: fn() {  },
          settled: fn() {  },
          scratch_released: fn() { cleaned.val },
          retention_released: fn() { cleaned.val },
          released: fn() {  },
          ready: fn() { Ok(()) },
        }
        Ok((payload, operations))
      },
      retained_bytes=fn() { Ok(amount) },
    ).unwrap()
    assert_true(
      @connector.prepared_execution_retained_bytes(prepared)
      is Err(Candidate(NotSelected)),
    )
    let (_, execution) = @strategy.start_captured_materializing_execution(
      run, 1, prepared,
    ).unwrap()
    @strategy.charge_task_execution_transfer(run, execution, 23L).unwrap()
    @strategy.settle_task_execution(run, execution, true).unwrap()
    let result = @strategy.complete_deferred_materializing_task_execution(
      run,
      execution,
      fn() {
        finishes.val += 1
        Err(MissingOutput)
      },
    )
    if amount == 40L {
      assert_true(result is Err(MissingOutput))
      assert_eq(finishes.val, 1)
      assert_eq(@resources.ledger_usage(ledger).held_bytes, 40L)
      assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 60L)
    } else {
      assert_true(result is Err(Compute(InvalidLimits)))
      assert_eq(finishes.val, 0)
      assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 100L)
    }
    assert_false(@strategy.captured_task_completed(run, 1))
    @strategy.close_task_execution(run, execution)
    let pending = @resources.ledger_usage(ledger)
    assert_eq(pending.held_bytes + pending.reserved_retention_bytes, 100L)
    assert_eq(pending.reserved_execution_bytes, 10L)
    @strategy.refresh_captured_retention(run)
    assert_eq(@resources.ledger_usage(ledger), pending)
    cleaned.val = true
    // The Host's late storage-refresh boundary must discharge the original
    // disposed execution too, without running its finisher or cleanup again.
    @strategy.refresh_captured_retention(run)
    let released = @resources.ledger_usage(ledger)
    assert_eq(released.reserved_execution_bytes, 0L)
    assert_true(
      @strategy.refresh_task_execution_cleanup(run, execution).unwrap(),
    )
    assert_eq(@resources.ledger_usage(ledger), released)
    @strategy.refresh_captured_retention(run)
    assert_eq(@resources.ledger_usage(ledger), released)
    assert_eq(finishes.val, if amount == 40L { 1 } else { 0 })
    assert_eq(released.held_bytes, 0L)
    assert_eq(released.reserved_retention_bytes, 0L)
    assert_eq(released.transferred_bytes, 23L)
  }
}

///|
test "prepared asynchronous execution reserves before calling installed payload" {
  let (run, _) = captured_graph_fixture()
  let (_, choice, candidate) = synchronous_test_choice(run)
  let ledger = @strategy.captured_dag_ledger(run)
  let calls = Ref(0)
  let cancelled = Ref(0)
  let disposed = Ref(0)
  let settled = Ref(0)
  let released = Ref(0)
  let prepared = @connector.bind_prepared_materializing_execution(
    choice,
    candidate,
    {
      transfer_bytes: 100L,
      retained_bytes: 100L,
      scratch_bytes: 10L,
      execution_bytes: 100L,
    },
    [],
    fn(payload) {
      calls.val += 1
      let operations : @connector.ExecutionLifecycleOperations[
        @strategy.RunIssue,
      ] = {
        cancel: fn() { cancelled.val += 1 },
        dispose: fn() { disposed.val += 1 },
        settled: fn() { settled.val += 1 },
        scratch_released: fn() { true },
        retention_released: fn() { true },
        released: fn() { released.val += 1 },
        ready: fn() { Ok(()) },
      }
      Ok((payload, operations))
    },
  ).unwrap()
  let saturation = @resources.reserve_attempt(
    ledger, 300000L, 32000000L, 134217728L,
  ).unwrap()
  let full = @resources.ledger_usage(ledger)
  assert_true(
    @strategy.start_captured_materializing_execution(run, 1, prepared)
    is Err(Physical(_)),
  )
  assert_eq(@resources.ledger_usage(ledger), full)
  assert_eq(calls.val, 0)
  assert_true(@connector.prepared_execution_available(prepared))
  @resources.settle_reservation(ledger, saturation).unwrap()
  let (payload, execution) = @strategy.start_captured_materializing_execution(
    run, 1, prepared,
  ).unwrap()
  assert_eq(payload, 17)
  assert_eq(calls.val, 1)
  assert_false(@connector.prepared_execution_available(prepared))
  assert_true(
    @connector.start_prepared_execution_lifecycle(prepared)
    is Err(Candidate(NotSelected)),
  )
  @strategy.charge_task_execution_transfer(run, execution, 23L).unwrap()
  assert_true(
    @strategy.complete_deferred_materializing_task_execution(run, execution, fn() {
      Err(MissingOutput)
    })
    is Err(Physical(InvalidCharge)),
  )
  @strategy.close_task_execution(run, execution)
  @strategy.close_task_execution(run, execution)
  assert_eq(cancelled.val, 1)
  assert_eq(disposed.val, 1)
  assert_eq(released.val, 0)
  @strategy.settle_task_execution(run, execution, false).unwrap()
  let pending = @resources.ledger_usage(ledger)
  assert_eq(pending.reserved_execution_bytes, 100L)
  assert_eq(pending.reserved_retention_bytes, 100L)
  assert_eq(pending.transferred_bytes, 23L)
  @strategy.settle_task_execution(run, execution, true).unwrap()
  assert_eq(settled.val, 1)
  assert_eq(released.val, 1)
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.reserved_execution_bytes, 0L)
  assert_eq(after.reserved_retention_bytes, 0L)
  assert_eq(after.transferred_bytes, 23L)
  assert_false(@strategy.captured_task_completed(run, 1))
}

///|
test "prepared execution rejects foreign task and revoked input without preparation" {
  let (run, issuer) = captured_graph_fixture()
  let (other, _) = captured_graph_fixture()
  let (_, choice, candidate) = synchronous_test_choice(run)
  let (_, foreign_choice, _) = synchronous_test_choice(other)
  let calls = Ref(0)
  let prepare = fn(
    _payload : Int32,
  ) -> Result[
    (Int32, @connector.ExecutionLifecycleOperations[@strategy.RunIssue]),
    @strategy.RunIssue,
  ] {
    calls.val += 1
    Err(MissingOutput)
  }
  let capacity : @connector.ExecutionCapacity = {
    transfer_bytes: 100L,
    retained_bytes: 100L,
    scratch_bytes: 10L,
    execution_bytes: 100L,
  }
  assert_true(
    @connector.bind_prepared_materializing_execution(
      foreign_choice,
      candidate,
      capacity,
      [],
      prepare,
    )
    is Err(NotSelected),
  )
  let prepared = @connector.bind_prepared_materializing_execution(
    choice,
    candidate,
    capacity,
    [],
    prepare,
  ).unwrap()
  let ledger = @strategy.captured_dag_ledger(other)
  let before = @resources.ledger_usage(ledger)
  assert_true(
    @strategy.start_captured_materializing_execution(other, 1, prepared)
    is Err(ForeignCandidate),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(@connector.prepared_execution_available(prepared))
  @mock.close_mock_query_issuer(issuer)
  assert_true(
    @strategy.start_captured_materializing_execution(run, 1, prepared)
    is Err(Compute(InputUnavailable)),
  )
  assert_eq(calls.val, 0)
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_false(@connector.prepared_execution_available(prepared))
  assert_true(@strategy.next_captured_task(run) is None)
}

///|
test "prepared execution still rejects foreign completed output and keeps holding until close" {
  let (run, _) = captured_graph_fixture()
  let (other, _) = captured_graph_fixture()
  captured_graph_local(other, 1).unwrap()
  let foreign = @strategy.captured_task_output(other, 1, Step(1)).unwrap()
  let (_, choice, candidate) = synchronous_test_choice(run)
  let prepared = @connector.bind_prepared_materializing_execution(
    choice,
    candidate,
    {
      transfer_bytes: 100L,
      retained_bytes: 100L,
      scratch_bytes: 10L,
      execution_bytes: 100L,
    },
    [],
    fn(payload) {
      let operations : @connector.ExecutionLifecycleOperations[
        @strategy.RunIssue,
      ] = {
        cancel: fn() {  },
        dispose: fn() {  },
        settled: fn() {  },
        scratch_released: fn() { true },
        retention_released: fn() { true },
        released: fn() {  },
        ready: fn() { Ok(()) },
      }
      Ok((payload, operations))
    },
    retained_bytes=fn() { Ok(40L) },
  ).unwrap()
  let (_, execution) = @strategy.start_captured_materializing_execution(
    run, 1, prepared,
  ).unwrap()
  @strategy.settle_task_execution(run, execution, true).unwrap()
  assert_true(
    @strategy.complete_materializing_task_execution(run, execution, foreign)
    is Err(ForeignCandidate),
  )
  assert_true(@strategy.captured_task_output(run, 1, Step(1)) is None)
  let ledger = @strategy.captured_dag_ledger(run)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 40L)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 60L)
  @strategy.close_task_execution(run, execution)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_true(@strategy.captured_task_output(other, 1, Step(1)) is Some(_))
}

///|
// Actual Strategy/Resource/connector lifecycle with explicit prepared ports.
// This wrapper starts no Model call; Model's per-attempt accounting is covered
// separately by the original Model quantity/composed-start controls.
test "non-Model task wrapper keeps same configured parent and consumes no Model quantities" {
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 300000L,
    retained_bytes: 32000000L,
    execution_bytes: 134217728L,
  }).unwrap()
  @resources.configure_quantities(ledger, {
    tokens: 33L,
    cost_units: 0L,
    duration_ms: 500L,
  }).unwrap()
  let (run, _) = captured_graph_fixture(original_ledger=Some(ledger))
  assert_true(physical_equal(@strategy.captured_dag_ledger(run), ledger))
  let (_, choice, candidate) = synchronous_test_choice(run)
  let calls = Ref(0)
  let prepared = @connector.bind_prepared_materializing_execution(
    choice,
    candidate,
    {
      transfer_bytes: 100L,
      retained_bytes: 100L,
      scratch_bytes: 10L,
      execution_bytes: 100L,
    },
    [],
    fn(payload) {
      calls.val += 1
      let operations : @connector.ExecutionLifecycleOperations[
        @strategy.RunIssue,
      ] = {
        cancel: fn() {  },
        dispose: fn() {  },
        settled: fn() {  },
        scratch_released: fn() { true },
        retention_released: fn() { true },
        released: fn() {  },
        ready: fn() { Ok(()) },
      }
      Ok((payload, operations))
    },
  ).unwrap()
  let before = @resources.quantity_usage(ledger)
  let resources_before = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_attempt(ledger, 0L, 0L, 0L)
    is Err(@resources.InvalidCharge),
  )
  assert_eq(@resources.ledger_usage(ledger), resources_before)
  let (payload, execution) = @strategy.start_captured_materializing_execution(
    run, 1, prepared,
  ).unwrap()
  assert_eq(payload, 17)
  assert_eq(calls.val, 1)
  assert_eq(@resources.quantity_usage(ledger), before)
  @strategy.close_task_execution(run, execution)
  assert_false(
    @strategy.refresh_task_execution_cleanup(run, execution).unwrap(),
  )
  @strategy.settle_task_execution(run, execution, true).unwrap()
  assert_true(@strategy.refresh_task_execution_cleanup(run, execution).unwrap())
  assert_eq(@resources.quantity_usage(ledger), before)
  assert_eq(@resources.ledger_usage(ledger).reserved_attempts, 0)
}

///|
test "completed original execution returns witnessed scratch while preserving live output and holding" {
  let (run, _) = captured_graph_fixture()
  let (_, choice, candidate) = synchronous_test_choice(run)
  let ledger = @strategy.captured_dag_ledger(run)
  let owner = @strategy.graph_task_owner(@strategy.captured_dag_graph(run), 1).unwrap()
  let input = @strategy.captured_task_input(run, 1, 100, 10000).unwrap()
  let completed = @execution.execute_fixed_producer_input(
    task_test_generated(owner),
    input,
    compute_test_limits(),
  ).unwrap()
  let output = @execution.completed_output(completed, Step(1)).unwrap()
  let scratch_released = Ref(false)
  let released = Ref(0)
  let disposed = Ref(0)
  let original : Ref[@strategy.TaskExecution?] = Ref(None)
  let nested_pending = Ref(false)
  let prepared = @connector.bind_prepared_materializing_execution(
    choice,
    candidate,
    {
      transfer_bytes: 100L,
      retained_bytes: 100L,
      scratch_bytes: 10L,
      execution_bytes: 100L,
    },
    [],
    payload => {
      let operations : @connector.ExecutionLifecycleOperations[
        @strategy.RunIssue,
      ] = {
        cancel: () => (),
        dispose: () => disposed.val += 1,
        settled: () => (),
        scratch_released: () => {
          if scratch_released.val && original.val is Some(active) {
            nested_pending.val = @strategy.refresh_task_execution_cleanup(
                run, active,
              )
              is Ok(false)
          }
          scratch_released.val
        },
        retention_released: () => true,
        released: () => released.val += 1,
        ready: () => Ok(()),
      }
      Ok((payload, operations))
    },
    retained_bytes=() => Ok(40L),
  ).unwrap()
  let (_, execution) = @strategy.start_captured_materializing_execution(
    run, 1, prepared,
  ).unwrap()
  original.val = Some(execution)
  @strategy.charge_task_execution_transfer(run, execution, 23L).unwrap()
  @strategy.settle_task_execution(run, execution, true).unwrap()
  @strategy.complete_materializing_task_execution(run, execution, output).unwrap()
  let pending = @resources.ledger_usage(ledger)
  assert_eq(pending.reserved_execution_bytes, 10L)
  assert_eq(pending.held_bytes, 40L)
  assert_false(
    @strategy.refresh_task_execution_cleanup(run, execution).unwrap(),
  )
  assert_eq(@resources.ledger_usage(ledger), pending)
  scratch_released.val = true
  // This is scratch-only accounting after the original witness. The false
  // result still reports output/retention custody, never a physical close ACK.
  assert_false(
    @strategy.refresh_task_execution_cleanup(run, execution).unwrap(),
  )
  assert_true(nested_pending.val)
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.reserved_execution_bytes, 0L)
  assert_eq(after.held_bytes, pending.held_bytes)
  assert_eq(after.transferred_bytes, pending.transferred_bytes)
  assert_eq(after.attempts, pending.attempts)
  assert_eq(disposed.val, 0)
  assert_eq(released.val, 0)
  assert_true(
    @strategy.captured_task_output(run, 1, Step(1)) is Some(live) &&
    @execution.completed_output_available(live),
  )
  assert_false(
    @strategy.refresh_task_execution_cleanup(run, execution).unwrap(),
  )
  assert_eq(@resources.ledger_usage(ledger), after)
  @strategy.close_task_execution(run, execution)
  assert_eq(disposed.val, 1)
  assert_eq(released.val, 1)
}
