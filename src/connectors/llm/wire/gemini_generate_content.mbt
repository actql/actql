///|
pub fn emit_gemini_generate_content_request(
  writer : @encode.Writer,
  system : String,
  user : String,
  max_output_tokens : Int64,
  schema : Json,
  temperature : Double,
  top_p : Double,
) -> Unit raise @encode.EncodeFailure {
  emit_gemini_generate_content_request_with_schema(
    writer,
    system,
    user,
    max_output_tokens,
    out => @encode.emit_json(schema, out),
    temperature,
    top_p,
  )
}

///|
/// The caller may emit the existing checked schema directly into this writer.
pub fn emit_gemini_generate_content_request_with_schema(
  writer : @encode.Writer,
  system : String,
  user : String,
  max_output_tokens : Int64,
  emit_schema : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
  temperature : Double,
  top_p : Double,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "systemInstruction")
  @encode.emit_json({ "parts": [{ "text": Json::string(system) }] }, writer)
  @encode.key(writer, "contents")
  @encode.emit_json(
    [{ "role": "user", "parts": [{ "text": Json::string(user) }] }],
    writer,
  )
  @encode.key(writer, "generationConfig")
  @encode.begin_object(writer)
  @encode.key(writer, "temperature")
  @encode.number_value(writer, temperature)
  @encode.key(writer, "topP")
  @encode.number_value(writer, top_p)
  @encode.key(writer, "maxOutputTokens")
  @encode.emit_json(output_token_limit(max_output_tokens), writer)
  @encode.key(writer, "responseMimeType")
  @encode.string_value(writer, "application/json")
  @encode.key(writer, "responseJsonSchema")
  emit_schema(writer)
  @encode.end_object(writer)
  @encode.end_object(writer)
}

///|
pub fn project_gemini_generate_content_response(
  root : @decode.Cursor,
) -> StructuredResponse {
  let usage = gemini_reported_usage(root)
  let (reason, result) = gemini_content_result(root)
  structured_response(root, "modelVersion", "responseId", usage, reason, result)
}

///|
fn gemini_reported_usage(root : @decode.Cursor) -> ReportedTokenUsage {
  match response_field(root, "usageMetadata") {
    Some(usage) if @decode.object_length(usage) is Some(_) => {
      let input = gemini_token_total(
        usage, "promptTokenCount", "toolUsePromptTokenCount",
      )
      let output = gemini_token_total(
        usage, "candidatesTokenCount", "thoughtsTokenCount",
      )
      {
        input_tokens: input.unwrap_or(None),
        output_tokens: output.unwrap_or(None),
        valid: input is Ok(_) && output is Ok(_),
      }
    }
    _ =>
      response_usage(
        root, "usageMetadata", "promptTokenCount", "candidatesTokenCount",
      )
  }
}

///|
fn gemini_token_total(
  usage : @decode.Cursor,
  base : String,
  supplement : String,
) -> Result[Int64?, Unit] {
  match response_field(usage, supplement) {
    None => response_tokens(usage, base)
    Some(_) =>
      match (response_tokens(usage, base), response_tokens(usage, supplement)) {
        (Ok(Some(count)), Ok(Some(extra))) => Ok(Some(count + extra))
        (Ok(None), Ok(Some(_))) => Ok(None)
        _ => Err(())
      }
  }
}

///|
fn gemini_content_result(root : @decode.Cursor) -> (String?, StructuredResult) {
  if response_field(root, "error") is Some(error) && !@decode.is_null(error) {
    return (None, GenerationFailed(response_text(error, "status")))
  }
  if response_field(root, "promptFeedback") is Some(feedback) &&
    response_text(feedback, "blockReason") is Some(block) &&
    block != "BLOCK_REASON_UNSPECIFIED" {
    return (Some(block), SafetyRejected)
  }
  match response_field(root, "candidates") {
    None => (None, NoCandidate)
    Some(candidates) =>
      match @decode.array_length(candidates) {
        Some(0) => (None, NoCandidate)
        Some(1) =>
          match @decode.element_at(candidates, 0) {
            Some(candidate) => gemini_candidate(candidate)
            None => (None, InvalidResponse)
          }
        _ => (None, InvalidResponse)
      }
  }
}

///|
fn gemini_candidate(candidate : @decode.Cursor) -> (String?, StructuredResult) {
  let reason = response_text(candidate, "finishReason")
  let result = match reason {
    Some("STOP") => gemini_candidate_text(candidate)
    Some("MAX_TOKENS") => Incomplete
    Some(
      "SAFETY"
      | "RECITATION"
      | "BLOCKLIST"
      | "PROHIBITED_CONTENT"
      | "SPII"
      | "IMAGE_SAFETY"
      | "IMAGE_PROHIBITED_CONTENT"
      | "IMAGE_RECITATION",
    ) => SafetyRejected
    _ => InvalidResponse
  }
  (reason, result)
}

///|
fn gemini_candidate_text(candidate : @decode.Cursor) -> StructuredResult {
  guard response_field(candidate, "content") is Some(content) &&
    response_text(content, "role") == Some("model") &&
    response_field(content, "parts") is Some(parts) &&
    @decode.array_length(parts) is Some(count) else {
    return InvalidResponse
  }
  let text = StringBuilder()
  let mut saw_text = false
  for index in 0..<count {
    guard @decode.element_at(parts, index) is Some(part) else {
      return InvalidResponse
    }
    if response_field(part, "functionCall") is Some(_) {
      return InvalidResponse
    }
    if response_field(part, "thought") is Some(thought) {
      match @decode.boolean(thought) {
        Ok(true) => continue
        Ok(false) => ()
        Err(_) => return InvalidResponse
      }
    }
    guard response_text(part, "text") is Some(value) else {
      return InvalidResponse
    }
    saw_text = true
    text.write_string(value)
  }
  if saw_text {
    Generated(text.to_string())
  } else {
    InvalidResponse
  }
}
