///|
/// The consumer Site selected by the Host for this checked edge.
pub type ClientRetainedInputDestination = @remote.RemoteRetainedInputDestination

///|
/// Host-installed access to current trusted owners. None of these values is
/// reconstructed from the saved input body. Authorization must cover the
/// original Run/edge and both current Transfer grants; this port issues no
/// grant and is not an execution capability.
pub struct ClientRetainedInputCurrent {
  site_binding_current : (String, String, String) -> Bool
  authority : () -> String
  now_unix_ms : () -> Int64
  authorized : (ClientRetainedInputProducer, @transfer.RemoteTransferRequest) -> Bool
  destination : ClientRetainedInputDestination?
}

///|
pub fn install_client_retained_input_current(
  site : () -> @site.ExecutionSite,
  authority : () -> String,
  now_unix_ms : () -> Int64,
  authorized : (ClientRetainedInputProducer, @transfer.RemoteTransferRequest) -> Bool,
  destination~ : ClientRetainedInputDestination? = None,
) -> ClientRetainedInputCurrent {
  install_client_retained_input_owner_current(
    (key, generation, bundle) => {
      let current = site()
      @site.site_key(current) == key &&
      @site.site_generation(current).to_string() == generation &&
      @site.site_binding_current(
        current,
        @site.site_generation(current),
        bundle,
      )
    },
    authority,
    now_unix_ms,
    authorized,
    destination~,
  )
}

///|
/// Install a trusted Host port to the existing current Site owner. It must
/// inspect the live identity/generation/bundle and availability, not saved
/// binding fields. A placed edge lends its selected consumer Site here; an
/// unplaced edge uses the original single-Site profile.
pub fn install_client_retained_input_owner_current(
  site_binding_current : (String, String, String) -> Bool,
  authority : () -> String,
  now_unix_ms : () -> Int64,
  authorized : (ClientRetainedInputProducer, @transfer.RemoteTransferRequest) -> Bool,
  destination~ : ClientRetainedInputDestination? = None,
) -> ClientRetainedInputCurrent {
  { site_binding_current, authority, now_unix_ms, authorized, destination, }
}

///|
fn retained_input_consumer_site_matches(
  current : ClientRetainedInputCurrent,
  producer : @remote.DispatchRequest,
  selected : ClientValuesSiteSelection,
) -> Bool {
  match current.destination {
    Some(destination) =>
      // The preceding input check observed this placed Site's live binding.
      selected.site_key == destination.site_key &&
      selected.site_generation == destination.site_generation &&
      selected.runtime_bundle_cid == destination.runtime_bundle_cid
    None => {
      let scope = @remote.dispatch_request_execution_scope(producer)
      selected.site_key == scope[0] &&
      selected.site_generation.to_string() == scope[1] &&
      selected.runtime_bundle_cid == scope[2]
    }
  }
}

///|
/// The current-input check has already bound the producer authority and
/// observed the destination. Resolving a checked edge uses those identities.
fn retained_input_consumer_matches(
  input : ClientRetainedTaskInput,
  current : ClientRetainedInputCurrent,
  request : ClientRequestIdentity,
  selected : ClientValuesSiteSelection,
) -> Bool {
  retained_input_consumer_site_matches(
    current,
    input.producer.request,
    selected,
  ) &&
  client_request_authority_scope_cid(request) ==
  @remote.dispatch_request_journal_key(input.producer.request)[0]
}

///|
/// Unplaced edges retain the original same-Site scope. Placed edges use the
/// checked consumer's own Site, generation and runtime.
pub fn client_retained_task_input_dispatch_site_matches(
  input : ClientRetainedTaskInput,
  dispatch : @remote.DispatchRequest,
  current : ClientRetainedInputCurrent,
) -> Bool {
  let scope = @remote.dispatch_request_execution_scope(dispatch)
  match current.destination {
    Some(destination) =>
      (scope[0], scope[1], scope[2]) ==
      (
        destination.site_key,
        destination.site_generation.to_string(),
        destination.runtime_bundle_cid,
      )
    None =>
      scope ==
      @remote.dispatch_request_execution_scope(
        client_retained_input_producer_dispatch(input.producer),
      )
  }
}

///|
/// A checked consumer edge joined to the original durable producer and an
/// independently committed Transfer destination. The bytes are replayable
/// evidence, not a borrow, start claim or proof of physical cleanup.
pub struct ClientRetainedTaskInput {
  producer : ClientRetainedInputProducer
  transfer_record : @transfer.RemoteTransferRecord
  physical : ClientTransferInput
  binding : @remote.RemoteInputBinding
}

///|
pub(all) enum ClientRetainedTaskInputIssue {
  ProducerUnavailable
  ForeignTransfer
  TransferNotCommitted
  StaleSiteGeneration
  ForeignAuthority
  AuthorizationUnavailable
  TransferExpired
  InvalidBinding
  Encoding
}

///|
/// Validate the exact producer occurrence and current Transfer grants before
/// physical handoff. A valid request is neither destination commit nor borrow
/// evidence. Cleanup remains allowed through its already acquired owners.
pub fn validate_client_retained_input_transfer_current(
  producer : ClientRetainedInputProducer,
  request : @transfer.RemoteTransferRequest,
  current : ClientRetainedInputCurrent,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  validate_client_retained_input_transfer(producer, request, current, true)
}

///|
/// A sender may lend its exact delegated route to the authenticated Transfer
/// destination. This checks the producer and the route; consumer admission
/// must still check live placement before borrowing receiver material.
pub fn validate_client_retained_input_transfer_for_send(
  producer : ClientRetainedInputProducer,
  request : @transfer.RemoteTransferRequest,
  current : ClientRetainedInputCurrent,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  validate_client_retained_input_transfer(producer, request, current, false)
}

///|
fn validate_client_retained_input_transfer(
  producer : ClientRetainedInputProducer,
  request : @transfer.RemoteTransferRequest,
  current : ClientRetainedInputCurrent,
  require_live_destination : Bool,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  if !client_retained_input_producer_available(producer) {
    return Err(ProducerUnavailable)
  }
  validate_client_retained_input_transfer_after_producer_observation(
    producer, request, current, require_live_destination,
  )
}

///|
fn validate_client_retained_input_transfer_scope(
  producer : ClientRetainedInputProducer,
  request : @transfer.RemoteTransferRequest,
  current : ClientRetainedInputCurrent,
  require_live_destination : Bool,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  let current_authority = (current.authority)()
  let dispatch = client_retained_input_producer_dispatch(producer)
  let scope = @remote.dispatch_request_execution_scope(dispatch)
  let facts = @transfer.request_projection(request)
  if !(current.site_binding_current)(scope[0], scope[1], scope[2]) ||
    facts[2] != scope[0] ||
    facts[3] != scope[1] {
    return Err(StaleSiteGeneration)
  }
  let destination_current = match current.destination {
    Some(destination) => {
      let generation = destination.site_generation.to_string()
      facts[4] == destination.site_key &&
      facts[5] == generation &&
      (if destination.site_key == scope[0] {
        generation == scope[1] && destination.runtime_bundle_cid == scope[2]
      } else {
        !require_live_destination ||
        (current.site_binding_current)(
          destination.site_key,
          generation,
          destination.runtime_bundle_cid,
        )
      })
    }
    None => facts[4] == scope[0] && facts[5] == scope[1]
  }
  if !destination_current {
    return Err(StaleSiteGeneration)
  }
  // The trusted caller obtains current authority from the existing owner.
  // Saved request bytes cannot supply their own current authorization.
  if current_authority.is_empty() ||
    @remote.dispatch_request_journal_key(dispatch)[0] != current_authority ||
    @transfer.request_journal_key(request)[0] != current_authority {
    return Err(ForeignAuthority)
  }
  Ok(())
}

///|
fn validate_client_retained_input_transfer_after_producer_observation(
  producer : ClientRetainedInputProducer,
  request : @transfer.RemoteTransferRequest,
  current : ClientRetainedInputCurrent,
  require_live_destination : Bool,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  match
    validate_client_retained_input_transfer_scope(
      producer, request, current, require_live_destination,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let facts = @transfer.request_projection(request)
  let subject = @remote.remote_managed_output_subject_projection(
    client_retained_input_producer_subject(producer),
  )
  if facts[6] != subject[1] ||
    facts[7] != subject[7] ||
    @transfer.request_schema_contract_cid(request) != subject[4] ||
    @transfer.request_view_contract_cid(request) != subject[5] ||
    @transfer.request_codec_contract_cid(request) != subject[6] ||
    @transfer.request_row_count(request).to_string() != subject[9] ||
    @transfer.request_manifest(request).referenced_bytes.to_string() !=
    subject[10] {
    return Err(ForeignTransfer)
  }
  if !@transfer.request_active_at(request, (current.now_unix_ms)()) {
    return Err(TransferExpired)
  }
  if !(current.authorized)(producer, request) {
    return Err(AuthorizationUnavailable)
  }
  // Authorization can re-enter the producer owner and begin its release.
  // Do not admit receiver work from the earlier availability observation.
  if !client_retained_input_producer_available(producer) {
    return Err(ProducerUnavailable)
  }
  Ok(())
}

///|
fn retained_task_input_current(
  producer : ClientRetainedInputProducer,
  transfer_record : @transfer.RemoteTransferRecord,
  current : ClientRetainedInputCurrent,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  match
    validate_client_retained_input_transfer_current(
      producer,
      @transfer.record_request(transfer_record),
      current,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !@transfer.record_is_destination_committed(transfer_record) {
    return Err(TransferNotCommitted)
  }
  Ok(())
}

///|
pub fn prepare_client_retained_task_input(
  producer : ClientRetainedInputProducer,
  transfer_record : @transfer.RemoteTransferRecord,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  destination_use_id : String,
  current : ClientRetainedInputCurrent,
  max_binding_bytes : Int32,
) -> Result[ClientRetainedTaskInput, ClientRetainedTaskInputIssue] {
  let request = @transfer.record_request(transfer_record)
  let receipt_json = match @transfer.destination_receipt_json(receipt) {
    Ok(value) => value
    Err(_) => return Err(ForeignTransfer)
  }
  // Re-admit the receipt against this exact request, not just its schema.
  if @transfer.admit_destination_receipt_json(
      receipt_json,
      request,
      @transfer.destination_receipt_cid(receipt),
    )
    is Err(_) {
    return Err(ForeignTransfer)
  }
  if @transfer.destination_receipt_projection(receipt)[4] ==
    @transfer.request_projection(request)[6] {
    // A destination must adopt its own material generation. A source holding
    // or process-local handle cannot substitute for an independent Transfer.
    return Err(ForeignTransfer)
  }
  let physical = match
    prepare_client_transfer_input(
      request,
      destination_use_id,
      @transfer.destination_receipt_cid(receipt),
      max_binding_bytes,
    ) {
    Ok(value) => value
    Err(_) => return Err(InvalidBinding)
  }
  let body = match
    encode_retained_task_binding(
      producer.edge,
      producer.request,
      producer.evidence,
      producer.subject,
      physical,
      receipt_json,
      max_binding_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let binding = match
    @remote.prepare_remote_input_binding(body, max_binding_bytes) {
    Ok(value) => value
    Err(_) => return Err(InvalidBinding)
  }
  retained_task_input_current(producer, transfer_record, current).map(_ => {
    producer,
    transfer_record,
    physical,
    binding,
  })
}

///|
// Issuance and restoration use the same canonical representation of the
// already checked edge and admitted owner values.
fn encode_retained_task_binding(
  edge : ClientRetainedInputEdge,
  producer_request : @remote.DispatchRequest,
  evidence : @remote.RemoteExecutionEvidence,
  subject : @remote.RemoteManagedOutputSubject,
  physical : ClientTransferInput,
  receipt_json : String,
  max_binding_bytes : Int32,
) -> Result[String, ClientRetainedTaskInputIssue] {
  guard @remote.dispatch_request_json(producer_request) is Ok(dispatch_json) &&
    @remote.remote_execution_evidence_json(evidence) is Ok(evidence_json) &&
    @remote.remote_managed_output_subject_json(subject) is Ok(subject_json) else {
    return Err(InvalidBinding)
  }
  try {
    let writer = @encode.writer(max_binding_bytes, 32, 2)
    @encode.begin_object(writer)
    for
      (key, value) in [
        ("consumer_input_port", edge.input_port),
        ("consumer_logical_cid", edge.consumer.logical_cid),
        ("consumer_task_key", edge.consumer.node_id),
        ("destination_receipt_json", receipt_json),
        (
          "physical_input_json",
          @remote.remote_input_binding_body(physical.binding),
        ),
        ("producer_evidence_json", evidence_json),
        ("producer_logical_cid", edge.producer.logical_cid),
        ("producer_output_port", edge.producer.output_port),
        ("producer_request_json", dispatch_json),
        ("producer_subject_json", subject_json),
        ("run_definition_cid", edge.run_definition_cid),
        ("version", "actql-remote-retained-task-input/0.1"),
      ] {
      @encode.key(writer, key)
      @encode.string_value(writer, value)
    }
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Restore against the re-admitted original Run and recovered owner records.
/// Canonical equality checks every port, occurrence and Transfer field. No
/// reservation is created here; recovery must retain the journal's existing
/// destination holding and the source's independent cleanup responsibility.
pub fn admit_client_retained_task_input(
  saved : @remote.RemoteInputBinding,
  producer : ClientRetainedInputProducer,
  transfer_record : @transfer.RemoteTransferRecord,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  destination_use_id : String,
  current : ClientRetainedInputCurrent,
  max_binding_bytes : Int32,
) -> Result[ClientRetainedTaskInput, ClientRetainedTaskInputIssue] {
  let value = match
    prepare_client_retained_task_input(
      producer, transfer_record, receipt, destination_use_id, current, max_binding_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @remote.remote_input_binding_cid(saved) !=
    @remote.remote_input_binding_cid(value.binding) ||
    @remote.remote_input_binding_body(saved) !=
    @remote.remote_input_binding_body(value.binding) {
    return Err(InvalidBinding)
  }
  Ok(value)
}

///|
pub fn client_retained_task_input_binding(
  value : ClientRetainedTaskInput,
) -> @remote.RemoteInputBinding {
  value.binding
}

///|
// Read the closed binding object before the checked route is admitted.
fn retained_task_binding_fields(
  saved : @remote.RemoteInputBinding,
  max_binding_bytes : Int32,
) -> Result[@decode.ObjectView, ClientRetainedTaskInputIssue] {
  let node = match
    @source.parse_json_bytes(
      @utf8.encode(@remote.remote_input_binding_body(saved)),
      { max_input_bytes: max_binding_bytes, max_nodes: 32, max_depth: 2, },
    ) {
    Ok(value) => value
    Err(_) => return Err(InvalidBinding)
  }
  let cursor = match
    @decode.admit(node, {
      max_nodes: 32,
      max_depth: 2,
      max_string_bytes: max_binding_bytes,
      max_total_string_bytes: max_binding_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err(InvalidBinding)
  }
  match
    @decode.closed_object(cursor, [
      "consumer_input_port", "consumer_logical_cid", "consumer_task_key", "destination_receipt_json",
      "physical_input_json", "producer_evidence_json", "producer_logical_cid", "producer_output_port",
      "producer_request_json", "producer_subject_json", "run_definition_cid", "version",
    ]) {
    Ok(value) => Ok(value)
    Err(_) => Err(InvalidBinding)
  }
}

///|
/// Join the previously admitted canonical route to the current producer and
/// the original destination journal records. The route already owns the
/// decoded physical binding. Only current admission can grant its use.
pub fn restore_client_retained_task_input(
  route : ClientRetainedTaskRoute,
  producer : ClientRetainedInputProducer,
  transfer_record : @transfer.RemoteTransferRecord,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  current : ClientRetainedInputCurrent,
) -> Result[ClientRetainedTaskInput, ClientRetainedTaskInputIssue] {
  guard client_retained_input_edge_projection(producer.edge) ==
    client_retained_input_edge_projection(route.edge) &&
    producer.edge.producer_schema_cid == route.edge.producer_schema_cid &&
    @remote.dispatch_request_identity(producer.request) ==
    @remote.dispatch_request_identity(route.producer_request) &&
    @remote.remote_execution_evidence_cid(producer.evidence) ==
    @remote.remote_execution_evidence_cid(route.producer_evidence) &&
    @remote.remote_managed_output_subject_cid(producer.subject) ==
    @remote.remote_managed_output_subject_cid(route.producer_subject) else {
    return Err(InvalidBinding)
  }
  guard @transfer.record_request_identity(transfer_record) ==
    @transfer.request_cid(route.physical.request) &&
    @transfer.destination_receipt_cid(receipt) ==
    @transfer.destination_receipt_cid(route.receipt) else {
    return Err(ForeignTransfer)
  }
  retained_task_input_current(producer, transfer_record, current).map(_ => {
    producer,
    transfer_record,
    physical: route.physical,
    binding: route.binding,
  })
}

///|
pub fn validate_client_retained_task_input_current(
  value : ClientRetainedTaskInput,
  current : ClientRetainedInputCurrent,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  retained_task_input_current(value.producer, value.transfer_record, current)
}

///|
pub fn client_retained_task_input_physical(
  value : ClientRetainedTaskInput,
) -> ClientTransferInput {
  value.physical
}

///|
pub fn client_retained_task_input_producer(
  value : ClientRetainedTaskInput,
) -> ClientRetainedInputProducer {
  value.producer
}

///|
pub(all) enum ClientRetainedTaskDispatchIssue {
  Input(ClientRetainedTaskInputIssue)
  Edge(ClientRetainedInputIssue)
  ForeignConsumer
  Dispatch(ClientTaskDispatchIssue)
}

///|
/// Issue a dependent dispatch only from a current owned retained input for
/// this exact checked edge. The durable Coordinator still owns the start
/// claim and must save the complete envelope before sending it.
pub fn prepare_client_retained_task_dispatch(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
  input : ClientRetainedTaskInput,
  current : ClientRetainedInputCurrent,
  source~ : ClientSourcePreparation? = None,
) -> Result[@remote.DispatchRequest, ClientRetainedTaskDispatchIssue] {
  issue_client_retained_task_dispatch(
    prepared, compilation, admission, definition, request, task, task_attempt, dispatch_id,
    selected, input, current, source,
  ).bind(dispatch => {
    validate_client_retained_task_input_current(input, current)
    .map_err(issue => ClientRetainedTaskDispatchIssue::Input(issue))
    .map(_ => dispatch)
  })
}

///|
fn issue_client_retained_task_dispatch(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
  input : ClientRetainedTaskInput,
  current : ClientRetainedInputCurrent,
  source : ClientSourcePreparation?,
) -> Result[@remote.DispatchRequest, ClientRetainedTaskDispatchIssue] {
  validate_client_retained_task_dispatch_input(
    prepared, compilation, admission, definition, request, task, selected, input,
    current,
  ).bind(_ => {
    let producer = client_retained_input_producer_dispatch(input.producer)
    let selected = if @remote.dispatch_request_execution_scope(producer)[0] ==
      selected.site_key {
      selected
    } else {
      guard checked_placed_client_task_obligations_cid(prepared, task)
        is Ok(obligations_cid) else {
        return Err(Dispatch(UnsupportedTask))
      }
      { ..selected, obligations_cid, }
    }
    client_task_dispatch_with_input(
      prepared,
      compilation,
      admission,
      definition,
      request,
      task,
      task_attempt,
      dispatch_id,
      selected,
      () => Ok(input.binding),
      source,
    ).map_err(issue => Dispatch(issue))
  })
}

///|
/// The installed pure-process policy has at most one task output identity.
/// Both Coordinator and recipient use the admitted original Task graph.
pub fn checked_placed_client_task_obligations_cid(
  prepared : PreparedClientProgram,
  task : Int32,
) -> Result[String, @execution.ManagedObligationIssue] {
  @strategy.checked_process_task_managed_obligations(
    prepared_client_graph(prepared),
    task,
    1,
  ).bind(@execution.managed_obligations_cid)
}

///|
fn validate_client_retained_task_dispatch_input(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  task : Int32,
  selected : ClientValuesSiteSelection,
  input : ClientRetainedTaskInput,
  current : ClientRetainedInputCurrent,
) -> Result[Unit, ClientRetainedTaskDispatchIssue] {
  let run = match
    bind_client_task_run(prepared, compilation, admission, definition) {
    Ok(value) => value
    Err(issue) => return Err(Edge(Run(issue)))
  }
  prepare_client_retained_dispatch_edge(prepared, run, task).bind(edge => {
    validate_client_retained_dispatch_edge(
      edge, request, selected, input, current,
    )
  })
}

///|
fn prepare_client_retained_dispatch_edge(
  prepared : PreparedClientProgram,
  run : ClientTaskRunBinding,
  task : Int32,
) -> Result[ClientRetainedInputEdge, ClientRetainedTaskDispatchIssue] {
  // This first profile owns one checked incoming edge, never a fabricated
  // aggregate binding for multiple inputs.
  if @strategy.graph_task_input_count(prepared_client_graph(prepared), task) !=
    Some(1) {
    return Err(ForeignConsumer)
  }
  resolve_client_retained_input_edge(
    prepared,
    client_task_run_binding_definition_cid(run),
    task,
    0,
  ).map_err(issue => Edge(issue))
}

///|
fn validate_client_retained_dispatch_edge(
  edge : ClientRetainedInputEdge,
  request : ClientRequestIdentity,
  selected : ClientValuesSiteSelection,
  input : ClientRetainedTaskInput,
  current : ClientRetainedInputCurrent,
) -> Result[Unit, ClientRetainedTaskDispatchIssue] {
  if client_retained_input_edge_projection(edge) !=
    client_retained_input_edge_projection(input.producer.edge) ||
    client_retained_input_edge_schema_cid(edge) !=
    client_retained_input_edge_schema_cid(input.producer.edge) {
    return Err(ForeignConsumer)
  }
  if !retained_input_consumer_matches(input, current, request, selected) {
    return Err(ForeignConsumer)
  }
  Ok(())
}

///|
pub fn client_retained_task_input_transfer_record(
  value : ClientRetainedTaskInput,
) -> @transfer.RemoteTransferRecord {
  value.transfer_record
}
