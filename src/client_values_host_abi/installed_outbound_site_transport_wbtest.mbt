///|
extern "js" fn test_placed_file_transport_ports(
  sent : (String) -> Unit,
  observed : () -> Unit,
  open : () -> Bool,
) -> NodePlacedFileSitePortsInput =
  #| (sent, observed, open) => ({
  #|   transport: {
  #|     isOpen: open,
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
  let open = Ref(true)
  let cid = "sha256:" + "a".repeat(64)
  let destination : @remote.RemoteRetainedInputDestination = {
    site_key: "recipient",
    site_generation: 1,
    runtime_bundle_cid: cid,
  }
  let ports = test_placed_file_transport_ports(
    wire => envelopes.push(wire),
    () => observations.val += 1,
    () => open.val,
  ).original(destination)
  let current_destination = ports.physical.synchronous.destination_current
  assert_true(current_destination(destination))
  assert_false(current_destination({ ..destination, site_generation: 2, }))
  let request = @remote.prepare_dispatch_request(
    "coordinator", cid, "task", 1, "dispatch", "recipient", 1, cid, "local", "local/1",
    "strategy/1", cid, cid, cid, cid, cid,
  ).unwrap()
  let receive : @installed_host.NativePlacedFileReceive = (_, _, _) => {
    Err(@installed_host.DispatchUnconfirmed)
  }
  let current : @installed_host.NativePlacedFileConsumerCurrent = fn(
    _,
    _,
    _,
    _,
  ) {
    Err(@installed_host.TransferUnavailable)
  }
  assert_true((ports.physical.send)("exact-envelope", receive, current) is None)
  assert_true((ports.physical.observe)(request, receive, current) is None)
  assert_eq(envelopes, ["exact-envelope"])
  assert_eq(observations.val, 1)
  open.val = false
  assert_false(current_destination(destination))
}

///|
extern "js" fn test_placed_file_admission_transport(
  called : (String, Int32, String, String, Int32) -> Unit,
) -> NodePlacedFileSitePortsInput =
  #| called => ({transport: {
  #|   async observeSiteAdmission(site, generation, cid, envelope, timeout, admit) {
  #|     called(site, generation, cid, envelope, timeout);
  #|     if (envelope === "lost") throw new Error("admission observation lost");
  #|     return admit("original observation");
  #|   },
  #| }})

///|
async test "placed File startup lends the same Gateway admission observation" {
  let attempts : Array[(String, Int32, String, String, Int32)] = []
  let admission = test_placed_file_admission_transport((
      site,
      generation,
      cid,
      envelope,
      timeout,
    ) => attempts.push((site, generation, cid, envelope, timeout)))
    .transport()
    .admission()
  let timeout = @host.CLIENT_WAIT_OBSERVATION_INTERVAL_MS
  let admit = body => body == "original observation"
  assert_true(
    (admission.observe)("receiver", 7, "cid", "query", timeout, admit),
  )
  assert_false(
    (admission.observe)("receiver", 7, "cid", "lost", timeout, admit),
  )
  assert_eq(attempts, [
    ("receiver", 7, "cid", "query", timeout),
    ("receiver", 7, "cid", "lost", timeout),
  ])
}

///|
extern "js" fn test_placed_file_direct_exchange(
  called : (String, String, String, Bytes) -> Unit,
) -> NodePlacedFileSitePortsInput =
  #| called => ({
  #|   transport: {},
  #|   async exchangeInput({url, method, headers, body}) {
  #|     called(url, method, headers[0].value, body);
  #|     if (method === "PUT") throw new Error("transport unconfirmed");
  #|     return {status: 409, body: Uint8Array.from([0, 255])};
  #|   }
  #| })

///|
async test "placed File Node exchanges original Direct bytes and returns unconfirmed replies" {
  let requests : Array[(String, String, String, Bytes)] = []
  let ports = test_placed_file_direct_exchange((url, verb, cid, body) => {
    requests.push((url, verb, cid, body))
  })
  let url = "https://receiver.invalid/transfer/receipt"
  let headers : FixedArray[@physical_http.NativeHttpHeader] = [
    { name: "actql-transfer-cid", value: "original-transfer", },
  ]
  let body = b"\x00\xff"
  let rejected = ports
    .original_http_exchange(url, @physical_http.Post, headers, body)
    .unwrap()
  assert_eq(rejected.status, 409)
  assert_eq(rejected.body, body)
  assert_true(
    ports.original_http_exchange(url, @physical_http.Put, headers, body)
    is Err(@physical_http.Transport(_)),
  )
  assert_eq(requests, [
    (url, "POST", "original-transfer", body),
    (url, "PUT", "original-transfer", body),
  ])
}
