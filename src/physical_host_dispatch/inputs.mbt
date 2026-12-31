///|
/// Construct a realization request from the exact completed predecessors of the
/// checked-ready task. No generated sequence or provider preparation is needed
/// to identify ports. The bounded handle array does not copy retained row data.
pub fn prepare_dispatch_inputs(
  driver : DispatchDriver,
  task : Int32,
  revision : @strategy.StrategyRevision,
  capacity : @connector.FixedComputeCapacity,
  max_entries : Int32,
  max_name_bytes : Int32,
  borrow_managed~ : @strategy.CapturedManagedRelationRead? = None,
) -> Result[@connector.FixedComputeRequest, DispatchIssue] {
  if max_entries < 0 || max_name_bytes < 0 {
    return Err(Candidate(InvalidLimits))
  }
  let run = driver.owner.run
  if @strategy.next_captured_task(run) != Some(task) ||
    !(@strategy.captured_dag_strategy(run) is Some(current) &&
    physical_equal(current, revision)) {
    return Err(StaleTask)
  }
  match @resources.charge_planning(@strategy.captured_dag_ledger(run), 1) {
    Err(issue) => return Err(Run(Physical(issue)))
    Ok(_) => ()
  }
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_task_owner(graph, task) is Some(owner) &&
    @strategy.graph_task_input_origins(graph, task) is Some(origins) else {
    return Err(StaleTask)
  }
  let count = origins.length()
  let producers = @strategy.captured_next_managed_producers(run)
  if count > 0 && producers.length() != count {
    return Err(StaleTask)
  }
  let inputs : Array[@execution.FixedRelationRead] = []
  for port in 0..<count {
    if producers[port] == -1 {
      match
        @strategy.captured_supplied_task_input(run, task, input_index=port) {
        Ok(input) => inputs.push(@execution.fixed_supplied_relation_read(input))
        Err(issue) => return Err(Run(issue))
      }
    } else {
      match
        @strategy.captured_task_input(
          run,
          task,
          max_entries,
          max_name_bytes,
          input_index=port,
          borrow_managed~,
        ) {
        Ok(input) =>
          inputs.push(@execution.fixed_completed_relation_read(input))
        Err(issue) => return Err(Run(issue))
      }
    }
  }
  @connector.prepare_bound_fixed_compute_request(
    owner, origins, inputs, capacity,
  ).map_err(issue => Candidate(issue))
}
