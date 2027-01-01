///|
fn keyed_wire_usage_fixture() -> (ClientKeyedLookupInput, () -> Bool) raise {
  let rows = "[" +
    ["é0", "é1"]
    .map(version => {
      "{\"path\":\"file.txt\",\"resource\":" +
      keyed_work_resource() +
      ",\"version\":\"" +
      version +
      "\"}"
    })
    .join(",") +
    "]"
  let (lookup, cleanup, _) = keyed_work_original_fixture(rows, 2, 1000000)
  (lookup, cleanup)
}

///|
test "planned Request history retains exact original encoder bytes and nodes without using byte count as nodes" {
  let (lookup, cleanup) = keyed_wire_usage_fixture()
  defer assert_true(cleanup())
  start_client_keyed_lookup_request_plan(lookup).unwrap()
  for row in 0..<2 {
    let request = keyed_work_request(lookup, row)
    retain_client_keyed_lookup_planned_request(lookup, request).unwrap()
    let (wire, _, original) = lookup.known[row]
    let history = original.unwrap()
    assert_true(physical_equal(history.request, request))
    assert_eq(history.wire_bytes, @utf8.encode(wire).length())
    assert_eq(
      history.wire_nodes,
      source_dependency_json_nodes(@json.parse(wire)),
    )
    assert_true(history.wire_bytes > wire.length())
    assert_true(history.wire_nodes < history.wire_bytes)
    assert_true(
      history.wire_depth > 0 && history.wire_depth < history.wire_nodes,
    )
    assert_eq(lookup.selected_wire_bytes, 0)
    assert_eq(lookup.selected_wire_nodes, 0)
    assert_eq(lookup.selected_wire_depth, 0)
  }
  assert_eq(lookup.known.length(), 2)
  assert_eq(lookup.max_work, 1000000)
}

///|
test "measured original Request facts keep full CID admission and cannot bless changed equal-size bytes" {
  let (lookup, cleanup) = keyed_wire_usage_fixture()
  defer assert_true(cleanup())
  start_client_keyed_lookup_request_plan(lookup).unwrap()
  let request = keyed_work_request(lookup, 0)
  retain_client_keyed_lookup_planned_request(lookup, request).unwrap()
  let (wire, _, original) = lookup.known[0]
  let history = original.unwrap()
  let cid = "sha256:" + @sha.text_hex(wire).unwrap()
  let observed = Ref((0, 0))
  let before = (bytes : Int32, nodes : Int32, _depth : Int32) => {
    observed.val = (bytes, nodes)
    true
  }
  admit_client_effect_dependency_capture_body(
    "request_values",
    Some(cid),
    wire,
    1000000,
    10000,
    100,
    Some(before),
    () => !lookup.closed,
    wire_extent=Some((history.wire_bytes, history.wire_nodes)),
  ).unwrap()
  |> ignore
  assert_eq(observed.val, (history.wire_bytes, history.wire_nodes))
  let changed = wire.replace(old="é0", new="é1")
  assert_true(changed != wire)
  assert_eq(@utf8.encode(changed).length(), history.wire_bytes)
  assert_true(
    admit_client_effect_dependency_capture_body(
      "request_values",
      Some(cid),
      changed,
      1000000,
      10000,
      100,
      Some(before),
      () => !lookup.closed,
      wire_extent=Some((history.wire_bytes, history.wire_nodes)),
    )
    is Err(_),
  )
  assert_eq(lookup.max_work, 1000000)
}

///|
test "observed requests borrow live wires and read the same values from Native saved pages" {
  let (lookup, cleanup) = keyed_wire_usage_fixture()
  defer assert_true(cleanup())
  start_client_keyed_lookup_request_plan(lookup).unwrap()
  for row in 0..<2 {
    retain_client_keyed_lookup_planned_request(
      lookup,
      keyed_work_request(lookup, row),
    ).unwrap()
  }
  lookup.planned_order = Some([1, 0])
  let live = capture_keyed_observed_requests(lookup, 1000000, 10000, 100, None).unwrap()
  assert_eq(live.length(), 2)
  assert_eq(live[0].wire, lookup.known[1].0)
  assert_eq(live[1].wire, lookup.known[0].0)
  let original = live.map(request => {
    let cid = "sha256:" + "1".repeat(64)
    let envelope = "{\"continuation\":null,\"request_schema_cid\":\"" +
      cid +
      "\",\"request_values\":" +
      request.wire +
      ",\"source_view_contract_cid\":\"" +
      cid +
      "\",\"transport_plan_cid\":\"" +
      cid +
      "\",\"version\":\"actql-lookup-semantic-request/0.1\"}"
    @publication.seal_publication_contract(
      "native_file_lookup_request", envelope, 1000000, 10000, 100,
    ).unwrap()
  })
  // The only page field this projection reads is the admitted semantic
  // Request. The Journal replay fixture separately verifies full page custody.
  let pages = original.map(request => ClientLookupOriginalPage::{
    request,
    slot: request,
    activation: request,
    raw: request,
    retention: request,
    event: request,
    adoption: request,
    logical: "",
    body: "",
  })
  lookup.replayed = Some((NativePages(pages), () => true, ""))
  defer {
    lookup.replayed = None
  }
  let live_history = lookup.known
  lookup.known = []
  defer {
    lookup.known = live_history
  }
  let measured = Ref(0)
  let cold = capture_keyed_observed_requests(
    lookup,
    1000000,
    10000,
    100,
    Some((kind, geometry, _) => {
      measured.val += 1
      kind == "request_values" && geometry.bytes > 0
    }),
  ).unwrap()
  assert_eq(measured.val, 2)
  assert_eq(cold.length(), live.length())
  for index, request in cold {
    assert_eq(request.cid, live[index].cid)
    assert_eq(request.wire, live[index].wire)
    assert_eq(request.owned_wire_units, request.wire.length())
  }
  assert_true(
    capture_keyed_observed_requests(
      lookup,
      1000000,
      10000,
      100,
      Some((_, _, _) => false),
    )
    is None,
  )
}
