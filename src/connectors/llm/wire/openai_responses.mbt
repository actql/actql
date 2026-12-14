///|
/// Project the single-turn Responses body from the selected model and checked
/// prompt and schema. The caller supplies the same bounded writer used for
/// the other physical requests.
pub fn emit_openai_responses_request(
  writer : @encode.Writer,
  model : String,
  system : String,
  user : String,
  max_output_tokens : Int32,
  schema : Json,
  temperature? : Double,
  top_p? : Double,
) -> Unit raise @encode.EncodeFailure {
  let body : Map[String, Json] = {
    "model": Json::string(model),
    "input": [
      { "role": "system", "content": Json::string(system) },
      {
        "role": "user",
        "content": [{ "type": "input_text", "text": Json::string(user) }],
      },
    ],
    "max_output_tokens": Json::number(max_output_tokens.to_double()),
    "store": false,
    "text": {
      "format": {
        "type": "json_schema",
        "name": "actql_output",
        "strict": true,
        "schema": schema,
      },
    },
  }
  if temperature is Some(value) {
    body["temperature"] = Json::number(value)
  }
  if top_p is Some(value) {
    body["top_p"] = Json::number(value)
  }
  @encode.emit_json(Json::object(body), writer)
}

///|
pub fn project_openai_responses_response(
  root : @decode.Cursor,
) -> StructuredResponse {
  let usage = response_usage(root, "usage", "input_tokens", "output_tokens")
  let status = response_text(root, "status")
  let incomplete_details = response_field(root, "incomplete_details")
  let detail = match incomplete_details {
    Some(details) => response_text(details, "reason")
    None => None
  }
  let reason = if status == Some("incomplete") && detail is Some(_) {
    detail
  } else {
    status
  }
  let result = if response_field(root, "error") is Some(error) &&
    !@decode.is_null(error) {
    let code = response_text(error, "code")
    GenerationFailed(
      if code is Some(_) {
        code
      } else {
        response_text(error, "type")
      },
    )
  } else {
    match status {
      Some("completed") =>
        if incomplete_details is None ||
          (incomplete_details is Some(value) && @decode.is_null(value)) {
          responses_message(root)
        } else {
          InvalidResponse
        }
      Some("incomplete") =>
        match detail {
          Some("content_filter") => Refused
          _ => Incomplete
        }
      Some("failed") => GenerationFailed(None)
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
fn responses_message(root : @decode.Cursor) -> StructuredResult {
  guard response_field(root, "output") is Some(output) &&
    @decode.array_length(output) is Some(count) else {
    return InvalidResponse
  }
  let mut message = None
  for index in 0..<count {
    guard @decode.element_at(output, index) is Some(item) else {
      return InvalidResponse
    }
    match response_text(item, "type") {
      Some("reasoning") => ()
      Some("message") if message is None => message = Some(item)
      _ => return InvalidResponse
    }
  }
  guard message is Some(item) &&
    response_text(item, "role") == Some("assistant") &&
    response_field(item, "content") is Some(content) &&
    @decode.array_length(content) is Some(count) &&
    count > 0 else {
    return InvalidResponse
  }
  if response_field(item, "status") is Some(_) &&
    response_text(item, "status") != Some("completed") {
    return InvalidResponse
  }
  let text = StringBuilder()
  for index in 0..<count {
    guard @decode.element_at(content, index) is Some(part) else {
      return InvalidResponse
    }
    match response_text(part, "type") {
      Some("output_text") =>
        match response_text(part, "text") {
          Some(value) => text.write_string(value)
          None => return InvalidResponse
        }
      Some("refusal") if response_text(part, "refusal") is Some(value) &&
        !value.is_empty() => return Refused
      _ => return InvalidResponse
    }
  }
  Generated(text.to_string())
}
