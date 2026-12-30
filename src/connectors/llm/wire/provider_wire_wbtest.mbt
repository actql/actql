///|
fn response_fixture(wire : String) -> @decode.Cursor {
  let source = @source.parse_json(wire, {
    max_input_bytes: 4096,
    max_nodes: 128,
    max_depth: 12,
  }).unwrap()
  @decode.admit(source, {
    max_nodes: 128,
    max_depth: 12,
    max_string_bytes: 4096,
    max_total_string_bytes: 4096,
  }).unwrap()
}

///|
fn sdk_report_fixture(
  provider : String,
  raw : String,
) -> RegisteredSdkReportedResponse raise {
  let decoded = @json.parse(
    "{\"content\":[{\"type\":\"text\",\"text\":\"{}\"}]," +
    "\"finishReason\":{\"unified\":\"stop\"},\"response\":{\"body\":" +
    raw +
    "}}",
  )
  project_registered_sdk_report(provider, Some(decoded), {
    field: (value, key) => {
      if value is Some(Object(fields)) {
        fields.get(key)
      } else {
        None
      }
    },
    single: value => {
      if value is Some(Array([item])) {
        Some(Some(item))
      } else {
        None
      }
    },
    text: value => if value is Some(String(text)) { Some(text) } else { None },
    tokens: value => {
      if value is Some(Number(number, ..)) {
        Some(number.to_int64())
      } else {
        None
      }
    },
    absent: value => value is None,
    nullish: value => value is None || value is Some(Null),
    object: value => value is Some(Object(_)),
  })
}

///|
test "registered SDK splits reported token zero, absence, and provider supplemental counts" {
  let messages = sdk_report_fixture(
    "anthropic.messages",
    (
      #| {"model":"fixture","id":"response","stop_reason":"end_turn","usage":{"input_tokens":0,"output_tokens":4}}
    ),
  )
  assert_eq(messages.text, Some("{}"))
  assert_eq(messages.input_tokens, Some(0L))
  assert_eq(messages.output_tokens, Some(4L))
  assert_eq(messages.reason, Some("end_turn"))
  assert_eq(sdk_report_fixture("anthropic.messages", "{}").input_tokens, None)
  let content = sdk_report_fixture(
    "google.generative-ai",
    (
      #| {"usageMetadata":{"promptTokenCount":0,"candidatesTokenCount":4,"thoughtsTokenCount":2}}
    ),
  )
  assert_eq(content.input_tokens, Some(0L))
  assert_eq(content.output_tokens, Some(6L))
  let missing_base = sdk_report_fixture(
    "google.generative-ai",
    (
      #| {"usageMetadata":{"thoughtsTokenCount":2}}
    ),
  )
  assert_eq(missing_base.input_tokens, None)
  assert_eq(missing_base.output_tokens, None)
}

///|
test "registered Responses preserves the complete, incomplete and refused Raw envelope" {
  let valid =
    #| {"id":"response","model":"fixture","status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"{}"}]}],"usage":{"input_tokens":3,"output_tokens":4}}
  let report = sdk_report_fixture("openai.responses", valid)
  assert_eq(report.finish, "stop")
  assert_true(report.complete)
  assert_eq(report.text, Some("{}"))
  assert_eq(report.input_tokens, Some(3L))
  assert_eq(report.output_tokens, Some(4L))
  for
    (reason, finish) in [
      ("max_output_tokens", "length"),
      ("content_filter", "content-filter"),
    ] {
    let report = sdk_report_fixture(
      "openai.responses",
      "{\"id\":\"response\",\"model\":\"fixture\",\"status\":\"incomplete\",\"incomplete_details\":{\"reason\":\"" +
      reason +
      "\"},\"usage\":{\"input_tokens\":0}}",
    )
    assert_eq(report.model, Some("fixture"))
    assert_eq(report.request_id, Some("response"))
    assert_eq(report.reason, Some(reason))
    assert_eq(report.finish, finish)
    assert_eq(report.text, None)
    assert_eq(report.input_tokens, Some(0L))
    assert_eq(report.output_tokens, None)
    assert_false(report.complete)
  }
  let refusal =
    #| {"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"refusal","refusal":"fixture"}]}]}
  assert_eq(sdk_report_fixture("openai.responses", refusal).finish, "refusal")
  for
    raw in [
      "{}",
      (
        #| {"status":"in_progress","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"{}"}]}]}
      ),
      (
        #| {"status":"completed","output":[{},{}]}
      ),
      (
        #| {"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"refusal","refusal":false}]}]}
      ),
    ] {
    let report = sdk_report_fixture("openai.responses", raw)
    assert_eq(report.finish, "other")
    assert_eq(report.input_tokens, None)
    assert_eq(report.output_tokens, None)
    assert_false(report.complete)
  }
}

///|
test "registered Chat providers retain Raw refusal and observed metadata" {
  let report = sdk_report_fixture(
    "openai.chat",
    (
      #| {"choices":[{"finish_reason":"stop","message":{"refusal":"fixture"}}],"system_fingerprint":"observed"}
    ),
  )
  assert_eq(report.finish, "refusal")
  assert_eq(report.reason, Some("stop"))
  assert_eq(report.metadata_name, Some("system_fingerprint"))
  assert_eq(report.metadata_value, Some("observed"))
  assert_false(report.complete)
  let report = sdk_report_fixture(
    "mistral.chat",
    (
      #| {"choices":[{"finish_reason":"content_filter"}]}
    ),
  )
  assert_eq(report.finish, "refusal")
  assert_eq(report.reason, Some("content_filter"))
  assert_false(report.complete)
}

///|
test "Messages preserves refusal, cutoff and actual usage separately from text" {
  let complete = project_anthropic_messages_response(
    response_fixture(
      (
        #| {"type":"message","role":"assistant","model":"observed","stop_reason":"end_turn","content":[{"type":"thinking","thinking":"ignored"},{"type":"text","text":"{}"}],"usage":{"output_tokens":0}}
      ),
    ),
  )
  assert_true(complete.result is Generated("{}"))
  assert_eq(complete.usage.input_tokens, None)
  assert_eq(complete.usage.output_tokens, Some(0L))
  assert_true(complete.usage.valid)
  let refused = project_anthropic_messages_response(
    response_fixture(
      (
        #| {"type":"message","stop_reason":"refusal","usage":{"input_tokens":2}}
      ),
    ),
  )
  assert_true(refused.result is Refused)
  assert_eq(refused.usage.input_tokens, Some(2L))
  assert_eq(refused.usage.output_tokens, None)
  assert_true(refused.usage.valid)
  let incomplete = project_anthropic_messages_response(
    response_fixture(
      (
        #| {"type":"message","stop_reason":"max_tokens"}
      ),
    ),
  )
  assert_true(incomplete.result is Incomplete)
  let failure = project_anthropic_messages_response(
    response_fixture(
      (
        #| {"type":"error","error":{"type":"overloaded_error"}}
      ),
    ),
  )
  assert_true(failure.result is GenerationFailed(Some("overloaded_error")))
}

///|
test "GenerateContent separates no candidate and block and keeps zero usage" {
  let empty = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"candidates":[],"usageMetadata":{"promptTokenCount":0}}
      ),
    ),
  )
  assert_true(empty.result is NoCandidate)
  assert_eq(empty.usage.input_tokens, Some(0L))
  assert_eq(empty.usage.output_tokens, None)
  assert_true(empty.usage.valid)
  let refused = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"promptFeedback":{"blockReason":"SAFETY"}}
      ),
    ),
  )
  assert_true(refused.result is SafetyRejected)
  assert_eq(refused.reason, Some("SAFETY"))
  let complete = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"modelVersion":"gemini-actual","responseId":"g1","candidates":[{"finishReason":"STOP","content":{"role":"model","parts":[{"text":"ignored","thought":true},{"text":"{}"}]}}]}
      ),
    ),
  )
  assert_true(complete.result is Generated("{}"))
  assert_eq(complete.reported_model, Some("gemini-actual"))
  assert_eq(complete.reported_revision, None)
  assert_eq(complete.request_id, Some("g1"))
}

///|
test "invalid token counts retain the real count but cannot complete generation" {
  let response = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"candidates":[{"finishReason":"STOP","content":{"role":"model","parts":[{"text":"{}"}]}}],"usageMetadata":{"promptTokenCount":7,"candidatesTokenCount":-1}}
      ),
    ),
  )
  assert_true(response.result is InvalidResponse)
  assert_eq(response.usage.input_tokens, Some(7L))
  assert_eq(response.usage.output_tokens, None)
  assert_false(response.usage.valid)
}

///|
test "structured requests match the pinned SDK wire and existing request verifiers" {
  let schema : Json = {
    "type": "object",
    "properties": { "x": { "type": "string" } },
    "required": ["x"],
    "additionalProperties": false,
  }
  // Captured from the actual SDK methods by replacing fetch with a recorder.
  let messages_wire =
    #| {"model":"claude-sonnet-4-6","max_tokens":64,"temperature":0.2,"output_config":{"format":{"type":"json_schema","schema":{"type":"object","properties":{"x":{"type":"string"}},"additionalProperties":false,"required":["x"]}}},"system":[{"type":"text","text":"system"}],"messages":[{"role":"user","content":[{"type":"text","text":"input"}]}]}
  let messages = @encode.writer(4096, 128, 12)
  emit_anthropic_messages_request_with_schema(
    messages,
    "claude-sonnet-4-6",
    "system",
    "input",
    64,
    out => @encode.emit_json(schema, out),
    0.2,
  )
  assert_eq(@json.parse(@encode.finish(messages)), @json.parse(messages_wire))

  let gemini_wire =
    #| {"generationConfig":{"maxOutputTokens":64,"temperature":0.2,"topP":0.9,"responseMimeType":"application/json","responseJsonSchema":{"type":"object","required":["x"],"properties":{"x":{"type":"string"}},"additionalProperties":false}},"contents":[{"role":"user","parts":[{"text":"input"}]}],"systemInstruction":{"parts":[{"text":"system"}]}}
  let gemini = @encode.writer(4096, 128, 12)
  emit_gemini_generate_content_request_with_schema(
    gemini,
    "system",
    "input",
    64,
    out => @encode.emit_json(schema, out),
    0.2,
    0.9,
  )
  assert_eq(@json.parse(@encode.finish(gemini)), @json.parse(gemini_wire))
}

///|
test "Gemini adds reported supplementary counts without fabricating missing base usage" {
  let result = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"usageMetadata":{"promptTokenCount":3,"toolUsePromptTokenCount":2,"candidatesTokenCount":7,"thoughtsTokenCount":4}}
      ),
    ),
  )
  assert_eq(result.usage.input_tokens, Some(5L))
  assert_eq(result.usage.output_tokens, Some(11L))
  assert_true(result.usage.valid)
  let absent = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"usageMetadata":{"thoughtsTokenCount":4}}
      ),
    ),
  )
  assert_eq(absent.usage.output_tokens, None)
  assert_true(absent.usage.valid)
}

///|
test "Malformed provider identifiers cannot be hidden as missing facts" {
  let messages = project_anthropic_messages_response(
    response_fixture(
      (
        #| {"type":"message","role":"assistant","id":"m1","model":"","stop_reason":"end_turn","content":[{"type":"text","text":"{}"}]}
      ),
    ),
  )
  assert_true(messages.result is InvalidResponse)
  assert_eq(messages.request_id, Some("m1"))
  let gemini = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"responseId":[],"candidates":[{"finishReason":"STOP","content":{"role":"model","parts":[{"text":"{}"}]}}]}
      ),
    ),
  )
  assert_true(gemini.result is InvalidResponse)
}

///|
test "GenerateContent does not use text or thought to mask a function call" {
  let answer = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"candidates":[{"finishReason":"STOP","content":{"role":"model","parts":[{"text":"{}","functionCall":{"name":"foreign","args":{}}}]}}]}
      ),
    ),
  )
  assert_true(answer.result is InvalidResponse)
  let thought = project_gemini_generate_content_response(
    response_fixture(
      (
        #| {"candidates":[{"finishReason":"STOP","content":{"role":"model","parts":[{"thought":true,"functionCall":{"name":"foreign","args":{}}},{"text":"{}"}]}}]}
      ),
    ),
  )
  assert_true(thought.result is InvalidResponse)
}

///|
test "Provider request writers refuse a byte or node limit before finalization" {
  let schema : Json = { "type": "object", "properties": {} }
  let codecs : Array[(@encode.Writer) -> Unit raise @encode.EncodeFailure] = [
    writer => {
      emit_anthropic_messages_request_with_schema(
        writer,
        "model",
        "sys",
        "input",
        16,
        out => @encode.emit_json(schema, out),
        0.2,
      )
    },
    writer => {
      emit_gemini_generate_content_request_with_schema(
        writer,
        "sys",
        "input",
        16,
        out => @encode.emit_json(schema, out),
        0.2,
        1.0,
      )
    },
  ]
  for emit in codecs {
    let full = @encode.writer(4096, 128, 12)
    emit(full)
    let expected = @encode.finish(full)
    let exact = @encode.writer(expected.length(), 128, 12)
    emit(exact)
    assert_eq(@encode.finish(exact), expected)
    for
      writer in [
        @encode.writer(expected.length() - 1, 128, 12),
        @encode.writer(4096, 1, 12),
        @encode.writer(4096, 128, 1),
      ] {
      let result = Ok(emit(writer)) catch { issue => Err(issue) }
      assert_true(result is Err(@encode.OutputLimit))
      let finishing = Ok(@encode.finish(writer)) catch { issue => Err(issue) }
      assert_true(finishing is Err(_))
    }
  }
}

///|
test "Structured provider codecs preserve checked Int64 token options" {
  let schema : Json = { "type": "object", "properties": {} }
  let codecs : Array[
    ((@encode.Writer, Int64) -> Unit raise @encode.EncodeFailure, String),
  ] = [
    (
      (writer, limit) => {
        emit_anthropic_messages_request_with_schema(
          writer,
          "model",
          "sys",
          "input",
          limit,
          out => @encode.emit_json(schema, out),
          0.2,
        )
      },
      "max_tokens",
    ),
    (
      (writer, limit) => {
        emit_gemini_generate_content_request_with_schema(
          writer,
          "sys",
          "input",
          limit,
          out => @encode.emit_json(schema, out),
          0.2,
          1.0,
        )
      },
      "maxOutputTokens",
    ),
  ]
  for codec in codecs {
    let (emit, field) = codec
    let admitted = @encode.writer(4096, 128, 12)
    emit(admitted, 9007199254740991L)
    let json = @json.parse(@encode.finish(admitted))
    let body = if field == "maxOutputTokens" {
      match json {
        Object(values) => values["generationConfig"]
        _ => fail("configuration missing")
      }
    } else {
      json
    }
    match body {
      Object(values) =>
        assert_eq(values[field], Json::number(9007199254740991.0))
      _ => fail("provider body missing")
    }
    let refused = @encode.writer(4096, 128, 12)
    let result = Ok(emit(refused, 9007199254740992L)) catch {
      issue => Err(issue)
    }
    assert_true(result is Err(@encode.InvalidNumber))
  }
}

///|
test "installed HTTP protocols bind their Project provider and response envelope" {
  for
    (api_mode, kind, codec, basis) in [
      (
        "chat-completions", "openai", "actql/openai-chat-envelope", "generation_finish",
      ),
      (
        "responses", "openai", "actql/openai-responses-envelope", "generation_finish",
      ),
      (
        "anthropic-messages", "anthropic", "actql/anthropic-messages-envelope", "generation_finish",
      ),
      (
        "gemini-generate-content", "google", "actql/gemini-generate-content-envelope",
        "generation_finish",
      ),
      (
        "typesafe-decision", "typesafe", "actql/typesafe-decision-envelope", "native_decision",
      ),
    ] {
    let provider = portable_model_http_by_mode(api_mode).unwrap()
    assert_eq(provider.route().project_provider_kind, kind)
    assert_eq(provider.route().codec_id, codec)
    assert_eq(provider.completion_basis(), basis)
  }
}

///|
test "portable provider registrations own unique modes and codecs" {
  let modes : Set[String] = Set([])
  let codecs : Set[String] = Set([])
  for provider in portable_model_http_providers() {
    assert_false(modes.contains(provider.route().api_mode))
    assert_false(codecs.contains(provider.route().codec_id))
    modes.insert(provider.route().api_mode)
    codecs.insert(provider.route().codec_id)
    assert_true(
      portable_model_http_by_mode(provider.route().api_mode) == Some(provider),
    )
    assert_true(
      portable_model_http_by_codec(provider.route().codec_id) == Some(provider),
    )
    assert_false(provider.route().headers.credential_name().is_empty())
  }
  assert_true(modes.contains(default_portable_generation_http().api_mode()))
  assert_true(portable_model_http_by_mode("unknown") is None)
  assert_true(portable_model_http_by_codec("unknown") is None)
}

///|
test "registered SDK response codecs preserve the bound envelope identity" {
  assert_eq(
    registered_sdk_response_codec_id("responses"),
    "actql/openai-responses-envelope",
  )
  for
    mode in [
      "chat-completions", "anthropic-messages", "gemini-generate-content", "external-mode",
    ] {
    assert_eq(
      registered_sdk_response_codec_id(mode),
      "actql/registered-sdk-output",
    )
  }
}
