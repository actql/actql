///|
pub struct ClientNodeRemoteHostRequests {
  mut accepting : Bool
  mut next : UInt64
  handling : Map[UInt64, NodeRunRequestPromise]
  mut closing : NodeRunRequestPromise?
}

///|
#export_name("clientNodeOpenRemoteHostRequests")
pub fn client_node_open_remote_host_requests() -> ClientNodeRemoteHostRequests {
  { accepting: true, next: 0, handling: {}, closing: None, }
}

///|
#export_name("clientNodeHandleRemoteHostRequest")
pub fn ClientNodeRemoteHostRequests::handle(
  self : Self,
  perform : () -> NodeRunRequestPromise,
  refuse : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  guard self.accepting else { return refuse() }
  // Register before authentication or another synchronous callback can
  // reenter shutdown from this request.
  let handled = node_run_request_defer(perform)
  let request = self.next
  self.next += 1
  self.handling[request] = handled
  node_run_request_after_settlement(handled, () => self.handling.remove(request))
  handled
}

///|
extern "js" fn settle_remote_host_requests(
  handling : FixedArray[NodeRunRequestPromise],
) -> NodeRunRequestPromise = "handling => Promise.allSettled(handling)"

///|
#export_name("clientNodeCloseRemoteHostRequests")
pub fn ClientNodeRemoteHostRequests::close(
  self : Self,
  close_host : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  self.accepting = false
  if self.closing is Some(closing) {
    return closing
  }
  let closing = node_run_request_defer(() => self.drain(close_host))
  self.closing = Some(closing)
  node_run_request_after_settlement(closing, () => self.closing = None)
  closing
}

///|
fn ClientNodeRemoteHostRequests::drain(
  self : Self,
  close_host : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  guard !self.handling.is_empty() else { return close_host() }
  let pending = []
  for _, handled in self.handling {
    pending.push(handled)
  }
  node_run_request_then(
    settle_remote_host_requests(FixedArray::from_array(pending)),
    _ => self.drain(close_host),
  )
}
