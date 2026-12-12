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

///|
pub(all) enum ClientEffectSourcePayloadIssue {
  MissingPhysicalClaim
  Source(ClientEffectSourceArtifactIssue)
  Payload(@payload.PublicationPayloadIssue)
  Custody(@publication.PublicationContractIssue)
  Replay(PublicationOutputExportIssue)
}

///|
pub(all) struct ClientEffectSourcePayload {
  request : @payload.PublicationPayloadRequest
  digest : String
  custody : ClientJournalPhysicalMutation
  replay : () -> Result[PublicationOutputReplay, ClientEffectSourcePayloadIssue]
  replay_current : () -> Bool
}

///|
/// Select the checked Effect input of the same claimed Run. Its replay and
/// custody use the original ordered rows and the Store's payload records.
pub fn ClientEffectCaptureOriginal::prepare_effect_source_payload(
  self : Self,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  source : @publication.CapturedEffectSourceArtifact,
  stream : @execution.CompletedOutputExport,
  receipt : @execution.CompletedRelationExportReceipt,
  limits : PublicationOutputExportLimits,
  attempt : String,
  max_payload_bytes : Int32,
  max_record_bytes : Int32,
) -> Result[ClientEffectSourcePayload, ClientEffectSourcePayloadIssue] {
  let facts = match
    client_effect_source_payload_facts(
      self.materials,
      inputs,
      member_index,
      artifact,
      source,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  let authority = self.publication.authority_cid
  // Acquired units can already supply a fresh, independently checked
  // physical export of the same semantic artifact. Only its original
  // transferred receipt can use the replay held with Content custody.
  let content_references = if physical_equal(artifact.export_receipt, receipt) {
    artifact.content_references
  } else {
    None
  }
  let (digest, bytes, _, _) = @execution.output_stream_identity(
    @execution.completed_relation_export_content(receipt),
  )
  if authority !=
    @publication.captured_effect_source_store_authority_cid(source) ||
    digest != facts.digest ||
    bytes != facts.bytes ||
    bytes < 1 ||
    bytes > max_payload_bytes {
    return Err(Source(ForeignInput))
  }
  let material = @publication.captured_effect_source_holding_cid(source)
  let request = match
    @payload.prepare_publication_payload_request(
      authority,
      attempt,
      material,
      facts.definition,
      facts.logical,
      facts.schema,
      facts.ordering,
      @execution.ordered_rows_canonical_contract_cid(),
      bytes.to_int64(),
      facts.rows,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Payload(issue))
  }
  let request_wire = match @payload.publication_payload_request_json(request) {
    Ok(value) => value
    Err(issue) => return Err(Payload(issue))
  }
  let custody = match
    @publication.native_effect_source_custody_record_json(
      self.materials.run_definition,
      source,
      request_wire,
      authority,
      digest,
      bytes.to_int64(),
      false,
      max_record_bytes,
    ) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Custody(issue))
  }
  Ok({
    request,
    digest,
    custody: {
      target: { namespace_name: "effect_source_custody", key: material, },
      expected_revision: None,
      body: custody,
    },
    replay: () => {
      replay_completed_publication_relation(
        stream,
        receipt,
        limits.values,
        limits.payload_wire,
        limits.max_batch_bytes,
        content_references?,
      ).map_err(issue => Replay(issue))
    },
    replay_current: () => {
      match content_references {
        None => @execution.completed_relation_export_receipt_live(receipt)
        Some(content) =>
          @execution.completed_content_replay_current(content, receipt)
      }
    },
  })
}

///|
/// The admitted physical Effect's own Run and publication authority.
pub fn ClientEffectCaptureOriginal::effect_source_original(
  self : Self,
) -> (@publication.PublicationContract, String) {
  (self.materials.run_definition, self.publication.authority_cid)
}

///|
/// Retain a private upstream Result from this Run without publishing it.
pub fn ClientEffectCaptureOriginal::prepare_effect_dependency_payload(
  self : Self,
  inputs : @strategy.CapturedEffectInputs,
  local_result : Int32,
  artifact : ClientEffectLocalResultArtifact,
  stream : @execution.CompletedOutputExport,
  receipt : @execution.CompletedRelationExportReceipt,
  limits : PublicationOutputExportLimits,
  attempt : String,
  max_bytes : Int32,
) -> Result[
  (
    @payload.PublicationPayloadRequest,
    String,
    () -> Result[PublicationOutputReplay, PublicationOutputExportIssue],
  ),
  ClientEffectSourcePayloadIssue,
] {
  guard client_effect_dependency_capture_matches(
      self.materials,
      inputs,
      artifact,
      local_result,
    ) &&
    @execution.completed_relation_export_receipt_live(receipt) else {
    return Err(Source(ForeignInput))
  }
  let (digest, bytes, _, rows) = @execution.output_stream_identity(
    @execution.completed_relation_export_content(receipt),
  )
  if digest != artifact.physical_cid ||
    bytes != artifact.physical_bytes ||
    bytes < 1 ||
    bytes > max_bytes {
    return Err(Source(ForeignInput))
  }
  let logical = @execution.completed_relation_export_identity(receipt)
  let schema = @execution.completed_relation_export_schema_identity(receipt)
  if @execution.logical_relation_cid(logical) !=
    @execution.logical_relation_cid(
      @execution.completed_relation_export_identity(artifact.export_receipt),
    ) ||
    @execution.relation_schema_cid(schema) !=
    @execution.relation_schema_cid(
      @execution.completed_relation_export_schema_identity(
        artifact.export_receipt,
      ),
    ) {
    return Err(Source(ForeignInput))
  }
  let request = match
    @payload.prepare_publication_payload_request(
      self.publication.authority_cid,
      attempt,
      client_effect_local_result_artifact_cid(artifact),
      client_effect_local_artifact_definition_cid(artifact),
      @execution.logical_relation_cid(logical),
      @execution.relation_schema_cid(schema),
      @publication.publication_contract_identity(
        @publication.result_ordering_evidence_contract(artifact.evidence),
      ),
      @execution.ordered_rows_canonical_contract_cid(),
      bytes.to_int64(),
      rows.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Payload(issue))
  }
  Ok(
    (
      request,
      digest,
      () => {
        replay_completed_publication_relation(
          stream,
          receipt,
          limits.values,
          limits.payload_wire,
          limits.max_batch_bytes,
        )
      },
    ),
  )
}
