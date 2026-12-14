///|
test "installed Chat checks the selected transport and credential on the exact original binding" {
  let provider = "models/direct"
  let install = "{\"provider_id\":\"models/direct\"}"
  let contract = "{\"required\":[\"model_defaults\"]}"
  let make = (adapter, mode, endpoint, credential) => {
    let config = "{\"provider_id\":\"models/direct\",\"selector\":\"risk\",\"model_id\":\"fixture\",\"adapter_kind\":\"" +
      adapter +
      "\",\"api_mode\":\"" +
      mode +
      "\",\"endpoint\":\"" +
      endpoint +
      "\",\"credential_reference\":\"" +
      credential +
      "\"}"
    let originals = client_program_prepare_model_provider_originals(
      install, contract, config, 4096, 256, 16, 100000,
    ).unwrap()
    let binding = @publication_host.issue_client_model_provider_binding(
      provider,
      originals.0,
      originals.2,
      originals.4,
    ).unwrap()
    (binding, originals.4)
  }
  let https = "https://fixture.invalid/v1/chat/completions"
  let http = "http://fixture.invalid/v1/chat/completions"
  let key = "MODEL_FIXTURE_KEY"
  let portable = make("portable-http", "chat-completions", https, key)
  let insecure = make("portable-http", "chat-completions", http, key)
  let sdk = make("ai-sdk", "chat_completions", https, key)
  let invalid_key = make("portable-http", "chat-completions", https, "9KEY")
  let selected = (
    original : (@publication.RunEvidenceValue, String),
    model,
    endpoint,
    credential,
  ) => {
    select_installed_chat_transport(
      original.0,
      original.1,
      provider,
      "risk",
      model,
      endpoint,
      credential,
      "chat-completions",
    )
  }
  assert_true(
    selected(portable, "fixture", https, key) ==
    Some(
      (
        https,
        key,
        "authorization",
        "Bearer ",
        "actql/openai-chat-envelope",
        None,
      ),
    ),
  )
  assert_true(selected(sdk, "fixture", https, key) is None)
  assert_true(
    @publication_host.client_model_registered_sdk_structured_support(
      sdk.0,
      sdk.1,
      provider,
      "risk",
      "fixture",
      "chat_completions",
      https,
    )
    is None,
  )
  assert_true(selected(portable, "fixture", https, "OTHER_MODEL_KEY") is None)
  assert_true(selected(invalid_key, "fixture", https, "9KEY") is None)
  assert_true(selected(portable, "fixture", https, "") is None)
  assert_true(selected(portable, "foreign", https, key) is None)
  assert_true(selected(insecure, "fixture", http, key) is None)
  assert_true(selected((portable.0, sdk.1), "fixture", https, key) is None)
}
