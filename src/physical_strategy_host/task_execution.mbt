///|
/// One exact run/task execution. Physical lifecycle belongs to the common
/// driver; the installed implementation owns its private transport state.
/// Construction is private: callers cannot attach arbitrary completion hooks.
struct TaskExecution {
  owner : StrategyOfferOwner
  task : Int32
  registration_key : String
  reservation : @resources.Reservation
  mut retained_bytes : (() -> Result[Int64, RunIssue])?
  mut scratch : Int64
  mut hooks : @connector.ExecutionLifecycleOperations[RunIssue]?
  mut execution_settled : Bool
  mut disposed : Bool
  mut cleanup_observation : CleanupObservation
  mut failed_holding : @resources.Holding?
  mut resident : ResidentExecution?
  attempt : @execution.ManagedExecutionAttempt
  mut admitted_managed_inputs : Array[@execution.ManagedInputBinding]?
  numeric : Array[TaskNumericReduction]
  numeric_captures : Array[TaskNumericCapture]
  numeric_pending : Array[TaskNumericExecution]
  numeric_occurrence_counts : Array[Int32?]
  mut numeric_sealed : Bool
  mut output_workspace_attached : Bool
}

///|
/// One selected static numeric slot. The checked slot owns the profile and
/// operation; the chosen candidate supplies exactly one pinned member.
priv struct TaskNumericReduction {
  observation : TaskNumericObservation
  reduction : @numeric.Reduction
}

///|
/// One exact dynamic occurrence captured before managed completion. The value
/// is the outcome returned by the selected common reduction, not a connector
/// supplied summary.
priv struct TaskNumericCapture {
  selected : Int32
  occurrence : Int32
  outcome : @numeric.Outcome
}

///|
fn numeric_reduction_slot_open(counts : Array[Int32?], index : Int32) -> Bool {
  counts.get(index).map(value => value is None).unwrap_or(false)
}

///|
/// No selected slot may reach either materializing completion form while its
/// attempt-wide seal is open. A task without numeric slots needs no seal.
fn numeric_reductions_ready_for_completion(
  selected_count : Int32,
  is_sealed : Bool,
) -> Bool {
  selected_count == 0 || is_sealed
}

///|
fn select_declared_numeric_member(
  profile : @numeric.Profile,
  declarations : Array[@connector.NumericReductionSupport],
) -> @numeric.Reduction? {
  let profile_cid = @numeric.cid(profile)
  let mut selected_member = None
  for support in declarations {
    if @connector.numeric_reduction_support_profile_cid(support) == profile_cid {
      if selected_member is Some(_) {
        return None
      }
      selected_member = Some(
        @connector.numeric_reduction_support_member_cid(support),
      )
    }
  }
  selected_member.bind(member_cid => {
    match @numeric.select(profile, member_cid) {
      Ok(reduction) => Some(reduction)
      Err(_) => None
    }
  })
}

///|
fn select_task_numeric_reductions_from_declarations(
  run : CapturedDAG,
  task : Int32,
  declarations : Array[@connector.NumericReductionSupport],
) -> Array[TaskNumericReduction]? {
  if task < 0 || task >= run.graph.numeric_count() {
    return None
  }
  let observations = run.graph.numeric_iter_at(task).unwrap()
  let selected = []
  for observation in observations {
    let profile = task_numeric_observation_profile(observation)
    guard select_declared_numeric_member(profile, declarations)
      is Some(reduction) else {
      return None
    }
    selected.push({ observation, reduction, })
  }
  Some(selected)
}

///|
fn[I] select_task_numeric_reductions(
  run : CapturedDAG,
  task : Int32,
  candidate : @connector.ManagedFixedComputeCandidate[I],
) -> Array[TaskNumericReduction]? {
  let declarations = []
  let count = @connector.managed_fixed_compute_candidate_numeric_reduction_count(
    candidate,
  )
  for index in 0..<count {
    declarations.push(
      @connector.managed_fixed_compute_candidate_numeric_reduction_at(
        candidate, index,
      ).unwrap(),
    )
  }
  select_task_numeric_reductions_from_declarations(run, task, declarations)
}

///|
fn select_fixed_task_numeric_reductions(
  run : CapturedDAG,
  task : Int32,
  candidate : @connector.FixedComputeCandidate,
) -> Array[TaskNumericReduction]? {
  let declarations = []
  let count = @connector.fixed_compute_candidate_numeric_reduction_count(
    candidate,
  )
  for index in 0..<count {
    declarations.push(
      @connector.fixed_compute_candidate_numeric_reduction_at(candidate, index).unwrap(),
    )
  }
  select_task_numeric_reductions_from_declarations(run, task, declarations)
}

///|
fn task_execution_cancel(execution : TaskExecution) -> Unit {
  (execution.hooks.unwrap().cancel)()
}

///|
fn task_execution_settled(execution : TaskExecution) -> Unit {
  (execution.hooks.unwrap().settled)()
}

///|
fn task_execution_ready(execution : TaskExecution) -> Result[Unit, RunIssue] {
  (execution.hooks.unwrap().ready)()
}

///|
fn task_execution_dispose(execution : TaskExecution) -> Unit {
  (execution.hooks.unwrap().dispose)()
}

///|
fn task_execution_retention_released(execution : TaskExecution) -> Bool {
  (execution.hooks.unwrap().retention_released)()
}

///|
fn task_execution_scratch_released(execution : TaskExecution) -> Bool {
  (execution.hooks.unwrap().scratch_released)()
}

///|
// Physical stop and output acceptance do not confirm scratch release.
fn task_output_remaining_scratch(execution : TaskExecution) -> Int64 {
  if task_execution_scratch_released(execution) {
    0L
  } else {
    execution.scratch
  }
}

///|
fn task_execution_released(
  hooks : @connector.ExecutionLifecycleOperations[RunIssue],
) -> Unit {
  (hooks.released)()
}

///|
/// One auxiliary retained allocation charged to an already admitted task.
/// This is not another attempt and does not create completion authority. The
/// trusted Host that owns the concrete allocation must release this token when
/// that allocation is no longer reachable by any admitted consumer.
struct TaskRetainedAllocation {
  owner : CapturedDAG
  execution : TaskExecution
  holding : @resources.Holding
  bytes : Int64
  mut live : Bool
}

///|
/// Registered materializing execution. A selected shared-resource realization
/// must supply its exact resource admission; omitting it cannot evade the
/// selected reuse contract. The owning driver supplies the admitted output at
/// the common completion boundary.
pub fn[T] start_captured_materializing_execution(
  run : CapturedDAG,
  task : Int32,
  prepared : @connector.PreparedExecution[T, RunIssue],
  resident? : ResidentExecution,
) -> Result[(T, TaskExecution), RunIssue] {
  start_task_execution(run, task, prepared, resident)
}

///|
/// Register one selected managed-profile execution without manufacturing a
/// legacy request or completion finisher. Store pin/use admission remains the
/// installed Host's responsibility inside its prepared lifecycle.
pub fn[I, T] start_captured_managed_execution(
  run : CapturedDAG,
  task : Int32,
  prepared : @connector.PreparedManagedExecution[I, T, RunIssue],
  transfer_limit? : Int64,
  strategy_estimate? : ManagedStrategyEstimate,
) -> Result[(T, TaskExecution), RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) {
    return Err(NotReady)
  }
  if !consume_task_activation(run, task) {
    return Err(ActivationNotAuthorized)
  }
  let candidate = @connector.prepared_managed_execution_candidate(prepared)
  let request = @connector.managed_fixed_compute_candidate_request(candidate)
  let admitted_inputs = @connector.managed_fixed_compute_request_bindings(
    request,
  )
  if !strategy_managed_candidate_matches(run, task, candidate) ||
    !captured_mixed_managed_inputs_match(run, task, admitted_inputs) {
    return Err(ForeignCandidate)
  }
  if !@connector.prepared_managed_execution_available(prepared) {
    return Err(Compute(NotSelected))
  }
  guard select_task_numeric_reductions(run, task, candidate) is Some(numeric) else {
    return Err(ForeignCandidate)
  }
  for (step, required) in run.join_limits[task] {
    guard @connector.prepared_managed_execution_join_output_ceiling(
        prepared, step,
      )
      is Some(actual) &&
      actual <= required else {
      return Err(ForeignCandidate)
    }
  }
  if !aggregate_output_limits_satisfied(run.aggregate_limits[task], (
      step,
      name,
      unit,
    ) => {
      @connector.prepared_managed_execution_aggregate_output_ceiling(
        prepared, step, name, unit,
      )
    }) {
    return Err(ForeignCandidate)
  }
  if !analytic_envelopes_satisfied(run.analytic_envelopes[task], step => {
      @connector.prepared_managed_execution_analytic_envelope(prepared, step)
    }) {
    return Err(ForeignCandidate)
  }
  let capacity = @connector.prepared_managed_execution_capacity(prepared)
  // An installed row transport may bound this exact attempt more tightly.
  // The original prepared capacity still limits the reservation.
  let transfer = transfer_limit.unwrap_or(capacity.transfer_bytes)
  let retention = capacity.retained_bytes
  let scratch = capacity.scratch_bytes
  let execution_capacity = capacity.execution_bytes
  if transfer < 0L ||
    transfer > capacity.transfer_bytes ||
    retention < 0L ||
    scratch < 0L ||
    execution_capacity < scratch {
    return Err(Physical(InvalidLimits))
  }
  if strategy_task_envelope(run, task) is Some(selected) &&
    (
      transfer > selected.transfer_bytes ||
      retention > selected.retained_bytes ||
      execution_capacity > selected.execution_bytes
    ) {
    return Err(Physical(InvalidCharge))
  }
  let strategy_before_start = strategy_estimate.map(estimate => {
    capture_started_managed_strategy(
      run,
      task,
      candidate,
      {
        transfer_bytes: transfer,
        retained_bytes: retention,
        execution_bytes: execution_capacity,
      },
      @resources.ledger_usage(run.ledger),
      estimate,
    )
  })
  let reservation = match
    @resources.reserve_attempt(
      run.ledger,
      transfer,
      retention,
      execution_capacity,
      quantities=@resources.quantity_neutral_amounts(run.ledger),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  if (run.record_managed_strategy, strategy_before_start)
    is (Some(record), Some(decision)) {
    match record(run, task, managed_compute_decision(run, task, decision)) {
      Ok(_) => ()
      Err(issue) => {
        @resources.settle_reservation(run.ledger, reservation) |> ignore
        fail_captured_task(run, task, issue)
        return Err(issue)
      }
    }
    if run.stopped ||
      run.generation != decision.generation ||
      next_captured_task(run) != Some(task) {
      @resources.settle_reservation(run.ledger, reservation) |> ignore
      return Err(NotReady)
    }
  }
  match @connector.start_prepared_managed_execution(prepared) {
    Err(issue) => {
      @resources.settle_reservation(run.ledger, reservation) |> ignore
      let failure = match issue {
        Candidate(issue) => RunIssue::Compute(issue)
        Implementation(issue) => issue
      }
      fail_captured_task(run, task, failure)
      Err(failure)
    }
    Ok((payload, hooks)) => {
      run.managed_strategy_revisions[task] = strategy_before_start
      let execution = register_captured_managed_execution(
        run,
        task,
        @connector.capability_registration_selection_key(
          @connector.managed_fixed_compute_candidate_registration(candidate),
        ),
        reservation,
        scratch,
        admitted_inputs,
        numeric,
        hooks,
        fn() {
          match @connector.prepared_managed_execution_retained_bytes(prepared) {
            Ok(bytes) => Ok(bytes)
            Err(Candidate(issue)) => Err(Compute(issue))
            Err(Implementation(issue)) => Err(issue)
          }
        },
      )
      Ok((payload, execution))
    }
  }
}

///|
/// This retained File route has one acquired Source and uses the common
/// profile without an implementation-specific numeric or output ceiling.
pub fn captured_coordinator_file_execution_supported(
  run : CapturedDAG,
  task : Int32,
  request : @connector.ManagedFixedComputeRequest[Int32],
) -> Bool {
  let first = captured_compute_first_task(run)
  next_captured_task(run) == Some(task) &&
  captured_next_managed_producers(run) is [source] &&
  source >= 0 &&
  source < first &&
  run.graph.owners_at(task) is Some(owner) &&
  physical_equal(owner, @connector.managed_fixed_compute_request_owner(request)) &&
  run.managed_selections[task] is None &&
  run.executions[task] is None &&
  run.failure is None &&
  run.strategy is None &&
  run.searched_generation is None &&
  captured_mixed_managed_inputs_match(
    run,
    task,
    @connector.managed_fixed_compute_request_bindings(request),
  ) &&
  select_task_numeric_reductions_from_declarations(run, task, []) is Some(_) &&
  run.join_limits[task].is_empty() &&
  run.interval_search_limits[task].is_empty() &&
  run.asof_search_limits[task].is_empty() &&
  run.aggregate_limits[task].is_empty() &&
  run.analytic_envelopes[task].is_empty()
}

///|
/// Reserve the installed Coordinator's checked File slot. The Coordinator
/// owns dispatch after the input receipt, and supplies its own lifecycle.
/// The registration key describes the already selected Site implementation.
pub fn start_captured_coordinator_file_execution(
  run : CapturedDAG,
  task : Int32,
  request : @connector.ManagedFixedComputeRequest[Int32],
  registration_key : String,
  capacity : @connector.ExecutionCapacity,
  current : () -> Bool,
  hooks : @connector.ExecutionLifecycleOperations[RunIssue],
  retained_bytes : () -> Result[Int64, RunIssue],
) -> Result[TaskExecution, RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) {
    return Err(NotReady)
  }
  if !captured_coordinator_file_execution_supported(run, task, request) {
    return Err(ForeignCandidate)
  }
  let inputs = @connector.managed_fixed_compute_request_bindings(request)
  let {
    transfer_bytes,
    retained_bytes: retained,
    scratch_bytes,
    execution_bytes,
  } = capacity
  if transfer_bytes < 0L ||
    retained < 0L ||
    scratch_bytes < 0L ||
    execution_bytes < scratch_bytes {
    return Err(Physical(InvalidLimits))
  }
  let generation = run.generation
  let still_selected = () => {
    current() &&
    run.generation == generation &&
    next_captured_task(run) == Some(task) &&
    run.managed_selections[task] is None &&
    run.executions[task] is None &&
    run.failure is None &&
    run.strategy is None &&
    run.searched_generation is None
  }
  if !still_selected() {
    return Err(NotReady)
  }
  if !consume_task_activation(run, task) {
    return Err(ActivationNotAuthorized)
  }
  let reservation = match
    @resources.reserve_attempt(
      run.ledger,
      transfer_bytes,
      retained,
      execution_bytes,
      quantities=@resources.quantity_neutral_amounts(run.ledger),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  if !still_selected() {
    return @resources.settle_reservation(run.ledger, reservation)
      .map_err(issue => Physical(issue))
      .bind(_ => Err(NotReady))
  }
  Ok(
    register_captured_managed_execution(
      run,
      task,
      registration_key,
      reservation,
      scratch_bytes,
      inputs,
      [],
      hooks,
      retained_bytes,
    ),
  )
}

///|
fn register_captured_managed_execution(
  run : CapturedDAG,
  task : Int32,
  registration_key : String,
  reservation : @resources.Reservation,
  scratch : Int64,
  admitted_inputs : Array[@execution.ManagedInputBinding],
  numeric : Array[TaskNumericReduction],
  hooks : @connector.ExecutionLifecycleOperations[RunIssue],
  retained_bytes : () -> Result[Int64, RunIssue],
) -> TaskExecution {
  let execution : TaskExecution = {
    owner: run.offer_owner,
    task,
    registration_key,
    reservation,
    retained_bytes: Some(retained_bytes),
    scratch,
    hooks: Some(hooks),
    execution_settled: false,
    disposed: false,
    cleanup_observation: CleanupReady,
    failed_holding: None,
    resident: None,
    attempt: @execution.issue_managed_execution_attempt(),
    admitted_managed_inputs: Some(admitted_inputs),
    numeric,
    numeric_captures: [],
    numeric_pending: [],
    numeric_occurrence_counts: Array::make(numeric.length(), None),
    numeric_sealed: false,
    output_workspace_attached: false,
  }
  run.executions[task] = Some(execution)
  run.running = Some((task, execution))
  execution
}

///|
/// Synchronous preparation only: the installed implementation may construct
/// owned transport state here, but must not start I/O. An error therefore has
/// confirmed absence of external work and releases the untouched reservation.
/// Actual execution starts only after the returned handle is registered.
fn[T] start_task_execution(
  run : CapturedDAG,
  task : Int32,
  prepared : @connector.PreparedExecution[T, RunIssue],
  resident : ResidentExecution?,
) -> Result[(T, TaskExecution), RunIssue] {
  if run.stopped {
    return Err(Stopped)
  }
  if next_captured_task(run) != Some(task) {
    return Err(NotReady)
  }
  if !consume_task_activation(run, task) {
    return Err(ActivationNotAuthorized)
  }
  let candidate = @connector.prepared_execution_candidate(prepared)
  if !strategy_candidate_matches(run, task, candidate) ||
    !captured_request_inputs_match(
      run,
      task,
      @connector.fixed_compute_candidate_request(candidate),
    ) {
    return Err(ForeignCandidate)
  }
  if !@connector.prepared_execution_available(prepared) {
    return Err(Compute(NotSelected))
  }
  guard select_fixed_task_numeric_reductions(run, task, candidate)
    is Some(numeric) else {
    return Err(ForeignCandidate)
  }
  for (step, required) in run.join_limits[task] {
    guard @connector.prepared_execution_join_output_ceiling(prepared, step)
      is Some(actual) &&
      actual <= required else {
      return Err(ForeignCandidate)
    }
  }
  if !aggregate_output_limits_satisfied(run.aggregate_limits[task], (
      step,
      name,
      unit,
    ) => {
      @connector.prepared_execution_aggregate_output_ceiling(
        prepared, step, name, unit,
      )
    }) {
    return Err(ForeignCandidate)
  }
  if !analytic_envelopes_satisfied(run.analytic_envelopes[task], step => {
      @connector.prepared_execution_analytic_envelope(prepared, step)
    }) {
    return Err(ForeignCandidate)
  }
  let capacity = @connector.prepared_execution_capacity(prepared)
  let transfer = capacity.transfer_bytes
  let retention = capacity.retained_bytes
  let scratch = capacity.scratch_bytes
  let execution_capacity = capacity.execution_bytes
  let shared_execution = match
    resident_execution_capacity(run, task, candidate, capacity, resident) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if transfer < 0L ||
    retention < 0L ||
    scratch < 0L ||
    execution_capacity < 0L ||
    scratch > execution_capacity ||
    shared_execution < 0L ||
    execution_capacity > 9223372036854775807L - shared_execution {
    return Err(Physical(InvalidLimits))
  }
  if strategy_task_envelope(run, task) is Some(capacity) &&
    (
      transfer > capacity.transfer_bytes ||
      retention > capacity.retained_bytes ||
      execution_capacity + shared_execution > capacity.execution_bytes
    ) {
    return Err(Physical(InvalidCharge))
  }
  // Shared resources already have their own reservation. They still contribute
  // to the selected task envelope, but are not reserved a second time here.
  let reservation = match
    @resources.reserve_attempt(
      run.ledger,
      transfer,
      retention,
      execution_capacity,
      quantities=@resources.quantity_neutral_amounts(run.ledger),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  if resident is Some(resource) {
    match activate_resident_execution(run, resource) {
      Ok(_) => ()
      Err(issue) => {
        @resources.settle_reservation(run.ledger, reservation) |> ignore
        return Err(issue)
      }
    }
  }
  match @connector.start_prepared_execution_lifecycle(prepared) {
    Err(issue) => {
      let failure = match issue {
        Candidate(issue) => RunIssue::Compute(issue)
        Implementation(issue) => issue
      }
      // Preserve the actual start failure even if same-owner retirement is
      // currently fenced. The pending resident handle and original census
      // retain cleanup responsibility; a cleanup refusal is not settlement.
      fail_captured_task(run, task, failure)
      if resident is Some(resource) {
        match abandon_resident_execution(resource) {
          Err(_) => return Err(failure)
          Ok(_) => ()
        }
      }
      @resources.settle_reservation(run.ledger, reservation) |> ignore
      Err(failure)
    }
    Ok((payload, hooks)) => {
      if resident is Some(resource) {
        resource.inputs.claimed = true
      }
      let execution : TaskExecution = {
        owner: run.offer_owner,
        task,
        registration_key: @connector.capability_registration_selection_key(
          @connector.fixed_compute_candidate_registration(candidate),
        ),
        reservation,
        retained_bytes: Some(fn() {
          match @connector.prepared_execution_retained_bytes(prepared) {
            Ok(bytes) => Ok(bytes)
            Err(Candidate(issue)) => Err(Compute(issue))
            Err(Implementation(issue)) => Err(issue)
          }
        }),
        scratch,
        hooks: Some(hooks),
        execution_settled: false,
        disposed: false,
        cleanup_observation: CleanupReady,
        failed_holding: None,
        resident,
        attempt: @execution.issue_managed_execution_attempt(),
        admitted_managed_inputs: None,
        numeric,
        numeric_captures: [],
        numeric_pending: [],
        numeric_occurrence_counts: Array::make(numeric.length(), None),
        numeric_sealed: numeric.is_empty(),
        output_workspace_attached: false,
      }
      run.executions[task] = Some(execution)
      run.running = Some((task, execution))
      Ok((payload, execution))
    }
  }
}

///|
/// Return the opaque attempt only to an owner holding the exact registered
/// execution. Preparations and connector registrations cannot derive it.
pub fn task_execution_managed_attempt(
  run : CapturedDAG,
  execution : TaskExecution,
) -> @execution.ManagedExecutionAttempt? {
  if task_execution_matches(run, execution) {
    Some(execution.attempt)
  } else {
    None
  }
}

///|
/// Lend the exact ordered inputs admitted when this task reserved its attempt.
pub fn task_execution_managed_input_bindings(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Array[@execution.ManagedInputBinding]? {
  if !captured_task_execution_current(run, execution.task, execution) {
    return None
  }
  execution.admitted_managed_inputs.map(inputs => inputs.copy())
}

///|
/// The selected Host owns the actual paid workspace and its pure output
/// attachment together. The Relation outcome can observe only its identity.
struct TaskOutputWorkspace {
  resource : @resources.StartedTaskWorkspace
  original : @execution.OutputWorkspaceOriginal
}

///|
/// Attach the checked sequence to the exact started Task before its provider
/// enters. Binding always mints the origin here and refuses a previously
/// attached sequence. The Host cannot re-pair another output's origin.
pub fn bind_task_execution_output_workspace(
  run : CapturedDAG,
  execution : TaskExecution,
  sequence : @execution.GeneratedSequence,
  limits : @execution.SequenceExecutionLimits,
  reserve : (Int64) -> Result[Unit, @execution.WorkspaceGrowthIssue],
  reserve_retained : ((Int64, Int64) -> Result[
    Unit,
    @execution.WorkspaceGrowthIssue,
  ])?,
) -> Result[
  (@execution.GeneratedSequence, TaskOutputWorkspace),
  @execution.SequenceRunIssue,
] {
  guard task_execution_matches(run, execution) &&
    !run.stopped &&
    !execution.disposed &&
    !execution.execution_settled &&
    !execution.output_workspace_attached &&
    @resources.capture_started_task_workspace(run.ledger, execution.reservation)
    is Some(resource) else {
    return Err(@execution.InputOwnership)
  }
  @execution.bind_generated_workspace_growth(
    sequence,
    limits,
    @resources.ledger_admission_limits(run.ledger).execution_bytes,
    reserve,
    meter_retained_outputs=true,
    reserve_retained~,
    track_output_origin=true,
  ).map(sequence => {
    let original = @execution.generated_output_workspace_original(sequence).unwrap()
    execution.output_workspace_attached = true
    (sequence, { resource, original, })
  })
}

///|
/// Match the same original attachment before borrowing its physical proof.
pub fn task_output_workspace_resource(
  workspace : TaskOutputWorkspace,
  original : @execution.OutputWorkspaceOriginal,
) -> @resources.StartedTaskWorkspace? {
  if @execution.same_output_workspace_original(workspace.original, original) {
    Some(workspace.resource)
  } else {
    None
  }
}

///|
/// Stable selected registration identity for trusted Host wiring. This is not
/// an implementation capability or permission to dispatch another attempt.
pub fn task_execution_registration_key(
  run : CapturedDAG,
  execution : TaskExecution,
) -> String? {
  if task_execution_matches(run, execution) {
    Some(execution.registration_key)
  } else {
    None
  }
}

///|
/// Count the exact static numeric slots selected for this managed attempt.
/// Foreign or already-replaced execution handles expose no selection.
pub fn task_execution_numeric_reduction_count(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Int32? {
  if task_execution_matches(run, execution) {
    Some(execution.numeric.length())
  } else {
    None
  }
}

///|
/// Execute and retain one dynamic occurrence through the attempt-owned common
/// boundary. A connector cannot replace a member, duplicate an occurrence, or
/// add observations after sealing the successful evaluation.
pub fn execute_task_numeric_reduction_for_slot(
  run : CapturedDAG,
  execution : TaskExecution,
  step : Int32,
  name : String,
  occurrence : Int32,
  contributors : Array[Double],
  expected_count : Int32,
  max_work : Int32,
) -> Result[@numeric.Outcome, @numeric.ReductionIssue]? {
  let pending = match
    start_task_numeric_reduction_for_slot(
      run, execution, step, name, occurrence, contributors, expected_count, max_work,
    ) {
    None => return None
    Some(Err(issue)) => return Some(Err(issue))
    Some(Ok(pending)) => pending
  }
  while true {
    match advance_task_numeric_reduction(run, pending) {
      None => {
        close_task_numeric_reduction(run, pending) |> ignore
        return None
      }
      Some(Err(issue)) => return Some(Err(issue))
      Some(Ok(None)) => ()
      Some(Ok(Some(outcome))) => return Some(Ok(outcome))
    }
  } nobreak {
    close_task_numeric_reduction(run, pending) |> ignore
    None
  }
}

///|
/// Seal one exact operation-owned slot after its evaluator has emitted the
/// complete occurrence domain. Expected cardinality never comes from captured
/// outcomes, so a missing occurrence remains observable.
pub fn seal_task_numeric_reduction_slot(
  run : CapturedDAG,
  execution : TaskExecution,
  step : Int32,
  name : String,
  occurrence_count : Int32,
) -> Bool {
  if !task_execution_matches(run, execution) ||
    execution.disposed ||
    execution.numeric_sealed ||
    occurrence_count < 0 {
    return false
  }
  let mut selected_index = None
  for index, selected in execution.numeric {
    if task_numeric_observation_step(selected.observation) == step &&
      task_numeric_observation_name(selected.observation) == name {
      if selected_index is Some(_) {
        return false
      }
      selected_index = Some(index)
    }
  }
  guard selected_index is Some(selected) &&
    execution.numeric_occurrence_counts[selected] is None else {
    return false
  }
  if execution.numeric_pending.any(pending => pending.selected == selected) {
    return false
  }
  let mut count = 0
  for capture in execution.numeric_captures {
    if capture.selected == selected {
      if capture.occurrence < 0 || capture.occurrence >= occurrence_count {
        return false
      }
      count += 1
    }
  }
  if count != occurrence_count {
    return false
  }
  execution.numeric_occurrence_counts[selected] = Some(occurrence_count)
  true
}

///|
/// Seal the exact attempt only after every operation-owned slot has already
/// closed. Completion refuses an execution with an unresolved slot.
pub fn seal_task_numeric_reductions(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Bool {
  if !task_execution_matches(run, execution) ||
    execution.disposed ||
    execution.numeric_sealed ||
    !execution.numeric_pending.is_empty() ||
    execution.numeric_occurrence_counts.any(value => value is None) {
    return false
  }
  execution.numeric_sealed = true
  true
}

///|
pub fn task_execution_numeric_capture_count(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Int32? {
  if task_execution_matches(run, execution) {
    Some(execution.numeric_captures.length())
  } else {
    None
  }
}

///|
pub fn task_execution_numeric_capture_work(
  run : CapturedDAG,
  execution : TaskExecution,
  index : Int32,
) -> Int32? {
  if !task_execution_matches(run, execution) {
    return None
  }
  execution.numeric_captures
  .get(index)
  .map(capture => @numeric.outcome_work(capture.outcome))
}

///|
pub fn task_execution_numeric_reduction_slot_cid(
  run : CapturedDAG,
  execution : TaskExecution,
  index : Int32,
) -> String? {
  if !task_execution_matches(run, execution) {
    return None
  }
  execution.numeric
  .get(index)
  .map(selected => task_numeric_observation_slot_cid(selected.observation))
}

///|
pub fn task_execution_numeric_reduction_member_cid(
  run : CapturedDAG,
  execution : TaskExecution,
  index : Int32,
) -> String? {
  if !task_execution_matches(run, execution) {
    return None
  }
  execution.numeric
  .get(index)
  .map(selected => @numeric.reduction_cid(selected.reduction))
}

///|
fn task_execution_matches(run : CapturedDAG, execution : TaskExecution) -> Bool {
  run.executions.get(execution.task).bind(x => x) is Some(owned) &&
  physical_equal(owned, execution)
}

///|
fn task_execution_retired(run : CapturedDAG, execution : TaskExecution) -> Bool {
  physical_equal(execution.owner, run.offer_owner) &&
  execution.execution_settled &&
  execution.disposed &&
  execution.hooks is None
}

///|
/// Observe the exact active execution of a checked slot. A task's retained
/// registration can still be read after it has stopped.
pub fn captured_task_execution_current(
  run : CapturedDAG,
  task : Int32,
  execution : TaskExecution,
) -> Bool {
  !run.stopped &&
  run.running is Some((active, original)) &&
  active == task &&
  physical_equal(original, execution)
}

///|
/// Account possible physical use at the installed driver's actual execution
/// boundary. Registration/preparation alone does not consume an attempt.
/// Repeated bounded advances of this same original consume it only once;
/// cancellation, empty output and lost outcomes never refund a started use.
/// This does not authorize execution or confirm its physical settlement.
pub fn begin_task_execution_use(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Result[Unit, @resources.LedgerIssue] {
  if !task_execution_matches(run, execution) {
    return Err(ForeignOwner)
  }
  if run.stopped || execution.disposed || execution.execution_settled {
    return Err(ClosedReservation)
  }
  @resources.consume_reserved_attempt(run.ledger, execution.reservation)
}

///|
/// Read the existing task reservation's transfer room for a bulk handoff.
pub fn task_execution_transfer_charge_fits(
  run : CapturedDAG,
  execution : TaskExecution,
  bytes : Int64,
  grow~ : Bool = false,
) -> Bool {
  task_execution_matches(run, execution) &&
  !execution.disposed &&
  !execution.execution_settled &&
  @resources.transfer_charge_fits(
    run.ledger,
    execution.reservation,
    bytes,
    grow~,
  )
}

///|
pub fn charge_task_execution_transfer(
  run : CapturedDAG,
  execution : TaskExecution,
  bytes : Int64,
  grow~ : Bool = false,
) -> Result[Unit, @resources.LedgerIssue] {
  if !task_execution_matches(run, execution) {
    return Err(ForeignOwner)
  }
  if execution.disposed || execution.execution_settled {
    return Err(ClosedReservation)
  }
  @resources.charge_transfer(run.ledger, execution.reservation, bytes, grow~)
}

///|
/// Grow workspace on the SAME original task before its next constructor.
/// Absolute extents are idempotent. An actual-output caller can grow retained
/// backing in this SAME atomic Resource resize too; attempts/transfers remain
/// unchanged. The ordinary scratch witness retains the grown amount until
/// the installed driver actually retires it, including on failure or stop.
pub fn grow_task_execution_workspace(
  run : CapturedDAG,
  execution : TaskExecution,
  scratch : Int64,
  retained~ : Int64? = None,
) -> Result[Unit, @resources.LedgerIssue] {
  if !task_execution_matches(run, execution) {
    return Err(ForeignOwner)
  }
  if run.stopped || execution.disposed || execution.execution_settled {
    return Err(ClosedReservation)
  }
  if scratch < execution.scratch {
    return Err(InvalidCharge)
  }
  let (original_retained, capacity) = match
    @resources.reservation_capacity_amounts(run.ledger, execution.reservation) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retained = retained.unwrap_or(original_retained)
  if retained < original_retained {
    return Err(InvalidCharge)
  }
  let extra = scratch - execution.scratch
  if extra > 9223372036854775807L - capacity {
    return Err(InvalidCharge)
  }
  match
    @resources.grow_execution_reservation_capacity(
      run.ledger,
      execution.reservation,
      retained,
      capacity + extra,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  execution.scratch = scratch
  // The resource current callback may have stopped this same original. Its
  // grown reservation remains owned for cleanup; no constructor may follow.
  if run.stopped || execution.disposed || execution.execution_settled {
    Err(ClosedReservation)
  } else {
    Ok(())
  }
}

///|
/// A materializing constructor which grows this SAME task before committing
/// output keeps that physically funded retention through ordinary completion.
/// No caller-supplied quantity replaces the reservation. Managed and resident
/// executions retain their separate existing completion contracts.
pub fn retain_materializing_task_execution_capacity(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Result[Unit, @resources.LedgerIssue] {
  if !task_execution_matches(run, execution) {
    return Err(ForeignOwner)
  }
  if run.stopped ||
    execution.disposed ||
    execution.execution_settled ||
    execution.admitted_managed_inputs is Some(_) ||
    execution.resident is Some(_) ||
    execution.retained_bytes is None ||
    !@resources.reservation_open(execution.reservation) {
    return Err(ClosedReservation)
  }
  match
    @resources.reservation_capacity_amounts(run.ledger, execution.reservation) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  execution.retained_bytes = Some(fn() {
    if !task_execution_matches(run, execution) ||
      execution.disposed ||
      !@resources.reservation_open(execution.reservation) {
      return Err(Physical(ForeignOwner))
    }
    @resources.reservation_capacity_amounts(run.ledger, execution.reservation)
    .map(value => value.0)
    .map_err(issue => Physical(issue))
  })
  Ok(())
}

///|
/// Convert part of this task's existing retention reservation into one exact
/// auxiliary physical allocation. This is used for bounded retained metadata
/// that is distinct from the task's primary output allocation. Capacity must
/// have been present in the selected task envelope before execution started.
pub fn retain_task_execution_allocation(
  run : CapturedDAG,
  execution : TaskExecution,
  bytes : Int64,
) -> Result[TaskRetainedAllocation, @resources.LedgerIssue] {
  if !task_execution_matches(run, execution) {
    return Err(ForeignOwner)
  }
  if execution.disposed || !@resources.reservation_open(execution.reservation) {
    return Err(ClosedReservation)
  }
  match @resources.retain_allocation(run.ledger, execution.reservation, bytes) {
    Err(issue) => Err(issue)
    Ok(holding) => Ok({ owner: run, execution, holding, bytes, live: true, })
  }
}

///|
/// Idempotently release the exact auxiliary allocation. Releasing it does not
/// close the task, settle native execution, or revoke any other allocation.
/// The token remains releasable after task cleanup so a late Host cleanup
/// acknowledgement cannot strand ledger capacity.
pub fn release_task_execution_allocation(
  allocation : TaskRetainedAllocation,
) -> Result[Bool, @resources.LedgerIssue] {
  if !allocation.live {
    return Ok(false)
  }
  match
    @resources.release_allocation(allocation.owner.ledger, allocation.holding) {
    Err(issue) => Err(issue)
    Ok(_) => {
      allocation.live = false
      Ok(true)
    }
  }
}

///|
pub fn task_execution_allocation_available(
  allocation : TaskRetainedAllocation,
) -> Bool {
  allocation.live &&
  @resources.holding_available(allocation.owner.ledger, allocation.holding)
}

///|
/// Acknowledgement is supplied by the installed trusted transport, not by
/// ordinary selection. False retains cleanup responsibility and all capacity.
pub fn settle_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
  confirmed : Bool,
) -> Result[Unit, @resources.LedgerIssue] {
  if task_execution_retired(run, execution) {
    return Ok(())
  }
  if !task_execution_matches(run, execution) {
    return Err(ForeignOwner)
  }
  if execution.execution_settled {
    return Ok(())
  }
  if !confirmed {
    return @resources.mark_cleanup_pending(run.ledger, execution.reservation)
  }
  // Actual execution stop releases native capacity. An independently owned
  // file/provisional output can still require retention after disposal.
  let result = @resources.settle_execution_reservation(
    run.ledger,
    execution.reservation,
    remaining_execution=if execution.disposed &&
      task_execution_scratch_released(execution) {
      0L
    } else {
      execution.scratch
    },
  )
  match result {
    Err(issue) => Err(issue)
    Ok(_) => {
      execution.execution_settled = true
      if execution.resident is Some(resource) {
        return_resident_inputs(resource.inputs) |> ignore
      }
      task_execution_settled(execution)
      if execution.disposed {
        release_task_execution(run, execution) |> ignore
      }
      Ok(())
    }
  }
}

///|
/// Verification, result holding and successful DAG completion are one boundary.
/// No success is exposed if the implementation cannot supply its owned output.
fn complete_materialized_execution(
  run : CapturedDAG,
  execution : TaskExecution,
  finish : () -> Result[@execution.CompletedOutput, RunIssue],
) -> Result[Unit, RunIssue] {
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
    !numeric_reductions_ready_for_completion(
      execution.numeric.length(),
      execution.numeric_sealed,
    ) {
    return Err(Physical(InvalidCharge))
  }
  if execution.resident is Some(resource) {
    guard resource.pending is Some(pending) &&
      pending.committed &&
      resident_environment_available(run, pending.environment) else {
      return Err(NotReady)
    }
  }
  match task_execution_ready(execution) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let retained_bytes = match execution.retained_bytes.unwrap()() {
    Ok(bytes) => bytes
    Err(issue) => return Err(issue)
  }
  let holding = match
    @resources.retain_allocation(
      run.ledger,
      execution.reservation,
      retained_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  execution.retained_bytes = None
  match finish() {
    Ok(output) => {
      let completed = match
        validate_materialized_task_output(
          run,
          task,
          output,
          holding,
          ForeignCandidate,
        ) {
        Err(issue) => Err(issue)
        Ok(_) => {
          let binding = match execution.resident {
            Some(resource) =>
              match resource.pending {
                Some(pending) =>
                  bind_resident_output(run, task, pending, output)
                None => Ok(())
              }
            None => Ok(())
          }
          match binding {
            Err(issue) => Err(issue)
            Ok(_) =>
              commit_materialized_task_output(
                run,
                task,
                output,
                holding,
                ForeignCandidate,
                execution.reservation,
                retained_bytes,
                task_output_remaining_scratch(execution),
              )
          }
        }
      }
      match completed {
        Err(issue) => {
          execution.failed_holding = Some(holding)
          fail_captured_task(run, task, issue)
          return Err(issue)
        }
        Ok(_) => ()
      }
      run.running = None
      Ok(())
    }
    Err(issue) => {
      execution.failed_holding = Some(holding)
      fail_captured_task(run, task, issue)
      Err(issue)
    }
  }
}

///|
/// Complete a materializing execution from its exact admitted output. This is
/// the migration target for in-memory implementations: the implementation no
/// longer owns a separate finish or publication success path.
pub fn complete_materializing_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
  output : @execution.CompletedOutput,
) -> Result[Unit, RunIssue] {
  complete_materialized_execution(run, execution, fn() { Ok(output) })
}

///|
/// Complete a materializing execution whose physical verifier can establish
/// the output only after the common holding has been admitted. The callback
/// has no publication authority and is not retained by the execution.
pub fn complete_deferred_materializing_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
  materialize : () -> Result[@execution.CompletedOutput, RunIssue],
) -> Result[Unit, RunIssue] {
  complete_materialized_execution(run, execution, materialize)
}

///|
/// Record the running attempt's computation failure as the task's primary
/// failure. A foreign or no longer running execution records nothing.
pub fn fail_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
  issue : RunIssue,
) -> Bool {
  guard run.running is Some((task, active)) &&
    physical_equal(active, execution) &&
    task_execution_matches(run, execution) else {
    return false
  }
  fail_captured_task(run, task, issue)
  true
}

///|
pub fn close_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Unit {
  if !task_execution_matches(run, execution) || execution.disposed {
    return
  }
  if run.running is Some((_, active)) && physical_equal(active, execution) {
    stop_captured_dag(run)
  }
  execution.disposed = true
  for pending in execution.numeric_pending {
    @numeric.close_reduction(pending.state)
    pending.closed = true
  }
  execution.numeric_pending.clear()
  execution.retained_bytes = None
  task_execution_dispose(execution)
  close_captured_task_output(run, execution.task)
  if execution.execution_settled {
    release_task_execution(run, execution) |> ignore
  }
}

///|
/// Private finalization only after disposal AND actual execution settlement.
/// Completed descendant holdings and already consumed transfer stay intact.
// Keep an accounting refusal with its existing owner even when the initiating
// close/settled API returns Unit. Checking fences only synchronous reentry;
// successful holding stages remain recorded by their consumed original fields.
priv enum CleanupObservation {
  CleanupReady
  CleanupChecking
  CleanupRefused(@resources.LedgerIssue)
}

///|
fn release_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Result[Bool, @resources.LedgerIssue] {
  let previous = execution.cleanup_observation
  match previous {
    CleanupChecking => return Ok(false)
    CleanupReady | CleanupRefused(_) => ()
  }
  execution.cleanup_observation = CleanupChecking
  let observed = release_task_execution_owned(run, execution)
  // Preserve the last accounting refusal until this original actually retires;
  // a later physical-pending observation does not erase that diagnosis.
  let result = match (observed, previous) {
    (Ok(false), CleanupRefused(issue)) => Err(issue)
    _ => observed
  }
  execution.cleanup_observation = match result {
    Err(issue) => CleanupRefused(issue)
    Ok(true) => CleanupReady
    Ok(false) => previous
  }
  result
}

///|
fn release_task_execution_owned(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Result[Bool, @resources.LedgerIssue] {
  if !execution.execution_settled || !task_execution_matches(run, execution) {
    return Ok(false)
  }
  if !execution.disposed {
    // A successful output owns its separate holding. Late provider cleanup
    // may now witness scratch retirement without revoking that output or
    // acknowledging its retention. The existing cleanup latch fences reentry.
    if !task_done(run, execution.task) {
      return Ok(false)
    }
    let scratch_released = task_execution_scratch_released(execution)
    if !task_execution_matches(run, execution) {
      return Ok(execution.hooks is None)
    }
    if scratch_released && @resources.reservation_open(execution.reservation) {
      match
        @resources.settle_execution_reservation(
          run.ledger,
          execution.reservation,
          remaining_execution=0L,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
    }
    // Output/holding/hooks remain with their original owner. This is never
    // the full cleanup acknowledgement while that output is still live.
    return Ok(false)
  }
  let scratch_released = task_execution_scratch_released(execution)
  // Installed predicates and Common currentness may reenter cleanup. Never
  // read retired hooks or clear a successor slot after one of those calls.
  if !task_execution_matches(run, execution) {
    return Ok(execution.hooks is None)
  }
  let retention_released = if scratch_released {
    task_execution_retention_released(execution)
  } else {
    false
  }
  if !task_execution_matches(run, execution) {
    return Ok(execution.hooks is None)
  }
  if !scratch_released || !retention_released {
    // A partial scratch settlement is still fallible accounting, not a
    // physical acknowledgement. Keep the same task for the next observation.
    if @resources.reservation_open(execution.reservation) {
      match
        @resources.settle_execution_reservation(
          run.ledger,
          execution.reservation,
          remaining_execution=if scratch_released {
            0L
          } else {
            execution.scratch
          },
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
    }
    return Ok(false)
  }
  if execution.failed_holding is Some(holding) {
    let released = @resources.release_allocation(run.ledger, holding)
    if !task_execution_matches(run, execution) {
      return Ok(execution.hooks is None)
    }
    match released {
      Err(issue) => return Err(issue)
      Ok(_) => execution.failed_holding = None
    }
  }
  if @resources.reservation_open(execution.reservation) {
    let settled = @resources.settle_reservation(
      run.ledger,
      execution.reservation,
    )
    if !task_execution_matches(run, execution) {
      return Ok(execution.hooks is None)
    }
    match settled {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  // Our revoked output may own another holding. Legitimate descendant pins
  // remain with the retention owner; a refused release owed now is not ACK.
  match release_captured_task_retention(run, execution.task) {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(false)
    Ok(true) => ()
  }
  captured_cleanup_confirmed(run, execution)
  run.executions[execution.task] = None
  let hooks = execution.hooks.unwrap()
  execution.hooks = None
  execution.resident = None
  execution.admitted_managed_inputs = None
  task_execution_released(hooks)
  collect_captured_retention(run)
  Ok(true)
}

///|
/// Poll original cleanup facts after disposal, or only witnessed scratch of
/// an already settled successful task while its output remains live. False
/// retains output/holding custody; no consumed transfer or work is refunded.
pub fn refresh_task_execution_cleanup(
  run : CapturedDAG,
  execution : TaskExecution,
) -> Result[Bool, @resources.LedgerIssue] {
  if task_execution_retired(run, execution) {
    return Ok(true)
  }
  if !task_execution_matches(run, execution) {
    return Err(ForeignOwner)
  }
  if !execution.disposed &&
    (!execution.execution_settled || !task_done(run, execution.task)) {
    return Err(InvalidCharge)
  }
  release_task_execution(run, execution)
}

///|
/// Retire one closed execution using the installed Site's stop observation.
/// A later cleanup turn only checks its still-held scratch and output.
pub fn reclaim_closed_task_execution(
  run : CapturedDAG,
  execution : TaskExecution,
  observe_stopped : () -> Bool,
) -> Result[Bool, @resources.LedgerIssue] {
  if !physical_equal(execution.owner, run.offer_owner) {
    return Err(ForeignOwner)
  }
  if !execution.disposed {
    return Err(InvalidCharge)
  }
  if execution.execution_settled {
    return refresh_task_execution_cleanup(run, execution)
  }
  let stopped = observe_stopped()
  if execution.execution_settled {
    return refresh_task_execution_cleanup(run, execution)
  }
  if !stopped {
    return Ok(false)
  }
  settle_task_execution(run, execution, true).map(_ => execution.hooks is None)
}
