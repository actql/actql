///|
/// Responses retains its original envelope identity across both routes.
/// Other SDK registrations report normalized structured output.
pub fn registered_sdk_response_codec_id(api_mode : String) -> String {
  if api_mode == openai_responses_http.route.api_mode {
    openai_responses_http.route.codec_id
  } else {
    "actql/registered-sdk-output"
  }
}
