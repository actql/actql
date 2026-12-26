///|
fn cancel_graph_consumer(
  steps : String,
  task : Int32,
  after_handoff~ : Bool = false,
  work_threshold~ : Int64 = 1L,
) -> Unit raise {
  let program =
    $|{"version":"actql/0.1","id":"graph-stop","stages":[{"id":"source","inputs":{},"steps":[
    $|{"values":{"schema":{"person_key":{"type":"number","nullable":false}},"rows":[{"person_key":1},{"person_key":2},{"person_key":3},{"person_key":4}]},"as":"nodes"},
    $|{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["person_key"],"labels":[{"name":"Node","properties":{"mode":"no_properties"}}]}],"edges":[]},"as":"g"},
    $|\{steps},
    $|{"from":"applied","node_rows":true,"as":"rows"}],"results":{"out":{"from":"rows","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"source","result":"out"}}}}
  let starts = []
  let body : Ref[String?] = Ref(None)
  let snapshots = Ref(0)
  let mut cancelled = None
  let mut advances = 0
  let (run, scope) = open_packaged_graph_scope(
    Program(program),
    body,
    snapshots,
    drive=Some((dag, index, operations) => {
      starts.push(index)
      if index != task {
        return (operations.execute)().map_err(issue => Driver(issue))
      }
      let mut work = 0L
      for _ in 0..<10000 {
        advances += 1
        let poll = match (operations.advance)(1) {
          Ok(value) => value
          Err(issue) => return Err(Driver(issue))
        }
        if poll.complete {
          return Err(MissingOutput)
        }
        work += poll.work
        if poll.work > 0L &&
          (poll.progress > 0L || (!after_handoff && work >= work_threshold)) {
          let active = !(operations.execution_stopped)()
          let usage = @resources.ledger_usage(
            @strategy.captured_dag_ledger(dag),
          )
          let accepted = (operations.request_cancel)()
          cancelled = Some((active, accepted, usage, operations))
          return Err(Fenced)
        }
      }
      Err(FinalizationLimit)
    }),
  )
  guard @local.drive_local_task_execution_scope(scope) is Err(failure) else {
    fail("Cancelled Graph task published")
  }
  guard cancelled is Some((active, accepted, usage, operations)) else {
    fail("Graph consumer did not reach the requested positive work boundary")
  }
  assert_true(@local.local_values_execution_failure_issue(failure) is Fenced)
  assert_true(active && accepted)
  assert_true(snapshots.val > 0)
  assert_eq(usage.holdings, task)
  assert_true(usage.held_bytes > 0L)
  let polls = advances
  let result = @strategy.graph_result_task(@strategy.captured_dag_graph(run), 0).unwrap()
  assert_false(@strategy.captured_task_completed(run, task))
  assert_false(@strategy.captured_task_completed(run, result))
  for _ in 0..<2 {
    assert_true(@local.retry_local_values_execution_failure_cleanup(failure))
    assert_true((operations.execution_stopped)())
    assert_eq(starts, Array::makei(task + 1, i => i))
    assert_eq(advances, polls)
    let closed = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
    assert_eq(closed.holdings, 0)
    assert_eq(closed.held_bytes, 0L)
    assert_eq(closed.reserved_execution_bytes, 0L)
    assert_eq(closed.reserved_transfer_bytes, 0L)
    assert_eq(closed.reserved_retention_bytes, 0L)
  }
}

///|
test "Local Graph diff and Delta conversion stop before returning their borrowed inputs" {
  let steps =
    #|{"from":"g","graph_diff":{"with":"g"},"as":"changes"},
    #|{"from":"g","apply_graph_delta":{"with":"changes","field":"delta"},"as":"applied"}
  cancel_graph_consumer(steps, 2, after_handoff=true)
  cancel_graph_consumer(steps, 3)
  cancel_graph_consumer(steps, 3, after_handoff=true)
}

///|
test "Local Graph union and subtraction keep their original inputs until stop" {
  let union =
    #|{"from":"g","union_graphs":{"with":["g","g"]},"as":"applied"}
  let subtract =
    #|{"from":"g","subtract_graphs":{"with":"g"},"as":"applied"}
  cancel_graph_consumer(union, 2, work_threshold=64L)
  cancel_graph_consumer(subtract, 2, work_threshold=64L)
}
