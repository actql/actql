///|
async test "a refused physical task keeps its cleanup and never starts the next DAG task" {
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
  for blocking in [true, false] {
    let ledger = @resources.create_ledger(requirements.maximum_limits()).unwrap()
    let graph = @publication_host.prepared_client_graph(prepared)
    let run = @strategy.open_source_free_dag(graph, ledger).unwrap()
    let dispatched : Array[Int32] = []
    let returned = Ref(false)
    let cleaned = Ref(0)
    let execute : (Int32) -> Result[Unit, LocalValuesExecutionIssue] = index => {
      dispatched.push(index)
      Err(MissingOutput)
    }
    let scope = open_local_cooperative_task_scope(
      run,
      () => true,
      index => {
        @async.pause()
        execute(index)
      },
      () => (),
      () => {
        cleaned.val += 1
        returned.val
      },
      execute_immediate?=if blocking { Some(execute) } else { None },
    )
    let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
    let failure = if blocking {
      drive_local_task_execution_scope(scope)
    } else {
      drive_scheduled_local_tasks(scope, authorize, () => 0.0, () => true)
      .map(_ => ())
      .map_err(error => error.0)
    }
    guard failure is Err(issue) else {
      fail("the original physical issue was lost")
    }
    assert_true(local_values_execution_failure_issue(issue) is MissingOutput)
    assert_eq(dispatched, [0])
    assert_eq(@strategy.next_captured_task(run), Some(0))
    assert_true(local_values_execution_failure_cleanup_pending(issue))
    assert_false(retry_local_values_execution_failure_cleanup(issue))
    returned.val = true
    assert_true(retry_local_values_execution_failure_cleanup(issue))
    assert_true(retry_local_values_execution_failure_cleanup(issue))
    assert_eq(cleaned.val, 2)
    assert_eq(dispatched, [0])
  }
}

///|
test "one-work provider polls consume only the remaining turn and respect first observation" {
  let sent : Array[Int32] = []
  let advance = fn(
    remaining : Int32,
  ) -> Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ] {
    sent.push(remaining)
    Ok({
      complete: false,
      waiting: false,
      await_io: false,
      settlement: None,
      progress: 0L,
      work: 1L,
    })
  }
  assert_true(
    advance_local_compute_turn(advance, 4, false) is Ok(ComputeNextTurn),
  )
  assert_eq(sent, [4, 3, 2, 1])
  assert_true(
    advance_local_compute_turn(advance, 4, true) is Ok(ComputeNextTurn),
  )
  assert_eq(sent, [4, 3, 2, 1, 4])
}
