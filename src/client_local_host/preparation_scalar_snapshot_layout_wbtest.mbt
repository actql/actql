///|
fn scalar_snapshot_layout(
  fields : Int32,
  name_bytes : Int32,
  rows : Int32,
  total_text_bytes~ : Int32? = None,
) -> ScalarSnapshotLayout? {
  if fields < 0 ||
    name_bytes < 0 ||
    rows < 0 ||
    (total_text_bytes is Some(bytes) && bytes < 0) {
    return None
  }
  let f = fields.to_int64()
  let r = rows.to_int64()
  let names = name_bytes.to_int64()
  let k = f * r
  let n = 1L + r + k
  let lexical = 1L + r + 2L * k
  // Numeric/Boolean rows retain only names. A checked JSON-leaf inventory
  // also admits Text, retaining its SAME total value-text envelope. No rows
  // means no decoded key/value Strings, even when the policy allows text.
  let text = if rows == 0 {
    0L
  } else {
    total_text_bytes.map(bytes => bytes.to_int64()).unwrap_or(r * names)
  }
  let quoted = if total_text_bytes is Some(_) { 2L * k } else { k }
  guard client_local_json_leaf_wire_byte_bound(fields, rows, text)
    is Some(wire_bytes) else {
    return None
  }
  let bytes = wire_bytes.to_int64()
  if n > 2147483645L ||
    lexical > 2147483647L ||
    text > 2147483647L ||
    bytes > 2147483647L {
    return None
  }
  let facts : ClosedValuesLexicalFacts = {
    input_bytes: bytes.to_int(),
    node_upper: lexical.to_int(),
    objects: rows,
    arrays: 1,
    fields_upper: k.to_int(),
    quoted_tokens: quoted.to_int(),
    quoted_utf16_units: text.to_int(),
    longest_quoted_utf16: if total_text_bytes is Some(_) {
      Int32::max(name_bytes, text.to_int())
    } else {
      name_bytes
    },
    longest_atom_utf16: 25,
    depth_upper: 2,
  }
  scalar_snapshot_layout_from_facts(fields, name_bytes, facts)
}

///|
test "scalar snapshot retains decoded keys and canonical rows across source retirement" {
  let a = scalar_snapshot_layout(1, 2, 100000).unwrap()
  let b = scalar_snapshot_layout(2, 4, 100000).unwrap()
  assert_true(a.retained.owned_utf16_units == 200000L)
  assert_true(b.retained.owned_utf16_units == 400000L)
  assert_true(
    @execution.preparation_representation_cost(b.retained).unwrap() >
    @execution.preparation_representation_cost(a.retained).unwrap(),
  )
  assert_true(
    @execution.preparation_representation_cost(a.temporary).unwrap() > 0L,
  )
  println(
    "snapshot100k R=\{@execution.preparation_representation_cost(a.retained).unwrap()} E=\{@execution.preparation_representation_cost(a.temporary).unwrap()}",
  )
}

///|
test "scalar snapshot empty rows Unicode-name scratch and overflow are bounded" {
  let empty = scalar_snapshot_layout(1, 9, 0).unwrap()
  assert_eq(empty.retained.owned_utf16_units, 0L)
  let a = scalar_snapshot_name_normalization_layout(3).unwrap()
  let b = scalar_snapshot_name_normalization_layout(9).unwrap()
  assert_true(
    @execution.preparation_representation_cost(b).unwrap() >
    @execution.preparation_representation_cost(a).unwrap(),
  )
  assert_true(scalar_snapshot_layout(-1, 0, 0) is None)
  assert_true(scalar_snapshot_layout(1, 2147483647, 1) is None)
  assert_true(scalar_snapshot_layout(1, 2, 2147483647) is None)
}

///|
test "scalar snapshot actual indexed cursor admission fits canonical retained bound" {
  let wire = "[{\"é\":null,\"𝄞\":true},{\"é\":1,\"𝄞\":false}]"
  let parsed = @source.parse_json(wire, {
    max_input_bytes: 1000,
    max_nodes: 7,
    max_depth: 2,
  }).unwrap()
  let cursor = @decode.admit(parsed, {
    max_nodes: 7,
    max_depth: 2,
    max_string_bytes: 1000,
    max_total_string_bytes: 1000,
  }).unwrap()
  let admission = @identity.start_cursor_admission(
    cursor,
    7,
    2,
    1000,
    1000,
    data_keys=true,
  ).unwrap()
  let mut value : @identity.CanonicalValue? = None
  for _ in 0..<1000 {
    match @identity.advance_cursor_admission(admission) {
      @identity.CursorAdmissionContinue => ()
      @identity.CursorAdmissionComplete(v, _, _) => {
        value = Some(v)
        break
      }
      _ => fail("unexpected cursor admission refusal")
    }
  }
  let v = value.unwrap()
  let actual = @identity.representation_extent(v, 7, 2, 1000)
  assert_eq(actual.nodes, 7L)
  let containers = actual.arrays + actual.objects
  let measured : @execution.PreparationRepresentationUnits = {
    record_headers: actual.nodes + 3L * containers + 4L,
    reference_slots: actual.nodes +
    2L * containers +
    actual.array_backing_slots +
    actual.object_backing_slots +
    8L,
    scalar_words: actual.nodes + 2L * containers,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  let quote = scalar_snapshot_layout(2, 6, 2).unwrap()
  assert_true(
    @execution.preparation_representation_cost(quote.retained).unwrap() >=
    @execution.preparation_representation_cost(measured).unwrap(),
  )
  let writer = @encode.writer(1000, 7, 2)
  @identity.emit_value(v, writer)
  assert_eq(@encode.finish(writer), wire)
}

///|
test "scalar snapshot consumes canonical construction units without repricing" {
  for units in [0, 1, 3, 9, 65536] {
    let extent = @canonical.nfc_lf_construction_extent(units).unwrap()
    let actual = scalar_snapshot_name_normalization_layout(units).unwrap()
    assert_eq(actual.record_headers, extent.record_headers)
    assert_eq(actual.reference_slots, extent.reference_slots)
    assert_eq(actual.scalar_words, extent.scalar_words)
    assert_eq(actual.owned_utf16_units, extent.owned_utf16_units)
    assert_eq(actual.owned_wire_bytes, 0L)
    // Ordering's private classes/run arrays end before composition starts.
    // With pinned expansion 4, max((3+5*4)U, (3+6*4)U) is 27U;
    // fixed controls and the shared representation tariffs remain unchanged.
    assert_eq(actual.record_headers, 100L)
    assert_eq(actual.reference_slots, 123L)
    assert_eq(actual.scalar_words, 528L + 27L * units.to_int64())
    assert_eq(actual.owned_utf16_units, 20L * units.to_int64() + 2L)
  }
  assert_true(scalar_snapshot_name_normalization_layout(-1) is None)
}

///|
test "JSON leaf snapshot retains Unicode Text and prices original escaped wire" {
  // Independent UTF-8 inventory: two label keys10, Tokyo6, then e+accent3,
  // quote1, LF1, NUL1 and a supplementary scalar4 = 26 bytes, 19 UTF-16 units.
  let wire = "[{\"label\":\"東京\"},{\"label\":\"é\\\"\\n\\u0000𝄞\"}]"
  let quote = scalar_snapshot_layout(1, 5, 2, total_text_bytes=Some(26)).unwrap()
  assert_eq(quote.retained.owned_utf16_units, 26L)
  let numeric = scalar_snapshot_layout(1, 5, 2).unwrap()
  assert_eq(quote.retained.record_headers, numeric.retained.record_headers + 2L)
  assert_true(
    @execution.preparation_representation_cost(quote.temporary).unwrap() >
    @execution.preparation_representation_cost(numeric.temporary).unwrap(),
  )
  let parsed = @source.parse_json(wire, {
    max_input_bytes: 1000,
    max_nodes: 5,
    max_depth: 2,
  }).unwrap()
  let cursor = @decode.admit(parsed, {
    max_nodes: 5,
    max_depth: 2,
    max_string_bytes: 26,
    max_total_string_bytes: 26,
  }).unwrap()
  let admission = @identity.start_cursor_admission(
    cursor,
    5,
    2,
    26,
    26,
    data_keys=true,
  ).unwrap()
  let mut value : @identity.CanonicalValue? = None
  for _ in 0..<1000 {
    match @identity.advance_cursor_admission(admission) {
      @identity.CursorAdmissionContinue => ()
      @identity.CursorAdmissionComplete(v, _, _) => {
        value = Some(v)
        break
      }
      _ => fail("original Unicode Text cursor admission")
    }
  }
  let actual = @identity.representation_extent(value.unwrap(), 5, 2, 26)
  let containers = actual.arrays + actual.objects
  let measured : @execution.PreparationRepresentationUnits = {
    record_headers: actual.nodes + 3L * containers + 4L + 4L,
    reference_slots: actual.nodes +
    2L * containers +
    actual.array_backing_slots +
    actual.object_backing_slots +
    8L,
    scalar_words: actual.nodes + 2L * containers,
    owned_utf16_units: 19L,
    owned_wire_bytes: 0L,
  }
  assert_true(
    @execution.preparation_representation_cost(quote.retained).unwrap() >=
    @execution.preparation_representation_cost(measured).unwrap(),
  )
  let writer = @encode.writer(1000, 5, 2)
  @identity.emit_value(value.unwrap(), writer)
  assert_eq(@encode.finish(writer), wire)
}

///|
test "JSON leaf snapshot preserves numeric wire bounds and empty invalid overflow guards" {
  for (fields, names, rows) in [(0, 0, 0), (1, 2, 2), (100, 500, 1000)] {
    // Independent pre-existing numeric specialization, not a second product
    // calculator or acceptance fallback.
    let expected = 30L +
      rows.to_int64() * (3L + 6L * names.to_int64() + 29L * fields.to_int64())
    assert_eq(
      client_local_scalar_wire_byte_bound(fields, names, rows),
      Some(expected.to_int()),
    )
  }
  let empty = scalar_snapshot_layout(1, 5, 0, total_text_bytes=Some(500000)).unwrap()
  assert_eq(empty.retained.owned_utf16_units, 0L)
  assert_true(
    scalar_snapshot_layout(1, 5, 0, total_text_bytes=Some(-1)) is None,
  )
  assert_true(
    scalar_snapshot_layout(1, 5, 1, total_text_bytes=Some(2147483647)) is None,
  )
  assert_true(client_local_json_leaf_wire_byte_bound(1, 1, 357913931L) is None)
}

///|
test "completed two-column snapshot reserves observed capacity within the original 512 MiB limit" {
  let number = @contract.primitive(NumberType, nullable=false)
  let schema = @schema.from_fields(
    [(@schema.Unqualified("x"), number), (@schema.Unqualified("y"), number)],
    max_fields=2,
    max_name_bytes=2,
  ).unwrap()
  // x in 0..99 and y in 0..999. The canonical logical relation contains
  // 100000 rows, two scalar cells per row and the three envelope nodes.
  let bytes = 1679029
  let nodes = 300003
  let rows = 100000
  let estimate = completed_snapshot_capacity_estimate(
    schema, bytes, nodes, rows, 3,
  ).unwrap()
  let upper = estimate.upper_bound.1 + publication_projection_execution
  let (retained, temporary) = estimate.for_reservation()
  let request = temporary + publication_projection_execution
  assert_true(estimate.estimate is Some(_))
  assert_true(retained > 0L)
  assert_true(upper > 536870912L)
  assert_true(request < 536870912L)
  println(
    "Completed snapshot100k: retention=\{retained} execution before=\{upper} after=\{request}",
  )
  let unknown = completed_snapshot_capacity_estimate(
    schema, bytes, nodes, rows, 4,
  ).unwrap()
  assert_true(unknown.estimate is None)
  assert_eq(unknown.for_reservation(), unknown.upper_bound)
}

///|
test "sealed numeric Result prices the bounded replay without whole-row admission" {
  let number = @contract.primitive(NumberType, nullable=false)
  let fields = Array::makei(15, index => {
    (@schema.Unqualified("c" + index.to_string()), number)
  })
  let schema = @schema.from_fields(fields, max_fields=15, max_name_bytes=64).unwrap()
  let bytes = 13655529
  let nodes = 1600003
  let rows = 100000
  let legacy = completed_snapshot_capacity_estimate(
      schema, bytes, nodes, rows, 3,
    )
    .unwrap()
    .for_reservation()
  let replayed = completed_snapshot_capacity_estimate(
      schema,
      bytes,
      nodes,
      rows,
      3,
      sealed_replay=true,
    )
    .unwrap()
    .for_reservation()
  let window = sealed_snapshot_replay_workspace(
    schema, bytes, nodes, rows, 3, 240, 65536,
  ).unwrap()
  let empty = completed_snapshot_capacity_estimate(
      schema,
      30,
      3,
      0,
      2,
      sealed_replay=true,
    )
    .unwrap()
    .for_reservation()
  assert_true(replayed.0 < legacy.0)
  assert_eq(replayed.0, empty.0)
  assert_eq(legacy.1 - replayed.1, 1776000752L)
  assert_true(window > 0L)
  assert_true(
    replayed.1 + window + publication_projection_execution < 536870912L,
  )
}
