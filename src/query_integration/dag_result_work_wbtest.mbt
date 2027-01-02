///|
test "original DAG charges every root Result alias before binding" {
  let program_prefix =
    #|{"version":"actql/0.1","id":"root-result-work","params":{"minimum":{"type":"number","nullable":false}},"stages":[{"id":"a","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > $minimum","as":"filtered"},{"select":["id"],"as":"captured"}],"results":{"r":{"from":"captured","fields":["id"]}}}],"results":{
  let first =
    #|"first":{"from":{"stage":"a","result":"r"}}
  let siblings =
    #|,"second":{"from":{"stage":"a","result":"r"}},"third":{"from":{"stage":"a","result":"r"}}
  for
    (exports, names) in [
      (first, ["first"]),
      (first + siblings, ["first", "second", "third"]),
    ] {
    let program = query_checked_program_fixture(
      program_text=Some(program_prefix + exports + "}}"),
    )
    let owners = physical_graph_owners(program)
    // Logical inventory visits the Stage, input and owner snapshot.
    let logical_work = 3
    // The physical partition visits the cut table (3), Unit (1), operations
    // (2), reverse operand/cut walk (5), and interior cut (1). It also scans
    // the checked Sources, then allocates and indexes the single Task (5).
    let physical_work = 12 + @program_check.source_execution_count(program) + 5
    // Each alias costs one binding, one cutoff visit, one remap and one entry
    // in the physical Task's output index.
    let work = logical_work + physical_work + 4 * names.length()
    assert_true(
      @strategy.prepare_checked_dag(program, owners, 1, work - 1)
      is Err(WorkLimit),
    )
    let graph = checkpoint_graph_issue(
      @strategy.prepare_checked_dag(program, owners, 1, work),
    )
    assert_eq(@strategy.graph_result_count(graph), names.length())
    assert_eq(@strategy.graph_task_count(graph), 1)
    assert_eq(@strategy.graph_data_count(graph), 0)
    let target = @lower.preparation_output_target(
      @lower.bound_preparation(owners[0]),
    ).unwrap()
    guard target is @pipeline.Step(step) else {
      fail("the captured Relation must have a checked producer step")
    }
    let producer = @strategy.graph_stage_operation_task(graph, 0, step).unwrap()
    let first_result = @strategy.graph_result_occurrence(graph, 0).unwrap()
    let seen = []
    for index in 0..<names.length() {
      let result = @strategy.graph_result_occurrence(graph, index).unwrap()
      seen.push(@execution.managed_result_occurrence_name(result))
      assert_eq(@strategy.graph_result_task(graph, index), Some(producer))
      assert_true(
        physical_equal(
          @execution.managed_result_occurrence_owner(result),
          owners[0],
        ),
      )
      let port = @execution.managed_result_occurrence_port(result)
      assert_eq(@relation_results.port_target(port), target)
      assert_true(
        physical_equal(
          port,
          @execution.managed_result_occurrence_port(first_result),
        ),
      )
      assert_eq(
        @execution.managed_result_occurrence_same(first_result, result),
        index == 0,
      )
    }
    assert_eq(seen, names)
  }
}

///|
test "original DAG spends obligation inventory without relying on expansion" {
  let program = query_checked_program_fixture(
    program_text=Some(
      (
        #|{"version":"actql/0.1","id":"requirement-work","stages":[{"id":"a","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"seed"}],"results":{"r":{"from":"seed","fields":["id"]}}}],"results":{"out":{"from":{"stage":"a","result":"r"}}}}
      ),
    ),
    parameter_json="{}",
  )
  let owners = physical_graph_owners(program)
  // The logical Stage, owner, Values obligation and root Result each cost
  // one visit. The singleton physical partition costs five more; Task
  // allocation/input indexing, requirement remapping and output indexing
  // cost six, plus three more visits to the root Result.
  let logical_work = 1 + 1 + 1 + 1
  let physical_work = 5 + 6 + 3
  let work = logical_work + physical_work
  for too_small in [logical_work - 1, work - 1] {
    assert_true(
      @strategy.prepare_checked_dag(
        program,
        owners,
        1,
        too_small,
        source_free_root=true,
      )
      is Err(WorkLimit),
    )
  }
  let graph = checkpoint_graph_issue(
    @strategy.prepare_checked_dag(
      program,
      owners,
      1,
      work,
      source_free_root=true,
    ),
  )
  assert_eq(@strategy.graph_task_count(graph), 1)
  assert_eq(@strategy.graph_task_operation_count(graph, 0), Some(1))
  assert_eq(
    @strategy.graph_task_interval(graph, 0).map(interval => {
      (interval.first, interval.end)
    }),
    Some(
      (
        0,
        @lower.node_count(
          @lower.bound_preparation(
            @strategy.graph_task_owner(graph, 0).unwrap(),
          ),
        ),
      ),
    ),
  )
  assert_eq(@strategy.graph_result_count(graph), 1)
  assert_eq(@strategy.graph_data_count(graph), 0)
}
