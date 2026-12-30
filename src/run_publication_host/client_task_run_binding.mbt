///|
pub struct ClientTaskRunBinding {
  run_definition_cid : String
  result_names : Array[String]
}

///|
pub(all) enum ClientTaskRunBindingIssue {
  ForeignRun
  UnsupportedProgram
}

///|
/// Bind the admitted Definition to the exact checked task compilation. The
/// empty initial Artifact set covers caller-supplied Run-start captures only;
/// a later provider acquisition must still produce its own Observation Set.
pub fn bind_client_task_run(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
) -> Result[ClientTaskRunBinding, ClientTaskRunBindingIssue] {
  if !client_pure_compiled_run_matches_admission(
      prepared,
      compilation.owner,
      client_task_compilation_compiled_plan(compilation),
      client_task_compilation_template(compilation),
      admission,
      run_definition,
    ) {
    return Err(ForeignRun)
  }
  let graph = prepared_client_graph(prepared)
  if @strategy.graph_task_count(graph) == 0 ||
    @strategy.graph_program_has_effects(graph) ||
    @strategy.graph_result_count(graph) == 0 ||
    !client_task_plan_inputs_plannable(prepared, compilation.infers) {
    return Err(UnsupportedProgram)
  }
  let names = client_task_compilation_result_names(compilation)
  if names.length() != @strategy.graph_result_count(graph) {
    return Err(UnsupportedProgram)
  }
  for index in 0..<names.length() {
    if @strategy.graph_result_name(graph, index) != Some(names[index]) {
      return Err(UnsupportedProgram)
    }
  }
  Ok({
    run_definition_cid: @publication.publication_contract_identity(
      run_definition,
    ),
    result_names: names,
  })
}

///|
/// A resident local computation can publish only the one output of its
/// original checked task with no input. Its Plan and Definition are still
/// bound by the same Task admission used by Source-backed computations.
pub fn bind_client_single_local_compute_task(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  task_key : String,
) -> Result[ClientTaskRunBinding, ClientTaskRunBindingIssue] {
  bind_client_task_run(prepared, compilation, admission, definition).bind(run => {
    let graph = prepared_client_graph(prepared)
    guard @strategy.graph_task_count(graph) == 1 &&
      prepared_client_task_index_for_node(prepared, task_key) is Some(task) &&
      @strategy.graph_task_input_count(graph, task) == Some(0) &&
      @strategy.graph_source_free_inputs_complete(graph) &&
      run.result_names.length() == 1 else {
      return Err(UnsupportedProgram)
    }
    Ok(run)
  })
}

///|
/// Both checked Pure carriers use the same original Program, Plan,
/// Template and initial-artifact identity checks.
fn client_pure_compiled_run_matches_admission(
  prepared : PreparedClientProgram,
  original : PreparedClientProgram,
  plan : @publication.PublicationContract,
  template : @publication.RunEvidenceValue,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
) -> Bool {
  physical_equal(prepared, original) &&
  @publication.check_run_publication_program_binding(
    admission,
    run_definition,
    prepared_client_identity(prepared).program_definition_cid,
    prepared_client_program_semantics_cid(prepared),
    prepared_client_check_environment_cid(prepared),
  )
  is Ok(_) &&
  @publication.run_publication_compiled_plan_cid(admission) ==
  @publication.publication_contract_identity(plan) &&
  @publication.run_publication_template_cid(admission) ==
  @publication.run_evidence_value_identity(template) &&
  @publication.run_definition_has_empty_initial_input_artifact_set(
    run_definition,
  )
}

///|
pub fn client_task_run_binding_definition_cid(
  binding : ClientTaskRunBinding,
) -> String {
  binding.run_definition_cid
}

///|
pub fn client_task_run_binding_result_names(
  binding : ClientTaskRunBinding,
) -> Array[String] {
  binding.result_names.copy()
}
