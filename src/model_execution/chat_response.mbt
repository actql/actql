///|
// Consume the original entered transport's raw envelope under the existing
// Model response phase. The profile and raw Artifact do not authorize send.
fn begin_chat_model_response(
  state : ModelState,
  prepared : PreparedModelRequest,
  raw : ModelPhysicalChatResponse,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[ModelCaptureBundle, ModelExecutionIssue] {
  if @bounded.stop_requested(reader) is Some(reason) {
    return @bounded.Stopped(reason, 1, 1)
  }
  guard state.progress.call is Some(original_call) &&
    model_chat_response_original(raw, original_call) &&
    state.physical_plans.get(prepared.request.slot) is Some(plan) &&
    plan.response_profile is Some(profile) &&
    @environment.model_response_profile_completion_basis(profile) ==
    "generation_finish" &&
    valid_cid(raw.raw_response_artifact_cid) &&
    !raw.observed_at.is_empty() &&
    raw.status >= 100 &&
    raw.status <= 599 else {
    return @bounded.Failed(OutputIdentity, 1, 1)
  }
  if !raw.transport_eof {
    state.progress.observing_response = false
    adopt_model_outcome(state, UnresolvedUnknown)
    return @bounded.Failed(UnknownCalls, 1, 1)
  }
  guard portable_generation_http_profile_mode(profile) is Some(mode) else {
    return @bounded.Failed(OutputIdentity, 1, 1)
  }
  let limits = @environment.model_response_profile_limits(profile)
  let chat = match start_chat_envelope_decode(raw.body, limits, mode~) {
    Ok(chat) => chat
    Err(issue) => return @bounded.Failed(issue, 1, 1)
  }
  let observation : @publication.ModelCaptureObservation = {
    origin: @publication.Reported,
    provider_model: None,
    provider_revision: None,
    provider_request_id: None,
    gateway_request_id: None,
    input_tokens: None,
    output_tokens: None,
    provider_finish_reason: None,
    historical_finish_reason: None,
    response_profile_cid: Some(
      @environment.model_response_profile_identity(profile),
    ),
    response_complete: None,
    raw_response_artifact_cid: Some(raw.raw_response_artifact_cid),
    provider_metadata: raw.provider_metadata,
    observed_at: raw.observed_at,
  }
  state.progress.phase = DecodePhysicalResponse(
    prepared,
    {
      body: raw.body,
      observation,
      transport_eof: raw.transport_eof,
      endpoint_complete: false,
      answer_complete: false,
    },
    {
      phase: ReadChat(chat),
      limits,
      remaining: limits.parse_work,
      raw_chat: Some(raw),
      observation: None,
    },
  )
  @bounded.Continue(1, 1)
}

///|
fn advance_chat_model_response(
  state : ModelState,
  cursor : ModelResponseDecode,
  chat : ChatEnvelopeDecode,
) -> @bounded.KernelStep[ModelCaptureBundle, ModelExecutionIssue] {
  guard cursor.raw_chat is Some(raw) &&
    state.progress.call is Some(call) &&
    call.terminal is Some(PhysicalChatResponse(original)) &&
    physical_equal(original, raw) else {
    return @bounded.Failed(RequestIdentity, 1, 1)
  }
  let provider_refused = !@io.http_status_succeeded(raw.status)
  // Keep quantities already read from the admitted original even when a
  // later stop or child work failure prevents shape or answer completion.
  if chat_envelope_usage(chat) is Some(usage) {
    match retain_chat_model_usage(state, call, usage, false) {
      Err(issue) => return @bounded.Failed(issue, 1, 1)
      Ok(_) => ()
    }
  }
  match advance_chat_envelope_decode(chat) {
    Err(OutputValue) if provider_refused =>
      accept_saved_model_http_rejection_without_usage(state, call, raw.status)
    Err(issue) => @bounded.Failed(issue, 1, 1)
    Ok(None) => {
      if chat_envelope_usage(chat) is Some(usage) {
        match retain_chat_model_usage(state, call, usage, false) {
          Err(issue) => return @bounded.Failed(issue, 1, 1)
          Ok(_) => ()
        }
      }
      cursor.remaining = chat.remaining
      @bounded.Continue(1, 1)
    }
    Ok(Some(facts)) => {
      // Preserve usage even on refusal, bad shape, HTTP failure or later
      // cancellation. Unknown remains None and is never an observed zero.
      match
        retain_chat_model_usage(
          state,
          call,
          http_response_usage(facts.usage),
          true,
        ) {
        Err(issue) => return @bounded.Failed(issue, 1, 1)
        Ok(_) => ()
      }
      match retire_model_raw_usage_child(call) {
        Err(issue) => return @bounded.Failed(issue, 1, 1)
        Ok(_) => ()
      }
      if provider_refused {
        state.progress.observing_response = false
        return accept_failed_model_slot(
          state,
          model_http_rejected_response_failure(raw.status),
        )
      }
      guard state.physical_plans.get(state.progress.slot) is Some(plan) &&
        plan.response_profile is Some(profile) else {
        return @bounded.Failed(RequestIdentity, 1, 1)
      }
      let observation : @publication.ModelCaptureObservation = {
        origin: @publication.Reported,
        provider_model: facts.reported_model,
        provider_revision: facts.reported_revision,
        provider_request_id: facts.request_id,
        gateway_request_id: None,
        input_tokens: facts.usage.input_tokens,
        output_tokens: facts.usage.output_tokens,
        provider_finish_reason: facts.reason,
        historical_finish_reason: None,
        response_profile_cid: Some(
          @environment.model_response_profile_identity(profile),
        ),
        response_complete: Some(false),
        raw_response_artifact_cid: Some(raw.raw_response_artifact_cid),
        provider_metadata: raw.provider_metadata,
        observed_at: raw.observed_at,
      }
      guard valid_reported_model_observation_fields(profile, observation) else {
        return @bounded.Failed(OutputIdentity, 1, 1)
      }
      guard facts.result is @llm_wire.Generated(answer) else {
        retain_chat_failure_observation(raw, observation, profile)
        let failure = match facts.result {
          @llm_wire.Refused => Refusal
          @llm_wire.SafetyRejected => SafetyRejected
          @llm_wire.Incomplete => Truncated
          @llm_wire.NoCandidate | @llm_wire.GenerationFailed(_) => ProviderError
          @llm_wire.InvalidResponse | @llm_wire.Generated(_) => SchemaInvalid
        }
        return accept_structured_model_failure(state, failure)
      }
      cursor.observation = Some(observation)
      let parse = match
        @source.start_json_parse(
          answer,
          {
            max_input_bytes: cursor.limits.response_bytes,
            max_nodes: cursor.limits.parse_nodes,
            max_depth: cursor.limits.parse_depth,
          },
          data_keys=true,
        ) {
        Ok(parse) => parse
        Err(issue) =>
          return @bounded.Failed(model_response_source_issue(issue.issue), 1, 1)
      }
      // One cumulative envelope+answer budget. Completing the envelope does
      // not reset the original work or create another physical operation.
      cursor.remaining = chat.remaining
      cursor.phase = ParseAnswer(parse)
      @bounded.Continue(1, 1)
    }
  }
}

///|
// Report only bounded, observed facts from the same authenticated Chat. The
// original full response/usage remain on their existing owners.
fn retain_chat_failure_observation(
  raw : ModelPhysicalChatResponse,
  observed : @publication.ModelCaptureObservation,
  profile : @environment.ModelResponseProfile,
) -> Unit {
  let bounded = (value : String?) => value.filter(text => text.length() <= 256)
  raw.failure_observation = Some({
    ..observed,
    provider_model: bounded(observed.provider_model),
    provider_request_id: bounded(observed.provider_request_id),
    provider_finish_reason: bounded(observed.provider_finish_reason),
    provider_metadata: if valid_saved_sdk_report_metadata(
        profile,
        observed.provider_metadata,
      ) {
      observed.provider_metadata
    } else {
      None
    },
  })
}

///|
fn retain_chat_model_usage(
  state : ModelState,
  call : ModelPhysicalCall,
  usage : ModelPhysicalUsage,
  terminal : Bool,
) -> Result[Unit, ModelExecutionIssue] {
  if call.usage_result is Some(result) {
    return result
  }
  if terminal ||
    (usage.input_tokens is Some(_) && usage.output_tokens is Some(_)) {
    observe_model_physical_usage(state, call, PhysicalUnknown(usage))
  } else {
    // Partial actuals stay on the original trace, without resolving the
    // uncertain token reservation or caching unknown as a final observation.
    observe_original_model_physical_usage(state, call, PhysicalUnknown(usage))
  }
}
