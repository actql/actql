///|
let openai_responses_http : PortableGenerationHttp = {
  route: {
    api_mode: "responses",
    codec_id: "actql/openai-responses-envelope",
    project_provider_kind: "openai",
    builder_id: "actql/native-portable-http",
    headers: openai_http_headers(),
  },
  request_fragments: 64L,
  request_work: input => if input.seed is None { Some(64) } else { None },
  emit_request: emit_openai_responses_request,
  response: Whole(project_openai_responses_envelope),
}

///|
fn emit_openai_responses_request(
  writer : @encode.Writer,
  input : HttpGenerationRequest,
  emit_schema : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "model")
  @encode.string_value(writer, input.model)
  @encode.key(writer, "input")
  @encode.emit_json(
    [
      { "role": "system", "content": Json::string(input.instructions) },
      {
        "role": "user",
        "content": [{ "type": "input_text", "text": Json::string(input.user) }],
      },
    ],
    writer,
  )
  @encode.key(writer, "temperature")
  @encode.number_value(writer, input.temperature)
  @encode.key(writer, "top_p")
  @encode.number_value(writer, input.top_p)
  @encode.key(writer, "max_output_tokens")
  @encode.emit_json(output_token_limit(input.max_output_tokens), writer)
  @encode.key(writer, "store")
  @encode.bool_value(writer, false)
  @encode.key(writer, "text")
  @encode.begin_object(writer)
  @encode.key(writer, "format")
  @encode.begin_object(writer)
  @encode.key(writer, "type")
  @encode.string_value(writer, "json_schema")
  @encode.key(writer, "strict")
  @encode.bool_value(writer, true)
  @encode.key(writer, "name")
  @encode.string_value(writer, "actql_output")
  @encode.key(writer, "schema")
  emit_schema(writer)
  @encode.end_object(writer)
  @encode.end_object(writer)
  @encode.end_object(writer)
}

///|
fn project_openai_responses_envelope(
  root : @decode.Cursor,
) -> StructuredResponse {
  let usage = response_usage(root, "usage", "input_tokens", "output_tokens")
  let status = response_text(root, "status")
  let details = response_field(root, "incomplete_details")
  let reason = if status == Some("incomplete") {
    details.bind(value => response_text(value, "reason"))
  } else {
    status
  }
  let result = if response_field(root, "error") is Some(error) &&
    !@decode.is_null(error) {
    GenerationFailed(response_text(error, "code"))
  } else {
    match (status, reason) {
      (Some("incomplete"), Some("max_output_tokens")) => Incomplete
      (Some("incomplete"), Some("content_filter")) => SafetyRejected
      (Some("failed"), _) => GenerationFailed(None)
      (Some("completed"), _) if details.map_or(true, @decode.is_null) =>
        openai_responses_message(root)
      _ => InvalidResponse
    }
  }
  structured_response(root, "model", "id", usage, reason, result)
}

///|
/// Both decoders locate the same assistant part. Each already owns its field
/// representation and applies its existing completion decision to that part.
fn[T] openai_responses_part(
  root : T,
  field : (T, String) -> T?,
  single : (T) -> T?,
  text : (T, String) -> String?,
) -> (T, T)? {
  guard field(root, "output").bind(single) is Some(message) &&
    text(message, "type") == Some("message") &&
    text(message, "role") == Some("assistant") &&
    field(message, "content").bind(single) is Some(part) else {
    return None
  }
  Some((message, part))
}

///|
fn openai_responses_message(root : @decode.Cursor) -> StructuredResult {
  guard openai_responses_part(
      root,
      response_field,
      value => {
        if @decode.array_length(value) == Some(1) {
          @decode.element_at(value, 0)
        } else {
          None
        }
      },
      response_text,
    )
    is Some((message, part)) else {
    return InvalidResponse
  }
  if response_field(message, "status") is Some(status) &&
    @decode.text(status) != Ok("completed") {
    return InvalidResponse
  }
  match response_text(part, "type") {
    Some("refusal") if response_text(part, "refusal") is Some(text) &&
      !text.is_empty() => Refused
    Some("output_text") if response_text(part, "text") is Some(text) =>
      Generated(text)
    _ => InvalidResponse
  }
}
