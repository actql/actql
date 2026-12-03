///|
// Bind the actual configured Run definition, Account and original execution
// context. A program/Plan CID or another equal Values input is not this Run.
fn local_compute_control_authorized(
  host : LocalComputeHost,
  authorization : @authorization.DispatchAuthorization,
  current : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  operation : String,
) -> Bool {
  current.account_id() == host.plan.account_id &&
  tuple.principal == host.plan.tuple.principal &&
  tuple.connection == host.plan.tuple.connection &&
  tuple.resource == host.plan.tuple.resource &&
  tuple.operation == operation &&
  @authorization.dispatch_authorization_matches(
    authorization,
    current,
    tuple,
    Activation,
    @publication.publication_contract_identity(host.plan.definition),
    host.plan.execution_context_cid,
  )
}

///|
/// Core pre-work stop-on-entry only. This is not a negotiated public control
/// capability, durable receipt, Run start, task grant or Effect approval.
/// This configured Owner supplies its SAME original graph and run definition.
pub fn prepare_local_compute_task_control(
  host : LocalComputeHost,
  authorization : @authorization.DispatchAuthorization,
  current : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
) -> Result[Unit, @strategy.CapturedTaskControlIssue] {
  if !local_compute_control_authorized(
      host, authorization, current, tuple, "pause",
    ) {
    return Err(AuthorizationMismatch)
  }
  let hooks = match prepare_local_compute_task_boundaries(host) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        match issue {
          Resource(resource) => @strategy.Resource(resource)
          Stopped => @strategy.Stopped
          _ => @strategy.AlreadyStarted
        },
      )
  }
  @strategy.prepare_captured_task_control(
    local_compute_run(host),
    hooks,
    authorization,
    current,
    tuple,
    @publication.publication_contract_identity(host.plan.definition),
    host.plan.execution_context_cid,
  )
}

///|
/// Reuse the original task Owner's gate. Actual durable command admission,
/// immutable receipt/lookup and public capability remain a separate supplier.
pub fn command_local_compute_task_control(
  host : LocalComputeHost,
  expected_revision : Int32,
  command : @strategy.CapturedTaskControlCommand,
  authorization : @authorization.DispatchAuthorization,
  current : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
) -> Result[Unit, @strategy.CapturedTaskControlIssue] {
  if !local_compute_control_authorized(
      host,
      authorization,
      current,
      tuple,
      if command == @strategy.Pause {
        "pause"
      } else {
        "resume"
      },
    ) {
    return Err(AuthorizationMismatch)
  }
  let run = local_compute_run(host)
  guard @strategy.captured_task_boundary_hooks(run) is Some(hooks) else {
    return Err(NotPrepared)
  }
  @strategy.command_captured_task_control(
    run,
    hooks,
    expected_revision,
    command,
    authorization,
    current,
    tuple,
    @publication.publication_contract_identity(host.plan.definition),
    host.plan.execution_context_cid,
  )
}

///|
/// The original managed task routes. Physical adapters still own provider
/// calls, current checks and pauses. Only the three work phases spend quantum.
#derive(Eq, Debug)
pub(all) enum LocalManagedTaskPhase {
  StartTask
  FeedTask
  ExecuteTask
  PrepareTaskFinalization
  FinalizeTask
  CompleteTask
  ObserveTask
}

///|
pub fn select_local_managed_task_phase(
  completed~ : Bool,
  invoked~ : Bool,
  operations_bound~ : Bool,
  input_pending~ : Bool,
  progress_seen~ : Bool,
  progress_paused~ : Bool,
  progress_complete~ : Bool,
  finalization_invoked~ : Bool,
) -> LocalManagedTaskPhase {
  if completed {
    ObserveTask
  } else if !invoked {
    if operations_bound || progress_seen || finalization_invoked {
      ObserveTask
    } else {
      StartTask
    }
  } else if !operations_bound {
    ObserveTask
  } else if input_pending {
    FeedTask
  } else if progress_paused {
    ObserveTask
  } else {
    match (finalization_invoked, progress_complete) {
      (false, false) => ExecuteTask
      (false, true) => PrepareTaskFinalization
      (true, false) => FinalizeTask
      (true, true) => CompleteTask
    }
  }
}

///|
fn LocalManagedTaskPhase::order(self : LocalManagedTaskPhase) -> Int32 {
  match self {
    StartTask => 0
    FeedTask => 1
    ExecuteTask => 2
    PrepareTaskFinalization => 3
    FinalizeTask => 4
    CompleteTask => 5
    ObserveTask => 6
  }
}

///|
fn LocalManagedTaskPhase::spends_quantum(self : LocalManagedTaskPhase) -> Bool {
  match self {
    FeedTask | ExecuteTask | FinalizeTask => true
    _ => false
  }
}

///|
/// Advance distinct phases of the same original task within one original Read.
/// A repeated phase, a second quantum, an effect or any pause returns control
/// to the Host. Strict phase order bounds administrative work independently
/// of result size, and each delegated phase still checks its own authority.
pub fn advance_local_managed_task(
  next : () -> LocalManagedTaskPhase,
  advance : (LocalManagedTaskPhase) -> Int32,
  same_read : () -> Result[Bool, Int32],
) -> Int32 {
  let mut phase = next()
  let mut spent = false
  while true {
    let code = advance(phase)
    if code != 0 {
      return code
    }
    spent = spent || phase.spends_quantum()
    let following = next()
    if following.order() <= phase.order() ||
      (spent && following.spends_quantum()) {
      return 0
    }
    match same_read() {
      Err(code) => return code
      Ok(false) => return 0
      Ok(true) => phase = following
    }
  }
  0
}
