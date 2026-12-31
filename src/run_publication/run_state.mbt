///|
/// Public diagnostic when a Run stops before it can publish a Result.
pub fn unpublished_run_diagnostic() -> (String, String) {
  ("ACTQL_E_UNPUBLISHED_RUN", "Run ended before publication")
}

///|
/// Immutable Run outcome. Current Result availability is validated separately
/// and never changes a terminal outcome.
#derive(Eq, Debug)
pub(all) enum RunOutcomeStatus {
  Preparing
  Running
  WaitingCheckpoint
  Resuming
  NeedsReconciliation
  Succeeded
  Failed
  Cancelled
}

///|
fn read_run_outcome_status(value : String) -> RunOutcomeStatus? {
  match value {
    "preparing" => Some(Preparing)
    "running" => Some(Running)
    "waiting_checkpoint" => Some(WaitingCheckpoint)
    "resuming" => Some(Resuming)
    "needs_reconciliation" => Some(NeedsReconciliation)
    "succeeded" => Some(Succeeded)
    "failed" => Some(Failed)
    "cancelled" => Some(Cancelled)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum ResultAvailabilityState {
  Available
  Unavailable
  Unknown
}

///|
#derive(Eq, Debug)
pub(all) enum ResultAvailabilityReason {
  ConfirmedPresent
  RetentionExpired
  Deleted
  PolicyUnavailable
  IntegrityFailed
  NotPublished
  StoreQueryFailed
  ClockUncertain
  VerificationPending
}

///|
#derive(Eq, Debug)
pub(all) struct ResultAvailability {
  name : String
  state : ResultAvailabilityState
  reason : ResultAvailabilityReason
}

///|
/// The identity of an action is fixed independently of later authorization or
/// I/O. ReadResult is only an instruction to perform a separate authorized
/// read, not read authority itself.
#derive(Eq, Debug)
pub(all) enum RunNextAction {
  ResolveCheckpoint
  Reconcile
  ReconcileRun
  ReadResult(Array[String])
  RefreshAvailability(Array[String])
  NoAction
}

///|
#derive(Eq, Debug)
pub(all) enum RunStateIssue {
  InvalidResultName(String)
  DuplicateDeclaredResult(String)
  DuplicateAvailability(String)
  MissingAvailability(String)
  ForeignAvailability(String)
  AvailabilityReasonMismatch(String)
  AggregateMismatch
  CheckpointMismatch
  ActionStatusMismatch
  EmptyActionResults
  DuplicateActionResult(String)
  UnknownActionResult(String)
  ResultNotAvailable(String)
  ResultNotUnknown(String)
  InvalidRunId
  InvalidObservationTime(String)
  EffectSetMismatch
  Encoding
}

///|
fn canonical_result_name(name : String) -> Bool {
  if name.is_empty() {
    return false
  }
  match @canonical.normalize_nfc_lf(name) {
    Ok(value) => value == name
    Err(_) => false
  }
}

///|
fn reason_matches(
  state : ResultAvailabilityState,
  reason : ResultAvailabilityReason,
) -> Bool {
  match (state, reason) {
    (Available, ConfirmedPresent) => true
    (
      Unavailable,
      RetentionExpired
      | Deleted
      | PolicyUnavailable
      | IntegrityFailed
      | NotPublished,
    ) => true
    (Unknown, StoreQueryFailed | ClockUncertain | VerificationPending) => true
    _ => false
  }
}

///|
fn availability_state(
  observations : Array[ResultAvailability],
  name : String,
) -> ResultAvailabilityState? {
  for observation in observations {
    if observation.name == name {
      return Some(observation.state)
    }
  }
  None
}

///|
fn validate_targets(
  targets : Array[String],
  declared : Array[String],
  observations : Array[ResultAvailability],
  expected : ResultAvailabilityState,
) -> Result[Unit, RunStateIssue] {
  if targets.is_empty() {
    return Err(EmptyActionResults)
  }
  let seen : Array[String] = []
  for name in targets {
    if seen.contains(name) {
      return Err(DuplicateActionResult(name))
    }
    seen.push(name)
    if !declared.contains(name) {
      return Err(UnknownActionResult(name))
    }
    match availability_state(observations, name) {
      Some(state) if state == expected => ()
      Some(_) if expected == Available => return Err(ResultNotAvailable(name))
      Some(_) => return Err(ResultNotUnknown(name))
      None => return Err(MissingAvailability(name))
    }
  }
  Ok(())
}

///|
/// Validate the portable semantic projection of actql-run-state/0.1.
///
/// JSON Schema validates the closed wire shape. This function owns relations
/// between dynamic Result names, per-Result observations, their aggregate and
/// the action selected for the immutable Run outcome.
pub fn validate_run_state(
  status : RunOutcomeStatus,
  declared_results : Array[String],
  observations : Array[ResultAvailability],
  result_available : Bool,
  action : RunNextAction,
  has_checkpoint : Bool,
) -> Result[Unit, RunStateIssue] {
  let declared_seen : Array[String] = []
  for name in declared_results {
    if !canonical_result_name(name) {
      return Err(InvalidResultName(name))
    }
    if declared_seen.contains(name) {
      return Err(DuplicateDeclaredResult(name))
    }
    declared_seen.push(name)
  }
  let observed_seen : Array[String] = []
  for observation in observations {
    if observed_seen.contains(observation.name) {
      return Err(DuplicateAvailability(observation.name))
    }
    observed_seen.push(observation.name)
    if !declared_results.contains(observation.name) {
      return Err(ForeignAvailability(observation.name))
    }
    if !reason_matches(observation.state, observation.reason) {
      return Err(AvailabilityReasonMismatch(observation.name))
    }
  }
  for name in declared_results {
    if !observed_seen.contains(name) {
      return Err(MissingAvailability(name))
    }
  }
  let all_available = !observations.is_empty() &&
    observations.all(observation => observation.state == Available)
  if result_available != all_available {
    return Err(AggregateMismatch)
  }
  match status {
    WaitingCheckpoint => {
      if !has_checkpoint {
        return Err(CheckpointMismatch)
      }
      if action is ResolveCheckpoint {
        return Ok(())
      }
      Err(ActionStatusMismatch)
    }
    NeedsReconciliation => {
      if has_checkpoint {
        return Err(CheckpointMismatch)
      }
      if action is Reconcile || action is ReconcileRun {
        return Ok(())
      }
      Err(ActionStatusMismatch)
    }
    Succeeded => {
      if has_checkpoint {
        return Err(CheckpointMismatch)
      }
      match action {
        ReadResult(targets) =>
          validate_targets(targets, declared_results, observations, Available)
        RefreshAvailability(targets) =>
          validate_targets(targets, declared_results, observations, Unknown)
        NoAction => Ok(())
        _ => Err(ActionStatusMismatch)
      }
    }
    _ => {
      if has_checkpoint {
        return Err(CheckpointMismatch)
      }
      if action is NoAction {
        return Ok(())
      }
      Err(ActionStatusMismatch)
    }
  }
}

///|
fn availability_state_text(state : ResultAvailabilityState) -> String {
  match state {
    Available => "available"
    Unavailable => "unavailable"
    Unknown => "unknown"
  }
}

///|
fn availability_reason_text(reason : ResultAvailabilityReason) -> String {
  match reason {
    ConfirmedPresent => "confirmed_present"
    RetentionExpired => "retention_expired"
    Deleted => "deleted"
    PolicyUnavailable => "policy_unavailable"
    IntegrityFailed => "integrity_failed"
    NotPublished => "not_published"
    StoreQueryFailed => "store_query_failed"
    ClockUncertain => "clock_uncertain"
    VerificationPending => "verification_pending"
  }
}

///|
fn action_for_succeeded_run(
  observations : Array[ResultAvailability],
) -> RunNextAction {
  let unknown : Array[String] = []
  let available : Array[String] = []
  for observation in observations {
    match observation.state {
      Unknown => unknown.push(observation.name)
      Available => available.push(observation.name)
      Unavailable => ()
    }
  }
  if !unknown.is_empty() {
    RefreshAvailability(unknown)
  } else if !available.is_empty() {
    ReadResult(available)
  } else {
    NoAction
  }
}

///|
/// Issue the canonical succeeded-Run state from exact Store observations.
/// The environment adapter observes storage and policy facts; this portable
/// owner fixes the aggregate and the only state-consistent next action.
pub fn issue_succeeded_run_state(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  observations : Array[ResultAvailability],
  observed_at : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunStateIssue] {
  issue_succeeded_run_state_view(
    run_id,
    updated_at,
    declared_results[:],
    observations,
    observed_at[:],
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn issue_succeeded_run_state_view(
  run_id : String,
  updated_at : String,
  declared_results : ArrayView[String],
  observations : Array[ResultAvailability],
  observed_at : ArrayView[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunStateIssue] {
  if run_id.is_empty() {
    return Err(InvalidRunId)
  }
  if observations.length() != observed_at.length() ||
    !valid_timestamp(updated_at) {
    return Err(InvalidObservationTime("run"))
  }
  for index, timestamp in observed_at {
    if !valid_timestamp(timestamp) {
      return Err(InvalidObservationTime(observations[index].name))
    }
  }
  let ordered = observations.copy()
  ordered.sort_by((left, right) => {
    @canonical.compare_utf16(left.name, right.name)
  })
  let times : Array[String] = []
  for item in ordered {
    let mut found = false
    for index, original in observations {
      if original.name == item.name {
        times.push(observed_at[index])
        found = true
      }
    }
    if !found {
      return Err(MissingAvailability(item.name))
    }
  }
  let declared = Array::makei(declared_results.length(), index => {
    declared_results[index]
  })
  declared.sort_by(@canonical.compare_utf16)
  let action = action_for_succeeded_run(ordered)
  let all_available = !ordered.is_empty() &&
    ordered.all(item => item.state == Available)
  match
    validate_run_state(
      Succeeded,
      declared,
      ordered,
      all_available,
      action,
      false,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "next_action")
    @encode.begin_object(writer)
    @encode.key(writer, "kind")
    match action {
      ReadResult(results) => {
        @encode.string_value(writer, "read_result")
        @encode.key(writer, "results")
        @encode.begin_array(writer)
        for result in results {
          @encode.string_value(writer, result)
        }
        @encode.end_array(writer)
      }
      RefreshAvailability(results) => {
        @encode.string_value(writer, "refresh_availability")
        @encode.key(writer, "results")
        @encode.begin_array(writer)
        for result in results {
          @encode.string_value(writer, result)
        }
        @encode.end_array(writer)
      }
      NoAction => @encode.string_value(writer, "none")
      _ => return Err(ActionStatusMismatch)
    }
    @encode.end_object(writer)
    @encode.key(writer, "result_availability")
    @encode.begin_object(writer)
    for index, observation in ordered {
      @encode.key(writer, observation.name)
      @encode.begin_object(writer)
      @encode.key(writer, "observed_at")
      @encode.string_value(writer, times[index])
      @encode.key(writer, "reason")
      @encode.string_value(writer, availability_reason_text(observation.reason))
      @encode.key(writer, "state")
      @encode.string_value(writer, availability_state_text(observation.state))
      @encode.end_object(writer)
    }
    @encode.end_object(writer)
    @encode.key(writer, "result_available")
    @encode.bool_value(writer, all_available)
    @encode.key(writer, "run_id")
    @encode.string_value(writer, run_id)
    @encode.key(writer, "status")
    @encode.string_value(writer, "succeeded")
    @encode.key(writer, "updated_at")
    @encode.string_value(writer, updated_at)
    @encode.key(writer, "version")
    @encode.string_value(writer, run_state_wire_version)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Portable string boundary used by environment adapters. State and reason
/// tokens are decoded here so adapters cannot own a second relation table.
pub fn issue_succeeded_run_state_wire(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  names : Array[String],
  states : Array[String],
  reasons : Array[String],
  observed_at : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunStateIssue] {
  issue_succeeded_run_state_wire_view(
    run_id,
    updated_at,
    declared_results[:],
    names[:],
    states[:],
    reasons[:],
    observed_at[:],
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn issue_succeeded_run_state_wire_view(
  run_id : String,
  updated_at : String,
  declared_results : ArrayView[String],
  names : ArrayView[String],
  states : ArrayView[String],
  reasons : ArrayView[String],
  observed_at : ArrayView[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunStateIssue] {
  if names.length() != states.length() ||
    names.length() != reasons.length() ||
    names.length() != observed_at.length() {
    return Err(MissingAvailability("observation"))
  }
  let observations : Array[ResultAvailability] = []
  for index, name in names {
    let state = match states[index] {
      "available" => Available
      "unavailable" => Unavailable
      "unknown" => Unknown
      _ => return Err(AvailabilityReasonMismatch(name))
    }
    let reason = match reasons[index] {
      "confirmed_present" => ConfirmedPresent
      "retention_expired" => RetentionExpired
      "deleted" => Deleted
      "policy_unavailable" => PolicyUnavailable
      "integrity_failed" => IntegrityFailed
      "not_published" => NotPublished
      "store_query_failed" => StoreQueryFailed
      "clock_uncertain" => ClockUncertain
      "verification_pending" => VerificationPending
      _ => return Err(AvailabilityReasonMismatch(name))
    }
    observations.push({ name, state, reason, })
  }
  issue_succeeded_run_state_view(
    run_id, updated_at, declared_results, observations, observed_at, max_wire_bytes,
    max_nodes, max_depth,
  )
}

///|
/// Project a Run before its publication index is committed. The caller
/// supplies the durable dispatch claim, a confirmed pre-dispatch failure and
/// the checked Result inventory; this owner chooses the phase, availability
/// and action. Loss of worker observation after a reservation does not prove
/// Run failure. Unknown execution uses Run reconciliation, never an invented
/// Effect inventory. Reconciliation itself does not authorize a new dispatch.
pub fn issue_effect_free_unpublished_run_state_wire(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  dispatch_reserved : Bool,
  pre_dispatch_failure_confirmed : Bool,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  cancelled_before_start~ : Bool = false,
  observed_terminal_outcome~ : RunOutcomeStatus? = None,
  execution_unknown~ : Bool = false,
  failure_code~ : String? = None,
  failure_message~ : String? = None,
) -> Result[String, RunStateIssue] {
  issue_unpublished_computation_run_state_wire(
    run_id,
    updated_at,
    declared_results,
    dispatch_reserved,
    pre_dispatch_failure_confirmed,
    max_wire_bytes,
    max_nodes,
    max_depth,
    cancelled_before_start~,
    observed_terminal_outcome~,
    execution_unknown~,
    failure_code~,
    failure_message~,
  )
}

///|
/// The same unpublished Run law before an Effect Checkpoint exists. The
/// typed Host caller binds the original Effect Run and computation facts;
/// this writer issues no Effect outcome, approval, publication or cleanup ACK.
pub fn issue_pre_checkpoint_unpublished_run_state_wire(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  dispatch_reserved : Bool,
  pre_dispatch_failure_confirmed : Bool,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  cancelled_before_start~ : Bool = false,
  observed_terminal_outcome~ : RunOutcomeStatus? = None,
  execution_unknown~ : Bool = false,
  effect_authorization_expired~ : Bool = false,
  publication_failure~ : (String, String)? = None,
) -> Result[String, RunStateIssue] {
  issue_unpublished_computation_run_state_wire(
    run_id,
    updated_at,
    declared_results,
    dispatch_reserved,
    pre_dispatch_failure_confirmed,
    max_wire_bytes,
    max_nodes,
    max_depth,
    cancelled_before_start~,
    observed_terminal_outcome~,
    execution_unknown~,
    failure_code=if effect_authorization_expired {
      Some("ACTQL_E_EFFECT_RUN_EXPIRED")
    } else {
      publication_failure.map(failure => failure.0)
    },
    failure_message=if effect_authorization_expired {
      Some("Effect authorization expired before first dispatch")
    } else {
      publication_failure.map(failure => failure.1)
    },
  )
}

///|
fn issue_unpublished_computation_run_state_wire(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  dispatch_reserved : Bool,
  pre_dispatch_failure_confirmed : Bool,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  cancelled_before_start~ : Bool = false,
  observed_terminal_outcome~ : RunOutcomeStatus? = None,
  execution_unknown~ : Bool = false,
  failure_code~ : String? = None,
  failure_message~ : String? = None,
) -> Result[String, RunStateIssue] {
  match validate_unpublished_run_identity(run_id, updated_at) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if pre_dispatch_failure_confirmed && !dispatch_reserved {
    return Err(ActionStatusMismatch)
  }
  if execution_unknown &&
    (
      !dispatch_reserved ||
      pre_dispatch_failure_confirmed ||
      cancelled_before_start ||
      observed_terminal_outcome is Some(_)
    ) {
    return Err(ActionStatusMismatch)
  }
  if observed_terminal_outcome is Some(outcome) {
    if !dispatch_reserved ||
      (
        outcome != RunOutcomeStatus::Failed &&
        outcome != RunOutcomeStatus::Cancelled
      ) {
      return Err(ActionStatusMismatch)
    }
  }
  let status = if observed_terminal_outcome is Some(outcome) {
    outcome
  } else if cancelled_before_start && !pre_dispatch_failure_confirmed {
    RunOutcomeStatus::Cancelled
  } else if !dispatch_reserved {
    RunOutcomeStatus::Preparing
  } else if pre_dispatch_failure_confirmed {
    RunOutcomeStatus::Failed
  } else if execution_unknown {
    RunOutcomeStatus::NeedsReconciliation
  } else {
    RunOutcomeStatus::Running
  }
  issue_determined_unpublished_run_state_wire(
    run_id,
    updated_at,
    declared_results,
    status,
    if execution_unknown {
      ReconcileRun
    } else {
      NoAction
    },
    max_wire_bytes,
    max_nodes,
    max_depth,
    failure_code~,
    failure_message~,
  )
}

///|
fn validate_unpublished_run_identity(
  run_id : String,
  updated_at : String,
) -> Result[Unit, RunStateIssue] {
  if run_id.is_empty() {
    return Err(InvalidRunId)
  }
  if !valid_timestamp(updated_at) {
    return Err(InvalidObservationTime("run"))
  }
  Ok(())
}

///|
/// Project the original Host's confirmed refusal before dispatch reservation.
pub fn issue_confirmed_dispatch_barrier_failure_run_state_wire(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunStateIssue] {
  validate_unpublished_run_identity(run_id, updated_at).bind(_ => {
    issue_determined_unpublished_run_state_wire(
      run_id,
      updated_at,
      declared_results,
      Failed,
      NoAction,
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
  })
}

///|
/// Canonical DATA for a Run whose complete cancellation and lack of Result
/// publication have already been established by its original Host owner.
/// This function validates and encodes DATA only: it neither establishes those
/// premises nor changes Checkpoint, approval, dispatch, custody or cleanup.
pub fn issue_confirmed_cancelled_unpublished_run_state_wire(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunStateIssue] {
  match validate_unpublished_run_identity(run_id, updated_at) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  issue_determined_unpublished_run_state_wire(
    run_id,
    updated_at,
    declared_results,
    Cancelled,
    NoAction,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Use only with the original Host's dispatch, settlement and physical-stop
/// observations. This wire issues no availability or current authority.
pub fn issue_bound_model_http_failed_run_state_wire(
  definition : PublicationContract,
  failure : BoundModelHttpFailure,
  updated_at : String,
  declared_results : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunStateIssue] {
  guard definition.name == "run_definition" &&
    definition.identity == failure.run_definition_cid &&
    contract_string(definition, "run_id") is Some(run_id) else {
    return Err(InvalidRunId)
  }
  match validate_unpublished_run_identity(run_id, updated_at) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  issue_determined_unpublished_run_state_wire(
    run_id,
    updated_at,
    declared_results,
    Failed,
    NoAction,
    max_wire_bytes,
    max_nodes,
    max_depth,
    model_failure=Some(failure),
  )
}

///|
/// Measure the longest closed Model HTTP diagnostic emitted by this codec.
/// No provider response text or physical Model evidence enters this candidate.
pub fn measure_model_http_failed_run_state_wire(
  run_id : String,
  updated_at : String,
  names : Array[String],
) -> Result[String, RunStateIssue] {
  let exemplar : BoundModelHttpFailure = {
    run_definition_cid: "",
    attempt_cid: "",
    raw_cid: "",
    diagnostic: model_http_schema_invalid_diagnostic(),
  }
  issue_determined_unpublished_run_state_wire(
    run_id,
    updated_at,
    names,
    Failed,
    NoAction,
    65536,
    8192,
    64,
    model_failure=Some(exemplar),
  )
}

///|
fn unpublished_run_results(
  declared_results : Array[String],
) -> (Array[String], Array[ResultAvailability]) {
  let names = declared_results.copy()
  names.sort_by(@canonical.compare_utf16)
  let observations : Array[ResultAvailability] = []
  for name in names {
    observations.push({ name, state: Unavailable, reason: NotPublished, })
  }
  (names, observations)
}

///|
fn write_unpublished_run_result_availability(
  writer : @encode.Writer,
  names : Array[String],
  updated_at : String,
) -> Unit raise {
  @encode.key(writer, "result_availability")
  @encode.begin_object(writer)
  for name in names {
    @encode.key(writer, name)
    @encode.begin_object(writer)
    @encode.key(writer, "observed_at")
    @encode.string_value(writer, updated_at)
    @encode.key(writer, "reason")
    @encode.string_value(writer, "not_published")
    @encode.key(writer, "state")
    @encode.string_value(writer, "unavailable")
    @encode.end_object(writer)
  }
  @encode.end_object(writer)
  @encode.key(writer, "result_available")
  @encode.bool_value(writer, false)
}

///|
fn issue_determined_unpublished_run_state_wire(
  run_id : String,
  updated_at : String,
  declared_results : Array[String],
  status : RunOutcomeStatus,
  action : RunNextAction,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  model_failure~ : BoundModelHttpFailure? = None,
  failure_code~ : String? = None,
  failure_message~ : String? = None,
) -> Result[String, RunStateIssue] {
  let (names, observations) = unpublished_run_results(declared_results)
  match validate_run_state(status, names, observations, false, action, false) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "next_action")
    @encode.begin_object(writer)
    @encode.key(writer, "kind")
    @encode.string_value(
      writer,
      if action is ReconcileRun {
        "reconcile_run"
      } else {
        "none"
      },
    )
    if action is ReconcileRun {
      @encode.key(writer, "reason")
      @encode.string_value(writer, "execution_unknown")
    }
    @encode.end_object(writer)
    write_unpublished_run_result_availability(writer, names, updated_at)
    @encode.key(writer, "run_id")
    @encode.string_value(writer, run_id)
    @encode.key(writer, "status")
    @encode.string_value(
      writer,
      match status {
        RunOutcomeStatus::Preparing => "preparing"
        RunOutcomeStatus::Running => "running"
        RunOutcomeStatus::NeedsReconciliation => "needs_reconciliation"
        RunOutcomeStatus::Failed => "failed"
        RunOutcomeStatus::Cancelled => "cancelled"
        _ => return Err(Encoding)
      },
    )
    if status is RunOutcomeStatus::Failed {
      let (code, message) = match model_failure {
        Some(original) => original.diagnostic
        None => {
          let (code, message) = unpublished_run_diagnostic()
          (failure_code.unwrap_or(code), failure_message.unwrap_or(message))
        }
      }
      @encode.key(writer, "terminal_error")
      @encode.begin_object(writer)
      @encode.key(writer, "code")
      @encode.string_value(writer, code)
      @encode.key(writer, "message")
      @encode.string_value(writer, message)
      @encode.end_object(writer)
    }
    @encode.key(writer, "updated_at")
    @encode.string_value(writer, updated_at)
    @encode.key(writer, "version")
    @encode.string_value(writer, run_state_wire_version)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// An independent, revisioned physical-control observation. Request acceptance
/// alone is never stop evidence; missing workers and elapsed time are not
/// inputs. A confirmed unstarted Run is stopped only after cancellation has
/// durably excluded any later start claim.
pub fn issue_run_control_observation_wire(
  revision : Int32,
  cancellation_requested : Bool,
  physically_unstarted : Bool,
  pre_dispatch_failure_confirmed : Bool,
  physical_close_confirmed : Bool,
) -> Result[String, RunStateIssue] {
  let facts : RunControlFacts = {
    revision,
    cancellation_requested,
    physically_unstarted,
    pre_dispatch_failure_confirmed,
    physical_close_confirmed,
  }
  facts
  .value()
  .bind(value => {
    Ok(@json.stringify_value(value, 1024, 16, 4)) catch {
      _ => Err(Encoding)
    }
  })
}
