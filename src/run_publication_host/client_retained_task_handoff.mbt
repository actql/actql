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
  read_client_retained_task_handoff(value)
  .map_err(input_issue)
  .bind(prepare)
  .bind(dispatch => {
    // The first authorization callback can return after the Transfer owner
    // has withdrawn custody. Observe the durable Transfer at that boundary.
    read_client_retained_task_handoff(value)
    .map_err(input_issue)
    .map(_ => dispatch)
  })
}
