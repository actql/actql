///|
/// Normalize the public installed transport option before binding the route.
#export_name("clientProgramNormalizeInstalledChatMode")
pub fn client_program_normalize_installed_chat_mode(
  supplied : String?,
) -> String? {
  match supplied {
    None => Some(@model.default_portable_generation_http().api_mode())
    Some(mode) =>
      @model.portable_generation_http_mode(mode).map(provider => {
        provider.api_mode()
      })
  }
}

///|
/// Original Common codec consumer; not a public provider-installation API.
#export_name("clientProgramProjectHTTPChatRequest")
pub fn client_program_project_http_chat_request(
  provider : @model.AdmittedModelProvider,
  request : @model.ModelRequest,
  model_id : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_frames : Int32,
  max_work : Int32,
  profile : @check_environment.ModelResponseProfile?,
) -> Result[
  (String, String, String, String, String),
  @model.ChatProjectionIssue,
] {
  guard profile.bind(@model.portable_generation_http_profile_mode) is Some(mode) else {
    return Err(@model.Unsupported)
  }
  @model.project_http_chat_request(
    provider,
    request,
    model_id,
    max_bytes,
    max_nodes,
    max_depth,
    max_frames,
    max_work,
    mode~,
  )
}
