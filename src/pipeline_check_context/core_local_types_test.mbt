///|
test "effective Local type roots are independent of equivalent snapshot evidence" {
  let body = "{\"output_carrier\":\"relation\",\"schema\":{\"additional_properties\":false,\"fields\":{\"id\":{\"nullable\":false,\"type\":\"number\"}},\"nullable\":false,\"type\":\"object\"},\"source_ref\":\"source:local/first/rows\",\"version\":\"actql-local-input-schema/0.1\"}"
  // Independent Node crypto digest and explicit JSON structural counts.
  let expected : @pipeline_check_context.CoreContractBody = LocalInputType(
    "sha256:ac3a6b9102dd5201e9a69b6a64f42066be6e64eef99cec7ee584e647bf5c9c1a",
  )
  let caps : @pipeline_check_context.CoreContractLimits = {
    max_work: 10000000,
    max_roots: 1000,
    max_bodies: 100,
    max_edges: 100,
  }
  let exact : @snapshot.Limits = {
    max_bytes: 234,
    max_nodes: 12,
    max_depth: 4,
  }
  let (source_identity, _, _) = prepared_identity_fixture()
  let declared = @pipeline_check_context.collect_core_contracts(
    source_identity,
    caps,
    hash_limits=Some(exact),
  ).unwrap()
  assert_eq(
    @pipeline_check_context.core_contract_hash_usage(declared),
    (234, 12),
  )
  for
    prefix in [
      "",
      "\"completeness\":\"partial\",\"input_cid\":\"sha256:" +
      "0".repeat(64) +
      "\",",
    ] {
    let (identity, _, _) = prepared_identity_fixture(
      schema_snapshots="[{" + prefix + body[1:].to_owned() + "]",
    )
    assert_true(
      @pipeline_check_context.collect_core_contracts(
        identity,
        caps,
        hash_limits=Some({ max_bytes: 0, max_nodes: 0, max_depth: 0, }),
      )
      is Err(BudgetExceeded),
    )
    let v = @pipeline_check_context.collect_core_contracts(
      identity,
      caps,
      hash_limits=Some(exact),
    ).unwrap()
    assert_eq(
      @pipeline_check_context.core_contract_root_count(v),
      @pipeline_check_context.core_contract_root_count(declared),
    )
    assert_eq(
      @pipeline_check_context.core_contract_body_count(v),
      @pipeline_check_context.core_contract_body_count(declared),
    )
    for i in 0..<@pipeline_check_context.core_contract_root_count(v) {
      let actual = @pipeline_check_context.core_contract_root_at(v, i).unwrap()
      let expected = @pipeline_check_context.core_contract_root_at(declared, i).unwrap()
      assert_eq(actual.site, expected.site)
      assert_eq(actual.body, expected.body)
    }
    assert_true(
      physical_equal(
        @pipeline_check_context.core_contract_identity(v),
        identity,
      ),
    )
    assert_eq(@pipeline_check_context.core_contract_hash_usage(v), (234, 12))
    assert_true(stage_has_contract(v, 0, expected))
    assert_false(stage_has_contract(v, 1, expected))
    let mut roots = 0
    for i in 0..<@pipeline_check_context.core_contract_root_count(v) {
      let root = @pipeline_check_context.core_contract_root_at(v, i).unwrap()
      if root.site is StageLocalInputType(stage, index) {
        assert_eq((stage, index), (0, 0))
        assert_eq(root.body, expected)
        roots += 1
      }
    }
    assert_eq(roots, 1)
    for
      short in [
        { ..exact, max_bytes: 233, },
        { ..exact, max_nodes: 11, },
        { ..exact, max_depth: 3, },
      ] {
      assert_true(
        @pipeline_check_context.collect_core_contracts(
          identity,
          caps,
          hash_limits=Some(short),
        )
        is Err(BudgetExceeded),
      )
    }
    let work = @pipeline_check_context.core_contract_usage(v).0
    assert_true(
      @pipeline_check_context.collect_core_contracts(
        identity,
        { ..caps, max_work: work, },
        hash_limits=Some(exact),
      )
      is Ok(_),
    )
    assert_true(
      @pipeline_check_context.collect_core_contracts(
        identity,
        { ..caps, max_work: work - 1, },
        hash_limits=Some(exact),
      )
      is Err(BudgetExceeded),
    )
  }
}

///|
test "unused columns-only Local inputs retain interpretation without a fabricated row type" {
  let (identity, _, _) = prepared_identity_fixture(unknown_input=true)
  let v = @pipeline_check_context.collect_core_contracts(identity, {
    max_work: 10000000,
    max_roots: 1000,
    max_bodies: 100,
    max_edges: 100,
  }).unwrap()
  let mut inputs = 0
  let mut typed = 0
  for i in 0..<@pipeline_check_context.core_contract_root_count(v) {
    let root = @pipeline_check_context.core_contract_root_at(v, i).unwrap()
    match root.site {
      StageLocalInputRules(stage, _) => {
        assert_eq(stage, 0)
        inputs += 1
      }
      StageLocalInputType(stage, _) => {
        assert_eq(stage, 0)
        assert_eq(
          @pipeline_check_context.core_contract_cid(root.body),
          "sha256:ac3a6b9102dd5201e9a69b6a64f42066be6e64eef99cec7ee584e647bf5c9c1a",
        )
        typed += 1
      }
      _ => ()
    }
  }
  assert_eq(inputs, 2)
  assert_eq(typed, 1)
  assert_eq(@pipeline_check_context.core_contract_hash_usage(v), (234, 12))
}

///|
test "a supplied complete schema refines an unused columns-only input under its own name" {
  let (identity, _, _) = prepared_identity_fixture(
    unknown_input=true,
    schema_snapshots="[{\"output_carrier\":\"relation\",\"schema\":{\"additional_properties\":false,\"fields\":{\"id\":{\"nullable\":false,\"type\":\"number\"}},\"nullable\":false,\"type\":\"object\"},\"source_ref\":\"source:local/first/unused\",\"version\":\"actql-local-input-schema/0.1\"}]",
  )
  let caps : @pipeline_check_context.CoreContractLimits = {
    max_work: 10000000,
    max_roots: 1000,
    max_bodies: 100,
    max_edges: 100,
  }
  let exact : @snapshot.Limits = {
    max_bytes: 470,
    max_nodes: 24,
    max_depth: 4,
  }
  let v = @pipeline_check_context.collect_core_contracts(
    identity,
    caps,
    hash_limits=Some(exact),
  ).unwrap()
  let expected : @pipeline_check_context.CoreContractBody = LocalInputType(
    "sha256:2169ba2009575b4b9144a119c2546939aaf9a179e9b63019b7e2b325110edeea",
  )
  assert_true(stage_has_contract(v, 0, expected))
  assert_false(stage_has_contract(v, 1, expected))
  assert_eq(@pipeline_check_context.core_contract_hash_usage(v), (470, 24))
  for short in [{ ..exact, max_bytes: 469, }, { ..exact, max_nodes: 23, }] {
    assert_true(
      @pipeline_check_context.collect_core_contracts(
        identity,
        caps,
        hash_limits=Some(short),
      )
      is Err(BudgetExceeded),
    )
  }
}
