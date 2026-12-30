///|
fn static_update_fixture_mapping_cid() -> String {
  let (_, fixture, _) = local_update_normalization_fixture()
  let environment = @checked.checking_environment_wire(fixture)
  let mapping_member = @environment.member_at(environment, MappingContracts, 0).unwrap()
  let mapping = @decode.open_object(@environment.member_body(mapping_member)).unwrap()
  @decode.nonempty_text_field(mapping, "mapping_contract_cid").unwrap()
}

///|
test "static Effect declarations retain original entry and checked contract identities" {
  let (original, compiled) = effect_static_computation_fixture()
  let set = client_effect_static_declarations(original, compiled, 1, 100).unwrap()
  assert_eq(set.program, prepared_client_effect_identity(original))
  assert_eq(
    set.compiled_plan_cid,
    @publication.publication_contract_identity(compiled.compiled.compiled_plan),
  )
  assert_eq(
    set.check_environment_cid,
    prepared_client_effect_computation_environment_cid(original),
  )
  assert_eq(set.unit_id, "source")
  assert_eq(set.members.length(), 1)
  let entry = set.members[0]
  assert_eq(entry.member_ordinal, 0)
  assert_eq(entry.stage_ordinal, 0)
  assert_eq(entry.effect_id, "save")
  assert_eq(entry.effect_kind, "update")
  assert_eq(entry.input, ResultDeclaration("out"))
  guard entry.contract is MappingDeclaration(reference, cid, target) else {
    fail("checked Mapping declaration was replaced by a Command")
  }
  assert_eq(reference, "mapping:crm.account.v1")
  assert_eq(target, "connector://crm/account")
  assert_eq(cid, static_update_fixture_mapping_cid())
  assert_eq(
    client_effect_static_declarations(original, compiled, 1, 100).unwrap(),
    set,
  )
  assert_true(original.normalization is None)
  assert_true(original.normalization_custody is None)
  // A caller's mutable display snapshot cannot replace the original inventory.
  set.members.clear()
  let again = client_effect_static_declarations(original, compiled, 1, 100).unwrap()
  assert_eq(again.members.length(), 1)
  assert_eq(again.members[0], entry)
}

///|
test "static Effect set preserves both original members and one total work allowance" {
  let (document, environment, limits) = local_update_normalization_fixture()
  let body =
    #|{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"},"id":"id","set":{"Name":{"field":"value"}}}}
  let document = document.replace(
    old="\"effects\":{\"save\":" + body + "}",
    new="\"effects\":{\"save\":" + body + ",\"save2\":" + body + "}",
  )
  let original = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    {
      ..limits,
      max_members: 2,
      effects: { ..limits.effects, max_members: 2, },
    },
  ).unwrap()
  let bounds = run_materials_limits()
  let compiled = issue_prepared_client_effect_compilation(
    original,
    run_materials_manifests(),
    bounds.sequence,
    bounds.max_sequence_steps,
    bounds.max_sequence_work,
    bounds.max_evidence_bytes,
    bounds.max_evidence_nodes,
    bounds.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  assert_true(
    client_effect_static_declarations(original, compiled, 1, 100)
    is Err(ClientEffectStaticDeclarationIssue::IncompleteInventory),
  )
  // Each descriptor costs four, with three body reads and one outer read.
  // Sixteen total units cover both entries.
  assert_true(
    client_effect_static_declarations(original, compiled, 2, 10)
    is Err(ClientEffectStaticDeclarationIssue::WorkLimit),
  )
  assert_true(
    client_effect_static_declarations(original, compiled, 2, 15)
    is Err(ClientEffectStaticDeclarationIssue::WorkLimit),
  )
  let set = client_effect_static_declarations(original, compiled, 2, 16).unwrap()
  assert_eq(set.members.length(), 2)
  assert_eq(
    set.members.map(entry => {
      (entry.member_ordinal, entry.stage_ordinal, entry.effect_id, entry.input)
    }),
    [
      (0, 0, "save", ResultDeclaration("out")),
      (1, 0, "save2", ResultDeclaration("out")),
    ],
  )
  assert_eq(set.members[0].contract, set.members[1].contract)
  assert_true(original.normalization is None)
  assert_true(original.normalization_custody is None)
}

///|
test "static Effect declarations refuse copied identity and invalid total bounds" {
  let (original, compiled) = effect_static_computation_fixture()
  let (foreign, _) = effect_static_computation_fixture()
  assert_eq(
    prepared_client_effect_identity(original),
    prepared_client_effect_identity(foreign),
  )
  assert_true(
    client_effect_static_declarations(foreign, compiled, 1, 100)
    is Err(ClientEffectStaticDeclarationIssue::ForeignCompilation),
  )
  for (members, work) in [(0, 100), (65, 100), (1, 0), (1, 10001)] {
    assert_true(
      client_effect_static_declarations(original, compiled, members, work)
      is Err(ClientEffectStaticDeclarationIssue::InvalidLimits),
    )
  }
  assert_true(
    client_effect_static_declarations(original, compiled, 1, 5)
    is Err(ClientEffectStaticDeclarationIssue::WorkLimit),
  )
  assert_eq(
    client_effect_static_declarations(original, compiled, 1, 6).unwrap().members.length(),
    1,
  )
}
