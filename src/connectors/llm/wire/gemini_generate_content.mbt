///|
pub fn emit_gemini_generate_content_request(
  writer : @encode.Writer,
  system : String,
  user : String,
  max_output_tokens : Int32,
  schema : Json,
  temperature : Double,
  top_p : Double,
) -> Unit raise @encode.EncodeFailure {
  let body : Json = {
    "systemInstruction": { "parts": [{ "text": Json::string(system) }] },
    "contents": [{ "role": "user", "parts": [{ "text": Json::string(user) }] }],
    "generationConfig": {
      "temperature": Json::number(temperature),
      "topP": Json::number(top_p),
      "maxOutputTokens": Json::number(max_output_tokens.to_double()),
      "responseMimeType": "application/json",
      "responseJsonSchema": schema,
    },
  }
  @encode.emit_json(body, writer)
}

///|
pub fn project_gemini_generate_content_response(
  root : @decode.Cursor,
) -> StructuredResponse {
  let usage = gemini_reported_usage(root)
  let (reason, result) = gemini_content_result(root)
  {
    usage,
    reported_model: response_text(root, "modelVersion"),
    reported_revision: None,
    request_id: response_text(root, "responseId"),
    reason,
    result: if usage.valid {
      result
    } else {
      InvalidResponse
    },
  }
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
    return (Some(block), Refused)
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
    ) => Refused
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
