// Reviewed production ownership boundaries. Whitespace/comments may vary;
// altered guards, publication, parent retention or release ordering require review.
import assert from 'node:assert/strict';
import {blockAfter} from './driver-retirement-source.mjs';
const normalize=(s: string)=>s.replace(/\/\/[^\n]*/g,'').replace(/\s+/g,'').replace(/,\)/g,')');
const reviewed = [
  {path:"src/physical_resources/ledger.mbt", anchor:"pub fn retain_allocation(", body:`{
  match reservation_check(ledger, reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if reservation.completed_output is Some(_) {
    return Err(ClosedReservation)
  }
  if bytes < 0L {
    return Err(InvalidCharge)
  }
  if bytes > reservation.retention {
    return Err(RetentionLimit)
  }
  let u = ledger.usage
  if u.holdings >= ledger.limits.holdings - ledger.delegated_holdings {
    return Err(HoldingLimit)
  }
  match check_original_holding_slot(ledger) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard ledger.next_holding_serial is Some(serial) else {
    return Err(IdentityOverflow)
  }
  reservation.retention -= bytes
  ledger.usage = {
    ..u,
    holdings: u.holdings + 1,
    reserved_retention_bytes: u.reserved_retention_bytes - bytes,
    held_bytes: u.held_bytes + bytes,
  }
  ledger.next_holding_serial = if serial == 2147483647 {
    None
  } else {
    Some(serial + 1)
  }
  let holding : Holding = {
    owner: ledger,
    serial,
    reservation_serial: reservation.serial,
    bytes,
    live: true,
  }
  record_original_holding(ledger, holding)
  Ok(holding)
}`},
  {path:"src/physical_resources/ledger.mbt", anchor:"pub fn release_allocation(", body:`{
  if !physical_equal(ledger, holding.owner) {
    return Err(ForeignOwner)
  }
  if !holding.live {
    return Err(ClosedHolding)
  }
  match check_original_resources_mutable(ledger) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !holding.live {
    return Err(ClosedHolding)
  }
  ledger.usage = {
    ..ledger.usage,
    held_bytes: ledger.usage.held_bytes - holding.bytes,
    holdings: ledger.usage.holdings - 1,
  }
  holding.live = false
  retire_original_holding(ledger, holding)
  Ok(())
}`},
  {path:"src/physical_strategy_host/retention.mbt", anchor:"fn collect_captured_retention(", body:`{
  for task = run.resources.length() - 1; task >= 0; task = task - 1 {
    release_captured_task_retention(run, task) |> ignore
  }
}`},
  {path:"src/physical_strategy_host/task_completion.mbt", anchor:"fn commit_task_output(", body:`{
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
  if run.done[task] {
    return Err(ForeignCandidate)
  }
  run.resources[task] = Some({
    holding,
    release_confirmed: fn() { true },
    cleanup_observation: CleanupReady,
    parents: task_parents(run, task),
  })
  run.outputs[task] = Some(output)
  run.lifetimes[task].completion = completion
  run.done[task] = true
  clear_captured_inputs(run, task)
  run.generation += 1
  record_captured_task_boundary_commit(run, task, reservation)
  Ok(())
}`},
  {path:"src/physical_strategy_host/task_completion.mbt", anchor:"pub fn[T] complete_managed_task_execution_with_inputs(", body:`{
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
  match task_execution_ready(execution) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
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
  let holding = if storage_bytes == 0L {
    if allocation is Some(_) {
      return Err(Physical(InvalidCharge))
    }
    None
  } else {
    guard allocation is Some(owned) &&
      owned.live &&
      physical_equal(owned.owner, run) &&
      physical_equal(owned.execution, execution) &&
      owned.bytes == storage_bytes &&
      @resources.holding_available(run.ledger, owned.holding) else {
      return Err(Physical(InvalidCharge))
    }
    Some(owned.holding)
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
      completion=prepare_captured_task_completion(
        run.graph,
        task,
        @execution.managed_completed_output_original_occurrence(output),
      ),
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
}`},
]
export function checkHoldingCustodySource(read: (path: string) => Buffer | string): {scope: string; wholePhysicalLifetimeUpper: false} {
  for (const {path,anchor,body} of reviewed)
    assert.equal(normalize(blockAfter(read(path).toString(),anchor)),normalize(body),'Changed reviewed holding custody boundary '+anchor);
  const retention = read('src/physical_strategy_host/retention.mbt').toString();
  const borrowed = normalize(blockAfter(retention, 'fn captured_task_retention_borrowed('));
  const release = normalize(blockAfter(retention, 'fn release_captured_task_retention_owned('));
  assert.ok(borrowed.includes(normalize('if child is Some(child) && child.parents.contains(task) { return true }')),
    'A retained child keeps its original parent holding');
  assert.ok(borrowed.includes(normalize('.any(edge => edge.consumer == active && edge.producer == task)')),
    'An active consumer keeps its original parent holding');
  const confirmed = release.indexOf(normalize('if !(resource.release_confirmed)() { return Ok(false) }'));
  const retired = release.indexOf(normalize('@resources.release_allocation(run.ledger, holding)'));
  assert.ok(confirmed >= 0 && confirmed < retired, 'Physical release must be confirmed before retiring the holding');
  return {scope:'managed completion token transfer, Ledger retain/release and captured parent retention',wholePhysicalLifetimeUpper:false};
}
