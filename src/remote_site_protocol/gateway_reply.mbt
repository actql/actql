///|
pub(all) enum GatewayOperation {
  SendDispatch(Bool)
  QueryDispatch
  CancelDispatch
  ReleaseDispatch
}

///|
fn gateway_controls_dispatch(operation : GatewayOperation) -> Bool {
  operation is (QueryDispatch | CancelDispatch)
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
  guard !candidates.is_empty() && dispatch_reply_envelope(body) is Ok(reply) else {
    return Unmatched
  }
  correlate_gateway_envelope(reply, candidates)
}

///|
fn correlate_gateway_envelope(
  reply : DispatchReplyEnvelope,
  candidates : Array[(Int32, GatewayOperation, DispatchRequest)],
) -> GatewayReply {
  let target = match reply {
    Report(cid, _, _) | Absent(cid) => cid
  }
  let prioritize_control = reply is Report(_, StatusReply, _) &&
    candidates
    .iter()
    .any(candidate => {
      let (_, operation, request) = candidate
      request.dispatch_request_cid == target &&
      gateway_controls_dispatch(operation)
    })
  for (index, operation, request) in candidates {
    if request.dispatch_request_cid != target {
      continue
    }
    match reply {
      Absent(_) => if operation is QueryDispatch { return NotSeen(index) }
      Report(_, kind, object) => {
        match (kind, operation) {
          (DispatchReply, SendDispatch(_)) => ()
          (DispatchReply, _) | (StatusReply, SendDispatch(false)) => continue
          (StatusReply, SendDispatch(true)) =>
            if prioritize_control {
              continue
            }
          (StatusReply, _) => ()
        }
        return match admit_dispatch_report(object, request, kind) {
          Ok(response) => Observe(index, operation, response)
          Err(_) => Unmatched
        }
      }
    }
  }
  Unmatched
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

///|
/// One Gateway lends a retained report to its durable receiver only after
/// admission. The loan ends on either outcome, independently of poll waiters.
/// The original receiver still decides custody and replay after the return.
pub fn gateway_retained_receipts() -> (String, String) -> (() -> Unit)? {
  let active : Map[(String, String), Unit] = Map([])
  fn(binding, report_cid) {
    let key = (binding, report_cid)
    if active.contains(key) {
      return None
    }
    active[key] = ()
    let mut returned = false
    Some(() => {
      if !returned {
        returned = true
        active.remove(key)
      }
    })
  }
}
