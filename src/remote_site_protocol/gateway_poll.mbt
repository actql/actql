///|
pub(all) enum GatewayPollRequest {
  PollDispatch(GatewayOperation, DispatchRequest, owned_work~ : Bool)
  PollOutput(owned_work~ : Bool)
  PollAdmission
  PollRepeated
}

///|
pub(all) struct GatewayPollCandidate {
  request : GatewayPollRequest
  peer_matches : Bool
  observation_only : Bool
  offered : Bool
}

///|
pub(all) enum GatewayPollAction {
  IdlePoll
  RepeatOffer(Int32)
  SpendOffer(Int32)
}

///|
/// Select one pending envelope in registration order for the authenticated
/// peer. A Query or Cancel removes only its exact Dispatch from consideration.
/// A spent offer remains spent when sending the envelope loses its reply.
pub fn gateway_poll_action(
  candidates : Array[GatewayPollCandidate],
) -> GatewayPollAction {
  let controls : Set[String] = Set([])
  for candidate in candidates {
    if candidate.request is PollDispatch(operation, request, ..) &&
      gateway_controls_dispatch(operation) {
      controls.insert(request.dispatch_request_cid)
    }
  }
  for index, candidate in candidates {
    if !candidate.peer_matches || candidate.observation_only {
      continue
    }
    let single = match candidate.request {
      PollDispatch(SendDispatch(_), request, owned_work~) => {
        if controls.contains(request.dispatch_request_cid) {
          continue
        }
        owned_work
      }
      PollOutput(owned_work~) => owned_work
      PollAdmission => true
      PollDispatch(_, _, ..) | PollRepeated => false
    }
    if !single {
      return RepeatOffer(index)
    }
    if !candidate.offered {
      return SpendOffer(index)
    }
  }
  IdlePoll
}
