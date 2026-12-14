///|
pub fn emit_anthropic_messages_request(
  writer : @encode.Writer,
  model : String,
  system : String,
  user : String,
  max_output_tokens : Int64,
  schema : Json,
  temperature : Double,
) -> Unit raise @encode.EncodeFailure {
  emit_anthropic_messages_request_with_schema(
    writer,
    model,
    system,
    user,
    max_output_tokens,
    out => @encode.emit_json(schema, out),
    temperature,
  )
}

///|
/// The caller may emit the existing checked schema directly into this writer.
pub fn emit_anthropic_messages_request_with_schema(
  writer : @encode.Writer,
  model : String,
  system : String,
  user : String,
  max_output_tokens : Int64,
  emit_schema : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
  temperature : Double,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "model")
  @encode.string_value(writer, model)
  @encode.key(writer, "system")
  @encode.emit_json([{ "type": "text", "text": Json::string(system) }], writer)
  @encode.key(writer, "messages")
  @encode.emit_json(
    [
      {
        "role": "user",
        "content": [{ "type": "text", "text": Json::string(user) }],
      },
    ],
    writer,
  )
  @encode.key(writer, "max_tokens")
  @encode.emit_json(output_token_limit(max_output_tokens), writer)
  @encode.key(writer, "temperature")
  @encode.number_value(writer, temperature)
  @encode.key(writer, "output_config")
  @encode.begin_object(writer)
  @encode.key(writer, "format")
  @encode.begin_object(writer)
  @encode.key(writer, "type")
  @encode.string_value(writer, "json_schema")
  @encode.key(writer, "schema")
  emit_schema(writer)
  @encode.end_object(writer)
  @encode.end_object(writer)
  @encode.end_object(writer)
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
  structured_response(root, "model", "id", usage, reason, result)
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
