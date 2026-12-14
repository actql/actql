///|
/// Fixed HTTP metadata supplied by a selected provider declaration. The
/// transport supplies credential material through its existing custody.
struct ProviderHttpHeaders {
  credential_name : String
  credential_prefix : String
  provider_header : (String, String)?
}

///|
pub fn ProviderHttpHeaders::credential_name(
  self : ProviderHttpHeaders,
) -> String {
  self.credential_name
}

///|
pub fn ProviderHttpHeaders::credential_prefix(
  self : ProviderHttpHeaders,
) -> String {
  self.credential_prefix
}

///|
/// The optional public header is independent of the credential header.
pub fn ProviderHttpHeaders::provider_header(
  self : ProviderHttpHeaders,
) -> (String, String)? {
  self.provider_header
}

///|
let bearer_http_headers : ProviderHttpHeaders = {
  credential_name: "authorization",
  credential_prefix: "Bearer ",
  provider_header: None,
}

///|
/// Used by both OpenAI Chat Completions and OpenAI Responses.
pub fn openai_http_headers() -> ProviderHttpHeaders {
  bearer_http_headers
}

///|
pub fn anthropic_messages_http_headers() -> ProviderHttpHeaders {
  {
    credential_name: "x-api-key",
    credential_prefix: "",
    provider_header: Some(("anthropic-version", "2023-06-01")),
  }
}

///|
pub fn gemini_generate_content_http_headers() -> ProviderHttpHeaders {
  {
    credential_name: "x-goog-api-key",
    credential_prefix: "",
    provider_header: None,
  }
}

///|
pub fn jev_decision_http_headers() -> ProviderHttpHeaders {
  bearer_http_headers
}
