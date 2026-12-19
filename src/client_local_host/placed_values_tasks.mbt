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
/// The installed physical owner supplies the wait and its original cleanup.
/// Once selected, a failure returns through this owner without a Local start.
pub(all) struct InstalledPlacedValuesTask {
  execute : async () -> Result[
    InstalledPlacedValuesResult,
    LocalValuesExecutionIssue,
  ] noraise
  close : () -> Unit
  reclaim : () -> Bool
}

///|
pub type InstalledPlacedValuesSelection = (Int32) -> Result[
  InstalledPlacedValuesTask?,
  LocalValuesExecutionIssue,
]

///|
priv struct PlacedValuesTaskOwner {
  physical : InstalledPlacedValuesTask
  mut result : ValuesResultRead?
}

///|
async fn PlacedValuesTaskOwner::receive(
  self : Self,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Result[Unit, LocalValuesExecutionIssue] noraise {
  let output = match (self.physical.execute)() {
    Ok(value) => value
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
