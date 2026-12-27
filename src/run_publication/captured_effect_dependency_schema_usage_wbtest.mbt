///|
test "schema body keeps original encoder nodes when only a column label grows" {
  let short =
    #|{"a":{"nullable":false,"type":"string"}}
  let long = "{\"" +
    "a".repeat(4096) +
    "\":{\"nullable\":false,\"type\":\"string\"}}"
  let a = admit_hashed_effect_dependency_body(
    "relation_schema", "sha256:a6fdd6aaeebbc3e1e731b017de57774622d432d2a6408ce2768a86aa35c8fb3c",
    short, 8192, 32, 8,
  ).unwrap()
  let cursor = material_cursor(long, 8192, 32, 8).unwrap()
  let b = admit_hashed_effect_dependency_body(
    "relation_schema",
    "sha256:8e9ef3eacadac4b4dfc1a06fc2261297b280328b00cb946a8f61f87bd18467e3",
    long,
    8192,
    32,
    8,
    cursor=Some(cursor),
  ).unwrap()
  let (ab, an, ad) = captured_effect_dependency_body_wire_usage(a).unwrap()
  let (bb, bn, bd) = captured_effect_dependency_body_wire_usage(b).unwrap()
  assert_true(bb > ab)
  assert_eq(an, 4)
  assert_eq(bn, an)
  assert_eq(ad, 2)
  assert_eq(bd, ad)
  assert_eq(captured_effect_dependency_body_field_count(a), Some(1))
  assert_eq(captured_effect_dependency_body_field_count(b), Some(1))
}

///|
test "schema cursor cannot replace the original canonical body or identity" {
  let wire =
    #|{"a":{"nullable":false,"type":"string"}}
  let cursor = material_cursor(wire, 8192, 32, 8).unwrap()
  assert_true(
    admit_hashed_effect_dependency_body(
      "relation_schema",
      "sha256:" + "0".repeat(64),
      wire,
      8192,
      32,
      8,
      cursor=Some(cursor),
    )
    is Err(InvalidBody),
  )
  assert_true(
    admit_hashed_effect_dependency_body(
      "relation_schema",
      "sha256:a6fdd6aaeebbc3e1e731b017de57774622d432d2a6408ce2768a86aa35c8fb3c",
      "{}",
      8192,
      32,
      8,
      cursor=Some(cursor),
    )
    is Err(InvalidBody),
  )
}

///|
test "a recovered dependency inventory preserves its exact canonical nested schema" {
  let wire =
    #|{"line\n":{"nullable":false,"type":"string"},"rows":{"items":{"additional_properties":false,"fields":{"é":{"nullable":false,"type":"boolean"}},"nullable":false,"type":"object"},"max_items":2,"nullable":false,"type":"array"}}
  // Independent SHA-256 of the normalized, UTF-8 schema bytes.
  let cid = "sha256:2679b107b8cbf00b11bcfc22750e8d40a731568a2f1d44841efcd2732add93dc"
  let schema = admit_captured_effect_dependency_body(
    "relation_schema",
    Some(cid),
    wire,
    8192,
    128,
    16,
  ).unwrap()
  let expected = "[{\"body\":" +
    wire +
    ",\"cid\":\"" +
    cid +
    "\",\"kind\":\"relation_schema\"}]"
  let byte_limit = @utf8.encode(expected).length()
  let limits : CapturedEffectDependencyLimits = {
    max_entries: 1,
    max_total_bytes: byte_limit,
    max_depth: 2,
    max_references: 1,
  }
  let prepared = prepare_captured_effect_dependency_inventory(
    [schema],
    [schema],
    128,
    16,
    _ => true,
    bounded_limits=Some(limits),
  ).unwrap()
  let issued = issue_prepared_captured_effect_dependency_inventory(prepared, _ => {
    true
  }).unwrap()
  assert_eq(captured_effect_dependency_inventory_json(issued), expected)
  let recovered = admit_captured_effect_dependency_inventory(
    expected,
    [schema],
    limits,
    128,
    16,
  ).unwrap()
  assert_eq(captured_effect_dependency_inventory_count(recovered), 1)
  assert_eq(captured_effect_dependency_body_json(recovered.bodies[0]), wire)
  assert_eq(captured_effect_dependency_body_cid(recovered.bodies[0]), cid)
  for
    invalid in [
      "null",
      "[]",
      wire.replace(old="é", new="e\u{0301}"),
      wire.replace(old="\\n", new="\\r\\n"),
    ] {
    assert_true(
      admit_captured_effect_dependency_body(
        "relation_schema",
        Some(cid),
        invalid,
        8192,
        128,
        16,
      )
      is Err(InvalidBody),
    )
  }
  assert_true(
    admit_captured_effect_dependency_body(
      "relation_schema",
      Some("malformed-cid"),
      wire,
      8192,
      128,
      16,
    )
    is Err(InvalidBody),
  )
}
