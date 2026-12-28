///|
// Logical byte costs apply on both targets. A raw span only describes storage
// in the Native allocator, which the JavaScript target does not use.
fn test_matches_target_raw_placement(raw : Int64) -> Bool {
  if @resources.has_managed_allocator_placement() {
    raw > 0L
  } else {
    raw == 0L
  }
}

///|
test "static plan quote controls are retained before any dynamic quote" {
  let mut calls = 0
  let mut retained = 0L
  let result = native_prepare_static_plan_quote_controls((r, e, raw) => {
    calls += 1
    retained = r
    if r > 0L && e == r && test_matches_target_raw_placement(raw) {
      Err(CapacityExceeded)
    } else {
      Err(CustodyLost)
    }
  })
  assert_true(result is Err(CapacityExceeded))
  assert_eq(calls, 1)
  assert_eq(retained, @local.client_static_plan_quote_construction_bytes())
}

///|
test "carrier measurement and issuance quotes keep distinct constructors" {
  let data : @host.ClientCarrierMeasurementConstruction = {
    value_nodes: 3,
    depth: 1,
    max_contract_nodes: 1,
    graph_nodes: 0,
    graph_branch: false,
    graph_edges: 0,
    max_graph_keys: 0,
    max_graph_labels: 0,
    reference_name_headers: 0L,
    reference_name_utf16: 0L,
    max_reference_name_utf16: 0L,
    presence_fields: None,
  }
  let (r, e, raw) = native_static_plan_carrier_measurement_working(data).unwrap()
  assert_eq(r, 0L)
  assert_true(e > 0L && test_matches_target_raw_placement(raw))
  let codec = @local.client_static_plan_carrier_codec_layout(data, (50, 3, 1)).unwrap()
  assert_eq(codec.retained.owned_utf16_units, 71L)
  assert_true(codec.scratch.owned_wire_bytes > 0L)
  assert_eq(codec.builder_utf16_bound, 0L)
  let presence = {
    ..data,
    presence_fields: Some(1),
    reference_name_headers: 1L,
    reference_name_utf16: 4L,
    max_reference_name_utf16: 4L,
  }
  for
    sample in [
      data,
      presence,
      { ..data, graph_branch: true, graph_nodes: 3, graph_edges: 2, },
    ] {
    let layout = @local.client_static_plan_carrier_measurement_layout(sample).unwrap()
    let (retained, cost, placement) = native_static_plan_carrier_measurement_working(
      sample,
    ).unwrap()
    assert_eq(retained, 0L)
    assert_eq(cost, layout.execution_cost)
    assert_true(test_matches_target_raw_placement(placement))
  }
  let emitted = @local.client_static_plan_carrier_codec_layout(
    presence,
    (70, 4, 2),
  ).unwrap()
  assert_eq(emitted.builder_utf16_bound, 70L)
  assert_true(
    emitted.scratch.owned_utf16_units > codec.scratch.owned_utf16_units,
  )
  assert_true(
    @local.client_static_plan_carrier_codec_layout(data, (0, 3, 1)) is None,
  )
}
