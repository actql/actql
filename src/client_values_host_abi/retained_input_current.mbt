///|
pub struct ClientValuesHostRetainedInputQuery {
  plan : ClientValuesHostRetainedInputPlan
  query : @remote.RemotePollRetainedCurrent
  envelope : String
  receipt_cid : String?
}

///|
#export_name("clientValuesHostPrepareRetainedInputCurrentQuery")
pub fn client_values_host_prepare_retained_input_current_query(
  plan : ClientValuesHostRetainedInputPlan,
  query_id : String,
) -> Result[
  ClientValuesHostRetainedInputQuery,
  @host.ClientRetainedTaskInputIssue,
] {
  match client_values_host_validate_retained_input_plan(plan) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let envelope = match
    @remote.remote_poll_retained_input_current_json(plan.plan, query_id) {
    Ok(value) => value
    Err(_) => return Err(@host.Encoding)
  }
  let query = match
    @remote.admit_remote_poll_retained_input_current_json(envelope) {
    Ok(value) => value
    Err(_) => return Err(@host.Encoding)
  }
  Ok({ plan, query, envelope, receipt_cid: None, })
}

///|
/// All saved values are lent by the Coordinator's current Read. The peer
/// contributes only its authenticated Site identity and fresh challenge.
#export_name("clientValuesHostPrepareRetainedConsumerCurrentQuery")
pub fn client_values_host_prepare_retained_consumer_current_query(
  producer : @host.ClientRetainedInputProducer,
  delivery_wire : String,
  consumer_cid : String,
  consumer_record_wire : String,
  peer_site : String,
  peer_generation : Int32,
  query_id : String,
  site_current : (String, String, String) -> Bool,
  authority : () -> String,
  now_unix_ms : () -> Int64,
  authorized : (String, String) -> Bool,
  destination : ClientValuesHostRetainedDestination,
  max_binding_bytes : Int32,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[
  ClientValuesHostRetainedInputQuery,
  @host.ClientRetainedTaskInputIssue,
] {
  guard @remote.admit_remote_poll_dispatch_json(delivery_wire) is Ok(delivery) &&
    @remote.dispatch_request_identity(
      @remote.remote_poll_dispatch_request(delivery),
    ) ==
    consumer_cid else {
    return Err(@host.InvalidBinding)
  }
  let current = retained_plan_current_ports(
    site_current, authority, now_unix_ms, authorized, destination,
  )
  let original = match
    @host.admit_client_retained_consumer_current(
      producer, delivery, consumer_record_wire, peer_site, peer_generation, current,
      max_binding_bytes, max_chunks, max_manifest_bytes, max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  prepare_original_retained_consumer_current_query(original, query_id)
}

///|
fn prepare_original_retained_consumer_current_query(
  original : @host.ClientRetainedConsumerPlan,
  query_id : String,
) -> Result[
  ClientValuesHostRetainedInputQuery,
  @host.ClientRetainedTaskInputIssue,
] {
  let plan : ClientValuesHostRetainedInputPlan = {
    producer: original.producer,
    current: original.current,
    intent: original.intent,
    plan: original.plan,
  }
  client_values_host_prepare_retained_input_current_query(plan, query_id).map(value => {
    ..value,
    receipt_cid: Some(original.receipt_cid),
  })
}

///|
pub struct NodePlacedFileCurrent {
  dispatch : @remote.DispatchRequest
  envelope : String
  admit : (String, String) -> Result[
    @remote.RemoteRetainedCurrentReply,
    @host.ClientRetainedTaskInputIssue,
  ]
}

///|
#external
pub type NodePlacedFileCurrentInput

///|
extern "js" fn NodePlacedFileCurrentInput::present(
  value : NodePlacedFileCurrent,
) -> NodePlacedFileCurrentInput = "value => value"

///|
extern "js" fn NodePlacedFileCurrentInput::absent() -> NodePlacedFileCurrentInput = "() => undefined"

///|
/// The executing Work supplies its current Coordinator Read. The gateway
/// supplies the authenticated peer, consumer identity and fresh challenge.
#export_name("clientInstalledFileRetainedConsumerCurrentQuery")
pub fn client_installed_file_retained_consumer_current_query(
  current : @installed_host.NativePlacedFileConsumerCurrent,
  consumer_cid : String,
  peer_site : String,
  peer_generation : Int32,
  query_id : String,
) -> Result[
  NodePlacedFileCurrentInput,
  @installed_host.NativeLocalFileTransferIssue,
] {
  let original = match current(consumer_cid, peer_site, peer_generation) {
    Ok(value) => value
    Err(
      @installed_host.ForeignAcquisition
      | @installed_host.Placement(@client.TaskNotCurrent)
      | @installed_host.RetainedInput(@host.InvalidBinding),
    ) => return Ok(NodePlacedFileCurrentInput::absent())
    Err(issue) => return Err(issue)
  }
  prepare_original_retained_consumer_current_query(original, query_id)
  .map_err(issue => @installed_host.RetainedInput(issue))
  .map(query => {
    NodePlacedFileCurrentInput::present({
      dispatch: @host.client_retained_input_producer_dispatch(original.producer),
      envelope: query.envelope,
      admit: (body, cid) => {
        client_values_host_admit_retained_input_current_reply(
          query,
          body,
          cid,
          original.max_chunks,
          original.max_manifest_bytes,
          original.max_referenced_bytes,
        )
      },
    })
  })
}

///|
#export_name("clientValuesHostRetainedInputCurrentEnvelope")
pub fn client_values_host_retained_input_current_envelope(
  query : ClientValuesHostRetainedInputQuery,
) -> Result[String, @host.ClientRetainedTaskInputIssue] {
  client_values_host_validate_retained_input_plan(query.plan).map(_ => {
    query.envelope
  })
}

///|
/// This is exact admission of a fresh authenticated response. Its bytes are
/// not a durable substitute for a subsequent query to current trusted Owners.
#export_name("clientValuesHostAdmitRetainedInputCurrentReply")
pub fn client_values_host_admit_retained_input_current_reply(
  query : ClientValuesHostRetainedInputQuery,
  body : String,
  cid : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[
  @remote.RemoteRetainedCurrentReply,
  @host.ClientRetainedTaskInputIssue,
] {
  match client_values_host_validate_retained_input_plan(query.plan) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let reply = match
    @remote.admit_remote_retained_input_current_reply_json(
      body,
      cid,
      query.query,
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(_) => return Err(@host.ForeignTransfer)
  }
  if query.receipt_cid is Some(expected) &&
    @transfer.destination_receipt_cid(
      @remote.remote_retained_input_current_reply_receipt(reply),
    ) !=
    expected {
    return Err(@host.ForeignTransfer)
  }
  client_values_host_validate_retained_input_plan(query.plan).map(_ => reply)
}

///|
pub fn client_values_host_retained_input_current_reply_facts(
  reply : @remote.RemoteRetainedCurrentReply,
) -> Result[Array[String], @host.ClientRetainedTaskInputIssue] {
  let receipt = @remote.remote_retained_input_current_reply_receipt(reply)
  let receipt_json = match @transfer.destination_receipt_json(receipt) {
    Ok(value) => value
    Err(_) => return Err(@host.Encoding)
  }
  Ok([
    @remote.remote_retained_input_current_reply_identity(reply),
    @remote.remote_retained_input_current_reply_json(reply),
    @remote.remote_retained_input_current_reply_transfer_record_json(reply),
    @transfer.destination_receipt_cid(receipt),
    receipt_json,
  ])
}

///|
#export_name("clientValuesHostRetainedInputCurrentReplyFacts")
pub fn client_values_host_retained_input_current_reply_facts__js(
  js_arg_0 : @remote.RemoteRetainedCurrentReply,
) -> Result[FixedArray[String], @host.ClientRetainedTaskInputIssue] {
  let js_boundary_export_result = client_values_host_retained_input_current_reply_facts(
    js_arg_0,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
