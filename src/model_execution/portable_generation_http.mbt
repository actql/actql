///|
pub using @llm_wire {
  type PortableGenerationHttp,
  type PortableModelHttp,
  default_portable_generation_http,
  portable_model_http_providers,
  registered_sdk_response_codec_id,
}

///|
using @llm_wire {
  type DecisionHttpCodec,
  portable_model_http_by_mode,
  portable_model_http_by_codec,
  registered_sdk_decision_questions,
}

///|
pub fn portable_generation_http_mode(value : String) -> PortableGenerationHttp? {
  portable_model_http_mode(value).bind(entry => entry.generation())
}

///|
pub fn portable_generation_http_profile_mode(
  profile : @environment.ModelResponseProfile,
) -> PortableGenerationHttp? {
  portable_model_http_profile_mode(profile).bind(entry => entry.generation())
}

///|
pub fn portable_model_http_mode(value : String) -> PortableModelHttp? {
  portable_model_http_by_mode(value)
}

///|
fn portable_model_http_profile_mode(
  profile : @environment.ModelResponseProfile,
) -> PortableModelHttp? {
  portable_model_http_by_codec(
    @environment.model_response_profile_codec_id(profile),
  )
}
