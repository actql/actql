///|
priv enum ClientNodeValuesResultReplay {
  Pending
  Active(@publication_host.PublicationOutputReplay)
  Finished
  Closed
}

///|
struct ClientNodeValuesResultPayload {
  output : @publication_host.PublicationOutputExport
  request : @payload.PublicationPayloadRequest
  record : @payload.PublicationPayloadRecord
  definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  retention : @publication.PublicationContract
  mut allocation_owner : (Int32, Bytes)?
  mut replay : ClientNodeValuesResultReplay
}

///|
pub(all) enum ClientNodeValuesResultPayloadIssue {
  ForeignOriginal
  Publisher(@publication.PublicationPublisherIssue)
  Request(@publication_host.PublicationOutputPayloadIssue)
  Record(@payload.PublicationPayloadIssue)
  Replay(@publication_host.PublicationOutputExportIssue)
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
  let intent = @payload.prepare_publication_payload_record(request)
  let body = match @payload.publication_payload_record_durable_json(intent) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Record(issue))
  }
  let bytes = @payload.publication_payload_request_max_bytes(request).to_int()
  guard output.content_cid() is Ok(digest) else { return Err(ForeignOriginal) }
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
    output,
    request,
    record: intent,
    definition,
    invocation,
    retention,
    allocation_owner: None,
    replay: Pending,
  })
}

///|
/// Drive one original replay under the Host's physical file/capacity owner.
/// Starting and cancelling this child do not consume the parent export.
#export_name("clientAdvanceNodeValuesResultPayload")
pub fn client_advance_node_values_result_payload(
  value : ClientNodeValuesResultPayload,
  operation : String,
) -> Result[String?, ClientNodeValuesResultPayloadIssue] {
  match (operation, value.replay) {
    ("begin", Pending) if @payload.publication_payload_record_ownership(
        value.record,
      )
      is Some(_) => {
      let replay = match value.output.replay_payload_request(value.request) {
        Ok(replay) => replay
        Err(issue) => return Err(Request(issue))
      }
      value.replay = Active(replay)
      Ok(None)
    }
    // The physical file writer appends fragments of the original payload.
    ("next", Active(replay)) =>
      replay.next(batch=true).map_err(issue => Replay(issue))
    ("finish", Active(replay)) =>
      match replay.finish() {
        Ok(tail) => {
          value.replay = Finished
          Ok(Some(tail))
        }
        Err(issue) => Err(Replay(issue))
      }
    ("cancel", Active(replay)) => {
      replay.cancel()
      value.replay = Closed
      Ok(None)
    }
    _ => Err(ForeignOriginal)
  }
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
  guard value.replay is Finished &&
    node_values_payload_row_current(value, revision, body) &&
    identity_words.length() == 4 &&
    node_local_journal_fixed_identity(identity_words, 0)
    is Some((device, inode)) &&
    size >= 0 &&
    revision >= 0 else {
    return Err(ForeignOriginal)
  }
  let durable = match @payload.admit_durable_publication_payload_record(body) {
    Ok(value) => value
    Err(issue) => return Err(Record(issue))
  }
  let record = match
    @payload.restore_durable_publication_payload_record(durable) {
    Ok(value) => value
    Err(issue) => return Err(Record(issue))
  }
  let request = @payload.publication_payload_record_request(record)
  guard @payload.publication_payload_record_revision(record) == revision &&
    @payload.publication_payload_request_json(request) is Ok(actual) &&
    @payload.publication_payload_request_json(value.request) is Ok(expected) &&
    actual == expected else {
    return Err(ForeignOriginal)
  }
  match
    @payload.validate_publication_payload_sealed_generation(
      record,
      { device, inode, size: size.to_int64(), },
      digest,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Record(issue))
  }
  value.output
  .issue_sealed_durable_binding(
    value.definition,
    value.invocation,
    value.retention,
    record,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
  .map_err(issue => Request(issue))
}
