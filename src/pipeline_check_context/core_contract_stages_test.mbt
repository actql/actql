///|
fn stage_has_contract(
  inventory : @pipeline_check_context.CoreContractInventory,
  stage : Int32,
  expected : @pipeline_check_context.CoreContractBody,
) -> Bool {
  for
    i in 0..<@pipeline_check_context.core_contract_stage_body_count(
      inventory, stage,
    ).unwrap() {
    if @pipeline_check_context.core_contract_stage_body_at(inventory, stage, i) ==
      Some(expected) {
      return true
    }
  }
  false
}

///|
test "publication retains primitive interpretation roots for a Stage without steps" {
  let (identity, _, _) = prepared_identity_fixture(third_stage=true)
  let inventory = @pipeline_check_context.collect_core_contracts(identity, {
    max_work: 10000000,
    max_roots: 1000,
    max_bodies: 100,
    max_edges: 100,
  }).unwrap()
  let mut publications = 0
  for i in 0..<@pipeline_check_context.core_contract_root_count(inventory) {
    let root = @pipeline_check_context.core_contract_root_at(inventory, i).unwrap()
    if root.site is StagePublicationRules(stage, index) {
      assert_eq(index, 0)
      assert_true(stage >= 0 && stage < 3)
      assert_eq(root.body, AdoptedBody(@pipeline.RelaPrimitive))
      publications += 1
    }
  }
  assert_eq(publications, 3)
  assert_true(
    stage_has_contract(inventory, 2, AdoptedBody(@pipeline.RelaPrimitive)),
  )
}

///|
test "Stage contract selections retain transitive dependencies without borrowing consumer imports" {
  let (identity, _, _) = prepared_identity_fixture()
  let v = @pipeline_check_context.collect_core_contracts(identity, {
    max_work: 10000000,
    max_roots: 1000,
    max_bodies: 100,
    max_edges: 100,
  }).unwrap()
  assert_eq(@pipeline_check_context.core_contract_stage_count(v), 2)
  assert_eq(
    @pipeline_check_context.core_contract_stage_body_count(v, 0),
    Some(33),
  )
  assert_eq(
    @pipeline_check_context.core_contract_stage_body_count(v, 1),
    Some(32),
  )
  assert_true(stage_has_contract(v, 0, LocalSnapshotRules))
  assert_eq(
    @pipeline_check_context.core_contract_cid(LocalSnapshotRules),
    "sha256:2525cf415e21053e77b5fb4fc199ea47617c4ddf5f6d1938dd0463a7f84961e4",
  )
  assert_true(
    @pipeline_check_context.core_contract_cid(LocalSnapshotRules) !=
    "sha256:b6757d1d2978133784f3b3cd464fa966e432dc0caa99b6cb05d618249ef1076c",
  )
  assert_true(
    @pipeline_check_context.core_contract_cid(LocalSnapshotRules) !=
    "sha256:9cac11de7a617035c56e06a5a6cb28dbbefd0b6ba6ca613a5c700b90d6968200",
  )
  assert_true(stage_has_contract(v, 0, LocalSourceReferenceRules))
  assert_false(stage_has_contract(v, 1, LocalSnapshotRules))
  assert_false(stage_has_contract(v, 1, LocalSourceReferenceRules))
  assert_false(
    stage_has_contract(v, 0, StageSemantics(@environment.GateRequirement)),
  )
  assert_true(
    stage_has_contract(v, 1, StageSemantics(@environment.GateRequirement)),
  )
  assert_false(
    stage_has_contract(v, 0, StageSemantics(@environment.ResultImportInterface)),
  )
  assert_true(
    stage_has_contract(v, 1, StageSemantics(@environment.ResultImportInterface)),
  )
  for stage in 0..<2 {
    assert_false(stage_has_contract(v, stage, SourceResponsePolicyRules))
    assert_false(stage_has_contract(v, stage, EffectiveDataPolicyRules))
    assert_true(stage_has_contract(v, stage, CanonicalIdentityRules))
    for
      (body, cid) in [
        (
          @environment.LocalContracts,
          "sha256:a1dcd5bf20a7d6dceedd4a298b684f439101d391063ae13bb61359bd10d30621",
        ),
        (
          @environment.LocalDependencies,
          "sha256:22a2636742d270464988e350adc168af898987e83f620cba893efb091d9f49e8",
        ),
      ] {
      assert_true(stage_has_contract(v, stage, StageSemantics(body)))
      assert_eq(
        @pipeline_check_context.core_contract_cid(StageSemantics(body)),
        cid,
      )
    }
    assert_true(
      stage_has_contract(v, stage, ExpressionBody(Inherited(UnicodeData))),
    )
    assert_true(
      stage_has_contract(
        v,
        stage,
        CatalogGrammarBody(@environment.CapacityGrammarBody),
      ),
    )
    let seen : Array[String] = []
    for
      i in 0..<@pipeline_check_context.core_contract_stage_body_count(v, stage).unwrap() {
      let cid = @pipeline_check_context.core_contract_cid(
        @pipeline_check_context.core_contract_stage_body_at(v, stage, i).unwrap(),
      )
      assert_false(seen.contains(cid))
      seen.push(cid)
    }
    assert_true(
      @pipeline_check_context.core_contract_stage_body_at(
        v,
        stage,
        seen.length(),
      )
      is None,
    )
  }
  assert_eq(
    @pipeline_check_context.core_contract_cid(
      StageSemantics(@environment.GateRequirement),
    ),
    "sha256:7556fa58d35f66d498511ef31800cddda05bacdb1f4eba7d654010ee9994351d",
  )
  for invalid in [-2147483648, -1, 2, 2147483647] {
    assert_true(
      @pipeline_check_context.core_contract_stage_body_count(v, invalid) is None,
    )
    assert_true(
      @pipeline_check_context.core_contract_stage_body_at(v, invalid, 0) is None,
    )
  }
  for invalid in [-2147483648, -1, 2147483647] {
    assert_true(
      @pipeline_check_context.core_contract_stage_body_at(v, 0, invalid) is None,
    )
  }
}
