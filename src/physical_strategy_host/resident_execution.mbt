///|
/// Exact shared-input admission for a single task. Construction neither
/// allocates an output nor claims the borrowers; common start owns both.
struct ResidentExecution {
  owner : StrategyOfferOwner
  task : Int32
  candidate : @connector.FixedComputeCandidate
  inputs : ResidentInputs
  prepare_output : (Int32) -> Result[
    (@execution.CompletedOutput) -> Result[@execution.ProducerStorage, RunIssue],
    RunIssue,
  ]
  retention : Int64
  independent_retention : Int64
  scratch : Int64
  mut pending : ResidentPendingOutput?
}

///|
/// retention bounds the copy inside the shared environment. independent_retention
/// bounds the separately completed output and defaults to the legacy row bound.
/// Neither value substitutes for the other's reservation or release evidence.
pub fn[T, P] prepare_resident_execution(
  run : CapturedDAG,
  task : Int32,
  choice : @connector.FixedComputeChoice,
  prepared : @connector.PreparedCompute[P],
  inputs : ResidentInputs,
  retention : Int64,
  scratch : Int64,
  prepare_output : (Int32) -> Result[T, RunIssue],
  bind_output : (T, @execution.CompletedOutput) -> Result[
    @execution.ProducerStorage,
    RunIssue,
  ],
  independent_retention? : Int64,
) -> Result[ResidentExecution, RunIssue] {
  guard @connector.fixed_compute_choice_payload(choice, prepared) is Some(_) &&
    resident_inputs_match(
      run,
      inputs,
      task,
      @connector.prepared_compute_candidate(prepared),
    ) else {
    return Err(ForeignCandidate)
  }
  let independent_retention = independent_retention.unwrap_or(retention)
  if retention < 0L || independent_retention < 0L || scratch < 0L {
    return Err(Physical(InvalidLimits))
  }
  Ok({
    owner: run.offer_owner,
    task,
    candidate: @connector.prepared_compute_candidate(prepared),
    inputs,
    prepare_output: fn(ordinal) {
      prepare_output(ordinal).map(plan => {
        fn(output) { bind_output(plan, output) }
      })
    },
    retention,
    independent_retention,
    scratch,
    pending: None,
  })
}

///|
fn resident_execution_capacity(
  run : CapturedDAG,
  task : Int32,
  candidate : @connector.FixedComputeCandidate,
  capacity : @connector.ExecutionCapacity,
  resident : ResidentExecution?,
) -> Result[Int64, RunIssue] {
  let selected = run.strategy.bind(revision => {
    strategy_resident_profile(revision, task)
  })
  match (selected, resident) {
    (None, None) => Ok(0L)
    (Some(selected), Some(resource)) => {
      guard physical_equal(resource.owner, run.offer_owner) &&
        resource.task == task &&
        physical_equal(resource.candidate, candidate) &&
        resource.pending is None &&
        resource.inputs.environment.profile is Some(actual) &&
        physical_equal(selected, actual) &&
        resident_inputs_match(run, resource.inputs, task, resource.candidate) else {
        return Err(ForeignCandidate)
      }
      // The shared copy is allocated inside the environment's independently
      // reserved capacity. Its size is not the size of the independent output
      // holding (which may be a canonical file plus metadata).
      guard run.strategy.bind(revision => {
          revision.choices.get(task).bind(value => value)
        })
        is Some(offer) else {
        return Err(ForeignCandidate)
      }
      if !resident_storage_capacity_matches(
          capacity,
          resource.retention,
          resource.independent_retention,
          resource.scratch,
          offer.resident_output_bytes,
        ) {
        return Err(Physical(InvalidCharge))
      }
      Ok(
        @resources.shared_capacity_usage(resource.inputs.environment.capacity).capacity,
      )
    }
    _ => Err(ForeignCandidate)
  }
}

///|
fn resident_storage_capacity_matches(
  capacity : @connector.ExecutionCapacity,
  copy_bytes : Int64,
  independent_bytes : Int64,
  scratch_bytes : Int64,
  offered_copy_bytes : Int64,
) -> Bool {
  copy_bytes >= 0L &&
  independent_bytes >= 0L &&
  scratch_bytes >= 0L &&
  copy_bytes <= offered_copy_bytes &&
  independent_bytes <= capacity.retained_bytes &&
  scratch_bytes <= capacity.scratch_bytes
}

///|
fn activate_resident_execution(
  run : CapturedDAG,
  resource : ResidentExecution,
) -> Result[Unit, RunIssue] {
  match
    prepare_resident_output(
      run,
      resource.inputs.environment,
      resource.retention,
      resource.prepare_output,
    ) {
    Err(issue) => Err(issue)
    Ok(pending) => {
      resource.pending = Some(pending)
      Ok(())
    }
  }
}

///|
fn abandon_resident_execution(
  resource : ResidentExecution,
) -> Result[Unit, @resources.LedgerIssue] {
  if resource.pending is Some(pending) {
    match @resources.retire_shared_capacity(pending.allocation) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    match @resources.release_shared_capacity(pending.allocation) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    resource.pending = None
  }
  Ok(())
}
