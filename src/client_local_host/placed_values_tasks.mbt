///|
/// A selected physical task produces the retained Relation of its original
/// checked slot. The driver observes this result after the physical owner has
/// committed completion on that DAG.
struct InstalledPlacedValuesResult {
  completed : @execution.ManagedCompletedOutput[Int32]
  material : @execution.ManagedRetainedOutput[Int32]
  read_row : (Int32) -> Result[String, LocalValuesExecutionIssue]
}

///|
// Both projections come from the same completion. The physical reader
// borrows the admitted handle for this call from its original Store owner.
fn placed_values_result(
  completed : @execution.ManagedCompletedOutput[Int32],
  material : @execution.ManagedRetainedOutput[Int32],
  read_row : (Int32, Int32) -> Result[String, LocalValuesExecutionIssue],
) -> InstalledPlacedValuesResult {
  {
    completed,
    material,
    read_row: row => {
      guard row >= 0 &&
        row < @execution.managed_completed_output_row_count(completed) &&
        @execution.managed_completed_output_payload(completed) is Some(handle) else {
        return Err(MissingOutput)
      }
      read_row(handle, row)
    },
  }
}

///|
/// An active exact observation waits without completing the checked task.
pub(all) enum InstalledPlacedValuesProgress {
  AwaitingPlacedEvidence
  PlacedValuesCompleted(InstalledPlacedValuesResult)
}

///|
/// Advance the original physical owner. After a confirmed active observation,
/// subsequent calls observe that same attempt. Failure uses its own cleanup.
pub(all) struct InstalledPlacedValuesTask {
  advance : async () -> Result[
    InstalledPlacedValuesProgress,
    LocalValuesExecutionIssue,
  ] noraise
  close : () -> Unit
  reclaim : () -> Bool
}

///|
pub type InstalledPlacedValuesSelection = (Int32, @cost.DurationEstimate?) -> Result[
  InstalledPlacedValuesTask?,
  LocalValuesExecutionIssue,
]

///|
/// Observe an installed candidate after its original inputs are supplied.
pub type InstalledPlacedValuesObservation = async (Int32) -> Unit noraise

///|
priv struct PlacedValuesTaskOwner {
  physical : InstalledPlacedValuesTask
  mut result : ValuesResultRead?
  mut yield_before_observation : Bool
}

///|
async fn PlacedValuesTaskOwner::receive(
  self : Self,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Result[Unit, LocalValuesExecutionIssue] noraise {
  let output = match (self.physical.advance)() {
    Ok(PlacedValuesCompleted(value)) => value
    Ok(AwaitingPlacedEvidence) => {
      self.yield_before_observation = true
      return Ok(())
    }
    Err(issue) => return Err(issue)
  }
  let completed = output.completed
  guard @strategy.captured_task_target(run, task) is Some(target) &&
    @strategy.captured_managed_task_output_matches(run, task, target, completed) else {
    return Err(MissingOutput)
  }
  self.result = Some({
    completed,
    material: () => Some(output.material),
    output_rows: () => @execution.managed_completed_output_row_count(completed),
    output_row: output.read_row,
    original_output: () => None,
  })
  Ok(())
}

///|
fn PlacedValuesTaskOwner::advance(
  self : Self,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> LocalValuesComputeTurn {
  if self.result is Some(_) {
    ComputeFinished
  } else if self.yield_before_observation {
    self.yield_before_observation = false
    ComputeNextTurn
  } else {
    ComputeWaitIo(() => self.receive(run, task))
  }
}

///|
fn reclaim_placed_values_task(
  placed : Map[Int32, PlacedValuesTaskOwner]?,
  index : Int32,
) -> Bool {
  guard placed is Some(table) && table.get(index) is Some(owner) else {
    return true
  }
  if !(owner.physical.reclaim)() {
    return false
  }
  table.remove(index)
  true
}
