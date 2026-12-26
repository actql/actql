///|
test "Client numeric admission preserves absent and mismatched profile refusal" {
  let expressions : @context.ExpressionProfiles = {
    text_time: false,
    veca: false,
  }
  let operations : @context.PureOperationProfiles = {
    rela: true,
    sga: false,
    tea: false,
    calendar: false,
    text_rank: false,
  }
  let absent = admit_client_check_environment(
    run_materials_environment_wire, run_materials_environment_cid, expressions, operations,
  ).unwrap()
  assert_eq(
    @checked.checking_environment_profile_selection(absent).numeric_profile_cid,
    None,
  )
  for
    foreign in [
      "sha256:0000000000000000000000000000000000000000000000000000000000000000",
      "sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
    ] {
    assert_true(
      admit_client_check_environment(
        run_materials_environment_wire,
        run_materials_environment_cid,
        expressions,
        operations,
        numeric_profile_cid=Some(foreign),
      )
      is None,
    )
  }
  let builtin = @numeric.cid(@numeric.builtin_profile())
  let admitted = admit_client_check_environment(
    run_materials_environment_wire,
    run_materials_environment_cid,
    expressions,
    operations,
    numeric_profile_cid=Some(builtin),
  ).unwrap()
  assert_eq(
    @checked.checking_environment_profile_selection(admitted).numeric_profile_cid,
    Some(builtin),
  )
}

///|
test "reopening SUM materials requires the original numeric profile and Run" {
  let document =
    #|{"version":"actql/0.1","id":"numeric-profile","stages":[{"id":"main","inputs":{},"steps":[
    #|{"as":"input","values":{"schema":{"x":{"type":"number","nullable":false}},"rows":[{"x":1},{"x":2}]}},
    #|{"as":"grouped","from":"input","group":{"by":[],"aggregates":{"total":{"fn":"sum","field":"x"}}}}],
    #|"results":{"rows":{"from":"grouped","fields":["total"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let expressions : @context.ExpressionProfiles = {
    text_time: false,
    veca: false,
  }
  let operations : @context.PureOperationProfiles = {
    rela: true,
    sga: false,
    tea: false,
    calendar: false,
    text_rank: false,
  }
  let profile = Some(@numeric.cid(@numeric.builtin_profile()))
  let environment = admit_client_check_environment(
    run_materials_environment_wire,
    run_materials_environment_cid,
    expressions,
    operations,
    numeric_profile_cid=profile,
  ).unwrap()
  let limits = run_materials_limits()
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    limits.preparation,
  ).unwrap()
  let compilation = issue_prepared_client_values_compilation(
    prepared,
    run_materials_manifests(),
    limits.sequence,
    limits.max_sequence_steps,
    limits.max_sequence_work,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
  ).unwrap()
  let compiled = issue_client_values_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "numeric-scope", "numeric-run", "2026-09-30T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let wire = issue_client_values_run_materials(
    prepared,
    compilation,
    client_compiled_run_admission(compiled),
    definition,
    environment,
    run_materials_environment_wire,
    document,
    None,
  ).unwrap()
  let cid = @publication.publication_contract_identity(definition)
  fn reopen(expected, numeric_profile_cid) {
    admit_client_run_materials(
      wire,
      expected,
      expressions,
      operations,
      run_materials_manifests(),
      limits,
      numeric_profile_cid~,
    )
  }
  assert_true(reopen(cid, None) is Err(_))
  assert_true(reopen(cid, Some("sha256:" + "a".repeat(64))) is Err(_))
  assert_true(reopen("sha256:" + "c".repeat(64), profile) is Err(_))
  let restored = reopen(cid, profile).unwrap()
  assert_eq(
    @publication.publication_contract_identity(restored.run_definition),
    cid,
  )
}
