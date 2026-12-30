///|
#external
pub type SdkRequestValue

///|
extern "js" fn field(value : SdkRequestValue, key : String) -> SdkRequestValue = "(value, key) => value[key]"

///|
extern "js" fn optional_field(
  value : SdkRequestValue,
  key : String,
) -> SdkRequestValue = "(value, key) => value?.[key]"

///|
extern "js" fn item(value : SdkRequestValue, index : Int32) -> SdkRequestValue = "(value, index) => value[index]"

///|
extern "js" fn text(value : String) -> SdkRequestValue = "value => value"

///|
extern "js" fn boolean(value : Bool) -> SdkRequestValue = "value => Boolean(value)"

///|
extern "js" fn empty_record() -> SdkRequestValue = "() => ({})"

///|
extern "js" fn set_field(
  target : SdkRequestValue,
  name : String,
  value : SdkRequestValue,
) -> Unit = "(target, name, value) => { target[name] = value; }"

///|
fn record(entries : Array[(String, SdkRequestValue)]) -> SdkRequestValue {
  let target = empty_record()
  for (name, value) in entries {
    set_field(target, name, value)
  }
  target
}

///|
extern "js" fn array(items : FixedArray[SdkRequestValue]) -> SdkRequestValue = "items => items"

///|
extern "js" fn is_missing(value : SdkRequestValue) -> Bool = "value => value === undefined"

///|
extern "js" fn is_text(value : SdkRequestValue, expected : String) -> Bool = "(value, expected) => value === expected"

///|
extern "js" fn is_boolean(value : SdkRequestValue, expected : Bool) -> Bool = "(value, expected) => value === Boolean(expected)"

///|
extern "js" fn is_number(value : SdkRequestValue) -> Bool = "value => typeof value === 'number'"

///|
extern "js" fn is_string(value : SdkRequestValue) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn number_is(value : SdkRequestValue, expected : Double) -> Bool = "(value, expected) => value === expected"

///|
fn add_if_present(
  entries : Array[(String, SdkRequestValue)],
  name : String,
  value : SdkRequestValue,
) -> Unit {
  if !is_missing(value) {
    entries.push((name, value))
  }
}

///|
priv struct RegisteredRequest {
  model : SdkRequestValue
  name : SdkRequestValue
  schema : SdkRequestValue
  temperature : SdkRequestValue
  top_p : SdkRequestValue
  tokens : SdkRequestValue
  seed : SdkRequestValue
  system : SdkRequestValue
  user : SdkRequestValue
}

///|
fn text_part(kind : String, content : SdkRequestValue) -> SdkRequestValue {
  record([("type", text(kind)), ("text", content)])
}

///|
fn user_message(content : SdkRequestValue) -> SdkRequestValue {
  record([("role", text("user")), ("content", content)])
}

///|
fn structured_chat_format(request : RegisteredRequest) -> SdkRequestValue {
  record([
    ("type", text("json_schema")),
    (
      "json_schema",
      record([
        ("name", request.name),
        ("schema", request.schema),
        ("strict", boolean(true)),
      ]),
    ),
  ])
}

///|
fn chat_request(
  input : RegisteredRequest,
  provider_options : SdkRequestValue,
  mistral : Bool,
) -> SdkRequestValue {
  let user_text = field(item(field(input.user, "content"), 0), "text")
  let entries = [
    ("model", input.model),
    ("temperature", input.temperature),
    ("top_p", input.top_p),
    ("max_tokens", input.tokens),
    ("response_format", structured_chat_format(input)),
  ]
  if mistral {
    add_if_present(entries, "random_seed", input.seed)
    let system = record([
      ("role", text("system")),
      ("content", field(input.system, "content")),
    ])
    let user = user_message(array([text_part("text", user_text)]))
    entries.push(("messages", array([system, user])))
  } else {
    add_if_present(entries, "seed", input.seed)
    add_if_present(
      entries,
      "store",
      field(field(provider_options, "openai"), "store"),
    )
    entries.push(("messages", array([input.system, user_message(user_text)])))
  }
  record(entries)
}

///|
fn responses_request(input : RegisteredRequest) -> SdkRequestValue {
  let user_text = field(item(field(input.user, "content"), 0), "text")
  let user = user_message(array([text_part("input_text", user_text)]))
  let format = record([
    ("type", text("json_schema")),
    ("name", input.name),
    ("schema", input.schema),
    ("strict", boolean(true)),
  ])
  let entries = [
    ("model", input.model),
    ("input", array([input.system, user])),
    ("store", boolean(false)),
    ("text", record([("format", format)])),
  ]
  add_if_present(entries, "temperature", input.temperature)
  add_if_present(entries, "top_p", input.top_p)
  add_if_present(entries, "max_output_tokens", input.tokens)
  record(entries)
}

///|
fn messages_request(input : RegisteredRequest) -> SdkRequestValue {
  let format = record([("type", text("json_schema")), ("schema", input.schema)])
  record([
    ("model", input.model),
    ("temperature", input.temperature),
    ("max_tokens", input.tokens),
    ("system", array([text_part("text", field(input.system, "content"))])),
    ("messages", array([input.user])),
    ("output_config", record([("format", format)])),
  ])
}

///|
fn generate_content_request(input : RegisteredRequest) -> SdkRequestValue {
  let user_text = field(item(field(input.user, "content"), 0), "text")
  let generation = record([
    ("temperature", input.temperature),
    ("topP", input.top_p),
    ("maxOutputTokens", input.tokens),
    ("responseMimeType", text("application/json")),
    ("responseJsonSchema", input.schema),
  ])
  let contents = record([
    ("role", text("user")),
    ("parts", array([record([("text", user_text)])])),
  ])
  let instructions = record([
    ("parts", array([record([("text", field(input.system, "content"))])])),
  ])
  record([
    ("generationConfig", generation),
    ("contents", array([contents])),
    ("systemInstruction", instructions),
  ])
}

///|
pub fn registered_sdk_factory_route_matches(
  sdk_provider : String,
  model_id : String,
  route : SdkRequestValue,
) -> Bool {
  let mode = field(route, "apiMode")
  let endpoint = field(route, "endpoint")
  match sdk_provider {
    "openai.chat" =>
      is_text(mode, "chat_completions") &&
      is_text(endpoint, "https://api.openai.com/v1/chat/completions")
    "openai.responses" =>
      model_id == "gpt-4.1-mini" &&
      is_text(field(route, "modelId"), model_id) &&
      is_text(mode, "responses") &&
      is_text(endpoint, "https://api.openai.com/v1/responses")
    "anthropic.messages" =>
      model_id == "claude-sonnet-4-6" &&
      is_text(mode, "messages") &&
      is_text(endpoint, "https://api.anthropic.com/v1/messages")
    "google.generative-ai" =>
      model_id == "gemini-2.5-flash" &&
      is_text(mode, "generate_content") &&
      is_text(
        endpoint, "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent",
      )
    "mistral.chat" =>
      model_id == "mistral-small-2603" &&
      is_text(field(route, "modelId"), model_id) &&
      is_text(mode, "chat_completions") &&
      is_text(endpoint, "https://api.mistral.ai/v1/chat/completions")
    _ => false
  }
}

///|
/// The original SDK tuples lend JavaScript leaves and the host lends structural
/// equality. This codec owns the exact expected shape, including absent fields.
pub fn registered_sdk_request_matches(
  sdk_provider : String,
  options : SdkRequestValue,
  route : SdkRequestValue,
  provider_options : SdkRequestValue,
  compare_wire : (SdkRequestValue) -> Bool,
  same_value : (SdkRequestValue, SdkRequestValue) -> Bool,
) -> Bool {
  let prompt = field(options, "prompt")
  let format = field(options, "responseFormat")
  let seed = field(options, "seed")
  let top_p = field(options, "topP")
  let temperature = field(options, "temperature")
  let tokens = field(options, "maxOutputTokens")
  let model = field(route, "modelId")
  match sdk_provider {
    "openai.chat" => ()
    "openai.responses" => {
      guard registered_sdk_factory_route_matches(
          sdk_provider, "gpt-4.1-mini", route,
        ) &&
        is_missing(seed) &&
        is_boolean(
          optional_field(field(provider_options, "openai"), "store"),
          false,
        ) else {
        return false
      }
    }
    "anthropic.messages" => {
      guard number_is(top_p, 1) &&
        is_missing(seed) &&
        is_text(
          field(field(provider_options, "anthropic"), "structuredOutputMode"),
          "outputFormat",
        ) else {
        return false
      }
    }
    "google.generative-ai" => {
      guard is_missing(seed) &&
        is_boolean(
          field(field(provider_options, "google"), "structuredOutputs"),
          true,
        ) else {
        return false
      }
    }
    "mistral.chat" => {
      guard registered_sdk_factory_route_matches(
          sdk_provider, "mistral-small-2603", route,
        ) &&
        number_is(field(prompt, "length"), 2) &&
        is_text(optional_field(item(prompt, 0), "role"), "system") &&
        is_text(optional_field(item(prompt, 1), "role"), "user") else {
        return false
      }
      let user_content = field(item(prompt, 1), "content")
      guard number_is(field(user_content, "length"), 1) &&
        is_text(field(item(user_content, 0), "type"), "text") &&
        is_number(tokens) &&
        is_number(temperature) &&
        is_number(top_p) &&
        is_text(optional_field(format, "type"), "json") &&
        !is_missing(field(format, "schema")) &&
        is_string(field(format, "name")) &&
        is_missing(field(format, "description")) &&
        same_value(
          provider_options,
          record([("mistral", record([("strictJsonSchema", boolean(true))]))]),
        ) else {
        return false
      }
    }
    _ => return false
  }
  let input : RegisteredRequest = {
    model,
    name: field(format, "name"),
    schema: field(format, "schema"),
    temperature,
    top_p,
    tokens,
    seed,
    system: item(prompt, 0),
    user: item(prompt, 1),
  }
  compare_wire(
    match sdk_provider {
      "openai.chat" => chat_request(input, provider_options, false)
      "openai.responses" => responses_request(input)
      "anthropic.messages" => messages_request(input)
      "google.generative-ai" => generate_content_request(input)
      "mistral.chat" => chat_request(input, provider_options, true)
      _ => return false
    },
  )
}
