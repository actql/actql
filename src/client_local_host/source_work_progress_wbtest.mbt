///|
fn source_progress_fixture() -> @builtin.ConfiguredComputeHost[
  @strategy.RunIssue,
] raise {
  let prepared = source_free_tasks_original_union()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let requirements = prepare_source_free_local_requirements(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let ledger = @resources.create_ledger(requirements.maximum_limits()).unwrap()
  open_source_free_local_retained_host_on_ledger(
    prepared,
    ledger,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    requirements=Some(requirements),
  ).unwrap()
}

///|
async test "the original task scope stops selection after a consumer fails" {
  for blocking in [true, false] {
    let owner = source_progress_fixture()
    let original = open_source_free_local_tasks_guarded(owner, 64, 100000, () => {
      true
    }).unwrap()
    let inspected : Array[Int32?] = []
    let started : Array[Int32] = []
    let scope = {
      ..original,
      prepare_original: expected => {
        inspected.push(expected)
        (original.prepare_original)(expected).map(plan => {
          plan.map(value => {
            ..value,
            await_inputs: None,
            start_original: () => {
              started.push(value.index)
              (value.start_original)().map(task => {
                if value.index == 1 {
                  task.map(active => {
                    ..active,
                    advance_compute_original: _ => Err(Fenced),
                  })
                } else {
                  task
                }
              })
            },
          })
        })
      },
    }
    let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
    let outcome = if blocking {
      drive_local_task_execution_scope(scope)
    } else {
      drive_scheduled_local_task_execution(scope, 64, authorize, () => 0.0, () => {
        true
      })
      .map(result => result.0)
      .map_err(error => error.0)
    }
    guard outcome is Err(failure) else {
      fail("a consumer refusal must stop the original DAG")
    }
    assert_true(local_values_execution_failure_issue(failure) is Fenced)
    assert_eq(inspected, [Some(0), Some(1)])
    assert_eq(started, [0, 1])
    assert_true(@strategy.captured_task_completed(original.run, 0))
    assert_false(@strategy.captured_task_completed(original.run, 1))
  }
}

///|
async test "the scheduler returns a committed Task turn before preparing another receiver" {
  let owner = source_progress_fixture()
  let original = open_source_free_local_tasks_guarded(owner, 64, 100000, () => {
    true
  }).unwrap()
  let borrowed = Ref(None)
  let prepared : Array[Int32] = []
  let scope = {
    ..original,
    prepare_original: expected => {
      guard borrowed.val is None else {
        return Err((original.refuse_original)(Fenced))
      }
      if expected is Some(task) {
        prepared.push(task)
      }
      (original.prepare_original)(expected)
    },
    finish_original: () => {
      guard borrowed.val is None else {
        return Err((original.refuse_original)(Fenced))
      }
      (original.finish_original)()
    },
  }
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let result = drive_scheduled_local_task_execution(
    scope,
    64,
    authorize,
    () => 0.0,
    () => true,
    with_task_turn=Some((task, advance) => {
      guard borrowed.val is None else { return false }
      borrowed.val = Some(task)
      advance()
      borrowed.val = None
      true
    }),
  )
  guard result is Ok((_, completed)) else {
    fail(
      "the previous Request must return before the next receiver is selected",
    )
  }
  assert_true(prepared.length() > 1)
  assert_eq(prepared, completed.map(pair => pair.0))
  assert_true(borrowed.val is None)
}

///|
async test "the original task scope rejects an incomplete stopped graph without starting work" {
  for blocking in [true, false] {
    let owner = source_progress_fixture()
    let run = @host_driver.dispatch_driver_run(
      @builtin.configured_host_driver(owner),
    )
    @strategy.stop_captured_dag(run)
    let work = Ref(0)
    let finalized = Ref(false)
    let execute : (Int32) -> Result[Unit, LocalValuesExecutionIssue] = _ => {
      work.val += 1
      Ok(())
    }
    let scope = open_local_cooperative_task_scope(
      run,
      () => true,
      index => execute(index),
      () => finalized.val = true,
      () => true,
      execute_immediate=execute,
    )
    let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
    let outcome = if blocking {
      drive_local_task_execution_scope(scope)
    } else {
      drive_scheduled_local_task_execution(scope, 64, authorize, () => 0.0, () => {
        true
      })
      .map(_ => ())
      .map_err(error => error.0)
    }
    guard outcome is Err(failure) else {
      fail("a stopped graph must remain incomplete")
    }
    assert_true(
      local_values_execution_failure_issue(failure) is UnsupportedGraph,
    )
    assert_eq(work.val, 0)
    assert_false(finalized.val)
  }
}

///|
async test "a refused scheduler turn holds original inputs until Compute cleanup is confirmed" {
  let owner = source_progress_fixture()
  let stop_confirmed = Ref(false)
  let original = open_source_free_local_tasks_guarded(
    owner,
    1,
    100000,
    () => true,
    cleanup_ready=Some(() => stop_confirmed.val),
  ).unwrap()
  let ledger = @strategy.captured_dag_ledger(original.run)
  let started : Array[Int32] = []
  let consumer_advances = Ref(0)
  let refused_at = Ref(None)
  let usage_at_stop = Ref(None)
  let finalized = Ref(false)
  let scope = {
    ..original,
    prepare_original: expected => {
      (original.prepare_original)(expected).map(plan => {
        plan.map(value => {
          ..value,
          start_original: () => {
            started.push(value.index)
            (value.start_original)().map(task => {
              task.map(active => {
                ..active,
                advance_compute_original: quantum => {
                  if value.index == 1 {
                    consumer_advances.val += 1
                  }
                  (active.advance_compute_original)(quantum)
                },
              })
            })
          },
        })
      })
    },
    finish_original: () => {
      finalized.val = true
      (original.finish_original)()
    },
  }
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let result = drive_scheduled_local_task_execution(
    scope,
    1,
    authorize,
    () => 0.0,
    () => {
      if consumer_advances.val == 0 {
        return true
      }
      refused_at.val = Some(consumer_advances.val)
      usage_at_stop.val = Some(@resources.ledger_usage(ledger))
      false
    },
  )
  guard result is Err((failure, None)) &&
    refused_at.val is Some(count) &&
    usage_at_stop.val is Some(held) else {
    fail("the original consumer must stop at its scheduler turn")
  }
  assert_true(local_values_execution_failure_issue(failure) is Fenced)
  assert_eq(started, [0, 1])
  assert_eq(consumer_advances.val, count)
  assert_true(@strategy.captured_task_completed(original.run, 0))
  assert_false(@strategy.captured_task_completed(original.run, 1))
  assert_false(finalized.val)
  assert_true(held.holdings > 0)
  assert_true(held.held_bytes > 0L)
  assert_true(local_values_execution_failure_cleanup_pending(failure))
  assert_false(retry_local_values_execution_failure_cleanup(failure))
  assert_eq(@resources.ledger_usage(ledger), held)

  stop_confirmed.val = true
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  let released = @resources.ledger_usage(ledger)
  assert_eq(released.holdings, 0)
  assert_eq(released.held_bytes, 0L)
  assert_eq(released.live_reservations, 0)
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  assert_eq(@resources.ledger_usage(ledger), released)
  assert_eq(started, [0, 1])
  assert_eq(consumer_advances.val, count)
  assert_false(finalized.val)
}

///|
async test "a debug owner can fence at the first committed task before the scheduler takes another" {
  let owner = source_progress_fixture()
  let scope = open_source_free_local_tasks_guarded(owner, 64, 100000, () => true).unwrap()
  let events : Array[(Int32, Bool)] = []
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let paused = Ref(None)
  let result = drive_scheduled_local_tasks(
    scope,
    authorize,
    () => 0.0,
    () => true,
    observe_task=Some((index, elapsed) => {
      events.push((index, elapsed is Some(_)))
    }),
    after_commit=Some(async fn(index) noraise {
      @async.pause()
      paused.val = Some(index)
      false
    }),
  )
  guard result is Err((failure, None)) else {
    fail("a stopped owner must not dispatch the next task")
  }
  assert_true(local_values_execution_failure_issue(failure) is Fenced)
  assert_eq(paused.val, Some(0))
  assert_eq(events, [(0, false), (0, true)])
}
