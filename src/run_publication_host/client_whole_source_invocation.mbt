///|
/// The same original full-input capture supplies the ordinary Source
/// observation. It is never cast to a Query requirement or emitted/readmitted.
pub fn issue_client_compiled_whole_source_invocation(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrences : ClientDirectAcquisitionOccurrences,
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
    occurrences,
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
/// The same original full-input capture supplies the ordinary Source
/// observation. It is never cast to a Query requirement or emitted/readmitted.
pub fn issue_client_compiled_direct_sources_invocation(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrences : ClientDirectAcquisitionOccurrences,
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
  if client_compiled_run_serialization(run) is Some(_) {
    return Err(@publication.RunEvidenceReferenceMismatch("task_run"))
  }
  prepare_client_compiled_direct_source_observation(
    run,
    definition,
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
  ).map(value => (value.observation, value.invocation))
}

///|
fn prepare_client_compiled_direct_source_observation(
  run : ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrences : ClientDirectAcquisitionOccurrences,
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
) -> Result[ClientDirectSourceObservation, @publication.RunEvidenceValueIssue] {
  guard run.compilation is Tasks(compilation) &&
    compilation.infers.is_empty() &&
    bind_client_task_run(run.owner, compilation, run.admission, definition)
    is Ok(_) else {
    return Err(@publication.RunEvidenceReferenceMismatch("task_run"))
  }
  if max_wire_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(@publication.RunEvidenceInvalidLimits)
  }
  if keyed is Some(value) {
    guard value.lookup.left.composed is Some(original) &&
      original.origin
      is SourceReadOrigin(prepared, original_run, lookup_index, _) &&
      physical_equal(prepared, run.owner) &&
      physical_equal(original.compiled, run) &&
      physical_equal(original.definition, definition) &&
      physical_equal(original.keyed, value.lookup.left.acquisition) &&
      @strategy.captured_dag_graph(original_run).bound_source_decisions()
      is Ok(decisions) &&
      decisions.lookup_left_acquisitions(lookup_index) is Some(left) &&
      left.length() == original.sources.length() &&
      client_composed_keyed_original_current(original) else {
      return Err(@publication.RunEvidenceReferenceMismatch("source_owner"))
    }
    for index, acquisition in left {
      guard decisions.at(acquisition) is Some(decision) &&
        decision.direct_read_index() is Some(direct) &&
        captures.get(direct) is Some(source) &&
        physical_equal(source, original.sources[index]) else {
        return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
      }
    }
  }
  prepare_client_direct_source_observation(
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
