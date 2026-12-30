///|
/// Primitive reads of one settled SDK decode. The caller still holds the
/// original response receipt and owns the SDK's physical decode.
pub(all) struct RegisteredSdkReportReader[T] {
  field : (T, String) -> T
  single : (T) -> T?
  text : (T) -> String?
  tokens : (T) -> Int64?
  absent : (T) -> Bool
  nullish : (T) -> Bool
  object : (T) -> Bool
}

///|
pub(all) struct RegisteredSdkReportedResponse {
  text : String?
  finish : String
  input_tokens : Int64?
  output_tokens : Int64?
  model : String?
  request_id : String?
  reason : String?
  complete : Bool
  metadata_name : String?
  metadata_value : String?
}

///|
priv struct RegisteredSdkRawFacts {
  input_tokens : Int64?
  output_tokens : Int64?
  model : String?
  request_id : String?
  reason : String?
  outcome : String?
  metadata_name : String?
  metadata_value : String?
}

///|
fn[T] RegisteredSdkReportReader::field_text(
  self : Self[T],
  value : T,
  key : String,
) -> String? {
  (self.text)((self.field)(value, key))
}

///|
fn[T] RegisteredSdkReportReader::reported_text(
  self : Self[T],
  value : T,
) -> String? {
  (self.text)(value).filter(text => !text.is_empty() && text.length() <= 256)
}

///|
fn[T] RegisteredSdkReportReader::reported_field(
  self : Self[T],
  value : T,
  key : String,
) -> String? {
  self.reported_text((self.field)(value, key))
}

///|
fn[T] RegisteredSdkReportReader::gemini_total(
  self : Self[T],
  value : T,
  base : String,
  extra : String,
) -> Int64? {
  let input = (self.tokens)((self.field)(value, base))
  let supplement = (self.field)(value, extra)
  if (self.absent)(supplement) {
    input
  } else {
    combine_gemini_reported_tokens(Ok(input), Ok((self.tokens)(supplement))).unwrap_or(
      None,
    )
  }
}

///|
fn[T] registered_sdk_chat_facts(
  raw : T,
  reader : RegisteredSdkReportReader[T],
  mistral : Bool,
) -> RegisteredSdkRawFacts {
  let usage = (reader.field)(raw, "usage")
  let choice = (reader.single)((reader.field)(raw, "choices"))
  let reason = choice.bind(choice => {
    reader.reported_field(choice, "finish_reason")
  })
  let refused = if mistral {
    reason == Some("content_filter")
  } else {
    choice
    .bind(choice => {
      reader.field_text((reader.field)(choice, "message"), "refusal")
    })
    .map_or(false, value => !value.is_empty())
  }
  {
    input_tokens: (reader.tokens)((reader.field)(usage, "prompt_tokens")),
    output_tokens: (reader.tokens)((reader.field)(usage, "completion_tokens")),
    model: reader.reported_field(raw, "model"),
    request_id: reader.reported_field(raw, "id"),
    reason,
    outcome: if refused {
      Some("refusal")
    } else {
      None
    },
    metadata_name: if !mistral && (reader.object)(raw) {
      Some("system_fingerprint")
    } else {
      None
    },
    metadata_value: if mistral {
      None
    } else {
      reader.reported_field(raw, "system_fingerprint")
    },
  }
}

///|
fn[T] registered_sdk_openai_responses_outcome(
  raw : T,
  reader : RegisteredSdkReportReader[T],
  status : String?,
  incomplete : String?,
  details : T,
) -> String {
  match incomplete {
    Some("max_output_tokens") => return "length"
    Some("content_filter") => return "content-filter"
    _ => ()
  }
  guard status == Some("completed") &&
    (reader.nullish)(details) &&
    openai_responses_part(
      raw,
      (value, name) => {
        let field = (reader.field)(value, name)
        if (reader.absent)(field) {
          None
        } else {
          Some(field)
        }
      },
      reader.single,
      (value, name) => reader.field_text(value, name),
    )
    is Some((_, part)) else {
    return "other"
  }
  match reader.field_text(part, "type") {
    Some("refusal") if reader.field_text(part, "refusal") is Some(text) &&
      !text.is_empty() => "refusal"
    Some("output_text") if reader.field_text(part, "text") is Some(_) => "stop"
    _ => "other"
  }
}

///|
fn[T] registered_sdk_openai_responses_facts(
  raw : T,
  reader : RegisteredSdkReportReader[T],
) -> RegisteredSdkRawFacts {
  let usage = (reader.field)(raw, "usage")
  let status = reader.field_text(raw, "status")
  let details = (reader.field)(raw, "incomplete_details")
  let incomplete = if status == Some("incomplete") {
    reader.field_text(details, "reason")
  } else {
    None
  }
  let reason = if status == Some("incomplete") {
    let reason = (reader.field)(details, "reason")
    if (reader.nullish)(reason) {
      status
    } else {
      reader.reported_text(reason)
    }
  } else {
    status
  }
  let outcome = registered_sdk_openai_responses_outcome(
    raw, reader, status, incomplete, details,
  )
  {
    input_tokens: (reader.tokens)((reader.field)(usage, "input_tokens")),
    output_tokens: (reader.tokens)((reader.field)(usage, "output_tokens")),
    model: reader.reported_field(raw, "model"),
    request_id: reader.reported_field(raw, "id"),
    reason: reason.filter(value => !value.is_empty() && value.length() <= 256),
    outcome: Some(outcome),
    metadata_name: None,
    metadata_value: None,
  }
}

///|
fn[T] registered_sdk_raw_facts(
  provider : String,
  raw : T,
  reader : RegisteredSdkReportReader[T],
) -> RegisteredSdkRawFacts {
  match provider {
    "openai.chat" => registered_sdk_chat_facts(raw, reader, false)
    "mistral.chat" => registered_sdk_chat_facts(raw, reader, true)
    "openai.responses" if (reader.object)(raw) =>
      registered_sdk_openai_responses_facts(raw, reader)
    "anthropic.messages" => {
      let usage = (reader.field)(raw, "usage")
      let reason = reader.reported_field(raw, "stop_reason")
      {
        input_tokens: (reader.tokens)((reader.field)(usage, "input_tokens")),
        output_tokens: (reader.tokens)((reader.field)(usage, "output_tokens")),
        model: reader.reported_field(raw, "model"),
        request_id: reader.reported_field(raw, "id"),
        reason,
        outcome: if reason == Some("refusal") {
          Some("refusal")
        } else {
          None
        },
        metadata_name: None,
        metadata_value: None,
      }
    }
    "google.generative-ai" => {
      let usage = (reader.field)(raw, "usageMetadata")
      let reason = (reader.single)((reader.field)(raw, "candidates"))
        .bind(candidate => {
          let reason = (reader.field)(candidate, "finishReason")
          if (reader.nullish)(reason) {
            None
          } else {
            Some(reason)
          }
        })
        .unwrap_or_else(() => {
          (reader.field)((reader.field)(raw, "promptFeedback"), "blockReason")
        })
      {
        input_tokens: reader.gemini_total(
          usage, "promptTokenCount", "toolUsePromptTokenCount",
        ),
        output_tokens: reader.gemini_total(
          usage, "candidatesTokenCount", "thoughtsTokenCount",
        ),
        model: reader.reported_field(raw, "modelVersion"),
        request_id: reader.reported_field(raw, "responseId"),
        reason: reader.reported_text(reason),
        outcome: None,
        metadata_name: None,
        metadata_value: None,
      }
    }
    _ =>
      {
        input_tokens: None,
        output_tokens: None,
        model: None,
        request_id: None,
        reason: None,
        outcome: None,
        metadata_name: None,
        metadata_value: None,
      }
  }
}

///|
/// Provider facts come from Raw only. Only the SDK's normalized *finish* may
/// serve as fallback, and the only answer comes from its single decoded text.
pub fn[T] read_registered_sdk_report(
  provider : String,
  decoded : T,
  reader : RegisteredSdkReportReader[T],
) -> RegisteredSdkReportedResponse {
  let raw = (reader.field)((reader.field)(decoded, "response"), "body")
  let facts = registered_sdk_raw_facts(provider, raw, reader)
  let finish = facts.outcome.unwrap_or_else(() => {
    reader
    .field_text((reader.field)(decoded, "finishReason"), "unified")
    .unwrap_or("unknown")
  })
  let text = if finish == "stop" {
    (reader.single)((reader.field)(decoded, "content")).bind(item => {
      if reader.field_text(item, "type") == Some("text") {
        reader.field_text(item, "text")
      } else {
        None
      }
    })
  } else {
    None
  }
  {
    text,
    finish,
    input_tokens: facts.input_tokens,
    output_tokens: facts.output_tokens,
    model: facts.model,
    request_id: facts.request_id,
    reason: facts.reason,
    complete: text is Some(_),
    metadata_name: facts.metadata_name,
    metadata_value: facts.metadata_value,
  }
}
