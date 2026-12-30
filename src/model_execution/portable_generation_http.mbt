///|
pub using @llm_wire {
  type PortableGenerationHttp,
  type PortableModelHttp,
  type RegisteredSdkRequestWire,
  registered_sdk_request_matches,
  registered_sdk_factory_route_matches,
  default_portable_generation_http,
  portable_model_http_providers,
  registered_sdk_response_codec_id,
}

///|
using @llm_wire {
  type DecisionHttpCodec,
  type RegisteredSdkReportReader,
  portable_model_http_by_mode,
  portable_model_http_by_codec,
  read_registered_sdk_report,
  registered_sdk_decision_questions,
}

///|
pub fn[T] project_registered_sdk_report(
  provider : String,
  decoded : T,
  reader : RegisteredSdkReportReader[T],
) -> ModelSavedSdkReport {
  let report = read_registered_sdk_report(provider, decoded, reader)
  (
    report.text,
    report.finish,
    report.input_tokens,
    report.output_tokens,
    report.model,
    report.request_id,
    report.reason,
    Some(report.complete),
    report.metadata_name,
    report.metadata_value,
  )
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
