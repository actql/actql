///|
/// Historical routing and cleanup facts bound to one checked input edge.
/// This value owns no current authority, borrow, start claim or reservation.
struct ClientRetainedTaskRoute {
  binding : @remote.RemoteInputBinding
  edge : ClientRetainedInputEdge
  consumer_request : @remote.DispatchRequest
  producer_request : @remote.DispatchRequest
  producer_evidence : @remote.RemoteExecutionEvidence
  producer_subject : @remote.RemoteManagedOutputSubject
  physical : ClientTransferInput
  receipt : @transfer.RemoteTransferDestinationReceipt
}

///|
/// Select only a same-Site journal lookup address from the bounded binding.
/// This is not checked-edge admission, completion evidence, current authority,
/// a borrow or a start claim. The selected producer must be found in the trusted
/// original journal, and ordinary full route admission must still follow.
pub fn client_retained_task_producer_lookup(
  saved : @remote.RemoteInputBinding,
  consumer : @remote.DispatchRequest,
  max_binding_bytes : Int32,
) -> Result[@remote.DispatchRequest, ClientRetainedTaskInputIssue] {
  if !@remote.remote_input_binding_matches_dispatch(saved, consumer) {
    return Err(InvalidBinding)
  }
  let fields = match retained_task_binding_fields(saved, max_binding_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (run, task) = @remote.dispatch_request_task_scope(consumer)
  guard client_transfer_input_text(fields, "version") ==
    Some("actql-remote-retained-task-input/0.1") &&
    client_transfer_input_text(fields, "run_definition_cid") == Some(run) &&
    client_transfer_input_text(fields, "consumer_task_key") == Some(task) &&
    client_transfer_input_text(fields, "producer_request_json") is Some(wire) &&
    @sha.text_hex(wire) is Ok(hash) &&
    @remote.admit_dispatch_request_json(wire, "sha256:" + hash) is Ok(producer) &&
    @remote.dispatch_request_json(producer) == Ok(wire) &&
    @remote.dispatch_request_task_scope(producer).0 == run &&
    @remote.dispatch_request_journal_key(producer)[0] ==
    @remote.dispatch_request_journal_key(consumer)[0] &&
    @remote.dispatch_request_execution_scope(producer) ==
    @remote.dispatch_request_execution_scope(consumer) else {
    return Err(InvalidBinding)
  }
  Ok(producer)
}

///|
pub fn admit_client_retained_task_route(
  saved : @remote.RemoteInputBinding,
  edge : ClientRetainedInputEdge,
  consumer : @remote.DispatchRequest,
  max_binding_bytes : Int32,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[ClientRetainedTaskRoute, ClientRetainedTaskInputIssue] {
  if !@remote.remote_input_binding_matches_dispatch(saved, consumer) ||
    @remote.dispatch_request_task_scope(consumer) !=
    (edge.run_definition_cid, edge.consumer.node_id) {
    return Err(InvalidBinding)
  }
  let fields = match retained_task_binding_fields(saved, max_binding_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard client_transfer_input_text(fields, "version") ==
    Some("actql-remote-retained-task-input/0.1") &&
    client_transfer_input_text(fields, "consumer_input_port") ==
    Some(edge.input_port) &&
    client_transfer_input_text(fields, "consumer_logical_cid") ==
    Some(edge.consumer.logical_cid) &&
    client_transfer_input_text(fields, "consumer_task_key") ==
    Some(edge.consumer.node_id) &&
    client_transfer_input_text(fields, "producer_logical_cid") ==
    Some(edge.producer.logical_cid) &&
    client_transfer_input_text(fields, "producer_output_port") ==
    Some(edge.producer.output_port) &&
    client_transfer_input_text(fields, "run_definition_cid") ==
    Some(edge.run_definition_cid) &&
    client_transfer_input_text(fields, "producer_request_json")
    is Some(request_json) &&
    client_transfer_input_text(fields, "producer_evidence_json")
    is Some(evidence_json) &&
    client_transfer_input_text(fields, "producer_subject_json")
    is Some(subject_json) &&
    client_transfer_input_text(fields, "physical_input_json")
    is Some(physical_json) &&
    client_transfer_input_text(fields, "destination_receipt_json")
    is Some(receipt_json) else {
    return Err(InvalidBinding)
  }
  guard @sha.text_hex(request_json) is Ok(request_hash) &&
    @remote.admit_dispatch_request_json(request_json, "sha256:" + request_hash)
    is Ok(producer_request) &&
    @remote.dispatch_request_task_scope(producer_request) ==
    (edge.run_definition_cid, edge.producer.node_id) &&
    @sha.text_hex(evidence_json) is Ok(evidence_hash) &&
    @remote.admit_remote_execution_evidence_json(
      evidence_json,
      "sha256:" + evidence_hash,
      producer_request,
    )
    is Ok(evidence) &&
    @sha.text_hex(subject_json) is Ok(subject_hash) &&
    @remote.admit_remote_managed_output_subject_json(
      subject_json,
      "sha256:" + subject_hash,
      producer_request,
    )
    is Ok(subject) &&
    @remote.remote_managed_output_subject_matches_evidence(
      subject, evidence, producer_request,
    ) else {
    return Err(InvalidBinding)
  }
  guard @remote.prepare_remote_input_binding(physical_json, max_binding_bytes)
    is Ok(physical_binding) &&
    admit_client_transfer_input(
      physical_binding, max_binding_bytes, max_chunks, max_manifest_bytes, max_referenced_bytes,
    )
    is Ok(physical) &&
    @transfer.admit_destination_receipt_json(
      receipt_json,
      physical.request,
      physical.destination_receipt_cid,
    )
    is Ok(receipt) else {
    return Err(ForeignTransfer)
  }
  let source_scope = @remote.dispatch_request_execution_scope(producer_request)
  let consumer_scope = @remote.dispatch_request_execution_scope(consumer)
  let facts = @transfer.request_projection(physical.request)
  let subject_facts = @remote.remote_managed_output_subject_projection(subject)
  let authority = @remote.dispatch_request_journal_key(consumer)[0]
  if @remote.dispatch_request_journal_key(producer_request)[0] != authority ||
    @transfer.request_journal_key(physical.request)[0] != authority ||
    facts[2] != source_scope[0] ||
    facts[3] != source_scope[1] ||
    facts[4] != consumer_scope[0] ||
    facts[5] != consumer_scope[1] ||
    facts[6] != subject_facts[1] ||
    facts[7] != subject_facts[7] ||
    subject_facts[4] != edge.producer_schema_cid ||
    @transfer.request_schema_contract_cid(physical.request) != subject_facts[4] ||
    @transfer.request_view_contract_cid(physical.request) != subject_facts[5] ||
    @transfer.request_codec_contract_cid(physical.request) != subject_facts[6] ||
    @transfer.request_row_count(physical.request).to_string() !=
    subject_facts[9] ||
    @transfer.request_manifest(physical.request).referenced_bytes.to_string() !=
    subject_facts[10] ||
    @transfer.destination_receipt_projection(receipt)[4] == facts[6] {
    return Err(ForeignTransfer)
  }
  // Reconstruct the original closed canonical body. Parsing equal-looking
  // nested JSON or matching a schema alone does not identify this occurrence.
  guard @transfer.destination_receipt_json(receipt) is Ok(canonical_receipt) else {
    return Err(InvalidBinding)
  }
  let canonical = match
    encode_retained_task_binding(
      edge, producer_request, evidence, subject, physical, canonical_receipt, max_binding_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if canonical != @remote.remote_input_binding_body(saved) {
    return Err(InvalidBinding)
  }
  Ok({
    binding: saved,
    edge,
    consumer_request: consumer,
    producer_request,
    producer_evidence: evidence,
    producer_subject: subject,
    physical,
    receipt,
  })
}

///|
pub fn client_retained_task_route_producer_dispatch(
  value : ClientRetainedTaskRoute,
) -> @remote.DispatchRequest {
  value.producer_request
}

///|
pub fn client_retained_task_route_physical(
  value : ClientRetainedTaskRoute,
) -> ClientTransferInput {
  value.physical
}

///|
pub fn client_retained_task_route_transfer(
  route : ClientRetainedTaskRoute,
) -> @transfer.RemoteTransferRequest {
  route.physical.request
}

///|
pub fn client_retained_task_route_receipt(
  value : ClientRetainedTaskRoute,
) -> @transfer.RemoteTransferDestinationReceipt {
  value.receipt
}

///|
/// A single authenticated observation bound to the checked consumer. It is
/// consumed through a live read port and is never a persisted start permit.
pub struct ClientRetainedConsumerCurrent {
  consumer_cid : String
  transfer_cid : String
  receipt_cid : String
}

///|
pub fn client_retained_task_route_consumer_dispatch(
  route : ClientRetainedTaskRoute,
) -> @remote.DispatchRequest {
  route.consumer_request
}

///|
// The original consumer binding already owns the checked edge, exact Transfer
// request, producer evidence and receipt. Reconstructing its plan does not
// establish current custody or permit a second Transfer.
fn prepare_client_placed_retained_route_plan(
  route : ClientRetainedTaskRoute,
) -> Result[
  (@remote.RemoteRetainedInputIntent, @remote.RemoteRetainedInputPlan),
  ClientRetainedTaskInputIssue,
] {
  let scope = @remote.dispatch_request_execution_scope(route.consumer_request)
  let generation : Int32 = @string.from_str(scope[1]) catch {
    _ => return Err(InvalidBinding)
  }
  let transfer = route.physical.request
  let facts = @transfer.request_projection(transfer)
  let edge = route.edge
  let intent = match
    @remote.prepare_remote_retained_input_intent(
      route.producer_request,
      {
        consumer_input_port: edge.input_port,
        consumer_logical_cid: edge.consumer.logical_cid,
        consumer_task_key: edge.consumer.node_id,
        destination_grant_cid: facts[11],
        producer_evidence_cid: @remote.remote_execution_evidence_cid(
          route.producer_evidence,
        ),
        producer_logical_cid: edge.producer.logical_cid,
        producer_output_port: edge.producer.output_port,
        producer_schema_cid: edge.producer_schema_cid,
        producer_subject_cid: @remote.remote_managed_output_subject_cid(
          route.producer_subject,
        ),
        route_capability_cid: facts[12],
        source_grant_cid: facts[10],
        transfer_attempt: @transfer.request_journal_key(transfer)[3],
        transfer_expires_unix_ms: @transfer.request_expires_unix_ms(transfer),
        transfer_max_bytes: @transfer.request_max_bytes(transfer),
      },
      destination=Some({
        site_key: scope[0],
        site_generation: generation,
        runtime_bundle_cid: scope[2],
      }),
    ) {
    Ok(value) => value
    Err(_) => return Err(InvalidBinding)
  }
  @remote.prepare_remote_retained_input_plan(
    intent,
    route.producer_subject,
    route.producer_evidence,
    transfer,
  )
  .map(plan => (intent, plan))
  .map_err(_ => ForeignTransfer)
}

///|
/// The destination compares the live response with its checked binding. The
/// Coordinator cannot substitute another output, consumer port or placement.
pub fn admit_client_retained_consumer_current_reply(
  route : ClientRetainedTaskRoute,
  query_wire : String,
  reply_wire : String,
  challenge : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[ClientRetainedConsumerCurrent, ClientRetainedTaskInputIssue] {
  guard @remote.admit_remote_poll_retained_input_current_json(query_wire)
    is Ok(query) &&
    @remote.remote_retained_input_current_query_identity(query) == challenge else {
    return Err(InvalidBinding)
  }
  guard prepare_client_placed_retained_route_plan(route) is Ok((_, expected)) &&
    @remote.remote_retained_input_plan_identity(expected) ==
    @remote.remote_retained_input_plan_identity(
      @remote.remote_retained_input_current_plan(query),
    ) &&
    @sha.text_hex(reply_wire) is Ok(hash) &&
    @remote.admit_remote_retained_input_current_reply_json(
      reply_wire,
      "sha256:" + hash,
      query,
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
    )
    is Ok(reply) &&
    @transfer.destination_receipt_cid(
      @remote.remote_retained_input_current_reply_receipt(reply),
    ) ==
    @transfer.destination_receipt_cid(route.receipt) else {
    return Err(ForeignTransfer)
  }
  Ok({
    consumer_cid: @remote.dispatch_request_identity(route.consumer_request),
    transfer_cid: @transfer.request_cid(route.physical.request),
    receipt_cid: @transfer.destination_receipt_cid(route.receipt),
  })
}

///|
/// Project the re-admitted checked producer. Every availability check borrows
/// current Coordinator evidence through the Site's actual authenticated port.
pub fn prepare_client_placed_retained_input_producer(
  route : ClientRetainedTaskRoute,
  read_current : () -> ClientRetainedConsumerCurrent?,
) -> ClientRetainedInputProducer {
  let consumer_cid = @remote.dispatch_request_identity(route.consumer_request)
  let transfer_cid = @transfer.request_cid(route.physical.request)
  let receipt_cid = @transfer.destination_receipt_cid(route.receipt)
  {
    edge: route.edge,
    request: route.producer_request,
    evidence: route.producer_evidence,
    subject: route.producer_subject,
    available: () => {
      read_current() is Some(current) &&
      current.consumer_cid == consumer_cid &&
      current.transfer_cid == transfer_cid &&
      current.receipt_cid == receipt_cid
    },
  }
}

///|
pub struct ClientRetainedConsumerPlan {
  producer : ClientRetainedInputProducer
  current : ClientRetainedInputCurrent
  intent : @remote.RemoteRetainedInputIntent
  plan : @remote.RemoteRetainedInputPlan
  receipt_cid : String
  max_chunks : Int32
  max_manifest_bytes : Int32
  max_referenced_bytes : Int64
}

///|
/// Lend the producer's current observation only to the exact accepted cross-Site
/// consumer. The Coordinator supplies the accepted record and checked binding
/// in the same live Read. The original delivery contains its checked binding.
pub fn admit_client_retained_consumer_current(
  producer : ClientRetainedInputProducer,
  delivery : @remote.RemotePollDispatch,
  consumer_record_wire : String,
  peer_site : String,
  peer_generation : Int32,
  current : ClientRetainedInputCurrent,
  max_binding_bytes : Int32,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[ClientRetainedConsumerPlan, ClientRetainedTaskInputIssue] {
  admit_retained_consumer_current_record(
    producer,
    delivery,
    authority => {
      read_client_retained_coordinator_snapshot(() => {
        Some((authority, consumer_record_wire))
      }).map(snapshot => snapshot.1)
    },
    peer_site,
    peer_generation,
    current,
    max_binding_bytes,
    max_chunks,
    max_manifest_bytes,
    max_referenced_bytes,
  )
}

///|
fn admit_retained_consumer_current_record(
  producer : ClientRetainedInputProducer,
  delivery : @remote.RemotePollDispatch,
  read_record : (String) -> @remote.CoordinatorDispatchIntentRecord?,
  peer_site : String,
  peer_generation : Int32,
  current : ClientRetainedInputCurrent,
  max_binding_bytes : Int32,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[ClientRetainedConsumerPlan, ClientRetainedTaskInputIssue] {
  let edge = client_retained_input_producer_edge(producer)
  let consumer = @remote.remote_poll_dispatch_request(delivery)
  let scope = @remote.dispatch_request_execution_scope(consumer)
  guard current.destination is Some(destination) &&
    destination.site_key == peer_site &&
    destination.site_generation == peer_generation &&
    (scope[0], scope[1], scope[2]) ==
    (
      destination.site_key,
      destination.site_generation.to_string(),
      destination.runtime_bundle_cid,
    ) else {
    return Err(InvalidBinding)
  }
  let authority = @remote.dispatch_request_journal_key(consumer)[0]
  guard read_record(authority) is Some(record) &&
    @remote.coordinator_dispatch_intent_matches_request(record, consumer) &&
    @remote.coordinator_execution_observation(
      record,
      authority,
      edge.run_definition_cid,
      edge.consumer.node_id,
    )
    is Ok(observed) &&
    observed.cleanup == Some(@remote.CleanupActive) &&
    observed.execution
    is Some(@remote.Accepted | @remote.Provisioning | @remote.Running) else {
    return Err(AuthorizationUnavailable)
  }
  let route = match
    admit_client_retained_task_route(
      @remote.remote_poll_dispatch_input_binding(delivery),
      edge,
      consumer,
      max_binding_bytes,
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let receipt_cid = @transfer.destination_receipt_cid(route.receipt)
  prepare_client_placed_retained_route_plan(route).map(pair => {
    let (intent, plan) = pair
    {
      producer,
      current,
      intent,
      plan,
      receipt_cid,
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
    }
  })
}

///|
/// Lend the existing route and limits from the handoff to the authenticated
/// receiving Site using the Coordinator's typed original observation.
pub fn ClientRetainedTaskHandoff::admit_current_consumer(
  self : Self,
  delivery : @remote.RemotePollDispatch,
  record : @remote.CoordinatorDispatchIntentRecord,
  peer_site : String,
  peer_generation : Int32,
) -> Result[ClientRetainedConsumerPlan, ClientRetainedTaskInputIssue] {
  admit_retained_consumer_current_record(
    self.producer,
    delivery,
    _ => Some(record),
    peer_site,
    peer_generation,
    self.current,
    self.max_binding_bytes,
    self.max_chunks,
    self.max_manifest_bytes,
    self.max_referenced_bytes,
  )
}
