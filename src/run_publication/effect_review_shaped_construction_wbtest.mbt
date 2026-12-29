///|
// Independent pinned logical representation tariff (H16/R8/W8/U16=2/B1).
fn review_shape_test_cost(
  value : EffectPreviewIdentityConstructionInventory,
) -> Int64 {
  16L * value.record_headers +
  8L * value.reference_slots +
  8L * value.scalar_words +
  2L * value.owned_utf16_units +
  value.owned_wire_bytes
}

///|
test "Review admission and sealing fit the original observed 101-row geometry" {
  // The observed independent volumes include the completed Review's self CID.
  // Use those counts as upper bounds for the body passed to the seal quote.
  let preview : @encode.EncodingConstructionGeometry = {
    bytes: 267145,
    nodes: 5406,
    depth: 10,
    arrays: 10,
    objects: 1014,
    fields: 5100,
    largest_object: 5100,
    strings: 5406,
    text_units: 267145,
  }
  let review : @encode.EncodingConstructionGeometry = {
    bytes: 247266,
    nodes: 5280,
    depth: 14,
    arrays: 6,
    objects: 1014,
    fields: 5174,
    largest_object: 5174,
    strings: 4056,
    text_units: 247266,
  }
  let input = review_original_input_inventory(preview, 1, 101).unwrap()
  let seal = effect_review_projection_sealing_inventory(review).unwrap()
  let retained = review_shape_test_cost(seal)
  let peak = review_shape_test_cost(input) + retained
  assert_true(retained > 0L && retained <= 29583190L)
  assert_true(peak > retained && peak < 536870912L)
  assert_true(review.bytes + 100 <= 262144)
  assert_true(
    effect_review_projection_sealing_inventory({ ..review, bytes: 0, }) is None,
  )
}

///|
test "101-row Review measures the original wire and rejects one byte of unfunded sealing" {
  let scope = preview_identity_test_cid("a")
  let run = preview_identity_test_cid("b")
  let policy = preview_identity_test_cid("c")
  let key = preview_identity_test_cid("4")
  let authoring = "sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a"
  let base = preview_identity_test_wire(
    run, authoring, key, "target-sentinel", scope, scope,
  )
  let max_input = 524288
  let max_output = 262144
  let max_nodes = 65536
  let max_depth = 64
  let parsed = parse_effect_preview_shape(base, max_input, max_nodes, max_depth).unwrap()
  guard @json.object_field(parsed, "effects") is Some(@json.Array(effects)) &&
    @json.array_at(effects, 0) is Some(effect) &&
    @json.object_field(effect, "changes") is Some(@json.Array(changes)) &&
    @json.array_at(changes, 0) is Some(row) else {
    fail("missing original Review fixture row")
  }
  let template = @json.stringify_value(row, max_input, max_nodes, max_depth)
  let rows = Array::makei(101, ordinal => {
    template.replace(old="target-sentinel", new="target-\{ordinal}")
  })
  let draft = base
    .replace(
      old="\"changes\":[" + template + "]",
      new="\"changes\":[" + rows.join(",") + "]",
    )
    .replace(old="\"count\":1", new="\"count\":101")
    .replace(old="\"max_items\":1", new="\"max_items\":101")
  let (wire, original) = author_effect_preview_semantic_wire(
    draft, run, authoring, max_input, max_nodes, max_depth,
  ).unwrap()
  assert_eq(effect_preview_row_count(original, 0), Some(101))
  let input = effect_review_original_projection_input_inventory(
    original, wire, max_input, max_nodes, max_depth,
  ).unwrap()
  let input_bytes = review_shape_test_cost(input)
  assert_true(
    effect_review_original_projection_input_inventory(
      original,
      wire,
      @utf8.encode(wire).length() - 1,
      max_nodes,
      max_depth,
    )
    is None,
  )
  let measured = Ref(None)
  let calls = Ref(0)
  let project = (wire_limit, memory_limit) => {
    project_effect_review_projection(
      original,
      wire,
      scope,
      ["effect_scope_approved"],
      policy,
      wire_limit,
      max_nodes,
      max_depth,
      preview_limits=Some((max_input, max_nodes, max_depth)),
      before_emission=Some(geometry => {
        calls.val += 1
        let output = effect_review_projection_sealing_inventory(geometry).unwrap()
        let needed = input_bytes + review_shape_test_cost(output)
        measured.val = Some(needed)
        needed <= memory_limit
      }),
    )
  }
  let review = project(max_output, 536870912L).unwrap()
  let peak = measured.val.unwrap()
  assert_eq(calls.val, 1)
  assert_true(peak > input_bytes && peak < 536870912L)
  assert_true(project(max_output, peak - 1L) is Err(Encoding))
  assert_eq(measured.val, Some(peak))
  assert_eq(calls.val, 2)
  let review_wire = run_evidence_value_json(review)
  let exact = @utf8.encode(review_wire).length()
  let repeated = project(exact, peak).unwrap()
  assert_eq(
    run_evidence_value_identity(repeated),
    run_evidence_value_identity(review),
  )
  assert_eq(run_evidence_value_json(repeated), review_wire)
  assert_true(project(exact - 1, peak) is Err(_))
  let calls_before = calls.val
  assert_true(project(32, peak) is Err(Encoding))
  assert_true(project(0, peak) is Err(InvalidLimits))
  assert_eq(calls.val, calls_before)
  guard @json.object_field(review.value, "displayed_rows")
    is Some(@json.Array(review_rows)) else {
    fail("missing displayed Review rows")
  }
  assert_eq(@json.array_count(review_rows), 101)
  for ordinal in 0..<101 {
    let row = @json.array_at(review_rows, ordinal).unwrap()
    assert_eq(
      contract_string_from_value(row, "target_row_identity"),
      Some("target-\{ordinal}"),
    )
    assert_eq(
      contract_string_from_value(row, "row_preview_cid"),
      Some(original.row_cids[0][ordinal]),
    )
  }
  let admitted = admit_effect_review_projection(
    original,
    wire,
    review_wire,
    scope,
    ["effect_scope_approved"],
    policy,
    max_output,
    max_nodes,
    max_depth,
    preview_limits=Some((max_input, max_nodes, max_depth)),
  ).unwrap()
  assert_eq(
    run_evidence_value_identity(admitted),
    run_evidence_value_identity(review),
  )
}
