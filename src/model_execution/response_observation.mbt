///|
/// In-process answer at the common Model execution boundary. Each case holds
/// the same admitted value and provider observation used by capture. The
/// Decision case retains the typed answers without rendering generated text.
pub enum ModelTaskResult {
  StructuredGeneration(@admitted.Value, @publication.ModelCaptureObservation)
  TypedDecision(@admitted.Value, @publication.ModelCaptureObservation)
}

///|
pub fn ModelTaskResult::kind(
  self : ModelTaskResult,
) -> @environment.ModelTaskKind {
  match self {
    StructuredGeneration(_, _) => @environment.StructuredGenerate
    TypedDecision(_, _) => @environment.Decision
  }
}

///|
fn ModelTaskResult::value(self : ModelTaskResult) -> @admitted.Value {
  match self {
    StructuredGeneration(value, _) | TypedDecision(value, _) => value
  }
}

///|
fn ModelTaskResult::observation(
  self : ModelTaskResult,
) -> @publication.ModelCaptureObservation {
  match self {
    StructuredGeneration(_, observation) | TypedDecision(_, observation) =>
      observation
  }
}

///|
fn observe_model_task_result(
  task : @environment.ModelTaskContract,
  value : @admitted.Value,
  observation : @publication.ModelCaptureObservation,
) -> ModelTaskResult {
  match @environment.model_task_kind(task) {
    @environment.StructuredGenerate => StructuredGeneration(value, observation)
    @environment.Decision => TypedDecision(value, observation)
  }
}

///|
fn lift_historical_model_response(
  task : @environment.ModelTaskContract,
  response : ModelResponse,
) -> ModelTaskResult {
  observe_model_task_result(task, response.value, {
    origin: @publication.HistoricalAdmitted,
    provider_model: Some(response.provider_model),
    provider_revision: None,
    provider_request_id: Some(response.provider_request_id),
    gateway_request_id: None,
    input_tokens: Some(response.input_tokens),
    output_tokens: Some(response.output_tokens),
    provider_finish_reason: None,
    historical_finish_reason: Some("stop"),
    response_profile_cid: None,
    response_complete: None,
    raw_response_artifact_cid: None,
    provider_metadata: None,
    observed_at: response.observed_at,
  })
}

///|
fn emit_model_optional_text(
  writer : @encode.Writer,
  value : String?,
) -> Unit raise @encode.EncodeFailure {
  match value {
    Some(text) => @encode.string_value(writer, text)
    None => @encode.null_value(writer)
  }
}

///|
fn emit_model_optional_tokens(
  writer : @encode.Writer,
  value : Int64?,
) -> Unit raise @encode.EncodeFailure {
  match value {
    Some(tokens) => @encode.decimal_number_value(writer, tokens.to_string())
    None => @encode.null_value(writer)
  }
}

///|
fn valid_model_optional_text(value : String?) -> Bool {
  match value {
    Some(text) => !text.is_empty()
    None => true
  }
}

///|
fn valid_model_optional_tokens(value : Int64?) -> Bool {
  match value {
    Some(tokens) => tokens >= 0L
    None => true
  }
}
