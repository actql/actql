///|
#export_name("strategyRemoteGatewayRetainedReceipts")
pub fn strategy_remote_gateway_retained_receipts() -> (String, String) -> (() -> Unit)? {
  @remote.gateway_retained_receipts()
}

///|
/// Opaque physical handles. The common queue owns the order and lifetime;
/// the transport keeps the callbacks and resolves the original Promises.
#external
pub type NodeGatewayPort

///|
#export_name("strategyRemoteGatewayQueue")
pub fn strategy_remote_gateway_queue(
  limit : Double,
  absent : NodeGatewayPort,
  coordinator : NodeGatewayPort,
) -> @remote.GatewayQueue[NodeGatewayPort] {
  @remote.GatewayQueue::new(limit, absent, coordinator)
}

///|
#export_name("strategyRemoteGatewayOffer")
pub fn strategy_remote_gateway_offer(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  operation : String,
  request : @remote.DispatchRequest,
  peer : NodeGatewayPort,
  work : NodeGatewayPort,
  receive : NodeGatewayPort,
  direct : NodeGatewayPort,
  read : NodeGatewayPort,
  admit : NodeGatewayPort,
  input : String,
  wire : String,
  subject : String,
  transfer : String,
  chunks : Double,
  manifest : Double,
  referenced : Int64,
  observe : Bool,
  encode : () -> String,
  accept : (NodeGatewayPort) -> Unit,
  cancel : (NodeGatewayPort) -> Unit,
) -> String {
  let offer : @remote.GatewayOffer = match operation {
    "dispatch" =>
      DispatchOffer(input, if wire == "" { None } else { Some(wire) })
    "query" => QueryOffer
    "cancel" => CancelOffer
    "release" => ReleaseOffer
    "plan" => OutputPlanOffer(wire, subject, chunks, manifest, referenced)
    "output" => OutputOffer(wire, subject, transfer, observe)
    "read" => OriginalPlan(wire)
    "transfer" => OriginalTransfer(wire)
    "current" => OriginalCurrent(wire, transfer)
    _ => return "InvalidOutboundDispatch"
  }
  queue.add(
    Some(request),
    offer,
    { peer, work, receive, direct, read, admit, },
    encode,
    accept,
    cancel,
  )
}

///|
#export_name("strategyRemoteGatewayAdmission")
pub fn strategy_remote_gateway_admission(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  peer : NodeGatewayPort,
  work : NodeGatewayPort,
  cid : String,
  wire : String,
  absent : NodeGatewayPort,
) -> Bool {
  queue.add(
    None,
    AdmissionOffer(cid, wire),
    {
      peer,
      work,
      receive: absent,
      direct: absent,
      read: absent,
      admit: absent,
    },
    () => wire,
    _ => (),
    _ => (),
  ) ==
  ""
}

///|
#export_name("strategyRemoteGatewayGetAdmission")
pub fn strategy_remote_gateway_get_admission(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  peer : NodeGatewayPort,
  cid : String,
  absent : NodeGatewayPort,
) -> NodeGatewayPort {
  queue.admission(peer, cid).unwrap_or(absent)
}

///|
#export_name("strategyRemoteGatewayPoll")
pub fn strategy_remote_gateway_poll(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  peer : NodeGatewayPort,
) -> String? {
  queue.poll(peer)
}

///|
#export_name("strategyRemoteGatewayReply")
pub fn strategy_remote_gateway_reply(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  peer : NodeGatewayPort,
  body : String,
  admit : (NodeGatewayPort) -> Bool,
  report : (NodeGatewayPort, NodeGatewayPort) -> Unit,
  not_seen : (NodeGatewayPort) -> Unit,
  observe : (
    NodeGatewayPort,
    @remote.GatewayOperation,
    @remote.RemoteDispatchResponse,
    Bool,
    NodeGatewayPort,
    Bool,
  ) -> Unit,
  replay : (NodeGatewayPort) -> Unit,
) -> Unit {
  queue.reply(peer, body, admit, report, not_seen, observe, replay)
}

///|
#export_name("strategyRemoteGatewayDelivery")
pub fn strategy_remote_gateway_delivery(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  work : NodeGatewayPort,
  operation : @remote.GatewayOperation,
  response : @remote.RemoteDispatchResponse,
  durable : Bool,
  current : (String) -> Bool,
) -> String {
  let owner = if durable {
    Some(fn(kind : @remote.GatewayOperation) {
      match kind {
        ReleaseDispatch => current("canRetireReleaseDelivery")
        CancelDispatch => current("canRetireCancellationDelivery")
        _ => false
      }
    })
  } else {
    None
  }
  match queue.delivery(work, operation, response, owner) {
    AwaitExecution => "await_execution"
    RetainDelivery => "retain"
    CompleteDelivery => "complete"
  }
}

///|
#export_name("strategyRemoteGatewayDetach")
pub fn strategy_remote_gateway_detach(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  work : NodeGatewayPort,
  last_waiter : Bool,
) -> Unit {
  queue.detach(work, last_waiter)
}

///|
#export_name("strategyRemoteGatewayWithdraw")
pub fn strategy_remote_gateway_withdraw(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  dispatch : @remote.DispatchRequest,
  reject : (NodeGatewayPort) -> Unit,
) -> Bool {
  queue.withdraw(@remote.dispatch_request_identity(dispatch), reject)
}

///|
#export_name("strategyRemoteGatewayCurrent")
pub fn strategy_remote_gateway_current(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  peer : NodeGatewayPort,
  cid : String,
  lend : (NodeGatewayPort, () -> Bool) -> Unit,
) -> Unit {
  queue.lend_current(peer, cid, lend)
}

///|
#export_name("strategyRemoteGatewayReturn")
pub fn strategy_remote_gateway_return(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  dispatch : @remote.DispatchRequest,
) -> Unit {
  queue.return_current(@remote.dispatch_request_identity(dispatch))
}

///|
#export_name("strategyRemoteGatewayDirect")
pub fn strategy_remote_gateway_direct(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  peer : NodeGatewayPort,
  lend : (NodeGatewayPort, String, Bool, () -> Bool) -> Bool,
) -> Int32 {
  queue.direct(peer, lend)
}

///|
#export_name("strategyRemoteGatewaySize")
pub fn strategy_remote_gateway_size(
  queue : @remote.GatewayQueue[NodeGatewayPort],
) -> Int32 {
  queue.size()
}

///|
#export_name("strategyRemoteGatewayClose")
pub fn strategy_remote_gateway_close(
  queue : @remote.GatewayQueue[NodeGatewayPort],
) -> Unit {
  queue.close()
}

///|
#export_name("strategyRemoteGatewayDrain")
pub fn strategy_remote_gateway_drain(
  queue : @remote.GatewayQueue[NodeGatewayPort],
  reject : (NodeGatewayPort) -> Unit,
) -> Unit {
  queue.drain(reject)
}
