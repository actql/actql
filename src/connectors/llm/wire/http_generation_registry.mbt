///|
pub(all) struct HttpGenerationRequest {
  model : String
  instructions : String
  user : String
  max_output_tokens : Int64
  seed : Int64?
  temperature : Double
  top_p : Double
}

///|
/// A response scanner reads fields from an admitted tree and exposes partial
/// usage. The Host owns the work budget and retires the scanner with the call.
pub struct IncrementalHttpResponse {
  usage : () -> ReportedTokenUsage
  advance : () -> StructuredResponse?
}

///|
pub fn IncrementalHttpResponse::usage(self : Self) -> ReportedTokenUsage {
  (self.usage)()
}

///|
pub fn IncrementalHttpResponse::advance(self : Self) -> StructuredResponse? {
  (self.advance)()
}

///|
/// The Host charges a measured tree before a whole-response projection and
/// charges each step of an incremental scanner.
pub(all) enum HttpResponseProjection {
  Incremental((@decode.Cursor) -> IncrementalHttpResponse)
  Whole((@decode.Cursor) -> StructuredResponse)
}

///|
pub struct PortableGenerationHttp {
  api_mode : String
  codec_id : String
  project_provider_kind : String
  builder_id : String
  headers : ProviderHttpHeaders
  request_fragments : Int64
  request_work : (HttpGenerationRequest) -> Int32?
  emit_request : (
    @encode.Writer,
    HttpGenerationRequest,
    (@encode.Writer) -> Unit raise @encode.EncodeFailure,
  ) -> Unit raise @encode.EncodeFailure
  response : HttpResponseProjection
}

///|
pub impl Eq for PortableGenerationHttp with fn equal(self, other) {
  self.api_mode == other.api_mode
}

///|
let default_http_generation_provider : PortableGenerationHttp = {
  api_mode: "chat-completions",
  codec_id: "actql/openai-chat-envelope",
  project_provider_kind: "openai",
  builder_id: "actql/native-portable-chat",
  headers: openai_http_headers(),
  request_fragments: 0L,
  request_work: input => Some(if input.seed is Some(_) { 45 } else { 43 }),
  emit_request: emit_openai_http_request,
  response: Incremental(start_openai_response),
}

///|
let portable_generation_http_registry : Array[PortableGenerationHttp] = [
  default_http_generation_provider,
  openai_responses_http,
  {
    api_mode: "anthropic-messages",
    codec_id: "actql/anthropic-messages-envelope",
    project_provider_kind: "anthropic",
    builder_id: "actql/native-portable-http",
    headers: anthropic_messages_http_headers(),
    request_fragments: 64L,
    request_work: input => {
      if input.seed is None && input.top_p == 1.0 {
        Some(64)
      } else {
        None
      }
    },
    emit_request: (writer, input, schema) => {
      emit_anthropic_messages_request_with_schema(
        writer,
        input.model,
        input.instructions,
        input.user,
        input.max_output_tokens,
        schema,
        input.temperature,
      )
    },
    response: Whole(project_anthropic_messages_response),
  },
  {
    api_mode: "gemini-generate-content",
    codec_id: "actql/gemini-generate-content-envelope",
    project_provider_kind: "google",
    builder_id: "actql/native-portable-http",
    headers: gemini_generate_content_http_headers(),
    request_fragments: 64L,
    request_work: input => if input.seed is None { Some(64) } else { None },
    emit_request: (writer, input, schema) => {
      emit_gemini_generate_content_request_with_schema(
        writer,
        input.instructions,
        input.user,
        input.max_output_tokens,
        schema,
        input.temperature,
        input.top_p,
      )
    },
    response: Whole(project_gemini_generate_content_response),
  },
]

///|
pub fn default_portable_generation_http() -> PortableGenerationHttp {
  default_http_generation_provider
}

///|
pub fn portable_generation_http_providers() -> Iter[PortableGenerationHttp] {
  portable_generation_http_registry.iter()
}

///|
pub fn portable_generation_http_by_mode(
  mode : String,
) -> PortableGenerationHttp? {
  for provider in portable_generation_http_registry {
    if provider.api_mode == mode {
      return Some(provider)
    }
  }
  None
}

///|
pub fn portable_generation_http_by_codec(
  codec : String,
) -> PortableGenerationHttp? {
  for provider in portable_generation_http_registry {
    if provider.codec_id == codec {
      return Some(provider)
    }
  }
  None
}

///|
pub fn PortableGenerationHttp::api_mode(self : Self) -> String {
  self.api_mode
}

///|
pub fn PortableGenerationHttp::codec_id(self : Self) -> String {
  self.codec_id
}

///|
pub fn PortableGenerationHttp::project_provider_kind(self : Self) -> String {
  self.project_provider_kind
}

///|
pub fn PortableGenerationHttp::builder_id(self : Self) -> String {
  self.builder_id
}

///|
pub fn PortableGenerationHttp::headers(self : Self) -> ProviderHttpHeaders {
  self.headers
}

///|
pub fn PortableGenerationHttp::request_fragments(self : Self) -> Int64 {
  self.request_fragments
}

///|
pub fn PortableGenerationHttp::request_work(
  self : Self,
  input : HttpGenerationRequest,
) -> Int32? {
  (self.request_work)(input)
}

///|
pub fn PortableGenerationHttp::emit_request(
  self : Self,
  writer : @encode.Writer,
  input : HttpGenerationRequest,
  schema : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Unit raise @encode.EncodeFailure {
  (self.emit_request)(writer, input, schema)
}

///|
pub fn PortableGenerationHttp::response(self : Self) -> HttpResponseProjection {
  self.response
}
