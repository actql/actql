///|
fn saved_effect_observed_fixture(
  wire : String,
  limits : @checkpoint.WireLimits,
) -> (@source.JsonSourcePreflight, @source.JsonSourceGeometry) raise {
  let preflight = @source.start_json_source_preflight(
    wire,
    {
      max_input_bytes: limits.max_wire_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    },
    data_keys=true,
  ).unwrap()
  while true {
    match @source.advance_json_source_preflight(preflight, 64).unwrap() {
      @source.JsonSourceContinue(..) => continue
      @source.JsonSourceReady(geometry, ..) => return (preflight, geometry)
      @source.JsonSourceFailed(_, ..) => fail("fixture preflight")
    }
  } nobreak {
    fail("fixture preflight terminal")
  }
}

///|
test "Native saved wire observed construction preserves DATA and consumes original parser once" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 64,
  }
  let wire = "{\"e\\u0301\":\"日😀\\n\",\"rows\":[1,null,true]}"
  let (preflight, geometry) = saved_effect_observed_fixture(wire, limits)
  defer @source.cancel_json_source_preflight(preflight)
  let (retained, peak, raw) = saved_effect_wire_construction(geometry).unwrap()
  assert_true(
    retained > 0L && peak >= retained && test_matches_target_raw_placement(raw),
  )
  let cursor = saved_effect_admit_preflight(preflight, limits).unwrap()
  let mut admitted = 0
  let (shared, observed) = admit_saved_wire_in_original_read(
    wire,
    limits,
    "invalid wire",
    "capacity",
    (actual_retained, actual_peak, actual_raw) => {
      admitted += 1
      if (actual_retained, actual_peak, actual_raw) == (retained, peak, raw) {
        Ok(())
      } else {
        Err("different quote")
      }
    },
  ).unwrap()
  assert_eq(admitted, 1)
  assert_eq(observed.input_bytes, geometry.input_bytes)
  assert_eq(observed.input_utf16_units, geometry.input_utf16_units)
  let shared_fields = @decode.closed_object(shared, ["é", "rows"]).unwrap()
  assert_eq(
    @decode.text(@decode.lookup(shared_fields, "é").unwrap()).unwrap(),
    "日😀\n",
  )
  let fields = @decode.closed_object(cursor, ["é", "rows"]).unwrap()
  assert_eq(
    @decode.text(@decode.lookup(fields, "é").unwrap()).unwrap(),
    "日😀\n",
  )
  assert_eq(
    @decode.elements(@decode.lookup(fields, "rows").unwrap()).unwrap().length(),
    3,
  )
  assert_true(saved_effect_admit_preflight(preflight, limits) is Err(_))
  // Large policy ceilings do not become a demand for this observed packet.
  assert_true(retained < 8388608L)
  assert_true(peak < 110100480L)
  assert_true(
    saved_effect_wire_construction({ ..geometry, fields: -1, }) is None,
  )
}

///|
test "Native saved wire same parser keeps duplicate and original limit refusals" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 64,
  }
  for
    (wire, selected) in [
      ("{\"x\":1,\"x\":2}", limits),
      ("[null]", { ..limits, max_nodes: 1, }),
      ("[[]]", { ..limits, max_depth: 1, }),
    ] {
    let (preflight, geometry) = saved_effect_observed_fixture(wire, selected)
    defer @source.cancel_json_source_preflight(preflight)
    assert_true(saved_effect_wire_construction(geometry) is Some(_))
    assert_true(saved_effect_admit_preflight(preflight, selected) is Err(_))
  }
}

///|
test "saved wire rejects a closed original loan and stops before funding a wire one byte over" {
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 2,
    max_nodes: 8,
    max_depth: 4,
  }
  let mut admissions = 0
  let deny = (_, _, _) => {
    admissions += 1
    Err("original read closed")
  }
  assert_true(
    admit_saved_wire_in_original_read(
      "{}", limits, "invalid wire", "capacity", deny,
    )
    is Err("original read closed"),
  )
  assert_eq(admissions, 1)
  assert_true(
    admit_saved_wire_in_original_read(
      "{}",
      { ..limits, max_wire_bytes: 1, },
      "invalid wire",
      "capacity",
      deny,
    )
    is Err("invalid wire"),
  )
  assert_eq(admissions, 1)
}
