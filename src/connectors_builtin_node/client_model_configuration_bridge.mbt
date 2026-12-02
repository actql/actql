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
/// Verify the retained route used by the standard fixed Chat installer.
/// A current installation must supply its fully resolved route.
#export_name("clientProgramInstalledChatConfigurationMatches")
pub fn client_program_installed_chat_configuration_matches(
  binding : @publication.RunEvidenceValue,
  configuration_wire : String,
  provider_id : String,
  selector : String,
  model_id : String,
  endpoint : String,
  transport : String,
) -> Bool {
  if transport != "portable-http" || !endpoint.has_prefix("https://") {
    return false
  }
  @publication_host.client_model_resolved_configuration_matches(
    binding, configuration_wire, provider_id, selector, model_id, "portable-http",
    "chat-completions", endpoint,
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
