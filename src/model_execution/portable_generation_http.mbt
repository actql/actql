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
) -> PortableGenerationHttp {
  let codec = @environment.model_response_profile_codec_id(profile)
  if codec == AnthropicMessages.codec_id() {
    AnthropicMessages
  } else if codec == GeminiGenerateContent.codec_id() {
    GeminiGenerateContent
  } else {
    ChatCompletions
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
