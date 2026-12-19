///|
fn read_client_retained_task_transfer(
  read_transfer : () -> String,
  receipt_wire : String,
  receipt_cid : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[
  (@transfer.RemoteTransferRecord, @transfer.RemoteTransferDestinationReceipt),
  ClientRetainedTaskInputIssue,
] {
  let durable = match
    @transfer.admit_durable_remote_transfer_record(
      @utf8.encode(read_transfer()),
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignTransfer)
  }
  let record = match @transfer.restore_durable_remote_transfer_record(durable) {
    Ok(value) => value
    Err(_) => return Err(ForeignTransfer)
  }
  let receipt = match
    @transfer.admit_destination_receipt_json(
      receipt_wire,
      @transfer.record_request(record),
      receipt_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignTransfer)
  }
  Ok((record, receipt))
}

///|
/// A replayable binding and ports to current existing owners. The first
/// successful Transfer snapshot is never retained as permanent authority.
pub struct ClientRetainedTaskHandoff {
  producer : ClientRetainedInputProducer
  saved : @remote.RemoteInputBinding
  read_transfer : () -> String
  receipt_wire : String
  receipt_cid : String
  destination_use_id : String
  current : ClientRetainedInputCurrent
  max_chunks : Int32
  max_manifest_bytes : Int32
  max_referenced_bytes : Int64
  max_binding_bytes : Int32
}

///|
fn read_client_retained_task_handoff(
  value : ClientRetainedTaskHandoff,
) -> Result[ClientRetainedTaskInput, ClientRetainedTaskInputIssue] {
  let (record, receipt) = match
    read_client_retained_task_transfer(
      value.read_transfer,
      value.receipt_wire,
      value.receipt_cid,
      value.max_chunks,
      value.max_manifest_bytes,
      value.max_referenced_bytes,
    ) {
    Ok(pair) => pair
    Err(issue) => return Err(issue)
  }
  admit_client_retained_task_input(
    value.saved,
    value.producer,
    record,
    receipt,
    value.destination_use_id,
    value.current,
    value.max_binding_bytes,
  )
}

///|
/// Current ports must query the trusted Host/Site/Transfer owners. A receipt
/// is admitted evidence, not physical payload access or a borrower claim.
pub fn prepare_client_retained_task_handoff(
  producer : ClientRetainedInputProducer,
  read_transfer : () -> String,
  receipt_wire : String,
  receipt_cid : String,
  destination_use_id : String,
  site_current : (String, String, String) -> Bool,
  authority : () -> String,
  now_unix_ms : () -> Int64,
  authorized : (String, String) -> Bool,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  max_binding_bytes : Int32,
  destination~ : ClientRetainedInputDestination? = None,
) -> Result[ClientRetainedTaskHandoff, ClientRetainedTaskInputIssue] {
  let current = install_client_retained_input_owner_current(
    site_current,
    authority,
    now_unix_ms,
    (producer, request) => {
      match @transfer.request_json(request) {
        Ok(wire) =>
          authorized(
            @remote.dispatch_request_identity(
              client_retained_input_producer_dispatch(producer),
            ),
            wire,
          )
        Err(_) => false
      }
    },
    destination~,
  )
  let (record, receipt) = match
    read_client_retained_task_transfer(
      read_transfer, receipt_wire, receipt_cid, max_chunks, max_manifest_bytes, max_referenced_bytes,
    ) {
    Ok(pair) => pair
    Err(issue) => return Err(issue)
  }
  let input = match
    prepare_client_retained_task_input(
      producer, record, receipt, destination_use_id, current, max_binding_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let value = {
    producer,
    saved: client_retained_task_input_binding(input),
    read_transfer,
    receipt_wire,
    receipt_cid,
    destination_use_id,
    current,
    max_chunks,
    max_manifest_bytes,
    max_referenced_bytes,
    max_binding_bytes,
  }
  // Detect a replaced/reclaimed destination across the initial handoff too.
  read_client_retained_task_handoff(value).map(_ => value)
}

///|
/// Check the saved canonical identity of an already prepared handoff.
/// Preparation observed current custody. Using the handoff still requires
/// observation at the next dispatch or borrow boundary.
pub fn match_saved_client_retained_task_handoff(
  value : ClientRetainedTaskHandoff,
  saved_wire : String,
  saved_cid : String,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  if @remote.remote_input_binding_body(value.saved) != saved_wire ||
    @remote.remote_input_binding_cid(value.saved) != saved_cid {
    return Err(InvalidBinding)
  }
  Ok(())
}

///|
pub fn validate_client_retained_task_handoff(
  value : ClientRetainedTaskHandoff,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  read_client_retained_task_handoff(value).map(_ => ())
}

///|
/// Historical binding wire is not authorization or a borrow/start claim.
pub fn client_retained_task_handoff_facts(
  value : ClientRetainedTaskHandoff,
) -> Array[String] {
  [
    @remote.remote_input_binding_cid(value.saved),
    @remote.remote_input_binding_body(value.saved),
  ]
}

///|
/// Issue the dependent task through the common dispatch admission. Reobserve
/// the live Transfer after the current-authority ports have returned.
pub fn prepare_client_retained_task_handoff_dispatch(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
  value : ClientRetainedTaskHandoff,
  source~ : ClientSourcePreparation? = None,
) -> Result[@remote.DispatchRequest, ClientRetainedTaskDispatchIssue] {
  with_current_client_retained_task_handoff(
    value,
    issue => ClientRetainedTaskDispatchIssue::Input(issue),
    input => {
      prepare_client_retained_task_dispatch(
        prepared,
        compilation,
        admission,
        definition,
        request,
        task,
        task_attempt,
        dispatch_id,
        selected,
        input,
        value.current,
        source~,
      )
    },
  )
}

///|
pub fn prepare_client_effect_retained_task_handoff_dispatch(
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
  value : ClientRetainedTaskHandoff,
) -> Result[@remote.DispatchRequest, ClientEffectRetainedInputIssue] {
  with_current_client_retained_task_handoff(
    value,
    issue => ClientEffectRetainedInputIssue::Input(issue),
    input => {
      prepare_client_effect_retained_task_dispatch(
        allowed,
        definition,
        request,
        task_attempt,
        dispatch_id,
        selected,
        input,
        value.current,
      )
    },
  )
}

///|
fn[Issue] with_current_client_retained_task_handoff(
  value : ClientRetainedTaskHandoff,
  input_issue : (ClientRetainedTaskInputIssue) -> Issue,
  prepare : (ClientRetainedTaskInput) -> Result[@remote.DispatchRequest, Issue],
) -> Result[@remote.DispatchRequest, Issue] {
  read_client_retained_task_handoff(value)
  .map_err(input_issue)
  .bind(prepare)
  .bind(dispatch => {
    read_client_retained_task_handoff(value)
    .map_err(input_issue)
    .map(_ => dispatch)
  })
}

///|
/// Lend the producer's current observation only to the exact accepted cross-Site
/// consumer. The Coordinator supplies these originals in the same live Read;
/// the authenticated peer cannot choose the placement, plan, or receipt.
pub fn admit_client_retained_consumer_current(
  handoff : ClientRetainedTaskHandoff,
  consumer : @remote.DispatchRequest,
  consumer_record_wire : String,
  intent : @remote.RemoteRetainedInputIntent,
  plan : @remote.RemoteRetainedInputPlan,
  result : @remote.RemoteRetainedInputResult,
  peer_site : String,
  peer_generation : Int32,
) -> Result[String, ClientRetainedTaskInputIssue] {
  guard @remote.remote_retained_input_intent_destination(intent)
    is Some(destination) else {
    return Err(InvalidBinding)
  }
  let edge = client_retained_input_producer_edge(handoff.producer)
  let scope = @remote.dispatch_request_execution_scope(consumer)
  if destination.site_key != peer_site ||
    destination.site_generation != peer_generation ||
    destination.site_key != scope[0] ||
    destination.site_generation.to_string() != scope[1] ||
    destination.runtime_bundle_cid != scope[2] ||
    handoff.current.destination != Some(destination) ||
    @remote.dispatch_request_journal_key(consumer)[0] !=
    @remote.dispatch_request_journal_key(
      client_retained_input_producer_dispatch(handoff.producer),
    )[0] ||
    @remote.dispatch_request_task_scope(consumer) !=
    (edge.run_definition_cid, edge.consumer.node_id) ||
    !@remote.remote_input_binding_matches_dispatch(handoff.saved, consumer) {
    return Err(InvalidBinding)
  }
  let authority = @remote.dispatch_request_journal_key(consumer)[0]
  guard read_client_retained_coordinator_snapshot(() => {
      Some((authority, consumer_record_wire))
    })
    is Some((_, record)) &&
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
  if @remote.remote_retained_input_plan_identity(plan) !=
    @remote.remote_retained_input_plan_identity(
      @remote.remote_retained_input_result_plan(result),
    ) ||
    @transfer.destination_receipt_cid(
      @remote.remote_retained_input_result_receipt(result),
    ) !=
    handoff.receipt_cid {
    return Err(ForeignTransfer)
  }
  validate_client_retained_input_plan(
    handoff.producer,
    intent,
    plan,
    handoff.current,
  ).map(_ => handoff.receipt_cid)
}
