///|
priv enum ModelSlotFailure {
  ProviderFailure(ModelProviderFailure)
  TokenBudgetExceeded
}

///|
fn ModelSlotFailure::execution_issue(self : Self) -> ModelExecutionIssue {
  match self {
    ProviderFailure(failure) => Provider(failure)
    TokenBudgetExceeded => Ledger(TokenLimit)
  }
}

///|
fn model_failure_outcome(failure : ModelProviderFailure) -> String? {
  match failure {
    RateLimit => Some("failed:rate_limit")
    Timeout => Some("failed:timeout")
    ProviderError => Some("failed:provider_error")
    Refusal => Some("failed:refusal")
    SchemaInvalid => Some("failed:schema_invalid")
    SafetyRejected => Some("failed:safety_rejected")
    Truncated => Some("failed:truncated")
    Cancelled => None
  }
}

///|
fn adopted_model_slot_outcome(slot : AdoptedModelSlot) -> String {
  match slot {
    Success(_) => "ok"
    NoResponseFailure(ProviderFailure(failure)) =>
      model_failure_outcome(failure).unwrap()
    NoResponseFailure(TokenBudgetExceeded) => "failed:budget_exceeded"
    UnresolvedUnknown => "result_unknown"
  }
}

///|
// A classified physical failure is adopted once. It is not an invented
// response, an authorization failure or an implicit retry instruction.
fn accept_failed_model_slot(
  state : ModelState,
  failure : ModelProviderFailure,
) -> @bounded.KernelStep[ModelCaptureBundle, ModelExecutionIssue] {
  guard model_failure_outcome(failure) is Some(outcome) else {
    return @bounded.Failed(Provider(failure), 1, 1)
  }
  if state.attempts.get(state.progress.slot) is Some(trace) {
    trace.category = "provider_failure"
    trace.failure = Some(outcome[7:].to_owned())
    trace.work = state.work
  }
  adopt_model_no_response_failure(state, ProviderFailure(failure), false)
}

///|
/// An entered response can exceed its token reservation after the ledger has
/// recorded the actuals. Keep the same Call for settlement before failing.
fn retain_model_response_budget_failure(
  state : ModelState,
  step : @bounded.KernelStep[ModelCaptureBundle, ModelExecutionIssue],
) -> @bounded.KernelStep[ModelCaptureBundle, ModelExecutionIssue] {
  guard step is @bounded.Failed(Ledger(TokenLimit), _, _) &&
    state.durable_calls &&
    state.progress.call is Some(call) &&
    call.usage_result is Some(Err(Ledger(TokenLimit))) &&
    call.raw_capture is Some(raw) &&
    raw.saved is Some(_) &&
    model_raw_capture_call_owned(call) &&
    @publication.model_raw_response_transport_facts(raw.response)
    is (status, true, _) &&
    @io.http_status_succeeded(status) else {
    return step
  }
  match retire_model_raw_usage_child(call) {
    Ok(_) => ()
    Err(issue) => return @bounded.Failed(issue, 1, 1)
  }
  if state.progress.phase is DecodePhysicalResponse(_, _, cursor) {
    cancel_model_response_decode(cursor)
  }
  state.progress.observing_response = false
  let failure = TokenBudgetExceeded
  finish_model_attempt_failure(state, failure.execution_issue())
  adopt_model_no_response_failure(state, failure, false)
}

///|
fn adopt_model_no_response_failure(
  state : ModelState,
  failure : ModelSlotFailure,
  restored : Bool,
) -> @bounded.KernelStep[ModelCaptureBundle, ModelExecutionIssue] {
  adopt_model_outcome(state, NoResponseFailure(failure))
  let unsettled = state.durable_calls && !restored
  if unsettled {
    state.progress.settlement = Some(state.progress.slot)
  }
  state.progress.slot += 1
  state.progress.phase = DispatchSlot
  if failure is TokenBudgetExceeded ||
    @infer.result_mode(@relation.prepared_infer_rows_owner(state.rows)) is Fail {
    if unsettled {
      // Keep the selected original frame through persistence and physical
      // retirement. The adopted slot already owns the first failure value.
      state.progress.phase = FailAfterSettlement
      return @bounded.Continue(1, 1)
    }
    if state.durable_calls {
      // A verified restored failure owns no new settlement, but it still
      // closes dispatch for every peer frame of this execution.
      state.stop_requested = true
    }
    return @bounded.Failed(failure.execution_issue(), 1, 1)
  }
  if state.progress.slot == @relation.prepared_infer_rows_count(state.rows) {
    complete_model_slots(state)
  } else {
    @bounded.Continue(1, 1)
  }
}

///|
fn complete_model_slots(
  state : ModelState,
) -> @bounded.KernelStep[ModelCaptureBundle, ModelExecutionIssue] {
  if order_model_window_outcomes(state) is Some(step) {
    return step
  }
  if state.durable_calls && state.progress.settlement is Some(_) {
    return @bounded.Continue(1, 1)
  }
  if !state.unknown_calls.is_empty() {
    return @bounded.Failed(UnknownCalls, 1, 1)
  }
  if state.source is RestoredSlots(read) {
    guard model_slot_replay_count(read) == Some(state.progress.slot) &&
      read.storage.bundle is Some(bundle) &&
      @publication.model_capture_bundle_count(bundle) == state.captures.length() else {
      return @bounded.Failed(OutputIdentity, 1, 1)
    }
  }
  let captures = match state.slot_window {
    Some(window) => {
      guard window.export_captures is Some(exported) &&
        exported.length() == state.captures.length() else {
        return @bounded.Failed(OutputIdentity, 1, 1)
      }
      // This is the already built logical DATA projection, not a sort or a
      // mutation of the original arrival-indexed nominal observations.
      window.export_captures = None
      exported
    }
    None => state.captures.copy()
  }
  @bounded.Complete(
    {
      task_cid: @environment.model_task_identity(state.task).2,
      fixed_request_cid: state.fixed_request_cid,
      captures,
    },
    1,
    1,
  )
}

///|
/// Outcome at a logical call position, including response-less failures. An
/// equal caller-authored bundle or CID cannot supply this owner observation.
pub fn verified_model_capture_outcome(
  capture : VerifiedModelCapture,
  slot : Int32,
) -> String? {
  if capture.released ||
    !capture.owner.state.accepted ||
    capture.owner.state.reclaimed {
    None
  } else {
    model_outcome_at(capture.owner.state, slot).map(adopted_model_slot_outcome)
  }
}
