///|
struct TraverseExecution {
  kernel : TraversePathsExecution
}

///|
pub enum TraversePoll {
  TraverseContinue(progress~ : Int64, work~ : Int64)
  TraverseComplete(@execution.CompletedOutput, progress~ : Int64, work~ : Int64)
  TraverseFailed(TraverseIssue, progress~ : Int64, work~ : Int64)
  TraverseStopped(@bounded.StopReason, progress~ : Int64, work~ : Int64)
}

///|
#derive(Eq, Debug)
pub(all) enum TraverseIssue {
  UnsupportedTraverseKernel
  TraversePathIssue(TraversePathsIssue)
}

///|
/// Run the current keyed traversal contract. The shared path owner validates
/// the exact input, completion owner, hop bounds and resources before use;
/// node emission must never select the retired homogeneous reach kernel.
pub fn start_traverse(
  control : @bounded.Control,
  preparation : @execution.CompletionPreparation,
  sequence : @lower.PreparedSequence,
  step : Int32,
  input : @graph.ProducerRead,
  max_rows : Int32,
  limits : @execution.ValueLimits,
  max_workspace_slots : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  inputs : Array[@execution.ProducerRead],
  max_paths~ : Int32 = max_workspace_slots,
) -> Result[TraverseExecution, TraverseIssue] {
  guard @lower.sequence_step(sequence, step)
    is Some(@lower.GraphTraverseStep(_)) else {
    return Err(UnsupportedTraverseKernel)
  }
  start_traverse_paths(
    control,
    preparation,
    sequence,
    step,
    input,
    max_rows,
    limits,
    max_workspace_slots,
    max_entries,
    max_name_bytes,
    inputs,
    max_paths~,
  )
  .map(paths => ({ kernel: paths, } : TraverseExecution))
  .map_err(issue => TraversePathIssue(issue))
}

///|
/// Use the same bounded path owner for an exact retained Graph handoff.
pub fn start_traverse_view(
  control : @bounded.Control,
  preparation : @execution.CompletionPreparation,
  sequence : @lower.PreparedSequence,
  step : Int32,
  view : @lifecycle.ProducerView,
  max_rows : Int32,
  limits : @execution.ValueLimits,
  max_workspace_slots : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  inputs : Array[@execution.ProducerRead],
  max_paths~ : Int32 = max_workspace_slots,
) -> Result[TraverseExecution, TraverseIssue] {
  let owner = @lower.sequence_owner(sequence)
  guard @lower.sequence_step(sequence, step)
    is Some(@lower.GraphTraverseStep(_)) &&
    @lifecycle.producer_view_kind(view) == @carrier.GraphKind &&
    @lifecycle.producer_read_reference_matches_operation_input(
      @lifecycle.producer_view_read_reference(view),
      owner,
      step,
      0,
    ) else {
    return Err(UnsupportedTraverseKernel)
  }
  start_traverse_paths_read(
    control,
    preparation,
    sequence,
    step,
    Viewed(view),
    max_rows,
    limits,
    max_workspace_slots,
    max_entries,
    max_name_bytes,
    inputs,
    max_paths~,
  )
  .map(paths => ({ kernel: paths, } : TraverseExecution))
  .map_err(issue => TraversePathIssue(issue))
}

///|
pub fn advance_traverse(
  value : TraverseExecution,
  quantum : Int32,
) -> Result[TraversePoll, TraverseIssue] {
  advance_traverse_paths(value.kernel, quantum)
  .map(poll => {
    match poll {
      TraversePathsContinue(progress~, work~) =>
        TraverseContinue(progress~, work~)
      TraversePathsComplete(output, progress~, work~) =>
        TraverseComplete(output, progress~, work~)
      TraversePathsFailed(issue, progress~, work~) =>
        TraverseFailed(TraversePathIssue(issue), progress~, work~)
      TraversePathsStopped(reason, progress~, work~) =>
        TraverseStopped(reason, progress~, work~)
    }
  })
  .map_err(issue => TraversePathIssue(issue))
}

///|
pub fn traverse_stopped(value : TraverseExecution) -> Bool {
  traverse_paths_stopped(value.kernel)
}

///|
pub fn traverse_cleanup_pending(value : TraverseExecution) -> Bool {
  traverse_paths_cleanup_pending(value.kernel)
}

///|
pub fn traverse_private_entry_count(value : TraverseExecution) -> Int32 {
  traverse_paths_private_entry_count(value.kernel)
}

///|
/// Diagnostic structural reservation, including selected-start overlap.
pub fn traverse_private_workspace_usage(
  value : TraverseExecution,
) -> (Int32, Int32) {
  traverse_paths_workspace_usage(value.kernel)
}

///|
pub fn traverse_value_item_attempts(value : TraverseExecution) -> Int32 {
  traverse_paths_value_item_attempts(value.kernel)
}

///|
/// Number of demanded hop predicates whose bounded evaluator has started.
pub fn traverse_predicate_starts(value : TraverseExecution) -> Int32 {
  traverse_paths_predicate_starts(value.kernel)
}

///|
/// Private selected candidates retained by the existing path owner, not public
/// Results or permission to publish. Used for boundary diagnostics.
pub fn traverse_shortest_winner_count(value : TraverseExecution) -> Int32 {
  traverse_paths_shortest_winner_count(value.kernel)
}

///|
pub fn cleanup_traverse(
  value : TraverseExecution,
) -> Result[Bool, TraverseIssue] {
  cleanup_traverse_paths(value.kernel).map_err(issue => TraversePathIssue(issue))
}
