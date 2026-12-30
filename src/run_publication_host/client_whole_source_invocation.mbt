///|
/// The same original full-input capture supplies the ordinary Source
/// observation. It is never cast to a Query requirement or emitted/readmitted.
pub fn issue_client_compiled_whole_source_invocation(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  capture : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  acquisition : @acquisition.SourceAcquisition,
  source : @publication.RunEvidenceValue,
  input : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_source_metadata~ : Int64,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  issue_client_compiled_direct_sources_invocation(
    run,
    definition,
    [capture],
    [identity],
    [WholeSourceOriginal(acquisition)],
    [source],
    [input],
    authority_scope_cid,
    data_policy_cid,
    capture_started_at,
    capture_completed_at,
    max_wire_bytes,
    max_nodes,
    max_depth,
    retained_source_metadata~,
    keyed=None,
  )
}

///|

///|
/// The same original full-input capture supplies the ordinary Source
/// observation. It is never cast to a Query requirement or emitted/readmitted.
pub fn issue_client_compiled_direct_sources_invocation(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  originals : Array[ClientDirectSourceOriginal],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_source_metadata~ : Int64,
  keyed~ : ClientKeyedLookupObservation?,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  @publication.RunEvidenceValueIssue,
] {
  guard run.compilation is Tasks(compilation) &&
    compilation.infers.is_empty() &&
    compilation.serialization is None &&
    bind_client_task_run(run.owner, compilation, run.admission, definition)
    is Ok(_) else {
    return Err(@publication.RunEvidenceReferenceMismatch("task_run"))
  }
  if max_wire_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(@publication.RunEvidenceInvalidLimits)
  }
  let occurrences = match
    select_client_direct_acquisition_occurrences(run.owner, max_nodes) {
    Ok(value) => value
    Err(_) =>
      return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
  }
  if keyed is Some(value) {
    guard value.lookup.left.composed is Some(original) &&
      original.origin is SourceReadOrigin(prepared, _) &&
      physical_equal(prepared, run.owner) &&
      physical_equal(original.compiled, run) &&
      physical_equal(original.definition, definition) &&
      physical_equal(original.keyed, value.lookup.left.acquisition) &&
      original.sources.length() == captures.length() &&
      client_composed_keyed_original_current(original) else {
      return Err(@publication.RunEvidenceReferenceMismatch("source_owner"))
    }
    for index, source in captures {
      if !physical_equal(source, original.sources[index]) {
        return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
      }
    }
  }
  issue_client_direct_source_observation(
    run.owner,
    client_task_compilation_template(compilation),
    occurrences,
    captures,
    identities,
    originals,
    sources,
    inputs,
    authority_scope_cid,
    data_policy_cid,
    capture_started_at,
    capture_completed_at,
    max_wire_bytes,
    max_nodes,
    max_depth,
    retained_source_metadata~,
    keyed~,
  )
}
