///|
fn parse_registered_request_fixture(wire : String) -> Json? {
  Some(try! @json.parse(wire))
}

///|
fn registered_request_fixture_field(value : Json?, name : String) -> Json? {
  match value {
    Some(Object(fields)) => fields.get(name)
    Some(Array(items)) if name == "length" =>
      Some(Json::number(items.length().to_double()))
    _ => None
  }
}

///|
let registered_request_fixture_wire : RegisteredSdkRequestWire[Json?] = {
  field: registered_request_fixture_field,
  optional_field: registered_request_fixture_field,
  item: (value, index) => {
    match value {
      Some(Array(items)) => items.get(index)
      _ => None
    }
  },
  text: value => Some(Json::string(value)),
  boolean: value => Some(Json::boolean(value)),
  record: fields => {
    Some(
      Json::object(
        Map::from_array(
          fields.map(pair => (pair.0, pair.1.unwrap_or(Json::null()))),
        ),
      ),
    )
  },
  array: items => {
    Some(
      Json::array(
        Array::from_iter(
          items.iter().map(value => value.unwrap_or(Json::null())),
        ),
      ),
    )
  },
  is_missing: value => value is None,
  is_text: (value, expected) => value == Some(Json::string(expected)),
  is_boolean: (value, expected) => value == Some(Json::boolean(expected)),
  is_number: value => value is Some(Number(_)),
  is_string: value => value is Some(String(_)),
  number_is: (value, expected) => value == Some(Json::number(expected)),
}

///|
fn same_test_value(a : Json?, b : Json?) -> Bool {
  a == b
}

///|
fn fixture_route(model : String, mode : String, endpoint : String) -> Json? {
  Some({
    "modelId": Json::string(model),
    "apiMode": Json::string(mode),
    "endpoint": Json::string(endpoint),
  })
}

///|
test "registered model request codecs admit only their original wire" {
  let options = parse_registered_request_fixture(
    (
      #|{"prompt":[{"role":"system","content":"Original instructions"},{"role":"user","content":[{"type":"text","text":"Original input"}]}],"responseFormat":{"type":"json","name":"answer","schema":{"type":"string"}},"temperature":0,"topP":1,"maxOutputTokens":16}
    ),
  )
  let cases = [
    (
      "openai.chat",
      "gpt-4.1-nano",
      "chat_completions",
      "https://api.openai.com/v1/chat/completions",
      (
        #|{"openai":{"store":false}}
      ),
      (
        #|{"model":"gpt-4.1-nano","temperature":0,"top_p":1,"max_tokens":16,"store":false,"messages":[{"role":"system","content":"Original instructions"},{"role":"user","content":"Original input"}],"response_format":{"type":"json_schema","json_schema":{"name":"answer","schema":{"type":"string"},"strict":true}}}
      ),
    ),
    (
      "openai.responses",
      "gpt-4.1-mini",
      "responses",
      "https://api.openai.com/v1/responses",
      (
        #|{"openai":{"store":false}}
      ),
      (
        #|{"model":"gpt-4.1-mini","temperature":0,"top_p":1,"max_output_tokens":16,"store":false,"input":[{"role":"system","content":"Original instructions"},{"role":"user","content":[{"type":"input_text","text":"Original input"}]}],"text":{"format":{"type":"json_schema","name":"answer","schema":{"type":"string"},"strict":true}}}
      ),
    ),
    (
      "anthropic.messages",
      "claude-sonnet-4-6",
      "messages",
      "https://api.anthropic.com/v1/messages",
      (
        #|{"anthropic":{"structuredOutputMode":"outputFormat"}}
      ),
      (
        #|{"model":"claude-sonnet-4-6","temperature":0,"max_tokens":16,"system":[{"type":"text","text":"Original instructions"}],"messages":[{"role":"user","content":[{"type":"text","text":"Original input"}]}],"output_config":{"format":{"type":"json_schema","schema":{"type":"string"}}}}
      ),
    ),
    (
      "google.generative-ai",
      "gemini-2.5-flash",
      "generate_content",
      "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
      (
        #|{"google":{"structuredOutputs":true}}
      ),
      (
        #|{"generationConfig":{"temperature":0,"topP":1,"maxOutputTokens":16,"responseMimeType":"application/json","responseJsonSchema":{"type":"string"}},"contents":[{"role":"user","parts":[{"text":"Original input"}]}],"systemInstruction":{"parts":[{"text":"Original instructions"}]}}
      ),
    ),
    (
      "mistral.chat",
      "mistral-small-2603",
      "chat_completions",
      "https://api.mistral.ai/v1/chat/completions",
      (
        #|{"mistral":{"strictJsonSchema":true}}
      ),
      (
        #|{"model":"mistral-small-2603","temperature":0,"top_p":1,"max_tokens":16,"messages":[{"role":"system","content":"Original instructions"},{"role":"user","content":[{"type":"text","text":"Original input"}]}],"response_format":{"type":"json_schema","json_schema":{"name":"answer","schema":{"type":"string"},"strict":true}}}
      ),
    ),
  ]
  for (provider, model, mode, endpoint, provider_wire, request_wire) in cases {
    let route = fixture_route(model, mode, endpoint)
    let provider_options = parse_registered_request_fixture(provider_wire)
    assert_true(
      registered_sdk_factory_route_matches(
        registered_request_fixture_wire, provider, model, route,
      ),
    )
    assert_false(
      registered_sdk_factory_route_matches(
        registered_request_fixture_wire,
        provider,
        model,
        fixture_route(model, mode, "https://fixture.invalid"),
      ),
    )
    let original = parse_registered_request_fixture(request_wire)
    let extended = parse_registered_request_fixture(
      "{\"extra\":true," + request_wire[1:].to_owned(),
    )
    for (wire, accepted) in [(original, true), (extended, false)] {
      let actual = registered_sdk_request_matches(
        registered_request_fixture_wire,
        provider,
        options,
        route,
        provider_options,
        expected => same_test_value(wire, expected),
        same_test_value,
      )
      assert_eq(actual, accepted)
    }
  }
}

///|
test "registered model request policy refuses unsupported options before inspecting wire" {
  let uninspected = _ => abort("wire inspected after a rejected SDK option")
  let responses = fixture_route(
    "gpt-4.1-mini", "responses", "https://api.openai.com/v1/responses",
  )
  let default_options = parse_registered_request_fixture(
    (
      #|{"prompt":[],"responseFormat":{},"topP":1}
    ),
  )
  assert_false(
    registered_sdk_request_matches(
      registered_request_fixture_wire,
      "openai.responses",
      default_options,
      responses,
      parse_registered_request_fixture(
        (
          #|{"openai":{"store":true}}
        ),
      ),
      uninspected,
      same_test_value,
    ),
  )
  let seeded = parse_registered_request_fixture(
    (
      #|{"prompt":[],"responseFormat":{},"topP":1,"seed":2}
    ),
  )
  assert_false(
    registered_sdk_request_matches(
      registered_request_fixture_wire,
      "anthropic.messages",
      seeded,
      fixture_route("", "", ""),
      parse_registered_request_fixture(
        (
          #|{"anthropic":{"structuredOutputMode":"outputFormat"}}
        ),
      ),
      uninspected,
      same_test_value,
    ),
  )
  assert_false(
    registered_sdk_request_matches(
      registered_request_fixture_wire,
      "google.generative-ai",
      seeded,
      fixture_route("", "", ""),
      parse_registered_request_fixture(
        (
          #|{"google":{"structuredOutputs":true}}
        ),
      ),
      uninspected,
      same_test_value,
    ),
  )
}
