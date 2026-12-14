///|
pub fn emit_anthropic_messages_request(
  writer : @encode.Writer,
  model : String,
  system : String,
  user : String,
  max_output_tokens : Int32,
  schema : Json,
  temperature : Double,
) -> Unit raise @encode.EncodeFailure {
  let body : Json = {
    "model": Json::string(model),
    "system": [{ "type": "text", "text": Json::string(system) }],
    "messages": [
      {
        "role": "user",
        "content": [{ "type": "text", "text": Json::string(user) }],
      },
    ],
    "max_tokens": Json::number(max_output_tokens.to_double()),
    "temperature": Json::number(temperature),
    "output_config": { "format": { "type": "json_schema", "schema": schema } },
  }
  @encode.emit_json(body, writer)
}

///|
pub fn project_anthropic_messages_response(
  root : @decode.Cursor,
) -> StructuredResponse {
  let usage = response_usage(root, "usage", "input_tokens", "output_tokens")
  let reason = response_text(root, "stop_reason")
  let result = if response_text(root, "type") == Some("error") {
    GenerationFailed(response_error_code(root, "type"))
  } else {
    match reason {
      Some("refusal") => Refused
      Some("max_tokens" | "model_context_window_exceeded") => Incomplete
      Some("end_turn" | "stop_sequence") => anthropic_message_text(root)
      _ => InvalidResponse
    }
  }
  {
    usage,
    reported_model: response_text(root, "model"),
    reported_revision: None,
    request_id: response_text(root, "id"),
    reason,
    result: if usage.valid {
      result
    } else {
      InvalidResponse
    },
  }
}

///|
fn anthropic_message_text(root : @decode.Cursor) -> StructuredResult {
  guard response_text(root, "type") == Some("message") &&
    response_text(root, "role") == Some("assistant") &&
    response_field(root, "content") is Some(content) &&
    @decode.array_length(content) is Some(count) else {
    return InvalidResponse
  }
  let text = StringBuilder()
  let mut saw_text = false
  for index in 0..<count {
    guard @decode.element_at(content, index) is Some(part) else {
      return InvalidResponse
    }
    match response_text(part, "type") {
      Some("thinking" | "redacted_thinking") => ()
      Some("text") =>
        match response_text(part, "text") {
          Some(value) => {
            saw_text = true
            text.write_string(value)
          }
          None => return InvalidResponse
        }
      _ => return InvalidResponse
    }
  }
  if saw_text {
    Generated(text.to_string())
  } else {
    InvalidResponse
  }
}
