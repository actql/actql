///|
priv struct ClientEffectSourcePayloadFacts {
  logical : String
  schema : String
  rows : Int64
  definition : String
  ordering : String
  digest : String
  bytes : Int32
}

///|
fn client_effect_source_payload_facts(
  materials : ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  source : @publication.CapturedEffectSourceArtifact,
) -> Result[ClientEffectSourcePayloadFacts, ClientEffectSourceArtifactIssue] {
  let owner = materials.prepared
  if !physical_equal(materials.compilation.owner, owner) ||
    !physical_equal(materials.compilation, materials.allowed.compilation) ||
    !@strategy.captured_effect_inputs_match_computation(inputs, owner.graph) ||
    !client_effect_local_artifact_matches_member(artifact, inputs, member_index) {
    return Err(ForeignInput)
  }
  let run = @publication.publication_contract_identity(materials.run_definition)
  if @strategy.captured_effect_inputs_run_definition_cid(inputs) != Some(run) ||
    client_effect_local_artifact_run_definition_cid(artifact) != Some(run) {
    return Err(ForeignRun)
  }
  guard @publication.captured_effect_source_payload_facts(
      source,
      materials.run_definition,
    )
    is Some((logical, schema, rows, invocation)) else {
    return Err(ForeignRun)
  }
  if client_effect_local_artifact_run_invocation_cid(artifact) !=
    Some(invocation) {
    return Err(ForeignInvocation)
  }
  guard @syntax.effect_header_at(
      @checked.effect_program_static_headers(owner.candidate),
      member_index,
    )
    is Some(header) &&
    @syntax.effect_header_id(header) ==
    @publication.captured_effect_source_effect_id(source) &&
    client_effect_local_member_source_matches(
      owner,
      inputs,
      member_index,
      artifact.invocation,
      artifact,
      source,
    ) else {
    return Err(ForeignInput)
  }
  Ok({
    logical,
    schema,
    rows,
    definition: client_effect_local_artifact_definition_cid(artifact),
    ordering: @publication.publication_contract_identity(
      @publication.result_ordering_evidence_contract(artifact.evidence),
    ),
    digest: artifact.physical_cid,
    bytes: artifact.physical_bytes,
  })
}

///|
/// Fix physical Source custody to the exact checked member and completed
/// local export. Generic Store payload metadata alone cannot establish that
/// this Result belongs to the original Run or Effect occurrence.
pub fn client_effect_source_payload_binding(
  materials : ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  source : @publication.CapturedEffectSourceArtifact,
  request : @payload.PublicationPayloadRequest,
) -> Result[(String, Int32), ClientEffectSourceArtifactIssue] {
  client_effect_source_payload_facts(
    materials, inputs, member_index, artifact, source,
  ).bind(facts => {
    guard artifact.source is ResultSource(_, _) else {
      return Err(ForeignInput)
    }
    if @payload.publication_payload_request_store_authority(request) !=
      @publication.captured_effect_source_store_authority_cid(source) ||
      @payload.publication_payload_request_result_definition(request) !=
      facts.definition ||
      @payload.publication_payload_request_ordering_evidence(request) !=
      facts.ordering ||
      @payload.publication_payload_request_logical_relation(request) !=
      facts.logical ||
      @payload.publication_payload_request_schema(request) != facts.schema ||
      @payload.publication_payload_request_row_count(request) != facts.rows ||
      facts.bytes.to_int64() >
      @payload.publication_payload_request_max_bytes(request) {
      return Err(ForeignInput)
    }
    Ok((facts.digest, facts.bytes))
  })
}
