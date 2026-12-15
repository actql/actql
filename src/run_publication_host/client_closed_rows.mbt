///|
/// Original checked owner inventory, before generated task views are expanded.
/// This changes only the sequence row envelope; cells, expression work, bytes,
/// admission and Run resource capacities retain their independent enforcement.
fn client_closed_owner_rows(
  owners : Array[@lower.BoundPrepared],
  graph : @strategy.CheckedDAG,
  max_work : Int32,
) -> (Int32, Bool, Set[String]?)? {
  if owners.is_empty() || owners.length() > max_work {
    return None
  }
  let mut remaining = max_work - owners.length()
  let mut maximum = 0
  let mut metered_inner_join = false
  let stage_bounds : Array[Array[Int32?]] = []
  for owner in owners {
    guard @lower.prepared_local_row_inventory(
        @lower.bound_preparation(owner),
        remaining,
      )
      is Some((rows, metered, used, bounds)) else {
      return None
    }
    remaining -= used
    stage_bounds.push(bounds)
    metered_inner_join = metered_inner_join || metered
    maximum = Int32::max(maximum, rows)
  }
  let task_count = @strategy.graph_task_count(graph)
  let result_count = @strategy.graph_result_count(graph)
  // The evaluator's row envelope is still run-wide. Only the exact Result
  // whose own output is unbounded may defer its publication byte quote.
  // Budget exhaustion preserves the conservative quote for every Result.
  let metered_result_names = if metered_inner_join &&
    task_count <= remaining &&
    result_count <= remaining - task_count {
    let names : Set[String] = Set([], capacity=result_count)
    let units = Array::make(task_count, -1)
    @strategy_view.visit_graph_task_units(graph, (unit, task) => {
      units[task] = unit
    })
    for index in 0..<result_count {
      guard @strategy.graph_result_task(graph, index) is Some(task) &&
        units.get(task) is Some(unit) &&
        stage_bounds.get(unit) is Some(bounds) &&
        @strategy.graph_result_occurrence(graph, index) is Some(occurrence) &&
        @results.port_target(
          @execution.managed_result_occurrence_port(occurrence),
        )
        is @pipeline.Step(step) &&
        bounds.get(step) is Some(None) else {
        continue
      }
      names.insert(@execution.managed_result_occurrence_name(occurrence))
    }
    Some(names)
  } else {
    None
  }
  Some((Int32::max(1, maximum), metered_inner_join, metered_result_names))
}
