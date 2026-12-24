///|
fn emit_openai_http_request(
  writer : @encode.Writer,
  input : HttpGenerationRequest,
  emit_schema : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "max_tokens")
  @encode.number_value(writer, input.max_output_tokens.to_double())
  @encode.key(writer, "messages")
  @encode.begin_array(writer)
  for (role, content) in [("system", input.instructions), ("user", input.user)] {
    @encode.begin_object(writer)
    @encode.key(writer, "content")
    @encode.string_value(writer, content)
    @encode.key(writer, "role")
    @encode.string_value(writer, role)
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "model")
  @encode.string_value(writer, input.model)
  @encode.key(writer, "n")
  @encode.number_value(writer, 1)
  @encode.key(writer, "response_format")
  @encode.begin_object(writer)
  @encode.key(writer, "json_schema")
  @encode.begin_object(writer)
  @encode.key(writer, "name")
  @encode.string_value(writer, "actql_output")
  @encode.key(writer, "schema")
  emit_schema(writer)
  @encode.key(writer, "strict")
  @encode.bool_value(writer, true)
  @encode.end_object(writer)
  @encode.key(writer, "type")
  @encode.string_value(writer, "json_schema")
  @encode.end_object(writer)
  if input.seed is Some(seed) {
    @encode.key(writer, "seed")
    @encode.number_value(writer, seed.to_double())
  }
  @encode.key(writer, "stream")
  @encode.bool_value(writer, false)
  @encode.key(writer, "temperature")
  @encode.number_value(writer, input.temperature)
  @encode.key(writer, "top_p")
  @encode.number_value(writer, input.top_p)
  @encode.end_object(writer)
}

///|
priv enum OpenAiEnvelopeRole {
  RootEnvelope
  ChoiceEnvelope
  MessageEnvelope
  UsageEnvelope
}

///|
priv struct OpenAiEnvelopeFrame {
  source : @decode.Cursor
  role : OpenAiEnvelopeRole
  mut next : Int32
}

///|
// Selected actual facts only. The entered physical terminal/Artifact keeps
// the complete original wire, including unknown data, until custody retires.
// Do not retain a second decoded root after the envelope child completes.
priv struct OpenAiEnvelopeFacts {
  mut answer : String?
  mut provider_model : String?
  mut provider_request_id : String?
  mut input_tokens : Int64?
  mut output_tokens : Int64?
  mut finish_reason : String?
  mut choices_seen : Bool
  mut index_seen : Bool
  mut message_seen : Bool
  mut role_seen : Bool
  mut refused : Bool
  mut malformed : Bool
}

///|
// A fixed four-role codec: root, one choice, one message and optional usage.
// Unknown fields stay in the retained original; they are not discarded or
// treated as malformed required answers. One field is inspected per advance.
fn scan_chat_envelope_field(
  frames : Array[OpenAiEnvelopeFrame],
  facts : OpenAiEnvelopeFacts,
  role : OpenAiEnvelopeRole,
  name : String,
  value : @decode.Cursor,
) -> Unit {
  match role {
    RootEnvelope =>
      match name {
        "choices" => {
          facts.choices_seen = true
          if @decode.array_length(value) == Some(1) &&
            @decode.element_at(value, 0) is Some(choice) &&
            @decode.object_length(choice) is Some(_) {
            frames.push({ source: choice, role: ChoiceEnvelope, next: 0, })
          } else {
            facts.malformed = true
          }
        }
        "object" =>
          if @decode.text(value) != Ok("chat.completion") {
            facts.malformed = true
          }
        "model" =>
          match optional_response_text(value) {
            Ok(model) => facts.provider_model = model
            Err(_) => facts.malformed = true
          }
        "id" =>
          match optional_response_text(value) {
            Ok(id) => facts.provider_request_id = id
            Err(_) => facts.malformed = true
          }
        "usage" =>
          if !@decode.is_null(value) {
            if @decode.object_length(value) is Some(_) {
              frames.push({ source: value, role: UsageEnvelope, next: 0, })
            } else {
              facts.malformed = true
            }
          }
        _ => ()
      }
    ChoiceEnvelope =>
      match name {
        "index" => {
          facts.index_seen = true
          if @decode.safe_integer(value) != Ok(0L) {
            facts.malformed = true
          }
        }
        "finish_reason" =>
          match optional_response_text(value) {
            Ok(reason) => facts.finish_reason = reason
            Err(_) => facts.malformed = true
          }
        "message" => {
          facts.message_seen = true
          if @decode.object_length(value) is Some(_) {
            frames.push({ source: value, role: MessageEnvelope, next: 0, })
          } else {
            facts.malformed = true
          }
        }
        _ => ()
      }
    MessageEnvelope =>
      match name {
        "role" => {
          facts.role_seen = true
          if @decode.text(value) != Ok("assistant") {
            facts.malformed = true
          }
        }
        "content" =>
          if !@decode.is_null(value) {
            match @decode.text(value) {
              Ok(answer) => facts.answer = Some(answer)
              _ => facts.malformed = true
            }
          }
        "refusal" =>
          match optional_response_text(value) {
            Ok(Some(_)) => facts.refused = true
            Ok(None) => ()
            Err(_) => facts.malformed = true
          }
        "tool_calls" | "annotations" =>
          if !@decode.is_null(value) && @decode.array_length(value) != Some(0) {
            facts.malformed = true
          }
        "audio" => if !@decode.is_null(value) { facts.malformed = true }
        _ => ()
      }
    UsageEnvelope =>
      match name {
        "prompt_tokens" =>
          match optional_response_tokens(value) {
            Ok(tokens) => facts.input_tokens = tokens
            Err(_) => facts.malformed = true
          }
        "completion_tokens" =>
          match optional_response_tokens(value) {
            Ok(tokens) => facts.output_tokens = tokens
            Err(_) => facts.malformed = true
          }
        _ => ()
      }
  }
}

///|
fn openai_response_result(facts : OpenAiEnvelopeFacts) -> StructuredResult {
  if facts.malformed {
    return InvalidResponse
  }
  if facts.refused {
    return Refused
  }
  if facts.finish_reason == Some("length") {
    return Incomplete
  }
  guard facts.choices_seen &&
    facts.index_seen &&
    facts.message_seen &&
    facts.role_seen &&
    facts.finish_reason == Some("stop") &&
    facts.answer is Some(answer) else {
    return InvalidResponse
  }
  Generated(answer)
}

///|
fn start_openai_response(root : @decode.Cursor) -> IncrementalHttpResponse {
  let facts : OpenAiEnvelopeFacts = {
    answer: None,
    provider_model: None,
    provider_request_id: None,
    input_tokens: None,
    output_tokens: None,
    finish_reason: None,
    choices_seen: false,
    index_seen: false,
    message_seen: false,
    role_seen: false,
    refused: false,
    malformed: false,
  }
  let frames : Array[OpenAiEnvelopeFrame] = [
    { source: root, role: RootEnvelope, next: 0, },
  ]
  let usage = () => {
    input_tokens: facts.input_tokens,
    output_tokens: facts.output_tokens,
    valid: !facts.malformed,
  }
  {
    usage,
    advance: () => {
      guard frames.last() is Some(frame) else {
        return Some({
          usage: usage(),
          reported_model: facts.provider_model,
          reported_revision: None,
          request_id: facts.provider_request_id,
          reason: facts.finish_reason,
          result: openai_response_result(facts),
        })
      }
      match @decode.field_at(frame.source, frame.next) {
        Some((name, value)) => {
          frame.next += 1
          scan_chat_envelope_field(frames, facts, frame.role, name, value)
        }
        None => frames.pop() |> ignore
      }
      None
    },
  }
}
