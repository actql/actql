///|
/// Additional material of the same selected Source read. The companion's
/// backing stays with the original RowRun until its transport and Compute
/// have stopped, then its actual buffer reclamation permits settlement.
struct RowInputCompanion {
  run : RowRun
  capacity : @resources.CapacityReservation
  reclaim : () -> Bool
  mut dag : (@strategy.CapturedDAG, Int32)?
  mut retiring : Bool
}

///|
pub fn reserve_row_input_companion(
  run : RowRun,
  acquisition : RowInputAcquisition,
  quote : @execution.ExecutionCapacity,
  reclaim : () -> Bool,
) -> Result[RowInputCompanion, RowHostIssue] {
  guard row_input_companion_admissible(run, acquisition) &&
    run.physical is Some(physical) else {
    return Err(InvalidState)
  }
  let capacity = match
    @resources.reserve_capacity(
      physical.ledger,
      @execution.execution_capacity_retained_bytes(quote),
      @execution.execution_capacity_execution_bytes(quote),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  if !row_input_companion_admissible(run, acquisition) {
    @resources.settle_capacity(physical.ledger, capacity) |> ignore
    return Err(InvalidState)
  }
  let companion = { run, capacity, reclaim, dag: None, retiring: false, }
  physical.retained_companion = Some(companion)
  Ok(companion)
}

///|
fn row_input_companion_admissible(
  run : RowRun,
  acquisition : RowInputAcquisition,
) -> Bool {
  !run.closed &&
  run.configuration is InputConfiguration(actual) &&
  physical_equal(actual, acquisition) &&
  run.attempt.state is Reading(_) &&
  run.physical is Some(physical) &&
  physical.retained_companion is None &&
  run.page_charge is None
}

///|
fn begin_row_input_companion_cleanup(companion : RowInputCompanion) -> Bool {
  if companion.retiring {
    return true
  }
  if companion.dag is Some((dag, task)) {
    @strategy.close_captured_task_output(dag, task)
    @strategy.refresh_captured_retention(dag)
    if !@strategy.captured_task_backing_reclaimable(dag, task) {
      return false
    }
  }
  companion.retiring = true
  true
}

///|
fn advance_row_input_companion_cleanup(run : RowRun) -> Bool {
  guard run.physical is Some(physical) &&
    physical.retained_companion is Some(companion) &&
    companion.retiring else {
    return true
  }
  (companion.reclaim)()
}

///|
/// Drain the two buffers of the same completed read in the normal cleanup
/// quantum. The transport and every consumer must have actually stopped.
pub fn advance_completed_row_input_cleanup(
  companion : RowInputCompanion,
) -> Result[Bool, RowHostIssue] {
  let run = companion.run
  guard run.physical is Some(physical) else { return Err(InvalidState) }
  if run.closed && physical.retained_companion is None {
    return Ok(true)
  }
  guard physical.retained_companion is Some(current) &&
    physical_equal(current, companion) else {
    return Err(InvalidState)
  }
  if !companion.retiring {
    guard physical.cleanup_confirmed is Some(confirm) && confirm() else {
      return Err(Evidence(UnverifiedTransport))
    }
    if !begin_row_input_companion_cleanup(companion) {
      return Err(InvalidState)
    }
    close_row_run(run)
  }
  advance_row_capture_cleanup(run, 64)
}

///|
pub fn row_input_companion_current(companion : RowInputCompanion) -> Bool {
  row_run_normal_available(companion.run) &&
  companion.run.physical is Some(physical) &&
  physical.retained_companion is Some(current) &&
  physical_equal(current, companion)
}

///|
pub fn row_input_companion_original(
  companion : RowInputCompanion,
  capture : RowSourceCapture,
) -> @execution.SuppliedRelationRead? {
  if physical_equal(companion.run, capture.run) &&
    row_input_companion_current(companion) {
    row_capture_original_read(capture)
  } else {
    None
  }
}

///|
/// Select the existing checked ordered output without constructing an evaluator or a
/// second acquisition. The graph's original input and owner stay unchanged.
pub fn row_input_ordered_output_context(
  acquisition : RowInputAcquisition,
  target : Int32,
) -> Result[@execution.CompletionPreparation, RowHostIssue] {
  let preparation = acquisition.preparation
  let owner = preparation.owner
  guard @lower.preparation_output_target(@lower.bound_preparation(owner)) ==
    Some(@pipeline.Step(target)) &&
    @lower.node_at(@lower.bound_preparation(owner), target) is Some(node) else {
    return Err(InvalidSpecification)
  }
  @execution.prepare_completion(
    preparation.contracts,
    preparation.sequence,
    [@lower.node_id(node)],
    preparation.limits.retention.max_work,
    preparation.limits.retention.max_nodes,
  ).map_err(_ => InvalidSpecification)
}

///|
pub fn row_input_bound_owner(
  acquisition : RowInputAcquisition,
) -> @lower.BoundPrepared {
  acquisition.preparation.owner
}

///|
pub fn row_input_program(
  acquisition : RowInputAcquisition,
) -> @context.ProgramSourceIdentity {
  acquisition.preparation.program
}
