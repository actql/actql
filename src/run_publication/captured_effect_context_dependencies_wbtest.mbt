///|
test "captured Effect context requires explicit dependency inventory without repair" {
  assert_true(
    admit_captured_effect_source_dependencies([], "[]", 10000, 1000, 32)
    is Ok(_),
  )
  for wire in ["null", "{}", " []", "[{\"kind\":\"caller_root\"}]"] {
    assert_true(
      admit_captured_effect_source_dependencies([], wire, 10000, 1000, 32)
      is Err(_),
    )
  }
  let explicit = parse_contract_wire(
    "{\"effect_source_local_inventory\":{},\"effect_dependency_inventory\":[]}",
    10000, 1000, 32,
  ).unwrap()
  assert_true(
    captured_effect_context_dependencies_valid(explicit, 10000, 1000, 32),
  )
  let prepared = admit_captured_effect_source_dependencies(
    [],
    "[]",
    10000,
    1000,
    32,
  ).unwrap()
  assert_true(
    captured_effect_context_dependencies_valid(
      explicit,
      2,
      1,
      1,
      prepared=Some(prepared),
    ),
  )
  assert_false(
    captured_effect_context_dependencies_valid(
      explicit,
      1,
      1,
      1,
      prepared=Some(prepared),
    ),
  )
  for
    wire in [
      "{\"effect_source_local_inventory\":{}}", "{\"effect_source_local_inventory\":{},\"effect_dependency_inventory\":null}",
      "{\"effect_source_local_inventory\":{},\"effect_dependency_inventory\":{}}",
      "{\"effect_dependency_inventory\":[]}", "{\"effect_source_local_inventory\":{\"write\":{}},\"effect_dependency_inventory\":[]}",
    ] {
    let context = parse_contract_wire(wire, 10000, 1000, 32).unwrap()
    for original in [None, Some(prepared)] {
      assert_false(
        captured_effect_context_dependencies_valid(
          context,
          10000,
          1000,
          32,
          prepared=original,
        ),
      )
    }
  }
}

///|
test "two Values members must match their one recorded Result on capture and recovery" {
  // Isolate root selection from transitive closure. Use a real admitted
  // artifact and the exact source fields read at this boundary.
  let leaf = relation_fixture_cid("1")
  let definition = import_binding_test_body(
    "local_result_definition",
    "{\"result_name\":\"rows\",\"unit_definition_cid\":\"" +
    leaf +
    "\",\"version\":\"actql-local-result-definition/0.1\"}",
  )
  let occurrence = issue_local_result_occurrence_evidence(
    definition.node.identity,
    relation_fixture_cid("2"),
    leaf,
    leaf,
    [],
    leaf,
    leaf,
    "owner",
    leaf,
    10000,
    1000,
    32,
  ).unwrap()
  let artifact = issue_complete_local_result_artifact(
    definition.node.identity,
    relation_fixture_cid("3"),
    occurrence,
    relation_fixture_retention(leaf),
    1,
    10000,
    1000,
    32,
  ).unwrap()
  let body = publication_contract_json(artifact)
  let cid = publication_contract_identity(artifact)
  let wire = "[{\"body\":" +
    body +
    ",\"cid\":\"" +
    cid +
    "\",\"kind\":\"result_artifact\"}]"
  let entries = parse_contract_wire(wire, 10000, 1000, 32).unwrap()
  fn source(
    id : String,
    original : String,
  ) -> CapturedLocalEffectSourceEvidence {
    let value = parse_contract_wire(
      "{\"artifact\":" +
      original +
      ",\"definition\":" +
      definition.wire +
      ",\"derivation\":{\"input_relation_cids\":[]},\"invocation\":{\"observation_cids\":[]}}",
      10000,
      1000,
      32,
    ).unwrap()
    { effect_id: id, value, }
  }
  let first = source("save_0", body)
  let second = source("save_1", body)
  let values = [first.value, second.value]
  let roots = effect_context_dependency_roots(values, entries, 10000, 1000, 32).unwrap()
  assert_eq(roots.map(root => (root.node.kind, root.node.identity)), [
    ("result_artifact", cid),
  ])
  let inventory : CapturedEffectDependencyInventory = {
    bodies: roots,
    roots,
    wire,
  }
  assert_true(
    captured_effect_dependency_sources_match(
      [first, second],
      inventory,
      10000,
      1000,
      32,
    ),
  )
  let changed = source("save_1", "{\"result_artifact_cid\":\"" + cid + "\"}")
  assert_false(
    captured_effect_dependency_sources_match(
      [first, changed],
      inventory,
      10000,
      1000,
      32,
    ),
  )
  assert_true(
    effect_context_dependency_roots(
      [first.value, changed.value],
      entries,
      10000,
      1000,
      32,
    )
    is Err(InvalidBody),
  )
  assert_true(
    effect_context_dependency_roots(
      values,
      entries,
      10000,
      1000,
      32,
      work=Some(_ => false),
    )
    is Err(ReferenceLimit),
  )
  assert_true(
    admit_captured_effect_source_dependencies(
      [first, second],
      "[]",
      10000,
      1000,
      32,
    )
    is Ok(_),
  )
}
