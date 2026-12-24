///|
pub type PortableGenerationHttp = @llm_wire.PortableGenerationHttp

///|
pub fn portable_generation_http_mode(value : String) -> PortableGenerationHttp? {
  @llm_wire.portable_generation_http_by_mode(value)
}

///|
pub fn default_portable_generation_http() -> PortableGenerationHttp {
  @llm_wire.default_portable_generation_http()
}

///|
pub fn portable_generation_http_profile_mode(
  profile : @environment.ModelResponseProfile,
) -> PortableGenerationHttp? {
  @llm_wire.portable_generation_http_by_codec(
    @environment.model_response_profile_codec_id(profile),
  )
}

///|
pub fn portable_generation_http_providers() -> Iter[PortableGenerationHttp] {
  @llm_wire.portable_generation_http_providers()
}
