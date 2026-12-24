///|
let registered_sdk_envelopes : Map[String, String] = {
  "responses": "actql/openai-responses-envelope",
}

///|
/// The codec identity for a registered SDK wire. The SDK's normalized
/// structured output uses the standard envelope unless the mode declares one.
pub fn registered_sdk_response_codec_id(api_mode : String) -> String {
  registered_sdk_envelopes
  .get(api_mode)
  .unwrap_or("actql/registered-sdk-output")
}
