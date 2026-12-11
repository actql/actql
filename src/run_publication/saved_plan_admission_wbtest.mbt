///|
test "saved compiled Plan value admission preserves full identity and wire checks" {
  let original = binding_construction_plan_fixture()
  let actual = admit_saved_compiled_plan_value(
    publication_contract_json(original),
    original.value,
    65536,
    8192,
    64,
  ).unwrap()
  assert_eq(actual.wire, original.wire)
  assert_eq(actual.identity, original.identity)
  let foreign = @json.object_with_string_field(
    @json.object_without_field(original.value, "compiled_plan_cid").unwrap(),
    "compiled_plan_cid",
    "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  ).unwrap()
  assert_true(
    admit_saved_compiled_plan_value(
      publication_contract_json(original),
      foreign,
      65536,
      8192,
      64,
    )
    is Err(IdentityMismatch),
  )
  assert_true(
    saved_compiled_plan_matches_definition(original, original, None) == false,
  )
  assert_true(saved_compiled_plan_validation_construction(0) is None)
  let small = saved_compiled_plan_validation_construction(10).unwrap()
  let large = saved_compiled_plan_validation_construction(100).unwrap()
  assert_true(large.reference_slots > small.reference_slots)
}

///|
test "saved Run Plan opens its map only after the Run, view and Program identities match" {
  let plan = binding_construction_plan_fixture()
  let (foreign_run, _, _, _, _) = inspect_fixture()
  let definition_body = @json.object_without_field(
    @json.object_without_field(foreign_run.value, "run_definition_cid").unwrap(),
    "compiled_plan_cid",
  ).unwrap()
  let definition_with_plan = @json.object_with_string_field(
    definition_body,
    "compiled_plan_cid",
    plan.identity,
  ).unwrap()
  let definition_wire = @json.stringify_value(
    definition_with_plan, 65536, 8192, 64,
  )
  let definition = seal_publication_contract(
    "run_definition", definition_wire, 65536, 8192, 64,
  ).unwrap()
  let program = contract_string(plan, "program_definition_cid").unwrap()
  let other_cid = inspect_fixture_cid("8")
  let mut reads = 0
  let read_map = () => {
    reads += 1
    Some(binding_construction_map_fixture().value)
  }
  for
    (run, view_cid, program_cid) in [
      (foreign_run, plan.identity, program),
      (definition, other_cid, program),
      (definition, plan.identity, other_cid),
    ] {
    assert_false(
      check_saved_run_plan_binding(
        plan, run, view_cid, program_cid, read_map, 65536, 8192, 64,
      ).unwrap(),
    )
  }
  assert_eq(reads, 0)
  assert_true(
    check_saved_run_plan_binding(
      plan,
      definition,
      plan.identity,
      program,
      read_map,
      65536,
      8192,
      64,
    ).unwrap(),
  )
  assert_eq(reads, 1)
  assert_true(
    check_saved_run_plan_binding(
      plan,
      definition,
      plan.identity,
      program,
      () => None,
      65536,
      8192,
      64,
    )
    is Err(InvalidSavedLogicalMap),
  )
}
