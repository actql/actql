///|
/// The actual completed restored Model execution is the sole output issuer.
/// Retain the original OutputUse before this call and until this Host retires;
/// releasing it neither closes the Model owner nor acknowledges physical stop.
pub fn client_program_installed_effect_managed_restored_model_host_open(
  owner : @client_local_host.ClientInstalledManagedRun,
  bound : @publication_host.PreparedClientEffectRun,
  sources : Array[@query.CapturedInputSource],
  held : @infer_host.OutputUse,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
) -> Result[
  ClientLocalEffectHost?,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  guard @infer_host.borrow_original_restored_host_output(
      held, compiled, definition, graph,
    )
    is Some((output, completed_model)) else {
    return Err(ForeignOriginal)
  }
  // The caller already owns held before this fallible boundary. An exception,
  // rejection or absent Host cannot orphan the output pin or authorize replay.
  @client_local_host.open_installed_effect_retained_model_host(
    owner, bound, sources, compiled, definition, graph, output, completed_model,
  ).map(value => {
    value.map(tuple => {
      let (host, run, sequences) = tuple
      { host, run, prepared: bound, sequences, }
    })
  })
}

///|
/// The original parent, not absence of a returned Host, owns partial cleanup.
#export_name("clientProgramRetireInstalledEffectCapturedConsumers")
pub fn client_program_retire_installed_effect_captured_consumers(
  owner : @client_local_host.ClientInstalledManagedRun,
) -> Result[Bool, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.retire_installed_effect_captured_consumers(owner)
}

///|
/// Project authenticated original Source evidence from this same Saved scope.
/// No Source observation, logical identity or capture is issued here.
pub fn client_program_restored_infer_source_originals(
  scope : @publication_host.ClientInferSavedCallScope,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
) -> Result[
  Array[(@publication.RunEvidenceValue, @publication.RunEvidenceValue)],
  @publication_host.ClientInferCallScopeIssue,
] {
  @publication_host.client_infer_saved_source_originals(
    scope, compiled, definition, occurrence, graph,
  )
}

///|
pub fn client_program_installed_effect_managed_restored_models_host_open(
  owner : @client_local_host.ClientInstalledManagedRun,
  bound : @publication_host.PreparedClientEffectRun,
  sources : Array[@query.CapturedInputSource],
  held : Array[@infer_host.OutputUse],
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graphs : Array[@publication_host.ClientInferPlanGraph],
) -> Result[
  ClientLocalEffectHost?,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  if held.is_empty() || held.length() != graphs.length() || held.length() > 128 {
    return Err(ForeignOriginal)
  }
  let originals = []
  for index in 0..<held.length() {
    guard @infer_host.borrow_original_restored_host_output(
        held[index],
        compiled,
        definition,
        graphs[index],
      )
      is Some((output, completed)) else {
      return Err(ForeignOriginal)
    }
    originals.push((graphs[index], output, completed))
  }
  @client_local_host.open_installed_effect_retained_models_host(
    owner, bound, sources, compiled, definition, originals,
  ).map(value => {
    value.map(tuple => {
      let (host, run, sequences) = tuple
      { host, run, prepared: bound, sequences, }
    })
  })
}

///|
#export_name("clientProgramInstalledEffectManagedRestoredModelHostOpen")
pub fn client_program_installed_effect_managed_restored_model_host_open__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @publication_host.PreparedClientEffectRun,
  js_arg_2 : FixedArray[@query.CapturedInputSource],
  js_arg_3 : @infer_host.OutputUse,
  js_arg_4 : @publication_host.ClientCompiledRun,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : @publication_host.ClientInferPlanGraph,
) -> Result[
  ClientLocalEffectHost?,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_effect_managed_restored_model_host_open(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRestoredInferSourceOriginals")
pub fn client_program_restored_infer_source_originals__js(
  js_arg_0 : @publication_host.ClientInferSavedCallScope,
  js_arg_1 : @publication_host.ClientCompiledRun,
  js_arg_2 : @publication.PublicationContract,
  js_arg_3 : @publication_host.ClientInferOccurrence,
  js_arg_4 : @publication_host.ClientInferPlanGraph,
) -> Result[
  FixedArray[(@publication.RunEvidenceValue, @publication.RunEvidenceValue)],
  @publication_host.ClientInferCallScopeIssue,
] {
  let js_boundary_export_result = client_program_restored_infer_source_originals(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramInstalledEffectManagedRestoredModelsHostOpen")
pub fn client_program_installed_effect_managed_restored_models_host_open__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @publication_host.PreparedClientEffectRun,
  js_arg_2 : FixedArray[@query.CapturedInputSource],
  js_arg_3 : FixedArray[@infer_host.OutputUse],
  js_arg_4 : @publication_host.ClientCompiledRun,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : FixedArray[@publication_host.ClientInferPlanGraph],
) -> Result[
  ClientLocalEffectHost?,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_effect_managed_restored_models_host_open(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
  )
  js_boundary_export_result
}
