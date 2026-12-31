///|
struct ModelAttemptTrace {
  attempt : @publication.RunEvidenceValue
  call : @publication.RunEvidenceValue
  authority : @publication.RunEvidenceValue
  reservation : @resources.QuantityAmounts?
  mut input_tokens : Int64?
  mut output_tokens : Int64?
  mut category : String
  mut failure : String?
  mut work : Int32
  mut response_cid : String?
  mut output_cid : String?
  mut response_issuer : String?
  mut evidence : ModelAttemptEvidence?
}

///|
/// Issued from the physical owner's trace. Schema admission of a body alone
/// cannot construct this handle or supply proof of a dispatched attempt.
pub struct ModelAttemptEvidence {
  attempt : @publication.RunEvidenceValue
  accounting : @publication.RunEvidenceValue
  outcome : @publication.RunEvidenceValue
  authority : @publication.RunEvidenceValue
}

///|
fn start_model_attempt(
  state : ModelState,
  admission : @publication_host.ClientInferDispatchAdmission,
  call : @publication.RunEvidenceValue,
  request : ModelRequest,
) -> Result[ModelAttemptTrace, ModelExecutionIssue] {
  if state.durable_calls {
    guard state.prepared_call_set is Some(prepared) else {
      return Err(CallEntryRefused)
    }
    match prepared.send_admission {
      BeforeFirstEntry => {
        // A refusal already known before the first Entry must not create a
        // durable attempt. Recheck once after that Entry is acknowledged.
        if @publication_host.check_client_infer_dispatch_current(admission)
          is Err(issue) {
          return Err(Authorization(issue))
        }
        prepared.send_admission = FirstEntryAdmitted(admission)
      }
      FirstEntryAdmitted(original) | InvocationAdmitted(original) =>
        if !physical_equal(original, admission) {
          return Err(CallEntryRefused)
        }
    }
  } else if @publication_host.check_client_infer_dispatch_current(admission)
    is Err(issue) {
    return Err(Authorization(issue))
  }
  let authority = @publication_host.client_infer_dispatch_authority(admission)
  seal_model_call_attempt(
    request.slot_cid,
    @publication_host.client_infer_dispatch_run_cid(admission),
    @environment.model_task_identity(state.task).2,
    request.fixed_request_cid,
    @publication.run_evidence_value_identity(authority),
    @environment.model_task_connector(state.task),
  ).map(attempt => {
    attempt,
    call,
    authority,
    reservation: state.quantity_capacity.map(capacity => capacity.per_attempt),
    input_tokens: None,
    output_tokens: None,
    category: "result_unknown",
    failure: Some("result_unknown"),
    work: 0,
    response_cid: None,
    output_cid: None,
    response_issuer: None,
    evidence: None,
  })
}

///|
fn seal_model_call_attempt(
  slot_cid : String,
  definition_cid : String,
  task_cid : String,
  fixed_request_cid : String,
  authority_cid : String,
  provider : String,
) -> Result[@publication.RunEvidenceValue, ModelExecutionIssue] {
  try {
    let writer = @encode.writer(model_attempt_proof_codec_bytes, 256, 8)
    @encode.begin_object(writer)
    for
      (name, value) in [
        ("version", "actql-model-call-attempt/0.1"),
        ("slot_cid", slot_cid),
        ("run_definition_cid", definition_cid),
        ("model_task_cid", task_cid),
        ("fixed_request_cid", fixed_request_cid),
        ("authority_evidence_cid", authority_cid),
        ("provider_id", provider),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, value)
    }
    @encode.key(writer, "attempt")
    // This provider has no retry path; another Run has a distinct definition.
    @encode.number_value(writer, 1)
    @encode.end_object(writer)
    @publication.seal_run_evidence_value(
      "model_call_attempt",
      @encode.finish(writer),
      model_attempt_proof_codec_bytes,
      256,
      8,
    ).map_err(issue => InvocationEvidence(issue))
  } catch {
    _ => Err(OutputIdentity)
  }
}

///|
/// Address the original single-attempt Entry on a backend keyed by attempt
/// CID. The reconstructed locator does not prove presence, absence, or
/// permission to resend; those facts require the original Journal Read.
pub fn model_recovery_attempt(
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  authority_cid : String,
) -> Result[@publication.RunEvidenceValue, ModelExecutionIssue] {
  let (_, definition_cid, _) = @publication.model_invocation_scope_run(scope)
  guard @publication.valid_contract_cid(authority_cid) &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((id, task, fixed)) else {
    return Err(OutputIdentity)
  }
  seal_model_call_attempt(
    id,
    definition_cid,
    task,
    fixed,
    authority_cid,
    @publication.model_invocation_scope_boundary(scope).connection,
  )
}

///|
fn finish_model_attempt_failure(
  state : ModelState,
  issue : ModelExecutionIssue,
) -> Unit {
  guard state.attempts.get(state.progress.slot) is Some(trace) else { return }
  trace.work = state.work
  match issue {
    OutputIdentity => {
      trace.category = "contract_violation"
      trace.failure = Some("output_identity")
    }
    OutputValue => {
      trace.category = "contract_violation"
      trace.failure = Some("output_value")
    }
    Ledger(TokenLimit | CostLimit | DurationLimit) => {
      trace.category = "contract_violation"
      trace.failure = Some("budget_exceeded")
    }
    _ => ()
  }
}

///|
fn finish_model_attempt_stop(
  state : ModelState,
  reason : @bounded.StopReason,
) -> Unit {
  guard state.attempts.get(state.progress.slot) is Some(trace) else { return }
  trace.work = state.work
  trace.category = "cancelled"
  trace.failure = Some(
    match reason {
      @bounded.Cancelled => "cancelled"
      @bounded.Deadline => "deadline"
    },
  )
}

///|
fn emit_optional_usage(
  writer : @encode.Writer,
  value : Int64?,
) -> Unit raise @encode.EncodeFailure {
  match value {
    Some(value) => @encode.decimal_number_value(writer, value.to_string())
    None => @encode.null_value(writer)
  }
}

///|
fn saved_failure_report(
  state : ModelState,
  slot : Int32,
  trace : ModelAttemptTrace,
) -> @publication.ModelCaptureObservation? {
  // Adopting a failure moves the execution cursor past the slot. Use the
  // retained terminal Call and exact Attempt here, as no new Raw read or
  // physical response admission can occur at this boundary.
  guard trace.category == "provider_failure" &&
    model_physical_call_at(state, slot) is Some(call) &&
    !call.retired &&
    call.entry is Some(entry) &&
    entry.slot == slot &&
    entry.send_started &&
    physical_equal(entry.trace, trace) &&
    call.raw_capture is Some(raw) &&
    physical_equal(raw.call, call) &&
    raw.saved is Some(confirmation) else {
    return None
  }
  let (receipt, selected) = match call.terminal {
    Some(PhysicalSavedStructuredResponse(saved)) =>
      (saved.receipt, saved.observation)
    Some(PhysicalChatResponse(chat)) if chat.transport_eof &&
      @io.http_status_succeeded(chat.status) =>
      (chat.saved_raw, chat.failure_observation)
    _ => return None
  }
  guard physical_equal(receipt.original, raw) &&
    physical_equal(receipt, confirmation) &&
    selected is Some(observation) &&
    observation.raw_response_artifact_cid is Some(_) &&
    observation.response_profile_cid is Some(_) else {
    return None
  }
  Some(observation)
}

///|
fn emit_saved_failure_report(
  observation : @publication.ModelCaptureObservation,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, "reported_response")
  @encode.begin_object(writer)
  for
    (name, value) in [
      (
        "raw_response_artifact_cid",
        observation.raw_response_artifact_cid.unwrap(),
      ),
      ("response_profile_cid", observation.response_profile_cid.unwrap()),
      ("observed_at", observation.observed_at),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, value)
  }
  for
    (name, value) in [
      ("provider_reported_model_id", observation.provider_model),
      ("provider_request_id", observation.provider_request_id),
      ("finish_reason", observation.provider_finish_reason),
    ] {
    if value is Some(text) {
      @encode.key(writer, name)
      @encode.string_value(writer, text)
    }
  }
  if observation.response_complete is Some(complete) {
    @encode.key(writer, "response_complete")
    @encode.bool_value(writer, complete)
  }
  if observation.provider_metadata is Some(metadata) {
    @encode.key(writer, "provider_metadata")
    @canonical.emit_value(metadata, writer)
  }
  @encode.end_object(writer)
}

///|
/// Enumerate retained physical attempt traces only after confirmed stop.
/// Reclaimed executions cannot be mistaken for an empty evidence inventory.
pub fn stopped_model_attempt_count(execution : ModelExecution) -> Int32? {
  if !@bounded.session_stopped(execution.session) || execution.state.reclaimed {
    return None
  }
  Some(execution.state.attempt_slots.length())
}

///|
/// A fixed-size proof per physically entered attempt. Unknown token, cost and
/// duration observations remain NULL, never fictitious zero measurements.
pub fn model_execution_attempt_evidence(
  execution : ModelExecution,
  slot : Int32,
) -> Result[ModelAttemptEvidence, ModelExecutionIssue] {
  guard (
      @bounded.session_stopped(execution.session) ||
      (
        execution.state.durable_calls &&
        model_outcome_at(execution.state, slot) is Some(_)
      )
    ) &&
    execution.state.attempts.get(slot) is Some(trace) else {
    return Err(OutputIdentity)
  }
  // A stopped kernel does not imply that an entered physical call has stopped
  // reporting usage. Do not freeze NULL accounting before that original poll
  // has reached a terminal observation; cleanup retains and drains it instead.
  if model_physical_call_at(execution.state, slot) is Some(call) &&
    call.entry is Some(entry) &&
    entry.slot == slot &&
    (
      call.usage_result is None ||
      (call.raw_capture is Some(raw) && !raw.usage_retired)
    ) {
    return Err(OutputIdentity)
  }
  if trace.evidence is Some(evidence) {
    return Ok(evidence)
  }
  // Detached immutable proof metadata may be read after cleanup, but new
  // proof encoding cannot consume a reservation already returned to capacity.
  if execution.state.reclaimed {
    return Err(OutputIdentity)
  }
  if check_model_original_resources_mutable(execution.state) is Err(issue) {
    return Err(issue)
  }
  if execution.state.original_startup is Some(_) &&
    !original_model_attempt_proof_capacity_current(execution.state) {
    return Err(Ledger(@resources.RetentionLimit))
  }
  let report = saved_failure_report(execution.state, slot, trace)
  let evidence = match
    seal_model_attempt_proof(trace, execution.state.limits, report) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if execution.state.original_startup is Some(_) &&
    model_attempt_proof_sealed_capacity(execution.state, slot, evidence) is None {
    return Err(Ledger(@resources.RetentionLimit))
  }
  trace.evidence = Some(evidence)
  Ok(evidence)
}

///|
fn seal_model_attempt_proof(
  trace : ModelAttemptTrace,
  limits : ModelExecutionLimits,
  report : @publication.ModelCaptureObservation?,
) -> Result[ModelAttemptEvidence, ModelExecutionIssue] {
  try {
    let attempt_cid = @publication.run_evidence_value_identity(trace.attempt)
    let slot_cid = @publication.run_evidence_value_identity(trace.call)
    let writer = @encode.writer(model_attempt_proof_codec_bytes, 256, 8)
    @encode.begin_object(writer)
    for
      (name, value) in [
        ("version", "actql-model-attempt-accounting/0.1"),
        ("attempt_cid", attempt_cid),
        ("slot_cid", slot_cid),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, value)
    }
    @encode.key(writer, "cumulative_work")
    @encode.number_value(writer, trace.work.to_double())
    // Version 0.1 records the configured Entry envelope. The live Ledger can
    // settle a measured port separately; it does not revise this saved wire.
    @encode.key(writer, "uncertain_wire_bytes")
    @encode.decimal_number_value(
      writer,
      (limits.max_request_bytes + limits.max_response_bytes).to_string(),
    )
    for
      (name, value) in [
        ("input_tokens", trace.input_tokens),
        ("output_tokens", trace.output_tokens),
        ("cost_units", None),
        ("duration_ms", None),
      ] {
      @encode.key(writer, name)
      emit_optional_usage(writer, value)
    }
    if trace.reservation is Some(reservation) {
      @encode.key(writer, "reservation")
      @encode.begin_object(writer)
      for
        (name, amount) in [
          ("tokens", reservation.tokens),
          ("cost_units", reservation.cost_units),
          ("duration_ms", reservation.duration_ms),
        ] {
        @encode.key(writer, name)
        @encode.decimal_number_value(writer, amount.to_string())
      }
      @encode.end_object(writer)
    }
    @encode.end_object(writer)
    let accounting = match
      @publication.seal_run_evidence_value(
        "model_attempt_accounting",
        @encode.finish(writer),
        model_attempt_proof_codec_bytes,
        256,
        8,
      ) {
      Ok(value) => value
      Err(issue) => return Err(InvocationEvidence(issue))
    }
    let writer = @encode.writer(model_attempt_proof_codec_bytes, 256, 8)
    @encode.begin_object(writer)
    for
      (name, value) in [
        ("version", "actql-model-attempt-outcome/0.1"),
        ("attempt_cid", attempt_cid),
        ("slot_cid", slot_cid),
        ("category", trace.category),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, value)
    }
    @encode.key(writer, "failure")
    match trace.failure {
      Some(value) => @encode.string_value(writer, value)
      None => @encode.null_value(writer)
    }
    if report is Some(observation) {
      emit_saved_failure_report(observation, writer)
    }
    @encode.end_object(writer)
    let outcome = match
      @publication.seal_run_evidence_value(
        "model_attempt_outcome",
        @encode.finish(writer),
        model_attempt_proof_codec_bytes,
        256,
        8,
      ) {
      Ok(value) => value
      Err(issue) => return Err(InvocationEvidence(issue))
    }
    Ok({
      attempt: trace.attempt,
      accounting,
      outcome,
      authority: trace.authority,
    })
  } catch {
    _ => Err(OutputIdentity)
  }
}

///|
pub fn model_attempt_identity(
  value : ModelAttemptEvidence,
) -> @publication.RunEvidenceValue {
  value.attempt
}

///|
pub fn model_attempt_accounting(
  value : ModelAttemptEvidence,
) -> @publication.RunEvidenceValue {
  value.accounting
}

///|
pub fn model_attempt_outcome(
  value : ModelAttemptEvidence,
) -> @publication.RunEvidenceValue {
  value.outcome
}

///|
pub fn model_attempt_authority(
  value : ModelAttemptEvidence,
) -> @publication.RunEvidenceValue {
  value.authority
}

///|
pub fn stopped_model_attempt_slot(
  execution : ModelExecution,
  index : Int32,
) -> Int32? {
  if !@bounded.session_stopped(execution.session) || execution.state.reclaimed {
    None
  } else {
    execution.state.attempt_slots.get(index)
  }
}
