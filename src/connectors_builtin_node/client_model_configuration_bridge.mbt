///|
/// Bounded canonical DATA for the existing Provider binding/defaults owners.
#export_name("clientProgramPrepareModelProviderOriginals")
pub fn client_program_prepare_model_provider_originals(
  installation_wire : String,
  contract_wire : String,
  configuration_wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Result[
  (String, String, String, String, String, String),
  @check_environment.ModelTaskIssue,
] {
  @publication_host.prepare_client_model_provider_originals(
    installation_wire, contract_wire, configuration_wire, max_bytes, max_nodes, max_depth,
    max_work,
  )
}

///|
/// Project only the transport of the exact configuration bound to the
/// selected Task. The Node port receives a reference and fixed header data.
#export_name("clientProgramSelectInstalledChatTransport")
pub fn client_program_select_installed_chat_transport(
  task : @check_environment.NormalizedPublicModelTask,
  binding : @publication.RunEvidenceValue,
  configuration_wire : String,
  model_id : String,
  endpoint : String,
  credential_environment : String,
  api_mode : String,
) -> (String, String, String, String, String, (String, String)?)? {
  select_installed_chat_transport(
    binding,
    configuration_wire,
    @check_environment.normalized_public_model_task_connector(task),
    @check_environment.normalized_public_model_task_model_selector(task),
    model_id,
    endpoint,
    credential_environment,
    api_mode,
  )
}

///|
fn select_installed_chat_transport(
  binding : @publication.RunEvidenceValue,
  configuration_wire : String,
  provider_id : String,
  selector : String,
  model_id : String,
  endpoint : String,
  credential_environment : String,
  api_mode : String,
) -> (String, String, String, String, String, (String, String)?)? {
  guard @model.portable_generation_http_mode(api_mode) is Some(mode) &&
    @publication_host.select_client_model_http_credential(
      binding, configuration_wire, provider_id, selector, model_id, api_mode, endpoint,
    )
    is Some(@publication_host.Environment(credential)) &&
    credential == credential_environment else {
    return None
  }
  let headers = mode.headers()
  Some(
    (
      endpoint,
      credential,
      headers.credential_name(),
      headers.credential_prefix(),
      mode.codec_id(),
      headers.provider_header(),
    ),
  )
}

///|
/// The SAME original admitted body's retained representation, priced through
/// the existing checked Common fold. Traversal scratch and Host alias holders
/// remain the caller's separately prefunded construction responsibilities.
#export_name("clientProgramModelRawOriginalRetainedCapacity")
pub fn client_program_model_raw_original_retained_capacity(
  body : @publication.CapturedEffectDependencyBody,
  max_nodes : Int32,
  max_depth : Int32,
  max_utf16_units : Int32,
) -> Result[@execution.ExecutionCapacity, @publication.PublicationContractIssue] {
  let (tree, controls, text) = match
    @publication.captured_effect_dependency_body_representation_extent(
      body, max_nodes, max_depth, max_utf16_units,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @execution.canonical_preparation_retained_bytes(
      tree,
      controls.record_headers,
      controls.reference_slots,
      controls.scalar_words,
      text,
    )
    is Some(bytes) &&
    @execution.execution_capacity(bytes, bytes) is Some(value) else {
    return Err(@publication.Encoding)
  }
  Ok(value)
}
