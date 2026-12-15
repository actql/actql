///|
pub(all) enum ClientTaskRuntimeSequenceIssue {
  Task(ClientTaskSequenceIssue)
  Fragments(@execution.SequenceFragmentIssue)
  InvalidCapacity
}

///|
pub(all) struct ClientTaskRuntimeSequenceLimits {
  sequence : @lower.SequenceLimits
  execution : @execution.SequenceExecutionLimits
  measurement : @execution.FixedInputGuardMeasureLimits
  fragments : @execution.SequenceFragmentLimits?
  max_work : Int32
  max_entries : Int32
}

///|
/// All physical tasks of the original checked Program get their own retained
/// target. Tasks from the same owner share its full lowering, complete fragment
/// inventory, and the capacity preflight for the unselected sequence.
pub fn prepare_client_task_runtime_sequences(
  value : PreparedClientProgram,
  contracts : @execution.RegisteredRelationContracts,
  fragment : @execution.FragmentContract?,
  ordered : @execution.RegisteredOrderedContract?,
  limits : ClientTaskRuntimeSequenceLimits,
) -> Result[Array[@execution.GeneratedSequence], ClientTaskRuntimeSequenceIssue] {
  client_task_runtime_sequences(value, contracts, limits, sequence => {
    match limits.fragments {
      None => Ok([])
      Some(fragment_limits) =>
        @execution.prepare_sequence_runtime_fragments(
          sequence, fragment, ordered, fragment_limits,
        )
    }
  })
}

///|
fn client_task_runtime_sequences(
  value : PreparedClientProgram,
  contracts : @execution.RegisteredRelationContracts,
  limits : ClientTaskRuntimeSequenceLimits,
  prepare_fragments : (@lower.PreparedSequence) -> Result[
    Array[@execution.FragmentRuntimeContext],
    @execution.SequenceFragmentIssue,
  ],
  lower~ : (@lower.BoundPrepared, @lower.SequenceLimits) -> Result[
    @lower.PreparedSequence,
    @lower.SequenceIssue,
  ] = @lower.prepare_sequence,
  capacity~ : (
    @execution.GeneratedSequence,
    @execution.SequenceExecutionLimits,
    @execution.FixedInputGuardMeasureLimits,
  ) -> @execution.ExecutionCapacity? = @execution.generated_sequence_capacity,
) -> Result[Array[@execution.GeneratedSequence], ClientTaskRuntimeSequenceIssue] {
  let sequences = []
  let originals : Array[
    (@lower.PreparedSequence, Array[@execution.FragmentRuntimeContext]),
  ] = []
  for task in 0..<@strategy.graph_task_count(value.graph) {
    let lowered = match
      prepared_client_full_sequence(value, task, limits.sequence, prepare=lower) {
      Ok(lowered) => lowered
      Err(Sequence(issue)) => return Err(Task(Sequence(issue)))
      Err(_) => return Err(Task(MissingTask))
    }
    let mut retained = None
    for (prepared, contexts) in originals {
      if physical_equal(prepared, lowered) {
        retained = Some(contexts)
        break
      }
    }
    let contexts = match retained {
      Some(contexts) => contexts
      None =>
        match prepare_fragments(lowered) {
          Ok(contexts) => contexts
          Err(issue) => return Err(Fragments(issue))
        }
    }
    let sequence = match
      prepare_client_task_sequence(
        value,
        task,
        contracts,
        contexts,
        limits.sequence,
        limits.max_work,
        limits.max_entries,
        prepared_sequence=Some(lowered),
      ) {
      Ok(sequence) => sequence
      Err(issue) => return Err(Task(issue))
    }
    // Before a task's physical range is selected, capacity depends on the
    // shared fragment inventory and these limits. The retained ID affects
    // wiring only. Local dispatch still prices each selected physical range.
    if retained is None {
      guard capacity(sequence, limits.execution, limits.measurement) is Some(_) else {
        return Err(InvalidCapacity)
      }
      originals.push((lowered, contexts))
    }
    sequences.push(sequence)
  }
  Ok(sequences)
}
