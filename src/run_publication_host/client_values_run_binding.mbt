///|
/// One checked source-free Values task bound to an admitted Run Definition.
/// This is compilation provenance, not Site selection or execution authority.
struct ClientValuesRunBinding {
  run_definition_cid : String
  task_key : String
  result_name : String
}

///|
pub(all) enum ClientValuesRunBindingIssue {
  ForeignRun
  UnsupportedProgram
}

///|
pub fn bind_source_free_client_values_run(
  prepared : PreparedClientProgram,
  compilation : ClientValuesCompilation,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
) -> Result[ClientValuesRunBinding, ClientValuesRunBindingIssue] {
  if !client_pure_compiled_run_matches_admission(
      prepared,
      compilation.owner,
      client_values_compilation_compiled_plan(compilation),
      client_values_compilation_template(compilation),
      admission,
      run_definition,
    ) {
    return Err(ForeignRun)
  }
  let graph = prepared_client_graph(prepared)
  if @strategy.graph_task_count(graph) != 1 ||
    @strategy.graph_task_input_count(graph, 0) != Some(0) ||
    prepared_client_result_count(prepared) != 1 {
    return Err(UnsupportedProgram)
  }
  guard prepared_client_result_name(prepared, 0) is Some(result_name) else {
    return Err(UnsupportedProgram)
  }
  if client_values_compilation_result_names(compilation) != [result_name] {
    return Err(UnsupportedProgram)
  }
  Ok({
    run_definition_cid: @publication.publication_contract_identity(
      run_definition,
    ),
    task_key: client_values_compilation_plan_node_id(compilation),
    result_name,
  })
}

///|
pub fn client_values_run_binding_definition_cid(
  binding : ClientValuesRunBinding,
) -> String {
  binding.run_definition_cid
}

///|
pub fn client_values_run_binding_task_key(
  binding : ClientValuesRunBinding,
) -> String {
  binding.task_key
}

///|
pub fn client_values_run_binding_result_name(
  binding : ClientValuesRunBinding,
) -> String {
  binding.result_name
}

///|
/// Host-selected physical Site coordinates. Selection does not grant Site
/// access; current authority, grant, budget and movement checks remain with
/// the installing Host and the common Remote runtime.
pub(all) struct ClientValuesSiteSelection {
  site_key : String
  site_generation : Int32
  runtime_bundle_cid : String
  connector_registration : String
  connector_revision : String
  strategy_revision : String
  obligations_cid : String
  budget_cid : String
  evidence_issuer_capability_cid : String
  grant_cid : String
}
