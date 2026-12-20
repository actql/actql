///|
extern "js" fn test_placed_file_transport_ports(
  sent : (String) -> Unit,
  observed : () -> Unit,
) -> NodePlacedFileSitePortsInput =
  #| (sent, observed) => ({
  #|   synchronous: {physical: {}},
  #|   transport: {
  #|     async send(wire) {
  #|       sent(wire);
  #|       throw new Error("test acknowledgement lost");
  #|     },
  #|     async observe() {
  #|       observed();
  #|       return undefined;
  #|     }
  #|   }
  #| })

///|
async test "placed File transport observes a lost Node reply without resending" {
  let envelopes : Array[String] = []
  let observations = Ref(0)
  let ports = test_placed_file_transport_ports(wire => envelopes.push(wire), () => {
    observations.val += 1
  }).original()
  let cid = "sha256:" + "a".repeat(64)
  let request = @remote.prepare_dispatch_request(
    "coordinator", cid, "task", 1, "dispatch", "recipient", 1, cid, "local", "local/1",
    "strategy/1", cid, cid, cid, cid, cid,
  ).unwrap()
  let receive : @installed_host.NativePlacedFileReceive = (_, _, _) => {
    Err(@installed_host.DispatchUnconfirmed)
  }
  let current : @installed_host.NativePlacedFileConsumerCurrent = (_, _, _) => {
    Err(@installed_host.TransferUnavailable)
  }
  assert_true((ports.physical.send)("exact-envelope", receive, current) is None)
  assert_true((ports.physical.observe)(request, receive, current) is None)
  assert_eq(envelopes, ["exact-envelope"])
  assert_eq(observations.val, 1)
}

///|
extern "js" fn test_placed_file_transfer_continuation(
  observe : () -> @js_async.Promise[
    Result[Bool, @installed_host.NativeLocalFileTransferIssue],
  ],
) -> NodePlacedFileTransferContinuation = "observe => observe"

///|
extern "js" fn test_placed_file_transfer_complete() -> NodePlacedFileTransferContinuation = "() => undefined"

///|
async test "placed File Node continuation waits for the same Transfer observation" {
  let observed = Ref(0)
  let continuation = test_placed_file_transfer_continuation(() => {
    @js_async.Promise::from_async(() => {
      observed.val += 1
      Ok(observed.val > 1)
    })
  })
  guard continuation.original() is Ok(@installed_host.TransferWaiting(observe)) else {
    fail("expected a physical observation continuation")
  }
  assert_eq(observed.val, 0)
  assert_true(observe() is Ok(None))
  assert_true(observe() is Ok(Some(_)))
  assert_eq(observed.val, 2)
  assert_true(
    test_placed_file_transfer_complete().original()
    is Ok(@installed_host.TransferReceived(_)),
  )
}
