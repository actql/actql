///|
test "Responses sends only the original input and strict schema without provider storage" {
  let entry = portable_model_http_by_mode("responses").unwrap()
  let provider = entry.generation().unwrap()
  let input : HttpGenerationRequest = {
    model: "bound",
    instructions: "system",
    user: "original",
    temperature: 0.25,
    top_p: 0.8,
    max_output_tokens: 300L,
    seed: None,
  }
  assert_true(provider.request_work(input) is Some(_))
  assert_eq(provider.request_work({ ..input, seed: Some(1L), }), None)
  assert_eq(entry.route().headers.credential_name(), "authorization")
  assert_eq(entry.route().headers.credential_prefix(), "Bearer ")
  let emit = fn(writer : @encode.Writer) -> Unit raise @encode.EncodeFailure {
    provider.emit_request(writer, input, out => {
      @encode.emit_json({ "type": "object" }, out)
    })
  }
  let expected =
    #|{"model":"bound","input":[{"role":"system","content":"system"},{"role":"user","content":[{"type":"input_text","text":"original"}]}],"temperature":0.25,"top_p":0.8,"max_output_tokens":300,"store":false,"text":{"format":{"type":"json_schema","strict":true,"name":"actql_output","schema":{"type":"object"}}}}
  let writer = @encode.writer(expected.length(), 128, 12)
  emit(writer)
  assert_eq(@json.parse(@encode.finish(writer)), @json.parse(expected))
  let small = @encode.writer(expected.length() - 1, 128, 12)
  let result = Ok(emit(small)) catch { issue => Err(issue) }
  assert_true(result is Err(@encode.OutputLimit))
}

///|
test "Responses keeps refusals, incomplete reasons, errors and missing usage distinct" {
  let read = wire => project_openai_responses_envelope(response_fixture(wire))
  let complete = read(
    (
      #|{"status":"completed","id":"r1","model":"reported","incomplete_details":null,"output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"{}"}]}],"usage":{"input_tokens":0}}
    ),
  )
  assert_true(complete.result is Generated("{}"))
  assert_eq(complete.reason, Some("completed"))
  assert_eq(complete.reported_model, Some("reported"))
  assert_eq(complete.request_id, Some("r1"))
  assert_eq(complete.usage.input_tokens, Some(0L))
  assert_eq(complete.usage.output_tokens, None)
  let refusal = read(
    (
      #|{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"refusal","refusal":"declined"}]}],"usage":{"output_tokens":3}}
    ),
  )
  assert_true(refusal.result is Refused)
  assert_eq(refusal.usage.output_tokens, Some(3L))
  let incomplete = read(
    (
      #|{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"{}"}]}]}
    ),
  )
  assert_true(incomplete.result is Incomplete)
  assert_eq(incomplete.reason, Some("max_output_tokens"))
  let blocked = read(
    (
      #|{"status":"incomplete","incomplete_details":{"reason":"content_filter"}}
    ),
  )
  assert_true(blocked.result is SafetyRejected)
  assert_eq(blocked.reason, Some("content_filter"))
  let failure = read(
    (
      #|{"status":"failed","error":{"code":"server_error"}}
    ),
  )
  assert_true(failure.result is GenerationFailed(Some("server_error")))
  assert_eq(failure.usage.input_tokens, None)
  assert_eq(failure.usage.output_tokens, None)
}

///|
test "Responses cannot complete with invalid usage, contradictory status, tool calls or several answers" {
  let body =
    #|{"status":"completed","output":[{"type":"message","role":"assistant","status":"completed","content":[{"type":"output_text","text":"{}"}]}],"usage":{"input_tokens":5,"output_tokens":2}}
  for
    (old, new) in [
      ("output_tokens\":2", "output_tokens\":-1"),
      ("completed", "in_progress"),
      ("assistant", "user"),
      ("output_text", "function_call"),
      ("[{\"type\":\"message\"", "[{}, {\"type\":\"message\""),
      ("[{\"type\":\"output_text\"", "[{}, {\"type\":\"output_text\""),
      ("{\"status\"", "{\"incomplete_details\":{},\"status\""),
      (
        "\"status\":\"completed\",\"content\"", "\"status\":\"incomplete\",\"content\"",
      ),
    ] {
    let facts = project_openai_responses_envelope(
      response_fixture(body.replace(old~, new~)),
    )
    assert_true(facts.result is InvalidResponse)
    assert_eq(facts.usage.input_tokens, Some(5L))
  }
}
