///|
/// Physical preparation performs no provider I/O. Each start, advance and
/// cleanup callback must do one bounded unit of adapter work. The execution
/// owner charges transitions and observes cancellation between these units.
/// A cursor retains its buffers until cleanup succeeds, including on refusal.
pub(all) struct ModelRequestPreflight {
  advance : () -> Result[ModelPreflightStep, ModelExecutionIssue]
  cleanup : () -> Bool
}

///|
/// A synchronous cursor may keep working. A pending adapter needs a Host turn.
pub(all) enum ModelPreflightStep {
  PreflightContinue
  PreflightWait
  PreflightPrepared(ModelPhysicalRequestPlan)
}

///|
// Existing installed Owner's current predicate is a refusal fence, never a
// caller-supplied admission/grant. Keep the original acquired child until
// SAME Model cleanup acknowledges it, including refusal before first advance.
// The original preparation envelope funds this wrapper/closure overlap.
pub fn guard_model_request_preflight_current(
  cursor : ModelRequestPreflight,
  current : () -> Bool,
) -> ModelRequestPreflight {
  {
    advance: () => if !current() { Err(Cancelled) } else { (cursor.advance)() },
    cleanup: cursor.cleanup,
  }
}

///|
/// The installed adapter retains the exact prepared payload in invoke. It
/// must not rebuild a different request at dispatch. Tokenizer/media bounds
/// describe the complete attempt, including the possible output, not usage.
pub struct ModelPhysicalRequestPlan {
  request : ModelRequest
  wire_bytes : Int64
  quantities : @resources.QuantityAmounts
  invocation : ModelPhysicalInvocation
  response_profile : @environment.ModelResponseProfile?
  evidence : ModelPhysicalRequestEvidence?
  attachments : Array[ModelContentAdmission]
}

///|
enum ModelPhysicalInvocation {
  Synchronous(() -> Result[ModelResponse, ModelProviderFailure]?)
  Asynchronous((ModelCallEntry) -> ModelPhysicalCall?)
  AsynchronousHttpChat(PreparedModelHttpChatRequest, ModelHttpChatStart?)
  AsynchronousMeasuredHttpChat(
    PreparedModelHttpChatRequest,
    (ModelCallEntry) -> ModelPhysicalCall?,
  )
  AsynchronousSavedStructured(
    StructuredModelCapability,
    (ModelCallEntry) -> ModelPhysicalCall?,
    (ModelPhysicalCall, ModelSavedRawReceipt, Bytes) -> ModelSavedStructuredDecoded?,
  )
}

///|
/// Optional physical-port originals, not reconstructed semantic requests.
/// The adapter must invoke the same retained rendered input. Unknown provider
/// internals belong in the context manifest as unknown, never invented context.
pub(all) struct ModelPhysicalRequestEvidence {
  rendered_input : String
  context_manifest : String
}

///|
pub fn model_physical_request_plan(
  request : ModelRequest,
  wire_bytes : Int64,
  quantities : @resources.QuantityAmounts,
  invoke : () -> Result[ModelResponse, ModelProviderFailure],
  evidence? : ModelPhysicalRequestEvidence,
  attachments~ : Array[ModelContentAdmission] = [],
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  model_physical_request_plan_with_observation(
    request,
    wire_bytes,
    quantities,
    () => Some(invoke()),
    evidence?,
    attachments~,
  )
}

///|
/// A foreign invocation that unwinds without a response returns None. Its
/// committed Entry is still evidence of a possibly sent request.
pub fn model_physical_request_plan_with_observation(
  request : ModelRequest,
  wire_bytes : Int64,
  quantities : @resources.QuantityAmounts,
  invoke : () -> Result[ModelResponse, ModelProviderFailure]?,
  evidence? : ModelPhysicalRequestEvidence,
  attachments~ : Array[ModelContentAdmission] = [],
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  prepare_model_physical_plan(
    request,
    wire_bytes,
    quantities,
    Synchronous(invoke),
    None,
    evidence,
    attachments,
  )
}

///|
/// The installed non-streaming generation adapter binds its actual codec and
/// profile. This is not resource funding, permission or a public capability.
/// Start must enter the retained fixed transport synchronously and retain its
/// original call before returning; it must not queue a new permission check.
pub fn model_async_physical_request_plan(
  request : ModelRequest,
  wire_bytes : Int64,
  quantities : @resources.QuantityAmounts,
  profile : @environment.ModelResponseProfile,
  installation : @environment.ModelResponseProfileInstallation,
  start : (ModelCallEntry) -> ModelPhysicalCall?,
  evidence? : ModelPhysicalRequestEvidence,
  attachments~ : Array[ModelContentAdmission] = [],
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  prepare_structured_model_physical_plan(
    request,
    wire_bytes,
    quantities,
    profile,
    installation,
    Asynchronous(start),
    evidence,
    attachments,
  )
}

///|
fn prepare_structured_model_physical_plan(
  request : ModelRequest,
  wire_bytes : Int64,
  quantities : @resources.QuantityAmounts,
  profile : @environment.ModelResponseProfile,
  installation : @environment.ModelResponseProfileInstallation,
  invocation : ModelPhysicalInvocation,
  evidence : ModelPhysicalRequestEvidence?,
  attachments : Array[ModelContentAdmission],
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  if @environment.model_task_kind(request.task) !=
    @environment.StructuredGenerate ||
    @environment.check_model_response_profile_binding(
      profile,
      request.task,
      installation,
      None,
    )
    is Err(_) {
    return Err(InvalidProvider)
  }
  let bounds = @environment.model_response_profile_limits(profile)
  if wire_bytes > bounds.request_bytes.to_int64() {
    return Err(RequestLimit)
  }
  prepare_model_physical_plan(
    request,
    wire_bytes,
    quantities,
    invocation,
    Some(profile),
    evidence,
    attachments,
  )
}

///|
// Native Decision has no generation settings or authored output-token floor.
// This dedicated builder consumes the same immutable request projection and
// installed asynchronous provider. Profile/quantity declarations are not
// startup funding, current authority, saved observations or permission to send.
pub fn model_async_native_decision_request_plan(
  request : ModelRequest,
  original : NativeDecisionRequest,
  provider : AdmittedModelProvider,
  wire_bytes : Int64,
  quantities : @resources.QuantityAmounts,
  profile : @environment.ModelResponseProfile,
  installation : @environment.ModelResponseProfileInstallation,
  probability : @environment.DecisionProbabilityProfile,
  start : (ModelCallEntry) -> ModelPhysicalCall?,
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  prepare_native_decision_physical_plan(
    request,
    original,
    provider,
    wire_bytes,
    quantities,
    profile,
    installation,
    probability,
    Asynchronous(entry => {
      // A retired/foreign borrowed view cannot re-enter the fixed adapter.
      // If retirement is observed after durable Entry, None preserves that
      // original entered Unknown responsibility; it is not an unsent proof.
      if native_decision_request_matches(original, provider, request) {
        start(entry)
      } else {
        None
      }
    }),
  )
}

///|
/// Match both the positional question map and the exact buffer retained by
/// portable preflight. The SDK path borrows its two original option wires.
fn ModelPhysicalInvocation::matches_decision(
  invocation : Self,
  original : NativeDecisionRequest,
  provider : AdmittedModelProvider,
  request : ModelRequest,
) -> Bool {
  if !native_decision_request_matches(original, provider, request) {
    return false
  }
  match invocation {
    Asynchronous(_) => original.payload is Some(SdkOptions(_, _))
    AsynchronousHttpChat(prepared, _)
    | AsynchronousMeasuredHttpChat(prepared, _) =>
      prepared.decision is Some(view) &&
      physical_equal(view, original) &&
      physical_equal(prepared.request, request) &&
      physical_equal(prepared.provider.original, provider) &&
      original.payload is Some(HttpBody(body)) &&
      physical_equal(body, prepared.body)
    _ => false
  }
}

///|
fn prepare_native_decision_physical_plan(
  request : ModelRequest,
  original : NativeDecisionRequest,
  provider : AdmittedModelProvider,
  wire_bytes : Int64,
  quantities : @resources.QuantityAmounts,
  profile : @environment.ModelResponseProfile,
  installation : @environment.ModelResponseProfileInstallation,
  probability : @environment.DecisionProbabilityProfile,
  invocation : ModelPhysicalInvocation,
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  if @environment.check_model_response_profile_binding(
      profile,
      request.task,
      installation,
      Some(probability),
    )
    is Err(_) {
    return Err(InvalidProvider)
  }
  if wire_bytes >
    @environment.model_response_profile_limits(profile).request_bytes.to_int64() {
    return Err(RequestLimit)
  }
  prepare_model_physical_plan(
    request,
    wire_bytes,
    quantities,
    invocation,
    Some(profile),
    None,
    [],
    native_original=(original, provider),
  )
}

///|
fn prepare_model_physical_plan(
  request : ModelRequest,
  wire_bytes : Int64,
  quantities : @resources.QuantityAmounts,
  invocation : ModelPhysicalInvocation,
  response_profile : @environment.ModelResponseProfile?,
  evidence : ModelPhysicalRequestEvidence?,
  attachments : Array[ModelContentAdmission],
  native_original? : (NativeDecisionRequest, AdmittedModelProvider),
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  if wire_bytes < 0L ||
    wire_bytes > 9007199254740991L ||
    quantities.tokens < 0L ||
    quantities.tokens > 9007199254740991L ||
    quantities.cost_units < 0L ||
    quantities.cost_units > 9007199254740991L ||
    quantities.duration_ms < 0L ||
    quantities.duration_ms > 9007199254740991L {
    return Err(InvalidLimits)
  }
  match @environment.model_task_generation_config(request.task) {
    Some(generation) => {
      if native_original is Some(_) {
        return Err(InvalidProvider)
      }
      if quantities.tokens < generation.max_output_tokens {
        return Err(InvalidLimits)
      }
    }
    None => {
      // No other caller, especially the synchronous fixture path, can turn a
      // missing generation config into an admitted Decision transport. Preserve
      // the exact original view and native profile checks without a Plan field.
      guard native_original is Some((original, provider)) &&
        invocation.matches_decision(original, provider, request) &&
        response_profile is Some(profile) &&
        provider.provider.invocation is AsynchronousPhysical &&
        @environment.model_task_kind(request.task) == @environment.Decision &&
        @environment.model_response_profile_completion_basis(profile) ==
        "native_decision" else {
        return Err(InvalidProvider)
      }
    }
  }
  match model_content_admissions_match(request, attachments, wire_bytes) {
    Err(issue) => return Err(Content(issue))
    Ok(_) => ()
  }
  let retained_evidence = retained_physical_evidence(evidence, wire_bytes)
  // Optional capture exhaustion cannot reject or resend a normal Model call.
  Ok({
    request,
    wire_bytes,
    quantities,
    invocation,
    response_profile,
    evidence: retained_evidence,
    attachments,
  })
}

///|
fn retained_physical_evidence(
  evidence : ModelPhysicalRequestEvidence?,
  wire_bytes : Int64,
) -> ModelPhysicalRequestEvidence? {
  let mut retained_evidence = evidence
  if evidence is Some(original) {
    // Retention shares the existing request envelope; optional Evidence may
    // not allocate another unreserved payload. Count UTF-8 without copying.
    let remaining = Ref(wire_bytes.min(1048576L))
    for text in [original.rendered_input, original.context_manifest] {
      if text.length().to_int64() > remaining.val {
        retained_evidence = None
        break
      }
      let mut index = 0
      while index < text.length() {
        let unit = text[index].to_int()
        let bytes = if unit < 128 {
          1L
        } else if unit < 2048 {
          2L
        } else if unit >= 55296 &&
          unit <= 56319 &&
          index + 1 < text.length() &&
          text[index + 1].to_int() >= 56320 &&
          text[index + 1].to_int() <= 57343 {
          index += 1
          4L
        } else {
          3L
        }
        if remaining.val < bytes {
          retained_evidence = None
          break
        }
        remaining.val -= bytes
        index += 1
      }
      if retained_evidence is None {
        break
      }
    }
  }
  retained_evidence
}

///|
/// Read only before the physical owner is reclaimed and only for an adopted
/// response. Missing physical originals stay missing, including restored calls.
pub fn model_evaluation_request(
  execution : ModelExecution,
  slot : Int32,
) -> (ModelRequest, ModelPhysicalRequestEvidence)? {
  if execution.state.reclaimed ||
    model_execution_invocation_evidence(execution, slot) is None {
    return None
  }
  guard execution.state.physical_plans.get(slot) is Some(plan) &&
    plan.evidence is Some(evidence) else {
    return None
  }
  Some((plan.request, evidence))
}

///|
pub type ModelPhysicalPreflight = (ModelRequest) -> Result[
  ModelRequestPreflight,
  ModelExecutionIssue,
]

///|
// The cursor, plan and retained array entries have a separate bookkeeping
// envelope. Payload buffers remain within the request/response reservation;
// an adapter must not allocate another unreserved copy during preparation.
let physical_preflight_metadata_bytes : Int64 = 256L

///|
fn cleanup_model_physical_preflight(state : ModelState) -> Bool {
  if !cleanup_model_window_calls(state) {
    return false
  }
  // The bounded session must keep its cleanup pending until all physical
  // cursors release successfully. Its cleanup result reports a transition,
  // not an idempotent success flag.
  if state.physical_cleanup_index < state.physical_cursors.length() {
    let index = state.physical_cleanup_index
    if !(state.physical_cursors[index].cleanup)() {
      return false
    }
    state.physical_cleanup_index += 1
  }
  state.physical_cleanup_index == state.physical_cursors.length() &&
  cleanup_model_window_unentered(state)
}

///|
// Mapped requests and every reservation already exist. No slot may dispatch
// until every physical plan has passed this common envelope/binding check.
fn advance_model_physical_preflight(
  state : ModelState,
) -> @bounded.KernelStep[ModelCaptureBundle, ModelExecutionIssue] {
  guard state.physical_preflight is Some(start) else {
    return @bounded.Failed(InvalidProvider, 1, 1)
  }
  let index = state.physical_next_slot
  state.progress.phase = PreparePhysicalRequests
  if index == state.requests.length() {
    state.progress.phase = DispatchSlot
    return @bounded.Continue(1, 1)
  }
  if !model_slot_send_eligible(state, index) {
    state.physical_next_slot += 1
    return @bounded.Continue(1, 1)
  }
  let request = state.requests[index].request
  if state.physical_pending is None {
    match start(request) {
      Err(issue) => return @bounded.Failed(issue, 1, 1)
      Ok(cursor) => {
        state.physical_cursors.push(cursor)
        state.physical_pending = Some(cursor)
      }
    }
    return @bounded.Continue(1, 1)
  }
  match (state.physical_pending.unwrap().advance)() {
    Err(issue) => @bounded.Failed(issue, 1, 1)
    Ok(PreflightContinue) => @bounded.Continue(1, 1)
    Ok(PreflightWait) => {
      state.progress.phase = AwaitPhysicalPreparation
      @bounded.Continue(1, 1)
    }
    Ok(PreflightPrepared(plan)) => {
      guard state.source is Provider(provider) else {
        return @bounded.Failed(InvalidProvider, 1, 1)
      }
      match (provider.invocation, plan.invocation) {
        (SynchronousFixture(_), Synchronous(_)) => ()
        (AsynchronousPhysical, Asynchronous(_)) =>
          if !state.durable_calls || plan.response_profile is None {
            return @bounded.Failed(InvalidProvider, 1, 1)
          }
        (AsynchronousPhysical, AsynchronousHttpChat(original, _))
        | (AsynchronousPhysical, AsynchronousMeasuredHttpChat(original, _)) =>
          if !physical_equal(provider, original.provider.capability.provider) ||
            !state.durable_calls ||
            plan.response_profile is None {
            return @bounded.Failed(InvalidProvider, 1, 1)
          }
        (AsynchronousPhysical, AsynchronousSavedStructured(capability, _, _)) =>
          if !physical_equal(provider, capability.provider) ||
            !state.durable_calls ||
            plan.response_profile is None {
            return @bounded.Failed(InvalidProvider, 1, 1)
          }
        _ => return @bounded.Failed(InvalidProvider, 1, 1)
      }
      if !physical_equal(plan.request, request) {
        return @bounded.Failed(RequestIdentity, 1, 1)
      }
      if plan.wire_bytes > state.limits.max_request_bytes {
        return @bounded.Failed(RequestLimit, 1, 1)
      }
      if plan.response_profile is Some(profile) {
        let bounds = @environment.model_response_profile_limits(profile)
        if !state.durable_calls ||
          bounds.request_bytes.to_int64() > state.limits.max_request_bytes ||
          bounds.response_bytes.to_int64() > state.limits.max_response_bytes {
          return @bounded.Failed(InvalidLimits, 1, 1)
        }
      }
      guard state.quantity_capacity is Some(capacity) else {
        return @bounded.Failed(InvalidLimits, 1, 1)
      }
      if plan.quantities.tokens > capacity.per_attempt.tokens {
        return @bounded.Failed(Ledger(@resources.TokenLimit), 1, 1)
      }
      if plan.quantities.cost_units > capacity.per_attempt.cost_units {
        return @bounded.Failed(Ledger(@resources.CostLimit), 1, 1)
      }
      if plan.quantities.duration_ms > capacity.per_attempt.duration_ms {
        return @bounded.Failed(Ledger(@resources.DurationLimit), 1, 1)
      }
      if model_attempt_proof_report(plan) is WithProviderReport {
        match prepare_original_model_attempt_report(state, request) {
          Err(issue) => return @bounded.Failed(issue, 1, 1)
          Ok(_) => ()
        }
      }
      state.physical_plans[index] = plan
      state.physical_pending = None
      state.physical_next_slot += 1
      @bounded.Continue(1, 1)
    }
  }
}

///|
fn model_slot_send_eligible(state : ModelState, slot : Int32) -> Bool {
  match state.send_mask {
    None => true
    Some(mask) => mask.get(slot).unwrap_or(false)
  }
}

///|
/// Monotone physical-cursor cleanup progress, never a stop or release permit.
/// A Host may schedule another bounded cleanup step only while this advances.
pub fn model_cleanup_progress(execution : ModelExecution) -> Int32 {
  execution.state.physical_cleanup_index
}
