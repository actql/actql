///|
priv enum ClientNodeValuesResultReplay {
  Pending
  Active(@publication_host.PublicationOutputReplay)
  Staged
  Finished
  Closed
}

///|
priv struct ClientNodeEffectSourcePayloadOriginal {
  run : @publication.PublicationContract
  source : @publication.CapturedEffectSourceArtifact
  authority : String
  max_record_bytes : Int32
}

///|
struct ClientNodeValuesResultPayload {
  request : @payload.PublicationPayloadRequest
  record : @payload.PublicationPayloadRecord
  confirm_digest : (String) -> Bool
  start_replay : () -> Result[
    @publication_host.PublicationOutputReplay,
    ClientNodeValuesResultPayloadIssue,
  ]
  bind_result : ((@payload.PublicationPayloadRecord, Int32, Int32, Int32) -> Result[
    @publication.PublicationContract,
    ClientNodeValuesResultPayloadIssue,
  ])?
  effect_source : ClientNodeEffectSourcePayloadOriginal?
  effect_dependency_digest : String?
  result_staging : @payload.PublicationResultStagingRecord?
  mut allocation_record : (Int32, Bytes)?
  mut replay : ClientNodeValuesResultReplay
}

///|
pub(all) enum ClientNodeValuesResultPayloadIssue {
  ForeignOriginal
  Publisher(@publication.PublicationPublisherIssue)
  Request(@publication_host.PublicationOutputPayloadIssue)
  Record(@payload.PublicationPayloadIssue)
  Replay(@publication_host.PublicationOutputExportIssue)
  EffectSource(@publication_host.ClientEffectSourcePayloadIssue)
}

///|
#export_name("clientNodeResultPayloadGeneration")
pub fn client_node_result_payload_generation() -> String {
  match
    @publication_host.generate_local_opaque_cid(
      count => @node_journal.attempt(() => @node_crypto.random_bytes(count)),
      nonce => {
        @node_journal.attempt(() => @sha.hex_bytes(@node_crypto.sha256(nonce)))
      },
    ) {
    Ok(generation) => generation
    Err(cause) => throw_node_result_payload_string_error(cause)
  }
}

///|
/// Select the existing completed Result output and the already-authorized
/// publication attempt. This prepares intent bytes before physical acquisition.
#export_name("clientPrepareNodeValuesResultPayload")
pub fn client_prepare_node_values_result_payload(
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  output : StrategyHostOutputExport,
  publisher : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  authority : String,
  material : String,
  max_bytes : Int32,
  accept : (String, Bytes, Int32, Int32, String, String, String) -> Bool,
) -> Result[ClientNodeValuesResultPayload, ClientNodeValuesResultPayloadIssue] {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(host),
  )
  guard output.core.matches_captured_run(run) else {
    return Err(ForeignOriginal)
  }
  prepare_node_values_result_payload(
    output.core,
    publisher,
    request,
    attempt,
    definition,
    invocation,
    retention,
    authority,
    material,
    max_bytes,
    accept,
  )
}

///|
#export_name("clientPrepareNodeSerializedResultPayload")
pub fn client_prepare_node_serialized_result_payload(
  selection : @publication_host.ClientResultTransformationPreparation,
  generation : @publication_host.ClientSerializationGeneration,
  output : StrategyHostOutputExport,
  publisher : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  authority : String,
  material : String,
  max_bytes : Int32,
  accept : (String, Bytes, Int32, Int32, String, String, String) -> Bool,
) -> Result[ClientNodeValuesResultPayload, ClientNodeValuesResultPayloadIssue] {
  guard selection.matches_serialization_export(
    output.core,
    generation,
    definition,
  ) else {
    return Err(ForeignOriginal)
  }
  prepare_node_values_result_payload(
    output.core,
    publisher,
    request,
    attempt,
    definition,
    invocation,
    retention,
    authority,
    material,
    max_bytes,
    accept,
  )
}

///|
#export_name("clientPrepareNodeInferResultPayload")
pub fn client_prepare_node_infer_result_payload(
  original : @infer_host.ResultPublication,
  output : StrategyHostOutputExport,
  publisher : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  authority : String,
  material : String,
  max_bytes : Int32,
  accept : (String, Bytes, Int32, Int32, String, String, String) -> Bool,
) -> Result[ClientNodeValuesResultPayload, ClientNodeValuesResultPayloadIssue] {
  guard @infer_host.result_publication_matches_export(
    original,
    output.core,
    definition,
    invocation,
  ) else {
    return Err(ForeignOriginal)
  }
  prepare_node_values_result_payload(
    output.core,
    publisher,
    request,
    attempt,
    definition,
    invocation,
    retention,
    authority,
    material,
    max_bytes,
    accept,
  )
}

///|
fn prepare_node_values_result_payload(
  output : @publication_host.PublicationOutputExport,
  publisher : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  authority : String,
  material : String,
  max_bytes : Int32,
  accept : (String, Bytes, Int32, Int32, String, String, String) -> Bool,
) -> Result[ClientNodeValuesResultPayload, ClientNodeValuesResultPayloadIssue] {
  guard @publication.project_publication_request_context(request) is Ok(context) &&
    context.run_definition_cid ==
    @publication.publication_contract_identity(definition) &&
    @publication.publication_contract_name(definition) == "run_definition" &&
    @publication.publication_contract_name(invocation) == "run_invocation" &&
    @publication.publication_contract_name(retention) ==
    "result_retention_policy" &&
    max_bytes > 0 else {
    return Err(ForeignOriginal)
  }
  match publisher.check(request, attempt, authority, Request, None) {
    Ok(_) => ()
    Err(issue) => return Err(Publisher(issue))
  }
  let request = match
    output.prepare_payload_request(
      @publication.publication_contract_identity(attempt),
      authority,
      material,
      max_bytes.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Request(issue))
  }
  guard output.content_cid() is Ok(digest) else { return Err(ForeignOriginal) }
  let staging = if publisher.reclaims_unpublished_results() {
    let limits = node_committed_result_limits()
    guard @publication.publication_index_scope_storage_key(
        context.namespace_id,
        context.authority_scope_cid,
        context.run_definition_cid,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
      is Ok(index_key) &&
      @payload.PublicationResultStagingRecord::prepare(
        context.run_definition_cid,
        @payload.publication_payload_request_attempt(request),
        material,
        index_key,
        @payload.publication_payload_request_max_bytes(request),
      )
      is Ok(staging) else {
      return Err(ForeignOriginal)
    }
    Some(staging)
  } else {
    None
  }
  prepare_node_publication_payload(
    request,
    digest,
    observed_digest => {
      output.content_cid() is Ok(current) && current == observed_digest
    },
    () => {
      output.replay_payload_request(request).map_err(issue => Request(issue))
    },
    Some((record, max_wire_bytes, max_nodes, max_depth) => {
      output
      .issue_sealed_durable_binding(
        definition, invocation, retention, record, max_wire_bytes, max_nodes, max_depth,
      )
      .map_err(issue => Request(issue))
    }),
    accept,
    result_staging=staging,
  )
}

///|
fn prepare_node_publication_payload(
  request : @payload.PublicationPayloadRequest,
  digest : String,
  confirm_digest : (String) -> Bool,
  start_replay : () -> Result[
    @publication_host.PublicationOutputReplay,
    ClientNodeValuesResultPayloadIssue,
  ],
  bind_result : ((@payload.PublicationPayloadRecord, Int32, Int32, Int32) -> Result[
    @publication.PublicationContract,
    ClientNodeValuesResultPayloadIssue,
  ])?,
  accept : (String, Bytes, Int32, Int32, String, String, String) -> Bool,
  result_staging~ : @payload.PublicationResultStagingRecord? = None,
) -> Result[ClientNodeValuesResultPayload, ClientNodeValuesResultPayloadIssue] {
  let intent = @payload.prepare_publication_payload_record(request)
  let body = match @payload.publication_payload_record_durable_json(intent) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Record(issue))
  }
  let bytes = @payload.publication_payload_request_max_bytes(request).to_int()
  if !accept(
      @payload.publication_payload_material_identity(request),
      body,
      bytes,
      @payload.publication_payload_record_transport_bytes,
      @payload.PUBLICATION_PAYLOAD_ALLOCATION_FILE,
      digest,
      @payload.PUBLICATION_PAYLOAD_NAMESPACE,
    ) {
    return Err(ForeignOriginal)
  }
  Ok({
    request,
    record: intent,
    confirm_digest,
    start_replay,
    bind_result,
    effect_source: None,
    effect_dependency_digest: None,
    result_staging,
    allocation_record: None,
    replay: Pending,
  })
}

///|
#export_name("clientPrepareNodeEffectSourcePayload")
pub fn client_prepare_node_effect_source_payload(
  capture : @publication_host.ClientEffectCaptureOriginal,
  publisher : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  authority : String,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  artifact : @publication_host.ClientEffectLocalResultArtifact,
  source : @publication.CapturedEffectSourceArtifact,
  stream : @execution.CompletedOutputExport,
  receipt : @execution.CompletedRelationExportReceipt,
  limits : @publication_host.PublicationOutputExportLimits,
  max_bytes : Int32,
  max_record_bytes : Int32,
  accept : (String, Bytes, Int32, Int32, String, String, String, String, Bytes) -> Bool,
) -> Result[ClientNodeValuesResultPayload, ClientNodeValuesResultPayloadIssue] {
  match publisher.check(request, attempt, authority, Request, None) {
    Ok(_) => ()
    Err(issue) => return Err(Publisher(issue))
  }
  let selected = match
    capture.prepare_effect_source_payload(
      inputs,
      member_index,
      artifact,
      source,
      stream,
      receipt,
      limits,
      @publication.publication_contract_identity(attempt),
      max_bytes,
      max_record_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(EffectSource(issue))
  }
  prepare_node_publication_payload(
    selected.request,
    selected.digest,
    observed_digest => {
      observed_digest == selected.digest && (selected.replay_current)()
    },
    () => (selected.replay)().map_err(issue => EffectSource(issue)),
    None,
    (key, body, bytes, cap, file, digest, record_namespace) => {
      accept(
        key,
        body,
        bytes,
        cap,
        file,
        digest,
        record_namespace,
        selected.custody.target.namespace_name,
        selected.custody.body,
      )
    },
  ).map(value => {
    let (run, _) = capture.effect_source_original()
    {
      ..value,
      effect_source: Some({ run, source, authority, max_record_bytes, }),
    }
  })
}

///|
/// Reuse only the exact sealed source and allocation of this live original.
#export_name("clientSelectNodeSealedEffectSourcePayload")
pub fn client_select_node_sealed_effect_source_payload(
  value : ClientNodeValuesResultPayload,
  revision : Int32,
  body : Bytes,
  allocation_revision : Int32,
  allocation_body : Bytes,
  custody_revision : Int32,
  custody_body : Bytes,
  reserved_bytes : Int32,
) -> Result[
  ClientNodeEffectPayloadGeneration,
  ClientNodeValuesResultPayloadIssue,
] {
  guard value.effect_source is Some(original) &&
    value.replay is Pending &&
    revision == 4 &&
    allocation_revision == 1 &&
    custody_revision == 0 &&
    reserved_bytes.to_int64() ==
    @payload.publication_payload_request_max_bytes(value.request) else {
    return Err(ForeignOriginal)
  }
  let payload = match
    @client_local_run.observe_local_sdk_effect_source_payload(
      original.run,
      original.source,
      original.authority,
      original.max_record_bytes,
      (namespace_name, key, bound) => {
        let (revision, body) = match namespace_name {
          "publication_payload" => (revision, body)
          "publication_payload_allocation" =>
            (allocation_revision, allocation_body)
          "effect_source_custody" => (custody_revision, custody_body)
          _ => return Err(())
        }
        if body.length() > bound {
          return Err(())
        }
        Ok(Some({ key, revision: revision.to_int64(), body, }))
      },
    ) {
    Ok(payload) => payload
    Err(_) => return Err(ForeignOriginal)
  }
  guard matches_sealed_effect_payload_retry(value, payload, payload.binding) else {
    return Err(ForeignOriginal)
  }
  Ok(node_effect_payload_generation(payload, payload.binding))
}

///|
fn[Binding] matches_sealed_effect_payload_retry(
  value : ClientNodeValuesResultPayload,
  payload : @client_local_run.LocalSDKObservedPayload[Binding],
  digest : String,
) -> Bool {
  let request = @payload.publication_payload_record_request(payload.record)
  // The retry owns a fresh attempt. The caller has already checked the
  // retained input against the admitted Source or the same Run's Result.
  @payload.prepare_publication_payload_request(
    @payload.publication_payload_request_store_authority(request),
    @payload.publication_payload_request_attempt(value.request),
    @payload.publication_payload_material_identity(request),
    @payload.publication_payload_request_result_definition(request),
    @payload.publication_payload_request_logical_relation(request),
    @payload.publication_payload_request_schema(request),
    @payload.publication_payload_request_ordering_evidence(request),
    @payload.publication_payload_request_codec(request),
    @payload.publication_payload_request_max_bytes(request),
    @payload.publication_payload_request_row_count(request),
  )
  is Ok(rebound) &&
  @payload.publication_payload_request_identity(rebound) ==
  @payload.publication_payload_request_identity(value.request) &&
  payload.generation.size ==
  @payload.publication_payload_request_max_bytes(value.request) &&
  (value.confirm_digest)(digest) &&
  @payload.validate_publication_payload_sealed_generation(
    payload.record,
    payload.generation,
    digest,
  )
  is Ok(_)
}

///|
#export_name("clientSelectNodeSealedEffectDependencyPayload")
pub fn client_select_node_sealed_effect_dependency_payload(
  value : ClientNodeValuesResultPayload,
  revision : Int32,
  body : Bytes,
  allocation_revision : Int32,
  allocation_body : Bytes,
  reserved_bytes : Int32,
) -> Result[
  ClientNodeEffectPayloadGeneration,
  ClientNodeValuesResultPayloadIssue,
] {
  let request = value.request
  guard value.effect_dependency_digest is Some(digest) &&
    value.replay is Pending &&
    revision == 4 &&
    allocation_revision == 1 &&
    reserved_bytes.to_int64() ==
    @payload.publication_payload_request_max_bytes(request) else {
    return Err(ForeignOriginal)
  }
  guard @client_local_run.observe_local_sdk_effect_capture_payload(
      @payload.publication_payload_material_identity(request),
      digest,
      reserved_bytes.to_int64(),
      @payload.publication_payload_request_store_authority(request),
      (namespace_name, key, bound) => {
        let (revision, body) = match namespace_name {
          "publication_payload" => (revision, body)
          "publication_payload_allocation" =>
            (allocation_revision, allocation_body)
          _ => return Err(())
        }
        if body.length() > bound {
          return Err(())
        }
        Ok(Some({ key, revision: revision.to_int64(), body, }))
      },
    )
    is Ok(payload) &&
    matches_sealed_effect_payload_retry(value, payload, digest) else {
    return Err(ForeignOriginal)
  }
  Ok(node_effect_payload_generation(payload, digest))
}

///|
#export_name("clientPrepareNodeEffectDependencyPayload")
pub fn client_prepare_node_effect_dependency_payload(
  capture : @publication_host.ClientEffectCaptureOriginal,
  publisher : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  authority : String,
  inputs : @strategy.CapturedEffectInputs,
  local_result : Int32,
  artifact : @publication_host.ClientEffectLocalResultArtifact,
  stream : @execution.CompletedOutputExport,
  receipt : @execution.CompletedRelationExportReceipt,
  limits : @publication_host.PublicationOutputExportLimits,
  max_bytes : Int32,
  accept : (String, Bytes, Int32, Int32, String, String, String) -> Bool,
) -> Result[ClientNodeValuesResultPayload, ClientNodeValuesResultPayloadIssue] {
  match publisher.check(request, attempt, authority, Request, None) {
    Ok(_) => ()
    Err(issue) => return Err(Publisher(issue))
  }
  let (payload, digest, replay) = match
    capture.prepare_effect_dependency_payload(
      inputs,
      local_result,
      artifact,
      stream,
      receipt,
      limits,
      @publication.publication_contract_identity(attempt),
      max_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(EffectSource(issue))
  }
  prepare_node_publication_payload(
    payload,
    digest,
    observed => {
      observed == digest &&
      @execution.completed_relation_export_receipt_live(receipt)
    },
    () => replay().map_err(issue => Replay(issue)),
    None,
    accept,
  ).map(value => { ..value, effect_dependency_digest: Some(digest), })
}

///|
#external
pub type NodeResultPayloadWriter

///|
extern "js" fn NodeResultPayloadWriter::write_text(
  self : Self,
  text : String,
) -> Unit = "(writer, text) => writer.write(text)"

///|
extern "js" fn NodeResultPayloadWriter::byte_size(self : Self) -> Int64 = "writer => writer.current().size"

///|
priv suberror NodeResultPayloadWriteFailure {
  InvalidNodeResultPayloadFragment
}

///|
impl @payload.PayloadWriter for NodeResultPayloadWriter with fn append_payload(
  self,
  fragment,
) {
  guard fragment is @payload.PayloadText(text) else {
    raise InvalidNodeResultPayloadFragment
  }
  self.write_text(text)
}

///|
extern "js" fn throw_node_result_payload_error(
  cause : @node_journal.HostError,
) -> Result[Bool, ClientNodeValuesResultPayloadIssue] = "(cause) => { throw cause; }"

///|
/// Advance one synchronous replay step on the Host's existing writer loan.
/// The Host still owns checks before this call and the final seal/close.
#export_name("clientCopyNodeValuesResultPayload")
pub fn client_copy_node_values_result_payload(
  value : ClientNodeValuesResultPayload,
  file : NodeResultPayloadWriter,
  source_unavailable : (ClientNodeValuesResultPayloadIssue) -> Unit,
) -> Result[Bool, ClientNodeValuesResultPayloadIssue] {
  match
    @node_journal.attempt(() => {
      copy_node_values_result_payload_step(value, file)
    }) {
    Ok(Err(issue)) if value.effect_source is Some(_) &&
      issue is Replay(Output(Unavailable)) => {
      source_unavailable(issue)
      Err(issue)
    }
    Ok(result) => result
    Err(cause) => {
      // Preserve thrown host failures from writing or from the producer.
      value.cancel_active_replay()
      throw_node_result_payload_error(cause)
    }
  }
}

///|
fn copy_node_values_result_payload_step(
  value : ClientNodeValuesResultPayload,
  file : NodeResultPayloadWriter,
) -> Result[Bool, ClientNodeValuesResultPayloadIssue] {
  let replay = match value.replay {
    Pending if @payload.publication_payload_record_ownership(value.record)
      is Some(_) => {
      let replay = match (value.start_replay)() {
        Ok(replay) => replay
        Err(issue) => return Err(issue)
      }
      value.replay = Active(replay)
      replay
    }
    Active(replay) => replay
    _ => return Err(ForeignOriginal)
  }
  try {
    let step = @payload.write_payload_step(
      file,
      () => {
        replay
        .next(batch=true)
        .map(chunk => chunk.map(text => @payload.PayloadText(text)))
        .map_err(issue => Replay(issue))
      },
      () => {
        replay
        .finish()
        .map(tail => {
          value.replay = Finished
          @payload.PayloadText(tail)
        })
        .map_err(issue => Replay(issue))
      },
    )
    match step {
      Ok(PayloadWriteMore) => Ok(false)
      Ok(PayloadWriteComplete) => {
        let actual = @payload.PayloadByteCount::admit(file.byte_size())
        let expected = @payload.PayloadByteCount::admit(
          @payload.publication_payload_request_max_bytes(value.request),
        )
        guard actual is Some(_) && actual == expected else {
          return throw_node_result_payload_error(
            node_publication_coded_error(
              "LocalPublicationPayloadOriginalChanged",
            ),
          )
        }
        Ok(true)
      }
      Err(issue) => {
        value.cancel_active_replay()
        Err(issue)
      }
    }
  } catch {
    _ => {
      value.cancel_active_replay()
      Err(ForeignOriginal)
    }
  }
}

///|
fn ClientNodeValuesResultPayload::cancel_active_replay(self : Self) -> Unit {
  if self.replay is Active(replay) {
    // The failed write remains primary if releasing its replay also fails.
    if @node_journal.attempt(() => replay.cancel()) is Ok(_) {
      self.replay = Closed
    }
  }
}

///|
fn ClientNodeValuesResultPayload::physical_content_complete(
  self : Self,
) -> Bool {
  self.replay is Finished || self.replay is Staged
}

///|
/// Bind the canonical Sealed row and its fresh physical generation to the same
/// live output. Store COMMIT and ReturnCommitted authorization stay separate.
#export_name("clientBindNodeValuesResultPayload")
pub fn client_bind_node_values_result_payload(
  value : ClientNodeValuesResultPayload,
  body : Bytes,
  revision : Int32,
  identity_words : FixedArray[Double],
  size : Int32,
  digest : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.PublicationContract,
  ClientNodeValuesResultPayloadIssue,
] {
  guard value.bind_result is Some(bind_result) else {
    return Err(ForeignOriginal)
  }
  confirm_node_publication_payload(
    value, body, revision, identity_words, size, digest,
  ).bind(record => bind_result(record, max_wire_bytes, max_nodes, max_depth))
}

///|
#export_name("clientConfirmNodeEffectSourcePayload")
pub fn client_confirm_node_effect_source_payload(
  value : ClientNodeValuesResultPayload,
  body : Bytes,
  revision : Int32,
  identity_words : FixedArray[Double],
  size : Int32,
  digest : String,
) -> Result[Unit, ClientNodeValuesResultPayloadIssue] {
  guard value.bind_result is None else { return Err(ForeignOriginal) }
  confirm_node_publication_payload(
    value, body, revision, identity_words, size, digest,
  ).map(_ => ())
}

///|
fn confirm_node_publication_payload(
  value : ClientNodeValuesResultPayload,
  body : Bytes,
  revision : Int32,
  identity_words : FixedArray[Double],
  size : Int32,
  digest : String,
) -> Result[
  @payload.PublicationPayloadRecord,
  ClientNodeValuesResultPayloadIssue,
] {
  guard value.physical_content_complete() &&
    node_values_payload_row_current(value, revision, body) &&
    identity_words.length() == 4 &&
    node_local_journal_fixed_identity(identity_words, 0)
    is Some((device, inode)) &&
    size >= 0 &&
    revision >= 0 else {
    return Err(ForeignOriginal)
  }
  // The physical row already matches this original record byte for byte.
  @payload.validate_publication_payload_sealed_generation(
    value.record,
    { device, inode, size: size.to_int64(), },
    digest,
  )
  .map(_ => value.record)
  .map_err(issue => Record(issue))
}
