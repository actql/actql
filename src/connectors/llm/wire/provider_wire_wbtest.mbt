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
test "Responses distinguishes completion, refusal and incomplete output" {
  let complete = project_openai_responses_response(
    response_fixture(
      (
        #| {"id":"r1","model":"observed","status":"completed","output":[{"type":"message","status":"completed","role":"assistant","content":[{"type":"output_text","text":"{\"x\":1}"}]}],"usage":{"input_tokens":0}}
      ),
    ),
  )
  assert_true(complete.result is Generated("{\"x\":1}"))
  assert_eq(complete.usage.input_tokens, Some(0L))
  assert_eq(complete.usage.output_tokens, None)
  assert_true(complete.usage.valid)
  assert_eq(complete.reported_model, Some("observed"))
  assert_eq(complete.request_id, Some("r1"))
  let refused = project_openai_responses_response(
    response_fixture(
      (
        #| {"status":"completed","output":[{"type":"message","status":"completed","role":"assistant","content":[{"type":"refusal","refusal":"declined"}]}],"usage":{"output_tokens":12}}
      ),
    ),
  )
  assert_true(refused.result is Refused)
  assert_eq(refused.usage.input_tokens, None)
  assert_eq(refused.usage.output_tokens, Some(12L))
  assert_true(refused.usage.valid)
  let incomplete = project_openai_responses_response(
    response_fixture(
      (
        #| {"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output":[]}
      ),
    ),
  )
  assert_true(incomplete.result is Incomplete)
  assert_eq(incomplete.reason, Some("max_output_tokens"))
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
test "Jev body matches the pinned SDK and keeps opaque keys and state" {
  let writer = @encode.writer(4096, 128, 12)
  let state : Json = ["é\r\né\n😀", 0, false, null, { "text": "" }]
  let questions : Map[String, Json] = {
    "constructor": {
      "type": "choice",
      "instructions": "",
      "criteria": { "constructor": "", "toString": "é\r\n", "other": "é" },
    },
    "score": {
      "type": "score",
      "instructions": "é\r\n",
      "criteria": ["", "middle", "high"],
    },
    "boolean": { "type": "boolean", "instructions": "" },
  }
  emit_jev_decision_request(writer, "jev-latest", state, questions)
  // Captured using the real @ai-sdk/typesafe-ai 3.0.13 transport interceptor.
  let pinned_sdk_wire =
    #| {"model":"jev-latest","state":["é\r\né\n😀",0,false,null,{"text":""}],"questions":{"constructor":{"type":"choice","instructions":"","criteria":{"constructor":"","toString":"é\r\n","other":"é"}},"score":{"type":"score","instructions":"é\r\n","criteria":["","middle","high"]},"boolean":{"type":"noul","instructions":""}}}
  assert_eq(@json.parse(@encode.finish(writer)), @json.parse(pinned_sdk_wire))
  assert_eq(questions["boolean"], { "type": "boolean", "instructions": "" })
}

///|
test "Jev reports missing token quantities and model without SDK defaults" {
  let (missing_model, missing_usage) = observe_jev_decision_response(
    response_fixture(
      (
        #| {"answers":{"boolean":{"type":"noul","noul":0}}}
      ),
    ),
  ).unwrap()
  assert_eq(missing_model, None)
  assert_eq(missing_usage.input_tokens, None)
  assert_eq(missing_usage.output_tokens, None)
  assert_true(missing_usage.valid)
  let (model, usage) = observe_jev_decision_response(
    response_fixture(
      (
        #| {"model":"observed","usage":{"input_tokens":0,"output_tokens":3},"answers":{"boolean":{"type":"noul","noul":0.25}}}
      ),
    ),
  ).unwrap()
  assert_eq(model, Some("observed"))
  assert_eq(usage.input_tokens, Some(0L))
  assert_eq(usage.output_tokens, Some(3L))
  assert_true(usage.valid)
}

///|
test "Jev rejects malformed model identifiers and preserves a null model as missing" {
  for
    body in [
      "{\"model\":7}", "{\"model\":false}", "{\"model\":{}}", "{\"model\":[]}", "{\"model\":\"\"}",
    ] {
    assert_true(observe_jev_decision_response(response_fixture(body)) is Err(_))
  }
  let (null_model, missing_usage) = observe_jev_decision_response(
    response_fixture("{\"model\":null}"),
  ).unwrap()
  assert_eq(null_model, None)
  assert_eq(missing_usage.input_tokens, None)
  assert_eq(missing_usage.output_tokens, None)
  assert_true(missing_usage.valid)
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
  let responses_wire =
    #| {"model":"gpt-4.1-mini","input":[{"role":"system","content":"system"},{"role":"user","content":[{"type":"input_text","text":"input"}]}],"temperature":0.2,"top_p":0.9,"max_output_tokens":64,"text":{"format":{"type":"json_schema","strict":true,"name":"actql_output","schema":{"type":"object","properties":{"x":{"type":"string"}},"required":["x"],"additionalProperties":false}}},"store":false}
  let responses = @encode.writer(4096, 128, 12)
  emit_openai_responses_request(
    responses,
    "gpt-4.1-mini",
    "system",
    "input",
    64,
    schema,
    temperature=0.2,
    top_p=0.9,
  )
  assert_eq(@json.parse(@encode.finish(responses)), @json.parse(responses_wire))

  let messages_wire =
    #| {"model":"claude-sonnet-4-6","max_tokens":64,"temperature":0.2,"output_config":{"format":{"type":"json_schema","schema":{"type":"object","properties":{"x":{"type":"string"}},"additionalProperties":false,"required":["x"]}}},"system":[{"type":"text","text":"system"}],"messages":[{"role":"user","content":[{"type":"text","text":"input"}]}]}
  let messages = @encode.writer(4096, 128, 12)
  emit_anthropic_messages_request(
    messages, "claude-sonnet-4-6", "system", "input", 64, schema, 0.2,
  )
  assert_eq(@json.parse(@encode.finish(messages)), @json.parse(messages_wire))

  let gemini_wire =
    #| {"generationConfig":{"maxOutputTokens":64,"temperature":0.2,"topP":0.9,"responseMimeType":"application/json","responseJsonSchema":{"type":"object","required":["x"],"properties":{"x":{"type":"string"}},"additionalProperties":false}},"contents":[{"role":"user","parts":[{"text":"input"}]}],"systemInstruction":{"parts":[{"text":"system"}]}}
  let gemini = @encode.writer(4096, 128, 12)
  emit_gemini_generate_content_request(
    gemini, "system", "input", 64, schema, 0.2, 0.9,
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
test "Responses accepts only the original single-item structured profile" {
  for
    wire in [
      // The pinned adapter reports both shapes as "other".
      (
        #| {"status":"completed","output":[{"type":"reasoning"},{"type":"message","role":"assistant","content":[{"type":"output_text","text":"{}"}]}]}
      ),
      (
        #| {"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"{"},{"type":"output_text","text":"}"}]}]}
      ),
      (
        #| {"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"{}"},{"type":"refusal","refusal":"no"}]}]}
      ),
      (
        #| {"status":"incomplete","incomplete_details":{"reason":"other"}}
      ),
    ] {
    let response = project_openai_responses_response(response_fixture(wire))
    assert_true(response.result is InvalidResponse)
  }
  let filtered = project_openai_responses_response(
    response_fixture(
      (
        #| {"status":"incomplete","incomplete_details":{"reason":"content_filter"}}
      ),
    ),
  )
  assert_true(filtered.result is SafetyRejected)
  assert_eq(filtered.reason, Some("content_filter"))
}

///|
test "Malformed provider identifiers cannot be hidden as missing facts" {
  let responses = project_openai_responses_response(
    response_fixture(
      (
        #| {"id":false,"model":"observed","status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"{}"}]}],"usage":{"input_tokens":0}}
      ),
    ),
  )
  assert_true(responses.result is InvalidResponse)
  assert_eq(responses.reported_model, Some("observed"))
  assert_eq(responses.usage.input_tokens, Some(0L))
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
  let null_id = project_openai_responses_response(
    response_fixture(
      (
        #| {"id":null,"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"{}"}]}]}
      ),
    ),
  )
  assert_true(null_id.result is Generated("{}"))
  assert_eq(null_id.request_id, None)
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
  let state : Json = ["one", "two"]
  let questions : Map[String, Json] = {
    "choice": { "type": "boolean", "instructions": "" },
  }
  let codecs : Array[(@encode.Writer) -> Unit raise @encode.EncodeFailure] = [
    writer => {
      emit_openai_responses_request(writer, "model", "sys", "input", 16, schema)
    },
    writer => {
      emit_anthropic_messages_request(
        writer, "model", "sys", "input", 16, schema, 0.2,
      )
    },
    writer => {
      emit_gemini_generate_content_request(
        writer, "sys", "input", 16, schema, 0.2, 1.0,
      )
    },
    writer => emit_jev_decision_request(writer, "model", state, questions),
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
        emit_openai_responses_request(
          writer, "model", "sys", "input", limit, schema,
        )
      },
      "max_output_tokens",
    ),
    (
      (writer, limit) => {
        emit_anthropic_messages_request(
          writer, "model", "sys", "input", limit, schema, 0.2,
        )
      },
      "max_tokens",
    ),
    (
      (writer, limit) => {
        emit_gemini_generate_content_request(
          writer, "sys", "input", limit, schema, 0.2, 1.0,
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
test "provider HTTP metadata preserves the captured SDK header layout" {
  for
    (headers, credential, prefix, provider_header) in [
      (openai_http_headers(), "authorization", "Bearer ", None),
      (
        anthropic_messages_http_headers(),
        "x-api-key",
        "",
        Some(("anthropic-version", "2023-06-01")),
      ),
      (gemini_generate_content_http_headers(), "x-goog-api-key", "", None),
      (jev_decision_http_headers(), "authorization", "Bearer ", None),
    ] {
    assert_eq(headers.credential_name(), credential)
    assert_eq(headers.credential_prefix(), prefix)
    assert_eq(headers.provider_header(), provider_header)
  }
}
