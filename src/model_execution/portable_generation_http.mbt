///|
/// Installed structured-generation protocols supported by the portable HTTP
/// port. Every mode borrows the same Model Entry and raw response custody.
#derive(Eq)
pub(all) enum PortableGenerationHttp {
  ChatCompletions
  AnthropicMessages
  GeminiGenerateContent
}

///|
pub fn portable_generation_http_mode(value : String) -> PortableGenerationHttp? {
  match value {
    "chat-completions" => Some(ChatCompletions)
    "anthropic-messages" => Some(AnthropicMessages)
    "gemini-generate-content" => Some(GeminiGenerateContent)
    _ => None
  }
}

///|
pub fn PortableGenerationHttp::codec_id(self : Self) -> String {
  match self {
    ChatCompletions => "actql/openai-chat-envelope"
    AnthropicMessages => "actql/anthropic-messages-envelope"
    GeminiGenerateContent => "actql/gemini-generate-content-envelope"
  }
}

///|
pub fn portable_generation_http_profile_mode(
  profile : @environment.ModelResponseProfile,
) -> PortableGenerationHttp? {
  match @environment.model_response_profile_codec_id(profile) {
    "actql/openai-chat-envelope" => Some(ChatCompletions)
    "actql/anthropic-messages-envelope" => Some(AnthropicMessages)
    "actql/gemini-generate-content-envelope" => Some(GeminiGenerateContent)
    _ => None
  }
}

///|
pub fn PortableGenerationHttp::headers(
  self : Self,
) -> @llm_wire.ProviderHttpHeaders {
  match self {
    ChatCompletions => @llm_wire.openai_http_headers()
    AnthropicMessages => @llm_wire.anthropic_messages_http_headers()
    GeminiGenerateContent => @llm_wire.gemini_generate_content_http_headers()
  }
}
