///|
/// Start already checked each ordered binding against the live producer slot,
/// receiving port and exact Run. Completion compares that admission witness
/// with the still-live acquired inputs, not with a public slot that may close
/// while the consumer owns its material.
fn admitted_managed_inputs_match(
  execution : TaskExecution,
  inputs : Array[@execution.ManagedInputBinding],
) -> Bool {
  guard execution.admitted_managed_inputs is Some(admitted) &&
    admitted.length() == inputs.length() else {
    return false
  }
  for index, input in inputs {
    if !@execution.managed_input_binding_same(admitted[index], input) ||
      !@execution.managed_input_binding_available(admitted[index]) ||
      !@execution.managed_input_binding_available(input) {
      return false
    }
  }
  true
}

///|
/// The only mutation that makes a task output visible to scheduling and
/// producer binding. Representation-specific verification must finish before
/// this call; no Connector callback runs after the slot is committed.
fn commit_task_output(
  run : CapturedDAG,
  task : Int32,
  output : CommittedTaskOutput,
  holding : @resources.Holding?,
  reservation : @resources.Reservation,
  output_bytes : Int64,
  remaining_execution : Int64,
  managed_inputs : Array[@execution.ManagedInputBinding]?,
  original : @execution.CompletedOutputOccurrence?,
) -> Result[Unit, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  guard task >= captured_compute_first_task(run) &&
    task < run.outputs.length() &&
    !run.done[task] &&
    run.outputs[task] is None &&
    run.resources[task] is None else {
    return Err(ForeignCandidate)
  }
  if holding is Some(value) && !@resources.holding_available(run.ledger, value) {
    return Err(Physical(InvalidCharge))
  }
  match
    @resources.settle_completed_output_reservation(
      run.ledger,
      reservation,
      holding,
      output_bytes,
      remaining_execution,
    ) {
    Err(issue) => return Err(Physical(issue))
    Ok(_) => ()
  }
  // The Ledger current callback may have committed this original slot.
  // Preserve its output, generation and task boundary in that case.
  if run.done[task] {
    return Err(ForeignCandidate)
  }
  // Commit the original parent borrows before clearing the active input
  // slots. A copied input remains a borrow until the actual consumer has
  // returned it, even when this task's output is already complete.
  run.resources[task] = Some({
    holding,
    release_confirmed: fn() { true },
    cleanup_observation: CleanupReady,
    parents: task_parents(run, task),
  })
  run.outputs[task] = Some(output)
  if run.lifetimes[task].completion is Some(_) {
    run.lifetimes[task].completion = Some({
      committed_inputs: Some(run.inputs[task].length()),
      original,
    })
  }
  run.done[task] = true
  commit_captured_result_inputs(run, task, managed_inputs)
  clear_captured_inputs(run, task)
  run.generation += 1
  record_captured_task_boundary_commit(run, task, reservation)
  Ok(())
}

///|
fn validate_materialized_task_output(
  run : CapturedDAG,
  task : Int32,
  output : @execution.CompletedOutput,
  holding : @resources.Holding,
  mismatch : RunIssue,
) -> Result[Unit, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  guard captured_task_target(run, task) is Some(target) &&
    @execution.completed_output_matches_port(
      output,
      run.graph.owners_at(task).unwrap(),
      target,
    ) &&
    captured_output_inputs_match(run, task, output) else {
    return Err(mismatch)
  }
  if !@resources.holding_available(run.ledger, holding) {
    return Err(Physical(InvalidCharge))
  }
  Ok(())
}

///|
/// Commit a verified materialized output without a Connector publication hook.
/// This is the product success boundary for synchronous and materializing work.
fn commit_materialized_task_output(
  run : CapturedDAG,
  task : Int32,
  output : @execution.CompletedOutput,
  holding : @resources.Holding,
  mismatch : RunIssue,
  reservation : @resources.Reservation,
  output_bytes : Int64,
  remaining_execution : Int64,
) -> Result[Unit, RunIssue] {
  match
    validate_materialized_task_output(run, task, output, holding, mismatch) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  commit_task_output(
    run,
    task,
    Materialized(output),
    Some(holding),
    reservation,
    output_bytes,
    remaining_execution,
    None,
    Some(@execution.completed_output_original_occurrence(output)),
  )
}

///|
// Check the exact active attempt before consulting its existing readiness
// hook. Each completion still verifies its own output Port and inputs.
fn ready_managed_task_completion(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Result[Int32, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  guard run.running is Some((task, active)) &&
    physical_equal(active, execution) &&
    task_execution_matches(run, execution) else {
    return Err(ForeignCandidate)
  }
  if execution.disposed ||
    !execution.execution_settled ||
    execution.resident is Some(_) ||
    !numeric_reductions_ready_for_completion(
      execution.numeric.length(),
      execution.numeric_sealed,
    ) {
    return Err(Physical(InvalidCharge))
  }
  task_execution_ready(execution).map(_ => task)
}

///|
fn managed_task_completion_holding(
  run : CapturedDAG,
  execution : TaskExecution,
  allocation : TaskRetainedAllocation?,
  storage_bytes : Int64,
) -> Result[@resources.Holding?, RunIssue] {
  if storage_bytes == 0L {
    if allocation is Some(_) {
      return Err(Physical(InvalidCharge))
    }
    return Ok(None)
  }
  guard allocation is Some(owned) &&
    owned.live &&
    physical_equal(owned.owner, run) &&
    physical_equal(owned.execution, execution) &&
    owned.bytes == storage_bytes &&
    @resources.holding_available(run.ledger, owned.holding) else {
    return Err(Physical(InvalidCharge))
  }
  Ok(Some(owned.holding))
}

///|
/// New-profile success boundary. It consumes an exact managed completion and
/// the already-admitted retained-body allocation without manufacturing a
/// legacy `CompletedOutput` or calling the legacy finisher. Resident-table
/// publication is deliberately excluded until it has an equivalent managed
/// ownership bridge.
pub fn[T] complete_managed_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
  output : @execution.ManagedCompletedOutput[T],
  allocation? : TaskRetainedAllocation,
  managed_inputs? : Array[@execution.ManagedProducerRead[T]],
) -> Result[Unit, RunIssue] {
  complete_managed_task_execution_with_inputs(
    run,
    execution,
    output,
    allocation?,
    managed_inputs?=managed_inputs.map(inputs => {
      inputs.map(input => @execution.managed_relation_input_binding(input))
    }),
  )
}

///|
/// Complete a Relation output from an exact ordered mixture of managed input
/// Carriers.
pub fn[T] complete_managed_task_execution_with_inputs(
  run : CapturedDAG,
  execution : TaskExecution,
  output : @execution.ManagedCompletedOutput[T],
  allocation? : TaskRetainedAllocation,
  managed_inputs? : Array[@execution.ManagedInputBinding],
) -> Result[Unit, RunIssue] {
  let task = match ready_managed_task_completion(run, execution) {
    Ok(task) => task
    Err(issue) => return Err(issue)
  }
  guard captured_task_target(run, task) is Some(target) &&
    @execution.managed_completed_output_matches_port(
      output,
      run.graph.owners_at(task).unwrap(),
      target,
    ) &&
    @execution.managed_completed_output_matches_attempt(
      output,
      execution.attempt,
    ) else {
    return Err(ForeignCandidate)
  }
  let input_matches = match managed_inputs {
    Some(inputs) =>
      admitted_managed_inputs_match(execution, inputs) &&
      @execution.managed_completed_output_matches_common_inputs(output, inputs)
    None => {
      let inputs = []
      for input in run.inputs[task] {
        guard input is Some(input) else { return Err(ForeignCandidate) }
        inputs.push(input)
      }
      @execution.managed_completed_output_matches_inputs(output, inputs)
    }
  }
  if !input_matches {
    return Err(ForeignCandidate)
  }
  guard @execution.managed_completed_output_storage_bytes(output)
    is Some(storage_bytes) else {
    return Err(MissingOutput)
  }
  let holding = match
    managed_task_completion_holding(run, execution, allocation, storage_bytes) {
    Ok(holding) => holding
    Err(issue) => return Err(issue)
  }
  if run.stopped || !@execution.managed_completed_output_available(output) {
    return Err(if run.stopped { Stopped } else { MissingOutput })
  }
  match
    commit_task_output(
      run,
      task,
      Managed(@execution.managed_completed_reference(output)),
      holding,
      execution.reservation,
      storage_bytes,
      task_output_remaining_scratch(execution),
      managed_inputs,
      Some(@execution.managed_completed_output_relation_occurrence(output)),
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if allocation is Some(owned) {
    // Ownership moved to the graph's retained task resource. The old Host
    // token can no longer release it independently.
    owned.live = false
  }
  execution.retained_bytes = None
  run.running = None
  Ok(())
}

///|
/// Common success boundary for a managed non-Relation Carrier. The typed
/// payload remains owned by its Carrier runtime and Host; this function stores
/// only the exact type-erased completion occurrence and retained allocation.
pub fn complete_carrier_managed_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
  output : @execution.CarrierManagedCompletedOutput,
  allocation? : TaskRetainedAllocation,
  managed_inputs? : Array[@execution.CarrierManagedProducerRead],
) -> Result[Unit, RunIssue] {
  complete_carrier_managed_task_execution_with_inputs(
    run,
    execution,
    output,
    allocation?,
    managed_inputs?=managed_inputs.map(inputs => {
      inputs.map(input => @execution.managed_carrier_input_binding(input))
    }),
  )
}

///|
/// Complete one Carrier output from an exact ordered mixture of Relation and
/// Carrier producer use sites.
pub fn complete_carrier_managed_task_execution_with_inputs(
  run : CapturedDAG,
  execution : TaskExecution,
  output : @execution.CarrierManagedCompletedOutput,
  allocation? : TaskRetainedAllocation,
  managed_inputs? : Array[@execution.ManagedInputBinding],
) -> Result[Unit, RunIssue] {
  let task = match ready_managed_task_completion(run, execution) {
    Ok(task) => task
    Err(issue) => return Err(issue)
  }
  guard captured_task_target(run, task) is Some(target) &&
    @execution.carrier_managed_completed_output_matches_port(
      output,
      run.graph.owners_at(task).unwrap(),
      target,
    ) &&
    @execution.carrier_managed_completed_output_matches_attempt(
      output,
      execution.attempt,
    ) else {
    return Err(ForeignCandidate)
  }
  let input_matches = match managed_inputs {
    Some(inputs) =>
      admitted_managed_inputs_match(execution, inputs) &&
      @execution.carrier_managed_completed_output_matches_managed_inputs(
        output, inputs,
      )
    None => {
      // An omitted input proof is valid only when no internal managed
      // producer edge exists. Acquisition and supplied inputs retain their
      // separate capture evidence and cannot be fabricated here.
      let has_internal = run.graph
        .data_iter()
        .any(edge => {
          edge.consumer == task &&
          edge.producer >= captured_compute_first_task(run)
        })
      !has_internal &&
      @execution.carrier_managed_completed_output_matches_inputs(output, [])
    }
  }
  if !input_matches {
    return Err(ForeignCandidate)
  }
  guard @execution.carrier_managed_completed_output_storage_bytes(output)
    is Some(storage_bytes) else {
    return Err(MissingOutput)
  }
  let holding = match
    managed_task_completion_holding(run, execution, allocation, storage_bytes) {
    Ok(holding) => holding
    Err(issue) => return Err(issue)
  }
  if run.stopped ||
    !@execution.carrier_managed_completed_output_available(output) {
    return Err(if run.stopped { Stopped } else { MissingOutput })
  }
  match
    commit_task_output(
      run,
      task,
      CarrierManaged(@execution.carrier_managed_completed_reference(output)),
      holding,
      execution.reservation,
      storage_bytes,
      task_output_remaining_scratch(execution),
      managed_inputs,
      None,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if allocation is Some(owned) {
    // Ownership moved to the graph's retained task resource. The old Host
    // token can no longer release it independently.
    owned.live = false
  }
  execution.retained_bytes = None
  run.running = None
  Ok(())
}
