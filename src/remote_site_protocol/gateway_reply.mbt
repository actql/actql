///|
pub(all) enum GatewayOperation {
  SendDispatch(Bool)
  QueryDispatch
  CancelDispatch
  ReleaseDispatch
}

///|
pub(all) enum GatewayReply {
  Unmatched
  NotSeen(Int32)
  Observe(Int32, GatewayOperation, RemoteDispatchResponse)
}

///|
pub(all) enum GatewayDelivery {
  AwaitExecution
  RetainDelivery
  CompleteDelivery
}

///|
/// Preserve registration order except that an explicit Query or Cancel owns
/// status for its exact request ahead of the outstanding Dispatch.
pub fn correlate_gateway_reply(
  body : String,
  candidates : Array[(Int32, GatewayOperation, DispatchRequest)],
) -> GatewayReply {
  let priority : Map[String, Bool] = Map([])
  for (_, operation, request) in candidates {
    match operation {
      QueryDispatch | CancelDispatch =>
        priority[dispatch_request_identity(request)] = true
      _ => ()
    }
  }
  let deferred = []
  for candidate in candidates {
    let (_, operation, request) = candidate
    if operation is SendDispatch(_) &&
      priority.contains(dispatch_request_identity(request)) {
      deferred.push(candidate)
      continue
    }
    if gateway_response(body, candidate) is Some(reply) {
      return reply
    }
  }
  for candidate in deferred {
    if gateway_response(body, candidate) is Some(reply) {
      return reply
    }
  }
  for (index, operation, request) in candidates {
    if operation is QueryDispatch &&
      admit_remote_poll_not_seen_json(body, request) is Ok(_) {
      return NotSeen(index)
    }
  }
  Unmatched
}

///|
fn gateway_response(
  body : String,
  candidate : (Int32, GatewayOperation, DispatchRequest),
) -> GatewayReply? {
  let (index, operation, request) = candidate
  if !(operation is SendDispatch(false)) {
    if admit_remote_dispatch_response_json(body, request, StatusReply)
      is Ok(response) {
      return Some(Observe(index, operation, response))
    }
  }
  // A native Site can repeat a Dispatch reply even after its acceptance.
  if operation is SendDispatch(_) &&
    admit_remote_dispatch_response_json(body, request, DispatchReply)
    is Ok(response) {
    return Some(Observe(index, operation, response))
  }
  None
}

///|
/// A durable owner must be consulted after admission, even for a replay.
/// Its missing proof cannot fall back to an older response.
pub fn gateway_delivery(
  operation : GatewayOperation,
  response : RemoteDispatchResponse,
  owner : ((GatewayOperation) -> Bool)?,
) -> GatewayDelivery {
  match operation {
    SendDispatch(_) =>
      if remote_dispatch_response_is_acceptance(response) {
        AwaitExecution
      } else {
        CompleteDelivery
      }
    QueryDispatch => CompleteDelivery
    CancelDispatch | ReleaseDispatch => {
      let retired = match owner {
        Some(current) => current(operation)
        None =>
          if operation is CancelDispatch {
            remote_dispatch_response_can_retire_cancellation_delivery(response)
          } else {
            remote_dispatch_response_can_retire_release_delivery(response)
          }
      }
      if retired {
        CompleteDelivery
      } else {
        RetainDelivery
      }
    }
  }
}

///|
pub(all) enum GatewayReplayAck {
  SendOutputAck
  MissingOutputAck
  ConfirmObservation
}

///|
/// An already admitted Output replay still requires the report-bound ACK.
pub fn gateway_replay_ack(
  version : String,
  has_output_ack : Bool,
) -> GatewayReplayAck {
  if has_output_ack {
    SendOutputAck
  } else if version == output_result_version {
    MissingOutputAck
  } else {
    ConfirmObservation
  }
}
