///|
#external
pub type InstalledHostCloseReply

///|
pub struct InstalledHostRequests {
  mut accepting : Bool
  mut next : UInt64
  handling : Map[UInt64, @js_async.Promise[Unit]]
  mut closing : @js_async.Promise[InstalledHostCloseReply]?
}

///|
#export_name("clientValuesHostOpenRequests")
pub fn client_values_host_open_requests() -> InstalledHostRequests {
  { accepting: true, next: 0, handling: {}, closing: None, }
}

///|
extern "js" fn defer_host_request(
  perform : () -> @js_async.Promise[Unit],
  settled : () -> Unit,
) -> @js_async.Promise[Unit] =
  #|(perform, settled) => {
  #|  const work = Promise.resolve().then(perform);
  #|  void work.then(settled, settled);
  #|  return work;
  #|}

///|
#export_name("clientValuesHostHandleRequest")
pub fn InstalledHostRequests::handle(
  self : Self,
  perform : () -> @js_async.Promise[Unit],
  refuse : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] {
  guard self.accepting else { return refuse() }
  // Register before an admitted callback can reenter shutdown.
  let request = self.next
  self.next += 1
  let handled = defer_host_request(perform, () => self.handling.remove(request))
  self.handling[request] = handled
  handled
}

///|
extern "js" fn drain_host_requests(
  handling : FixedArray[@js_async.Promise[Unit]],
  close : () -> @js_async.Promise[InstalledHostCloseReply],
  settled : () -> Unit,
) -> @js_async.Promise[InstalledHostCloseReply] =
  #|(handling, close, settled) => {
  #|  const work = Promise.allSettled(handling).then(close);
  #|  void work.then(settled, settled);
  #|  return work;
  #|}

///|
#export_name("clientValuesHostCloseRequests")
pub fn InstalledHostRequests::close(
  self : Self,
  close_host : () -> @js_async.Promise[InstalledHostCloseReply],
) -> @js_async.Promise[InstalledHostCloseReply] {
  self.accepting = false
  if self.closing is Some(closing) {
    return closing
  }
  // Admission is closed above, so only these requests can own the Host.
  let pending = []
  for _, handled in self.handling {
    pending.push(handled)
  }
  let closing = drain_host_requests(
    FixedArray::from_array(pending),
    close_host,
    () => self.closing = None,
  )
  self.closing = Some(closing)
  closing
}
