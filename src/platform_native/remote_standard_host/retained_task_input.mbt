///|
pub struct NativeRemoteRetainedInputCurrent {
  common : @publication_host.ClientRetainedInputCurrent
}

///|
pub fn install_native_remote_retained_input_current(
  site : () -> @site.ExecutionSite,
  authority : () -> String,
  now_unix_ms : () -> Int64,
  authorized : (
    @publication_host.ClientRetainedInputProducer,
    @transfer.RemoteTransferRequest,
  ) -> Bool,
) -> NativeRemoteRetainedInputCurrent {
  {
    common: @publication_host.install_client_retained_input_current(
      site, authority, now_unix_ms, authorized,
    ),
  }
}

///|
pub struct NativeRemoteRetainedTaskInput {
  common : @publication_host.ClientRetainedTaskInput
  physical : NativeRemoteStandardTransferInput
  binding : @remote.RemoteInputBinding
}

///|
/// Reuse the installed common current ports; do not reconstruct authority from
/// saved binding fields or take a successful answer as a permanent grant.
pub fn install_native_remote_retained_input_owner_current(
  current : @publication_host.ClientRetainedInputCurrent,
) -> NativeRemoteRetainedInputCurrent {
  { common: current, }
}

///|
pub fn restore_native_remote_retained_task_input(
  saved : @remote.RemoteInputBinding,
  producer : @publication_host.ClientRetainedInputProducer,
  transfer_record : @transfer.RemoteTransferRecord,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  current : NativeRemoteRetainedInputCurrent,
  limits : NativeRemoteStandardTransferBindingLimits,
) -> Result[NativeRemoteRetainedTaskInput, NativeRemoteRetainedTaskInputIssue] {
  let common = match
    @publication_host.restore_client_retained_task_input(
      saved,
      producer,
      transfer_record,
      receipt,
      current.common,
      limits.max_binding_bytes,
      limits.max_chunks,
      limits.max_manifest_bytes,
      limits.max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(native_retained_task_input_issue(issue))
  }
  Ok({
    common,
    physical: native_transfer_input(
      @publication_host.client_retained_task_input_physical(common),
    ),
    binding: @publication_host.client_retained_task_input_binding(common),
  })
}

///|
/// Pair the exact accepted binding with the destination's own durable
/// Transfer and receipt. The supplied producer/current ports still decide
/// whether the checked edge is live; a receipt never grants execution.
pub fn restore_native_retained_input_from_destination(
  saved : @remote.RemoteInputBinding,
  producer : @publication_host.ClientRetainedInputProducer,
  destination : @transfer_journal.Journal,
  transfer : @transfer.RemoteTransferRequest,
  receipt_cid : String,
  current : NativeRemoteRetainedInputCurrent,
  limits : NativeRemoteStandardTransferBindingLimits,
) -> Result[NativeRemoteRetainedTaskInput, NativeRemoteRetainedTaskInputIssue] {
  let record = match destination.require(transfer) {
    Ok(value) => value
    Err(_) => return Err(ForeignTransfer)
  }
  let receipt = match destination.inspect_destination_receipt(transfer) {
    Ok(Some(value)) if @transfer.destination_receipt_cid(value) == receipt_cid =>
      value
    _ => return Err(ForeignTransfer)
  }
  restore_native_remote_retained_task_input(
    saved, producer, record, receipt, current, limits,
  )
}

///|
pub fn native_remote_retained_task_input_destination_use_id(
  value : NativeRemoteRetainedTaskInput,
) -> String {
  value.physical.destination_use_id
}

///|
pub(all) enum NativeRemoteRetainedTaskInputIssue {
  ProducerUnavailable
  ForeignTransfer
  TransferNotCommitted
  StaleSiteGeneration
  ForeignAuthority
  AuthorizationUnavailable
  TransferExpired
  InputMaterial(@transfer_client.NativeRemoteTransferClientIssue)
  InvalidBinding
  Encoding
}

///|
fn native_retained_task_input_issue(
  issue : @publication_host.ClientRetainedTaskInputIssue,
) -> NativeRemoteRetainedTaskInputIssue {
  match issue {
    @publication_host.ProducerUnavailable => ProducerUnavailable
    @publication_host.ForeignTransfer => ForeignTransfer
    @publication_host.TransferNotCommitted => TransferNotCommitted
    @publication_host.StaleSiteGeneration => StaleSiteGeneration
    @publication_host.ForeignAuthority => ForeignAuthority
    @publication_host.AuthorizationUnavailable => AuthorizationUnavailable
    @publication_host.TransferExpired => TransferExpired
    @publication_host.InvalidBinding => InvalidBinding
    @publication_host.Encoding => Encoding
  }
}

///|
pub fn prepare_native_remote_retained_task_input(
  producer : @publication_host.ClientRetainedInputProducer,
  transfer_record : @transfer.RemoteTransferRecord,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  destination_use_id : String,
  current : NativeRemoteRetainedInputCurrent,
  max_binding_bytes : Int32,
) -> Result[NativeRemoteRetainedTaskInput, NativeRemoteRetainedTaskInputIssue] {
  let common = match
    @publication_host.prepare_client_retained_task_input(
      producer,
      transfer_record,
      receipt,
      destination_use_id,
      current.common,
      max_binding_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(native_retained_task_input_issue(issue))
  }
  let physical = native_transfer_input(
    @publication_host.client_retained_task_input_physical(common),
  )
  Ok({
    common,
    physical,
    binding: @publication_host.client_retained_task_input_binding(common),
  })
}

///|
/// Re-admit the saved body against the recovered producer, Transfer and
/// current trusted Site owners. This creates no holding or reservation.
pub fn admit_native_remote_retained_task_input(
  saved : @remote.RemoteInputBinding,
  producer : @publication_host.ClientRetainedInputProducer,
  transfer_record : @transfer.RemoteTransferRecord,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  destination_use_id : String,
  current : NativeRemoteRetainedInputCurrent,
  max_binding_bytes : Int32,
) -> Result[NativeRemoteRetainedTaskInput, NativeRemoteRetainedTaskInputIssue] {
  let common = match
    @publication_host.admit_client_retained_task_input(
      saved,
      producer,
      transfer_record,
      receipt,
      destination_use_id,
      current.common,
      max_binding_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(native_retained_task_input_issue(issue))
  }
  let physical = native_transfer_input(
    @publication_host.client_retained_task_input_physical(common),
  )
  Ok({
    common,
    physical,
    binding: @publication_host.client_retained_task_input_binding(common),
  })
}

///|
pub fn native_remote_retained_task_input_binding(
  value : NativeRemoteRetainedTaskInput,
) -> @remote.RemoteInputBinding {
  value.binding
}

///|
/// Dispatch admission and Transfer receipt admission each have their own
/// Site scope. Matching the input body does not bind those two scopes.
pub fn native_remote_retained_task_dispatch_matches(
  value : NativeRemoteRetainedTaskInput,
  dispatch : @remote.DispatchRequest,
) -> Bool {
  let scope = @remote.dispatch_request_execution_scope(dispatch)
  let transfer = @transfer.request_projection(value.physical.request)
  scope[0] == transfer[4] &&
  scope[1] == transfer[5] &&
  @remote.remote_input_binding_matches_dispatch(value.binding, dispatch)
}

///|
fn native_retained_task_consumer_edge(
  input : NativeRemoteRetainedTaskInput,
  dispatch : @remote.DispatchRequest,
  current : NativeRemoteRetainedInputCurrent,
) -> @publication_host.ClientRetainedInputEdge? {
  let producer = @publication_host.client_retained_task_input_producer(
    input.common,
  )
  let edge = @publication_host.client_retained_input_producer_edge(producer)
  let ports = @publication_host.client_retained_input_edge_projection(edge)
  guard native_remote_retained_task_dispatch_matches(input, dispatch) &&
    @remote.dispatch_request_task_scope(dispatch) == (ports[0], ports[5]) &&
    @publication_host.client_retained_task_input_dispatch_site_matches(
      input.common,
      dispatch,
      current.common,
    ) &&
    @remote.dispatch_request_journal_key(dispatch)[0] ==
    @remote.dispatch_request_journal_key(
      @publication_host.client_retained_input_producer_dispatch(producer),
    )[0] else {
    return None
  }
  Some(edge)
}

///|
fn native_retained_task_input_current(
  value : NativeRemoteRetainedTaskInput,
  current : NativeRemoteRetainedInputCurrent,
) -> Result[Unit, NativeRemoteRetainedTaskInputIssue] {
  @publication_host.validate_client_retained_task_input_current(
    value.common,
    current.common,
  ).map_err(native_retained_task_input_issue)
}

///|
/// Confirm an existing physical reader before attaching it to the consumer.
/// Failure leaves the caller's reader/holding owner intact for cleanup retry.
/// Passing this check grants neither execution nor source reacquisition.
pub fn validate_native_remote_retained_task_input_borrow(
  value : NativeRemoteRetainedTaskInput,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  current : NativeRemoteRetainedInputCurrent,
) -> Result[Unit, NativeRemoteRetainedTaskInputIssue] {
  match native_retained_task_input_current(value, current) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if @transfer_client.destination_material_use_receipt_cid(material) !=
    value.physical.destination_receipt_cid ||
    @transfer_client.destination_material_use_id(material) !=
    value.physical.destination_use_id {
    return Err(ForeignTransfer)
  }
  match @transfer_client.validate_destination_material_use(material) {
    Ok(_) => ()
    Err(issue) => return Err(InputMaterial(issue))
  }
  // Physical validation may race with cancellation, expiry or revocation.
  // Recheck the trusted owners after it without freeing any reader on failure.
  native_retained_task_input_current(value, current)
}
