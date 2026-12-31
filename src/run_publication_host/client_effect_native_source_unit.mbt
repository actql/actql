///|
/// Bind a distinct completed whole-Source Unit from its ORIGINAL capture tuple.
/// This does not accept ModelContribution, infer a producer from names, or grant a read.
/// The caller retains the real Source and backs all bounded metadata first.
pub fn issue_client_whole_native_effect_source_unit(
  owner : PreparedClientEffectComputation,
  direct : ClientDirectAcquisitionOccurrences,
  index : Int32,
  captured : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  acquisition : @acquisition.SourceAcquisition,
  input : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  publication_retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientEffectAcquiredEvidence, ClientEffectAcquiredEvidenceIssue] {
  guard client_direct_acquisition_occurrences_match_effect_program(
      direct, owner,
    ) &&
    client_direct_acquisition_occurrence_at(direct, index)
    is Some((unit, ordinal, task)) &&
    client_source_acquisition_matches_effect_program(
      owner, unit, ordinal, acquisition,
    ) &&
    @query.captured_source_matches_input_acquisition(captured, acquisition) &&
    @query.captured_source_relation_identity_matches_source(identity, captured) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  let graph = @strategy.checked_effect_computation_graph(owner.graph)
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  let mut producers = 0
  for check in direct.checks {
    if @checked.source_execution_subject(check).stage == unit {
      producers += 1
    }
  }
  guard task == unit &&
    graph.is_capture_task(task) &&
    // One complete producer, not one contribution to a multi-Source Unit.
    producers == 1 &&
    @strategy.graph_task_owner(graph, task) is Some(original) &&
    @query.captured_source_matches(
      captured,
      @checked.source_identity(@strategy.graph_program(graph)),
      original,
    ) &&
    @checked.unit_definition_cid(program, unit) is Some(definition) &&
    @checked.unit_used_values_cid(program, unit) is Some(values) &&
    @checked.unit_contracts_cid(program, unit) is Some(contracts) &&
    @checked.unit_pipeline(program, unit) is Some(pipeline) &&
    client_effect_source_unit_without_model(pipeline) &&
    @checked.unit_result_import_count(program, unit) == Some(0) &&
    @checked.unit_import_cid_count(program, unit) == Some(0) &&
    @planning.source_acquisition_evidence_facts(acquisition) is Some(facts) else {
    return Err(Invocation(MissingUnit))
  }
  if @publication.admit_completed_source_input_logical(
      input,
      @query.captured_source_relation_logical_cid(identity),
      @query.captured_source_relation_schema_cid(identity),
      facts.source_contract_cid,
      "{\"stable\":false,\"keys\":[]}",
      max_bytes,
      max_nodes,
      max_depth,
    )
    is Err(_) ||
    @publication.admit_completed_source_observation_binding(
      observation,
      input,
      facts.source_ref,
      facts.source_contract_cid,
      authority_scope_cid,
      facts.source_data_policy_cid,
      max_bytes,
      max_nodes,
      max_depth,
    )
    is Err(_) {
    return Err(Invocation(ForeignSourceObservation))
  }
  let (request, request_cid) = match
    client_effect_whole_source_request_material(
      acquisition, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  let retention = match
    @publication.issue_result_retention_for_data_policy(
      publication_retention,
      facts.source_data_policy_cid,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Relation(@publication.Contract(issue)))
  }
  let (relation, ordering, scope) = match
    @publication.issue_captured_source_input_relation(
      input,
      observation,
      request_cid,
      @query.captured_source_relation_row_count(identity),
      retention,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Relation(issue))
  }
  let invocation = match
    issue_client_local_unit_invocation(
      owner,
      unit,
      definition,
      values,
      contracts,
      @checked.checked_local_policy_cid(program),
      [@publication.run_evidence_value_identity(observation)],
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  // Request emission may observe an original Ref. Do not return an artifact
  // after that callback has retired or replaced the captured input.
  if !@query.captured_source_available(captured) {
    return Err(Invocation(ForeignCapturedInput))
  }
  Ok({
    owner,
    identity,
    captured,
    purpose: SingleSourceUnit,
    invocation,
    input,
    observation,
    request,
    request_cid,
    retention,
    publication_retention,
    relation,
    ordering,
    scope,
  })
}

///|
// An input is not the complete provenance of an inline Model Unit. Inspect
// only the original immutable checked operations, not text or a new checker.
fn client_effect_source_unit_without_model(
  pipeline : @pipeline.CheckedPipeline,
) -> Bool {
  for step in 0..<@pipeline.step_count(pipeline) {
    if @pipeline.step_at(pipeline, step) is Some(original) &&
      original.operation is @pipeline.Infer(_) {
      return false
    }
  }
  true
}

///|
// One publication preimage for all Whole Source contribution/Unit issuers.
// The original RowRun reserves its field-reference scratch before capture;
// explicit semantic callers must back that same scratch before entering here.
// A writer is synchronous, so its temporary array is gone before the next one.
// Transport spelling and the original Request/binding indices stay unchanged.
fn client_effect_whole_source_request_material(
  acquisition : @acquisition.SourceAcquisition,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(@encode.EncodedDocument, String), ClientEffectLocalInvocationIssue] {
  @acquisition.parameterized_request_canonical_document(
    @acquisition.source_acquisition_request(acquisition),
    max_bytes,
    max_nodes,
    max_depth,
  )
  .map_err(_ => ClientEffectLocalInvocationIssue::Encoding)
  .bind(document => {
    @sha.text_hex(@encode.document_text(document))
    .map(hash => (document, "sha256:" + hash))
    .map_err(_ => ClientEffectLocalInvocationIssue::Encoding)
  })
}
