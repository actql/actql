///|
fn read_client_retained_transfer_record(
  read_transfer : () -> String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[@transfer.RemoteTransferRecord, ClientRetainedTaskInputIssue] {
  @transfer.admit_durable_remote_transfer_record(
    @utf8.encode(read_transfer()),
    max_chunks,
    max_manifest_bytes,
    max_referenced_bytes,
  )
  .bind(@transfer.restore_durable_remote_transfer_record)
  .map_err(_ => ForeignTransfer)
}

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
  let record = match
    read_client_retained_transfer_record(
      read_transfer, max_chunks, max_manifest_bytes, max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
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
  priv physical : ClientTransferInput
  read_transfer : () -> String
  current : ClientRetainedInputCurrent
  max_binding_bytes : Int32
  max_chunks : Int32
  max_manifest_bytes : Int32
  max_referenced_bytes : Int64
}

///|
/// The committed receipt and its original Transfer reader.
pub(all) struct ClientRetainedTransferReceipt {
  read_record : () -> String
  wire : String
  cid : String
  destination_use_id : String
}

///|
/// Live ports and the bounds already allocated for the Transfer.
pub(all) struct ClientRetainedTransferAuthority {
  site_current : (String, String, String) -> Bool
  now_unix_ms : () -> Int64
  authorized : (ClientRetainedInputProducer, @transfer.RemoteTransferRequest) -> Bool
  max_chunks : Int32
  max_manifest_bytes : Int32
  max_referenced_bytes : Int64
  max_binding_bytes : Int32
}

///|
/// Borrow live movement authorization for the selected Transfer destination.
pub fn ClientRetainedTransferAuthority::input_current(
  self : Self,
  authority : () -> String,
  destination : ClientRetainedInputDestination?,
  authorize_route~ : ((@transfer.RemoteTransferRequest) -> Bool)? = None,
) -> ClientRetainedInputCurrent {
  install_client_retained_input_owner_current(
    self.site_current,
    authority,
    self.now_unix_ms,
    (producer, request) => {
      if authorize_route is Some(allowed) && !allowed(request) {
        return false
      }
      (self.authorized)(producer, request)
    },
    destination~,
  )
}

///|
fn read_current_client_retained_transfer(
  value : ClientRetainedTaskHandoff,
) -> Result[@transfer.RemoteTransferRecord, ClientRetainedTaskInputIssue] {
  let request = value.physical.request
  let current = value.current
  // Authorization may withdraw the selected Site or Transfer. Recheck the
  // current scope and read the durable destination after it returns.
  match
    validate_client_retained_input_transfer_scope(
      value.producer,
      request,
      current,
      true,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !@transfer.request_active_at(request, (current.now_unix_ms)()) {
    return Err(TransferExpired)
  }
  if !client_retained_input_producer_available(value.producer) {
    return Err(ProducerUnavailable)
  }
  read_client_retained_transfer_record(
    value.read_transfer,
    value.max_chunks,
    value.max_manifest_bytes,
    value.max_referenced_bytes,
  ).bind(record => {
    if @transfer.record_request_identity(record) !=
      @transfer.request_cid(request) {
      Err(ForeignTransfer)
    } else if !@transfer.record_is_destination_committed(record) {
      Err(TransferNotCommitted)
    } else {
      Ok(record)
    }
  })
}

///|
fn read_client_retained_task_handoff(
  value : ClientRetainedTaskHandoff,
) -> Result[ClientRetainedTaskInput, ClientRetainedTaskInputIssue] {
  validate_client_retained_input_transfer_current(
    value.producer,
    value.physical.request,
    value.current,
  )
  .bind(_ => read_current_client_retained_transfer(value))
  .map(transfer_record => {
    producer: value.producer,
    transfer_record,
    physical: value.physical,
    binding: value.saved,
  })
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
  prepare_current_client_retained_task_handoff(
    producer,
    {
      read_record: read_transfer,
      wire: receipt_wire,
      cid: receipt_cid,
      destination_use_id,
    },
    {
      site_current,
      now_unix_ms,
      authorized: (producer, request) => {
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
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
      max_binding_bytes,
    },
    authority,
    destination,
  ).map(pair => pair.0)
}

///|
/// Lend the post-authorization snapshot only to the operation performing
/// admission. A later dispatch or borrow still needs its own current check.
fn prepare_current_client_retained_task_handoff(
  producer : ClientRetainedInputProducer,
  receipt : ClientRetainedTransferReceipt,
  transfer_authority : ClientRetainedTransferAuthority,
  authority : () -> String,
  destination : ClientRetainedInputDestination?,
  authorize_route~ : ((@transfer.RemoteTransferRequest) -> Bool)? = None,
) -> Result[
  (ClientRetainedTaskHandoff, ClientRetainedTaskInput),
  ClientRetainedTaskInputIssue,
] {
  let current = transfer_authority.input_current(
    authority,
    destination,
    authorize_route~,
  )
  let (record, description) = match
    read_client_retained_task_transfer(
      receipt.read_record,
      receipt.wire,
      receipt.cid,
      transfer_authority.max_chunks,
      transfer_authority.max_manifest_bytes,
      transfer_authority.max_referenced_bytes,
    ) {
    Ok(pair) => pair
    Err(issue) => return Err(issue)
  }
  let input = match
    prepare_client_retained_task_input(
      producer,
      record,
      description,
      receipt.destination_use_id,
      current,
      transfer_authority.max_binding_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let value = {
    producer,
    saved: input.binding,
    physical: input.physical,
    read_transfer: receipt.read_record,
    current,
    max_binding_bytes: transfer_authority.max_binding_bytes,
    max_chunks: transfer_authority.max_chunks,
    max_manifest_bytes: transfer_authority.max_manifest_bytes,
    max_referenced_bytes: transfer_authority.max_referenced_bytes,
  }
  // The request and receipt came from the first admitted snapshot. Compare
  // its mutable custody after the authorization that admitted the input.
  read_current_client_retained_transfer(value).map(transfer_record => {
    (value, { ..input, transfer_record, })
  })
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
      issue_client_retained_task_dispatch(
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
        source,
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
      issue_client_effect_retained_task_dispatch(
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
fn[Output, Issue] with_current_client_retained_task_handoff(
  value : ClientRetainedTaskHandoff,
  input_issue : (ClientRetainedTaskInputIssue) -> Issue,
  prepare : (ClientRetainedTaskInput) -> Result[Output, Issue],
) -> Result[Output, Issue] {
  // The caller builds a dispatch from checked data. Durable admission and
  // the physical start occur separately, under the original coordinator.
  read_client_retained_task_handoff(value).map_err(input_issue).bind(prepare)
}
