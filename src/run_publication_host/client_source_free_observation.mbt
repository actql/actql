///|
/// A source-free Observation Set belongs to a checked compilation, not to a
/// caller-supplied Template CID. The installed Host supplies its data policy.
fn issue_client_source_free_invocation(
  template : @publication.RunEvidenceValue,
  data_policy_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  issue_client_observation_from_template(
    template,
    NoExternalSources,
    data_policy_cid,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// A source-free checked task graph uses the same no-external-source
/// observation as a direct Values compilation, bound to its own template.
pub fn issue_client_task_source_free_invocation(
  compilation : ClientTaskCompilation,
  data_policy_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  // Absence of SourceView inputs does not mean absence of acquisition.
  // Model observations must enter the containing Invocation after capture.
  if compilation.serialization is Some(_) {
    return Err(@publication.RunEvidenceReferenceMismatch("content_generation"))
  }
  if !compilation.infers.is_empty() {
    return Err(@publication.RunEvidenceReferenceMismatch("model_capture"))
  }
  if !@strategy.graph_source_free_inputs_complete(compilation.owner.graph) {
    return Err(
      @publication.RunEvidenceValueIssue::RunEvidenceReferenceMismatch(
        "source_free_compilation",
      ),
    )
  }
  issue_client_source_free_invocation(
    client_task_compilation_template(compilation),
    data_policy_cid,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn issue_client_effect_source_free_invocation(
  compilation : ClientEffectCompilation,
  data_policy_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  issue_client_source_free_invocation(
    client_effect_compilation_template(compilation),
    data_policy_cid,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// The Local Values occurrence uses the Host's admitted Result policy original,
/// never a Source installation or an unrelated Model egress CID. Compilation
/// alternatives are selected by their actual common-owner type, not fallback.
pub fn issue_client_compiled_local_values_invocation(
  value : ClientCompiledRun,
  definition : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  if check_client_compiled_run_definition(value, definition) is Err(_) ||
    !@strategy.graph_source_free_inputs_complete(value.owner.graph) ||
    prepared_client_uses_graph_carrier(value.owner) ||
    @strategy.graph_program_has_effects(value.owner.graph) ||
    !client_compiled_run_infers(value).is_empty() {
    return Err(@publication.RunEvidenceReferenceMismatch("local_values_run"))
  }
  let bodies = match
    client_compiled_run_publication_policy_bodies(
      value, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) =>
      return Err(
        @publication.RunEvidenceReferenceMismatch("local_values_policy"),
      )
  }
  guard bodies.length() > 0 && bodies[0].0 == "data_policy" else {
    return Err(@publication.RunEvidenceReferenceMismatch("local_values_policy"))
  }
  match value.compilation {
    Tasks(compilation) =>
      issue_client_task_source_free_invocation(
        compilation,
        bodies[0].1,
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
    Effects(_) =>
      Err(@publication.RunEvidenceReferenceMismatch("local_values_run"))
  }
}
