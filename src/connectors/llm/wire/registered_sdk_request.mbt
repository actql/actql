///|
pub(all) struct RegisteredSdkRequestWire[T] {
  field : (T, String) -> T
  optional_field : (T, String) -> T
  item : (T, Int32) -> T
  text : (String) -> T
  boolean : (Bool) -> T
  record : (Array[(String, T)]) -> T
  array : (FixedArray[T]) -> T
  is_missing : (T) -> Bool
  is_text : (T, String) -> Bool
  is_boolean : (T, Bool) -> Bool
  is_number : (T) -> Bool
  is_string : (T) -> Bool
  number_is : (T, Double) -> Bool
}

///|
fn[T] add_if_present(
  wire : RegisteredSdkRequestWire[T],
  entries : Array[(String, T)],
  name : String,
  value : T,
) -> Unit {
  if !(wire.is_missing)(value) {
    entries.push((name, value))
  }
}

///|
priv struct RegisteredRequest[T] {
  model : T
  name : T
  schema : T
  temperature : T
  top_p : T
  tokens : T
  seed : T
  system : T
  user : T
}

///|
fn[T] text_part(
  wire : RegisteredSdkRequestWire[T],
  kind : String,
  content : T,
) -> T {
  (wire.record)([("type", (wire.text)(kind)), ("text", content)])
}

///|
fn[T] user_message(wire : RegisteredSdkRequestWire[T], content : T) -> T {
  (wire.record)([("role", (wire.text)("user")), ("content", content)])
}

///|
fn[T] structured_chat_format(
  wire : RegisteredSdkRequestWire[T],
  request : RegisteredRequest[T],
) -> T {
  (wire.record)([
    ("type", (wire.text)("json_schema")),
    (
      "json_schema",
      (wire.record)([
        ("name", request.name),
        ("schema", request.schema),
        ("strict", (wire.boolean)(true)),
      ]),
    ),
  ])
}

///|
fn[T] chat_request(
  wire : RegisteredSdkRequestWire[T],
  input : RegisteredRequest[T],
  provider_options : T,
  mistral : Bool,
) -> T {
  let user_text = (wire.field)(
    (wire.item)((wire.field)(input.user, "content"), 0),
    "text",
  )
  let entries = [
    ("model", input.model),
    ("temperature", input.temperature),
    ("top_p", input.top_p),
    ("max_tokens", input.tokens),
    ("response_format", structured_chat_format(wire, input)),
  ]
  if mistral {
    add_if_present(wire, entries, "random_seed", input.seed)
    let system = (wire.record)([
      ("role", (wire.text)("system")),
      ("content", (wire.field)(input.system, "content")),
    ])
    let user = user_message(
      wire,
      (wire.array)([text_part(wire, "text", user_text)]),
    )
    entries.push(("messages", (wire.array)([system, user])))
  } else {
    add_if_present(wire, entries, "seed", input.seed)
    add_if_present(
      wire,
      entries,
      "store",
      (wire.field)((wire.field)(provider_options, "openai"), "store"),
    )
    entries.push(
      ("messages", (wire.array)([input.system, user_message(wire, user_text)])),
    )
  }
  (wire.record)(entries)
}

///|
fn[T] responses_request(
  wire : RegisteredSdkRequestWire[T],
  input : RegisteredRequest[T],
) -> T {
  let user_text = (wire.field)(
    (wire.item)((wire.field)(input.user, "content"), 0),
    "text",
  )
  let user = user_message(
    wire,
    (wire.array)([text_part(wire, "input_text", user_text)]),
  )
  let format = (wire.record)([
    ("type", (wire.text)("json_schema")),
    ("name", input.name),
    ("schema", input.schema),
    ("strict", (wire.boolean)(true)),
  ])
  let entries = [
    ("model", input.model),
    ("input", (wire.array)([input.system, user])),
    ("store", (wire.boolean)(false)),
    ("text", (wire.record)([("format", format)])),
  ]
  add_if_present(wire, entries, "temperature", input.temperature)
  add_if_present(wire, entries, "top_p", input.top_p)
  add_if_present(wire, entries, "max_output_tokens", input.tokens)
  (wire.record)(entries)
}

///|
fn[T] messages_request(
  wire : RegisteredSdkRequestWire[T],
  input : RegisteredRequest[T],
) -> T {
  let format = (wire.record)([
    ("type", (wire.text)("json_schema")),
    ("schema", input.schema),
  ])
  (wire.record)([
    ("model", input.model),
    ("temperature", input.temperature),
    ("max_tokens", input.tokens),
    (
      "system",
      (wire.array)([
        text_part(wire, "text", (wire.field)(input.system, "content")),
      ]),
    ),
    ("messages", (wire.array)([input.user])),
    ("output_config", (wire.record)([("format", format)])),
  ])
}

///|
fn[T] generate_content_request(
  wire : RegisteredSdkRequestWire[T],
  input : RegisteredRequest[T],
) -> T {
  let user_text = (wire.field)(
    (wire.item)((wire.field)(input.user, "content"), 0),
    "text",
  )
  let generation = (wire.record)([
    ("temperature", input.temperature),
    ("topP", input.top_p),
    ("maxOutputTokens", input.tokens),
    ("responseMimeType", (wire.text)("application/json")),
    ("responseJsonSchema", input.schema),
  ])
  let contents = (wire.record)([
    ("role", (wire.text)("user")),
    ("parts", (wire.array)([(wire.record)([("text", user_text)])])),
  ])
  let instructions = (wire.record)([
    (
      "parts",
      (wire.array)([
        (wire.record)([("text", (wire.field)(input.system, "content"))]),
      ]),
    ),
  ])
  (wire.record)([
    ("generationConfig", generation),
    ("contents", (wire.array)([contents])),
    ("systemInstruction", instructions),
  ])
}

///|
pub fn[T] registered_sdk_factory_route_matches(
  wire : RegisteredSdkRequestWire[T],
  sdk_provider : String,
  model_id : String,
  route : T,
) -> Bool {
  let mode = (wire.field)(route, "apiMode")
  let endpoint = (wire.field)(route, "endpoint")
  match sdk_provider {
    "openai.chat" =>
      (wire.is_text)(mode, "chat_completions") &&
      (wire.is_text)(endpoint, "https://api.openai.com/v1/chat/completions")
    "openai.responses" =>
      model_id == "gpt-4.1-mini" &&
      (wire.is_text)((wire.field)(route, "modelId"), model_id) &&
      (wire.is_text)(mode, "responses") &&
      (wire.is_text)(endpoint, "https://api.openai.com/v1/responses")
    "anthropic.messages" =>
      model_id == "claude-sonnet-4-6" &&
      (wire.is_text)(mode, "messages") &&
      (wire.is_text)(endpoint, "https://api.anthropic.com/v1/messages")
    "google.generative-ai" =>
      model_id == "gemini-2.5-flash" &&
      (wire.is_text)(mode, "generate_content") &&
      (wire.is_text)(
        endpoint, "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
      )
    "mistral.chat" =>
      model_id == "mistral-small-2603" &&
      (wire.is_text)((wire.field)(route, "modelId"), model_id) &&
      (wire.is_text)(mode, "chat_completions") &&
      (wire.is_text)(endpoint, "https://api.mistral.ai/v1/chat/completions")
    _ => false
  }
}

///|
/// The original SDK tuples lend JavaScript leaves and the host lends structural
/// equality. This codec owns the exact expected shape, including absent fields.
pub fn[T] registered_sdk_request_matches(
  wire : RegisteredSdkRequestWire[T],
  sdk_provider : String,
  options : T,
  route : T,
  provider_options : T,
  compare_wire : (T) -> Bool,
  same_value : (T, T) -> Bool,
) -> Bool {
  let prompt = (wire.field)(options, "prompt")
  let format = (wire.field)(options, "responseFormat")
  let seed = (wire.field)(options, "seed")
  let top_p = (wire.field)(options, "topP")
  let temperature = (wire.field)(options, "temperature")
  let tokens = (wire.field)(options, "maxOutputTokens")
  let model = (wire.field)(route, "modelId")
  match sdk_provider {
    "openai.chat" => ()
    "openai.responses" => {
      guard registered_sdk_factory_route_matches(
          wire, sdk_provider, "gpt-4.1-mini", route,
        ) &&
        (wire.is_missing)(seed) &&
        (wire.is_boolean)(
          (wire.optional_field)(
            (wire.field)(provider_options, "openai"),
            "store",
          ),
          false,
        ) else {
        return false
      }
    }
    "anthropic.messages" => {
      guard (wire.number_is)(top_p, 1) &&
        (wire.is_missing)(seed) &&
        (wire.is_text)(
          (wire.field)(
            (wire.field)(provider_options, "anthropic"),
            "structuredOutputMode",
          ),
          "outputFormat",
        ) else {
        return false
      }
    }
    "google.generative-ai" => {
      guard (wire.is_missing)(seed) &&
        (wire.is_boolean)(
          (wire.field)(
            (wire.field)(provider_options, "google"),
            "structuredOutputs",
          ),
          true,
        ) else {
        return false
      }
    }
    "mistral.chat" => {
      guard registered_sdk_factory_route_matches(
          wire, sdk_provider, "mistral-small-2603", route,
        ) &&
        (wire.number_is)((wire.field)(prompt, "length"), 2) &&
        (wire.is_text)(
          (wire.optional_field)((wire.item)(prompt, 0), "role"),
          "system",
        ) &&
        (wire.is_text)(
          (wire.optional_field)((wire.item)(prompt, 1), "role"),
          "user",
        ) else {
        return false
      }
      let user_content = (wire.field)((wire.item)(prompt, 1), "content")
      guard (wire.number_is)((wire.field)(user_content, "length"), 1) &&
        (wire.is_text)(
          (wire.field)((wire.item)(user_content, 0), "type"),
          "text",
        ) &&
        (wire.is_number)(tokens) &&
        (wire.is_number)(temperature) &&
        (wire.is_number)(top_p) &&
        (wire.is_text)((wire.optional_field)(format, "type"), "json") &&
        !(wire.is_missing)((wire.field)(format, "schema")) &&
        (wire.is_string)((wire.field)(format, "name")) &&
        (wire.is_missing)((wire.field)(format, "description")) &&
        same_value(
          provider_options,
          (wire.record)([
            (
              "mistral",
              (wire.record)([("strictJsonSchema", (wire.boolean)(true))]),
            ),
          ]),
        ) else {
        return false
      }
    }
    _ => return false
  }
  let input : RegisteredRequest[T] = {
    model,
    name: (wire.field)(format, "name"),
    schema: (wire.field)(format, "schema"),
    temperature,
    top_p,
    tokens,
    seed,
    system: (wire.item)(prompt, 0),
    user: (wire.item)(prompt, 1),
  }
  compare_wire(
    match sdk_provider {
      "openai.chat" => chat_request(wire, input, provider_options, false)
      "openai.responses" => responses_request(wire, input)
      "anthropic.messages" => messages_request(wire, input)
      "google.generative-ai" => generate_content_request(wire, input)
      "mistral.chat" => chat_request(wire, input, provider_options, true)
      _ => return false
    },
  )
}
