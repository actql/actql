///|
// Existing checked Row Source and actual Local Task/Resource owners. Physical
// transport and Account are fixture ports, not ordinary DuckDB acceptance.
fn metered_tail_dispatch(
  value : CapturedTasksFixture,
) -> (
  @strategy.CapturedDAG,
  @local_driver.LocalManagedDispatchConfiguration[Int32],
) {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(value.setup),
  ).unwrap()
  let inputs : Array[@local_driver.LocalManagedAvailableOutput[Int32]] = [
    @local_driver.local_managed_captured_relation_input(),
  ]
  // The captured continuation consumes its admitted DAG without replanning.
  let obligations = configured_local_next_managed_obligations(value.setup).unwrap()
  let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed, inputs, obligations, 0L,
    )
    .unwrap()
    .unwrap()
  (run, dispatch)
}

///|
test "metered Local tail keeps original Source and all results through same Ledger cleanup" {
  let value = captured_tasks_fixture()
  let before = @resources.ledger_usage(value.ledger)
  let execution = execute_captured_local_tasks_guarded(
    value.setup,
    value.capture,
    value.requirements,
    1,
    100000,
    () => true,
  ).unwrap()
  assert_eq(execution.rows().unwrap(), ["{\"id\":2}"])
  assert_true(execution.close())
  assert_true(execution.close())
  let after = @resources.ledger_usage(value.ledger)
  assert_eq(after.attempts, before.attempts + 2)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_true(@row_source_host.row_capture_source(value.capture) is Ok(_))
  captured_tasks_close_source(value)
}

///|
test "actual Task output growth refusal preserves Source and returns only failed Task obligations" {
  let value = captured_tasks_fixture()
  let before = @resources.ledger_usage(value.ledger)
  let (run, dispatch) = metered_tail_dispatch(value)
  let (_, startup) = @local_driver.local_managed_dispatch_site_capacity(
    dispatch,
  ).unwrap()
  let limits = @resources.ledger_limits(value.ledger)
  let block = @resources.reserve_capacity(
    value.ledger,
    0L,
    limits.execution_bytes -
    @resources.ledger_usage(value.ledger).reserved_execution_bytes -
    startup,
  ).unwrap()
  let operations = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
  let tasks : Array[LocalValuesTaskExecution?] = Array::make(3, None)
  tasks[1] = Some({ operations, settled: false, completed: None, })
  guard (operations.execute)()
    is Err(
      @local_driver.ExecutionCapacityRefusal(
        @resources.ExecutionLimit,
        needed,
        available,
        policy,
      ),
    ) else {
    fail("expected the original typed ExecutionLimit reservation refusal")
  }
  assert_true(needed > available && available >= 0L && policy >= available)
  assert_false(@strategy.captured_task_completed(run, 1))
  let mut closed = false
  for _ in 0..<10000 {
    if close_local_values_tasks(run, tasks) {
      closed = true
      break
    }
  }
  assert_true(closed)
  assert_true(@row_source_host.row_capture_source(value.capture) is Ok(_))
  @resources.settle_capacity(value.ledger, block).unwrap()
  let after = @resources.ledger_usage(value.ledger)
  assert_eq(after.attempts, before.attempts + 1)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  captured_tasks_close_source(value)
}

///|
#cfg(target="js")
fn managed_funding_id_row_bytes() -> Int64 {
  // Array header, cell and row-index slots, and a checked small integer.
  136L + 2L * 16L + 32L
}

///|
#cfg(not(target="js"))
fn managed_funding_id_row_bytes() -> Int64 {
  64L + 2L * 16L + 16L
}

///|
test "actual Task accepts exact output backing when a spare page cannot fit" {
  // Filter and projection each retain two one-column rows. Field names are
  // shared by the schema. The predicate's temporary operands are released
  // before the four retained rows coexist, so that scratch does not add to
  // the high-water mark. A spare 16 KiB page still cannot fit.
  let exact = 4L * managed_funding_id_row_bytes()
  for short in [false, true] {
    let value = captured_tasks_fixture()
    let before = @resources.ledger_usage(value.ledger)
    let (run, dispatch) = metered_tail_dispatch(value)
    let (_, startup) = @local_driver.local_managed_dispatch_site_capacity(
      dispatch,
    ).unwrap()
    let block = @resources.reserve_capacity(
      value.ledger,
      0L,
      @resources.ledger_limits(value.ledger).execution_bytes -
      @resources.ledger_usage(value.ledger).reserved_execution_bytes -
      startup -
      (if short { exact - 1L } else { exact }),
    ).unwrap()
    let operations = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
    let tasks : Array[LocalValuesTaskExecution?] = Array::make(3, None)
    tasks[1] = Some({ operations, settled: false, completed: None, })
    let result = (operations.execute)()
    if short {
      guard result
        is Err(
          @local_driver.ExecutionCapacityRefusal(
            @resources.ExecutionLimit,
            needed,
            available,
            _,
          ),
        ) else {
        fail(
          "one-byte-short exact backing must preserve its typed ExecutionLimit",
        )
      }
      assert_eq(needed, available + 1L)
      assert_false(@strategy.captured_task_completed(run, 1))
    } else {
      result.unwrap()
      assert_eq((operations.output_rows)(), 2)
      assert_eq((operations.output_row)(0).unwrap(), "{\"id\":3}")
      assert_eq((operations.output_row)(1).unwrap(), "{\"id\":2}")
      assert_true((operations.execution_stopped)())
      assert_eq(
        @resources.ledger_usage(value.ledger).reserved_execution_bytes,
        @resources.ledger_limits(value.ledger).execution_bytes,
      )
    }
    assert_true(close_local_values_tasks(run, tasks))
    @resources.settle_capacity(value.ledger, block).unwrap()
    let after = @resources.ledger_usage(value.ledger)
    assert_eq(after.attempts, before.attempts + 1)
    assert_eq(after.held_bytes, before.held_bytes)
    assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
    assert_true(@row_source_host.row_capture_source(value.capture) is Ok(_))
    captured_tasks_close_source(value)
  }
}

///|
fn small_managed_output_retention(
  remaining : Int64?,
) -> (Int64, @local_driver.LocalDispatchIssue?) raise {
  let value = captured_tasks_fixture()
  let before = @resources.ledger_usage(value.ledger)
  let (run, dispatch) = metered_tail_dispatch(value)
  let (startup, _) = @local_driver.local_managed_dispatch_site_capacity(
    dispatch,
  ).unwrap()
  let held = before.held_bytes + before.reserved_retention_bytes
  let blocked = match remaining {
    Some(limit) =>
      @resources.ledger_limits(value.ledger).retained_bytes - held - limit
    // Make this run's finalization peak observable over the earlier Source
    // preparation peak in the original Ledger. The sibling consumes no attempts.
    None => before.peak_retention_bytes - held + 1L
  }
  assert_true(blocked >= 0L)
  let blocker = @resources.reserve_capacity(value.ledger, blocked, 0L).unwrap()
  let output = 2L * managed_funding_id_row_bytes()
  let operations = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
  let task : LocalValuesTaskExecution = {
    operations,
    settled: false,
    completed: None,
  }
  let tasks : Array[LocalValuesTaskExecution?] = [None, Some(task), None]
  let payload : Ref[Int32?] = Ref(Some(1))
  let available = () => payload.val is Some(_)
  (operations.execute)().unwrap()
  (operations.prepare_finalization)(
    payload.val.unwrap(),
    operations.storage_bytes,
    available,
  ).unwrap()
  let mut finalization : Result[Unit, @local_driver.LocalDispatchIssue]? = None
  for _ in 0..<100000 {
    match (operations.advance_finalization)(1) {
      Ok(progress) =>
        if progress.complete {
          finalization = Some(Ok(()))
          break
        }
      Err(issue) => {
        finalization = Some(Err(issue))
        break
      }
    }
  }
  let issue = match finalization.unwrap() {
    Ok(_) => {
      assert_true((operations.settle)().unwrap() is InputsReturned)
      task.settled = true
      let completed = (operations.complete)(
        payload.val.unwrap(),
        operations.storage_bytes,
        available,
      ).unwrap()
      task.completed = Some(completed)
      assert_eq(
        @execution.managed_completed_output_storage_bytes(completed),
        Some(startup + output),
      )
      assert_eq(
        @resources.ledger_usage(value.ledger).held_bytes - before.held_bytes,
        startup + output,
      )
      assert_true(@strategy.captured_task_completed(run, 1))
      None
    }
    Err(issue) => {
      assert_false(@strategy.captured_task_completed(run, 1))
      Some(issue)
    }
  }
  let high_water = @resources.ledger_usage(value.ledger).peak_retention_bytes
  assert_true(high_water > before.peak_retention_bytes)
  let peak = high_water - held - blocked
  assert_true(peak < value.requirements.maximum_limits().retained_bytes)
  if issue is None {
    assert_true(peak >= startup + output)
  }
  // The owning fixture drops its retained payload before acknowledging cleanup.
  payload.val = None
  let mut closed = false
  for _ in 0..<10000 {
    if close_local_values_tasks(run, tasks) {
      closed = true
      break
    }
  }
  assert_true(closed)
  @resources.settle_capacity(value.ledger, blocker).unwrap()
  let after = @resources.ledger_usage(value.ledger)
  assert_eq(after.attempts, before.attempts + 1)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_true(@row_source_host.row_capture_source(value.capture) is Ok(_))
  captured_tasks_close_source(value)
  (peak, issue)
}

///|
test "small actual output completes on tight original retention despite large declared maximum" {
  let (normal_peak, baseline_issue) = small_managed_output_retention(None)
  assert_true(baseline_issue is None)
  // A constrained ledger can switch to the provider's smaller backing.
  // Measure that path before using a one-byte deficit as a refusal witness.
  let (tight_peak, tight_issue) = small_managed_output_retention(
    Some(normal_peak - 1L),
  )
  let peak = match tight_issue {
    None => {
      assert_true(tight_peak < normal_peak)
      tight_peak
    }
    Some(
      @local_driver.ExecutionCapacityRefusal(
        @resources.RetentionLimit,
        needed,
        available,
        _,
      ),
    ) => {
      assert_eq(needed, available + 1L)
      normal_peak
    }
    Some(_) => fail("expected measured backing or original retention refusal")
  }
  let (exact, exact_issue) = small_managed_output_retention(Some(peak))
  assert_eq(exact, peak)
  assert_true(exact_issue is None)
  let (_, short_issue) = small_managed_output_retention(Some(peak - 1L))
  guard short_issue
    is Some(
      @local_driver.ExecutionCapacityRefusal(
        @resources.RetentionLimit,
        needed,
        available,
        policy,
      ),
    ) else {
    fail("one byte below the actual retention peak must refuse finalization")
  }
  assert_eq(needed, available + 1L)
  assert_true(policy >= available)
}

///|
test "real retention exhaustion refuses output before atomic capacity mutation" {
  let value = captured_tasks_fixture()
  let before = @resources.ledger_usage(value.ledger)
  let (run, dispatch) = metered_tail_dispatch(value)
  let (startup, execution) = @local_driver.local_managed_dispatch_site_capacity(
    dispatch,
  ).unwrap()
  let block = @resources.reserve_capacity(
    value.ledger,
    @resources.ledger_limits(value.ledger).retained_bytes -
    before.held_bytes -
    before.reserved_retention_bytes -
    startup -
    (2L * managed_funding_id_row_bytes() - 1L),
    0L,
  ).unwrap()
  let operations = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
  let tasks : Array[LocalValuesTaskExecution?] = [
    None,
    Some({ operations, settled: false, completed: None, }),
    None,
  ]
  let started = @resources.ledger_usage(value.ledger)
  let mut working_grew_before_output = false
  let mut refused = false
  for _ in 0..<10000 {
    let before_step = @resources.ledger_usage(value.ledger)
    match (operations.advance)(1) {
      Err(
        @local_driver.ExecutionCapacityRefusal(
          @resources.RetentionLimit,
          needed,
          available,
          policy,
        ),
      ) => {
        let row = managed_funding_id_row_bytes()
        assert_eq(needed, row)
        assert_eq(available, row - 1L)
        assert_true(policy >= available)
        let after_step = @resources.ledger_usage(value.ledger)
        // Earlier successful predicate funding remains live. This exact
        // failed grow atomically leaves BOTH reservation dimensions and
        // original holdings unchanged; spent work is not rolled back.
        assert_eq(
          after_step.reserved_retention_bytes,
          before_step.reserved_retention_bytes,
        )
        assert_eq(
          after_step.reserved_execution_bytes,
          before_step.reserved_execution_bytes,
        )
        assert_eq(after_step.held_bytes, before_step.held_bytes)
        assert_eq(after_step.live_reservations, before_step.live_reservations)
        refused = true
        break
      }
      Err(_) =>
        fail("expected the original typed RetentionLimit reservation refusal")
      Ok(progress) => {
        let after_step = @resources.ledger_usage(value.ledger)
        if after_step.reserved_execution_bytes >
          started.reserved_execution_bytes &&
          after_step.reserved_retention_bytes ==
          started.reserved_retention_bytes {
          working_grew_before_output = true
        }
        assert_false(progress.complete)
      }
    }
  }
  assert_true(refused && working_grew_before_output)
  assert_true(
    @resources.ledger_usage(value.ledger).reserved_execution_bytes >
    before.reserved_execution_bytes + execution,
  )
  assert_false(@strategy.captured_task_completed(run, 1))
  assert_true(close_local_values_tasks(run, tasks))
  @resources.settle_capacity(value.ledger, block).unwrap()
  let after = @resources.ledger_usage(value.ledger)
  assert_eq(after.attempts, before.attempts + 1)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_true(@row_source_host.row_capture_source(value.capture) is Ok(_))
  captured_tasks_close_source(value)
}

///|
test "cancelling an actual growing Task retains Source until its own cleanup" {
  let value = captured_tasks_fixture()
  let before = @resources.ledger_usage(value.ledger)
  let (run, dispatch) = metered_tail_dispatch(value)
  let operations = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
  let tasks : Array[LocalValuesTaskExecution?] = Array::make(3, None)
  tasks[1] = Some({ operations, settled: false, completed: None, })
  let started = @resources.ledger_usage(value.ledger).reserved_execution_bytes
  let mut grew = false
  for _ in 0..<100000 {
    (operations.advance)(1).unwrap() |> ignore
    if @resources.ledger_usage(value.ledger).reserved_execution_bytes > started {
      grew = true
      break
    }
  }
  assert_true(grew)
  assert_true((operations.request_cancel)())
  // Cancellation requests stop; the same started provider must report its
  // actual bounded stop before cleanup can relinquish its reservation.
  let mut stopped = false
  for _ in 0..<10000 {
    (operations.advance)(1) |> ignore
    if (operations.execution_stopped)() {
      stopped = true
      break
    }
  }
  assert_true(stopped)
  let mut closed = false
  for _ in 0..<10000 {
    if close_local_values_tasks(run, tasks) {
      closed = true
      break
    }
  }
  assert_true(closed)
  assert_false(@strategy.captured_task_completed(run, 1))
  assert_true(@row_source_host.row_capture_source(value.capture) is Ok(_))
  let after = @resources.ledger_usage(value.ledger)
  assert_eq(after.attempts, before.attempts + 1)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  captured_tasks_close_source(value)
}

///|
test "metered Cross Join task preserves exact duplicate rows on its original Source Ledger" {
  let document =
    #|{"version":"actql/0.1","id":"funded-cross-chain","stages":[{"id":"acquire","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > 0"},{"select":["id"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id"]}}},{"id":"compute","inputs":{"r":{"result":{"stage":"acquire","result":"rows"}}},"steps":[{"from":"r","cross_join":{"with":"r","select":{"id":"left.id"}},"as":"pairs"},{"from":"pairs","select":["id"],"as":"selected"},{"from":"selected","select":["id"],"as":"out"}],"results":{"rows":{"from":"out","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"compute","result":"rows"}}}}
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let prepared = match
    @publication_host.prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Syntax(issue)) => fail("Cross Join syntax: " + @debug.to_string(issue))
    Err(Check(issue)) =>
      fail(
        "Cross Join check: " +
        @debug.to_string(@checked.diagnostic_category(issue)),
      )
    Err(_) => fail("Cross Join preparation outside syntax/check")
  }
  let value = captured_tasks_fixture(original=Some(prepared))
  let before = @resources.ledger_usage(value.ledger)
  let execution = execute_captured_local_tasks_guarded(
    value.setup,
    value.capture,
    value.requirements,
    1,
    100000,
    () => true,
  ).unwrap()
  let rows = execution.rows().unwrap()
  rows.sort()
  assert_eq(rows, [
    "{\"id\":1}", "{\"id\":1}", "{\"id\":1}", "{\"id\":2}", "{\"id\":2}", "{\"id\":2}",
    "{\"id\":3}", "{\"id\":3}", "{\"id\":3}",
  ])
  assert_true(execution.close())
  let after = @resources.ledger_usage(value.ledger)
  assert_eq(after.attempts, before.attempts + 1)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_true(@row_source_host.row_capture_source(value.capture) is Ok(_))
  captured_tasks_close_source(value)
}
