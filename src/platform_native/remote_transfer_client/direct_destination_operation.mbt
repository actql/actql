///|
/// These operations borrow the exact request admitted by the receiving owner.
/// Transport adapters supply the authenticated peer and bytes before calling it.
pub(all) enum NativeDirectDestinationOperation {
  AdmitDirectDestination(Int64, Int64)
  WriteDirectDestinationChunk(Int32, Bytes)
  CommitDirectDestination
  CancelDirectDestination
  ObserveDirectDestinationReceipt(Bool)
}

///|
pub(all) enum NativeDirectDestinationReply {
  DirectDestinationBody(Bytes)
  DirectDestinationReleased(Bytes)
}

///|
pub(all) enum NativeDirectDestinationOperationIssue {
  DirectDestinationExpired
  DirectDestinationUnavailable
  DirectDestinationOperation(NativeRemoteTransferClientIssue)
}

///|
pub fn advance_direct_destination(
  journal : @journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
  now : Int64?,
  operation : NativeDirectDestinationOperation,
) -> Result[NativeDirectDestinationReply, NativeDirectDestinationOperationIssue] {
  let active = now is Some(time) && @transfer.request_active_at(request, time)
  match operation {
    ObserveDirectDestinationReceipt(observe_material) =>
      observe_direct_destination_reply(
        journal, request, active, observe_material,
      )
    _ if !active => Err(DirectDestinationExpired)
    AdmitDirectDestination(max_bytes, max_objects) =>
      direct_destination_record_reply(
        admit_durable_direct_destination(
          journal, request, max_bytes, max_objects,
        ),
      )
    WriteDirectDestinationChunk(index, body) =>
      direct_destination_record_reply(
        write_durable_direct_destination_chunk(
          journal, root, request, index, body,
        ).bind(_ => journal.require(request).map_err(issue => Durable(issue))),
      )
    CommitDirectDestination =>
      direct_destination_record_reply(
        commit_durable_direct_destination(journal, root, request),
      )
    CancelDirectDestination =>
      direct_destination_record_reply(
        cancel_durable_direct_destination(journal, root, request),
      )
  }
}

///|
fn direct_destination_record_reply(
  record : Result[
    @transfer.RemoteTransferRecord,
    NativeRemoteTransferClientIssue,
  ],
) -> Result[NativeDirectDestinationReply, NativeDirectDestinationOperationIssue] {
  record
  .bind(value => {
    @transfer.remote_transfer_reply_json(value).map_err(issue => Protocol(issue))
  })
  .map(wire => DirectDestinationBody(@utf8.encode(wire)))
  .map_err(issue => DirectDestinationOperation(issue))
}

///|
fn observe_direct_destination_reply(
  journal : @journal.Journal,
  request : @transfer.RemoteTransferRequest,
  active : Bool,
  observe_material : Bool,
) -> Result[NativeDirectDestinationReply, NativeDirectDestinationOperationIssue] {
  let receipt = match
    observe_committed_direct_destination_receipt(journal, request) {
    Ok(value) => value
    Err(_) => return Err(DirectDestinationUnavailable)
  }
  let body = match @transfer.destination_receipt_json(receipt) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(DirectDestinationOperation(Protocol(issue)))
  }
  if observe_material {
    return match journal.inspect_destination_material(request, receipt) {
      Ok(@journal.DestinationMaterialActive) if active =>
        Ok(DirectDestinationBody(body))
      Ok(@journal.DestinationMaterialReleased) =>
        Ok(DirectDestinationReleased(body))
      _ => Err(DirectDestinationUnavailable)
    }
  }
  if active {
    Ok(DirectDestinationBody(body))
  } else {
    Err(DirectDestinationExpired)
  }
}
