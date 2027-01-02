///|
fn captured_task_inventory_document(task_count : Int32) -> String {
  let stages : Array[String] = [
    (
      #|{"id":"capture","inputs":{"records":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"records","select":["id"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id"]}}}
    ),
    (
      #|{"id":"main","inputs":{"records":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"from":"records","filter":"id > 1"},{"select":["id"],"as":"selected"},{"from":"records","select":["id"],"as":"complete"},{"from":"complete","group":{"by":[],"aggregates":{"id":{"fn":"count"}}},"as":"out"}],"results":{"rows":{"from":"out","fields":["id"]}}}
    ),
  ]
  let mut previous = "main"
  // FILTER and SELECT can share one Task. Each following authored Unit is a
  // separate checked dependency and keeps the inventory on the requested side
  // of the 32-Task boundary.
  for index in 0..<(task_count - 2) {
    let name = "compute\{index}"
    stages.push(
      "{\"id\":\"\{name}\",\"inputs\":{\"r\":{\"result\":{\"stage\":\"\{previous}\",\"result\":\"rows\"}}},\"steps\":[{\"filter\":\"id >= 0\"},{\"select\":[\"id\"],\"as\":\"selected\"}],\"results\":{\"rows\":{\"from\":\"selected\",\"fields\":[\"id\"]}}}",
    )
    previous = name
  }
  "{\"version\":\"actql/0.1\",\"id\":\"captured-task-inventory\",\"stages\":[" +
  stages.join(",") +
  "],\"results\":{\"answer\":{\"from\":{\"stage\":\"\{previous}\",\"result\":\"rows\"}}}}"
}

///|
// Checked Source/Compute originals only; no Native File I/O or Run grant.
test "one captured Source retains checked task inventories across thirty two" {
  for count in [31, 32, 33, 35] {
    let prepared = single_installed_task_inventory_prepared(
      captured_task_inventory_document(count),
      count,
    )
    let graph = @publication_host.prepared_client_graph(prepared)
    assert_eq(
      @publication_host.prepared_client_captured_prefix_count(prepared),
      1,
    )
    assert_eq(@strategy.graph_captured_prefix(graph), 1)
    assert_eq(@strategy.graph_result_count(graph), 1)
    assert_eq(@strategy.graph_task_count(graph), count)
    assert_eq(@strategy.graph_result_task(graph, 0), Some(count - 1))
    for task in 0..<count {
      assert_eq(@strategy.graph_task_unit_index(graph, task), Some(task))
      assert_true(@strategy.graph_task_covers_unit(graph, task))
    }
    assert_eq(@strategy.graph_data_count(graph), count - 1)
    let upstream = Array::make(count, false)
    for index in 0..<@strategy.graph_data_count(graph) {
      let edge = @strategy.graph_data_at(graph, index).unwrap()
      assert_eq(edge.producer + 1, edge.consumer)
      assert_eq(edge.input, 0)
      assert_false(upstream[edge.consumer])
      upstream[edge.consumer] = true
    }
    assert_false(upstream[0])
    for task in 1..<count {
      assert_true(upstream[task])
    }
    assert_false(@strategy.graph_program_has_effects(graph))
    assert_false(@publication_host.prepared_client_uses_graph_carrier(prepared))
    assert_true(
      @publication_host.prepared_client_composed_infer_occurrences(prepared)
      .unwrap()
      .is_empty(),
    )
    assert_true(
      @publication_host.prepared_client_serialization_occurrences(prepared).is_empty(),
    )
  }
}
