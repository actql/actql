///|
test "saved Capture hands the exact admitted dependency evidence to Effect restoration" {
  let chain = captured_run_test_chain()
  let captured = final_test_captured(chain)
  let prepared = @run_publication.prepare_saved_captured_effect_run(
    captured, 65536, 4096, 32,
  ).unwrap()
  assert_true(
    physical_equal(
      @run_publication.prepared_captured_effect_run_contract(prepared),
      captured,
    ),
  )
  assert_eq(
    @run_publication.captured_effect_dependency_inventory_json(
      @run_publication.prepared_captured_effect_run_inventory(prepared),
    ),
    "[]",
  )
  let preview = final_test_preview(chain)
  let restore = captured => {
    @run_publication.admit_retained_effectful_computation(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      captured,
      preview,
      65536,
      4096,
      32,
      prepared=Some(prepared),
    )
  }
  assert_true(restore(captured) is Ok(_))
  let store_authority = @run_publication.publication_contract_identity(
    chain.run,
  )
  let bind = (capture, proof) => {
    @run_publication.prepare_effect_capture_holding_binding(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      chain.manifest,
      chain.receipt,
      capture,
      preview,
      store_authority,
      65536,
      4096,
      32,
      prepared=proof,
    )
  }
  let admitted_holding = bind(captured, Some(prepared)).unwrap()
  let wire_holding = bind(captured, None).unwrap()
  assert_eq(
    @run_publication.effect_capture_holding_identity(admitted_holding),
    @run_publication.effect_capture_holding_identity(wire_holding),
  )
  assert_true(
    physical_equal(
      @run_publication.effect_capture_holding_contract(admitted_holding),
      captured,
    ),
  )
  assert_true(
    bind(final_test_captured(chain), Some(prepared))
    is Err(EvidenceInventoryMismatch(_)),
  )
  assert_true(
    restore(final_test_captured(chain)) is Err(EvidenceInventoryMismatch(_)),
  )
  assert_true(
    @run_publication.prepare_saved_captured_effect_run(
      chain.receipt,
      65536,
      4096,
      32,
    )
    is Err(InvalidBody),
  )
}

///|
test "prepared dependency inventory retains exact nonempty root DATA without caller array aliases" {
  // Independent canonical empty acquisition-scope vector.
  let cid = "sha256:58aca71c9645edf63bfebadb8d0717cccebbc1a7092ad6f12ee9192304401bc3"
  let wire = "{\"self_cid\":\"" +
    cid +
    "\",\"sources\":[],\"version\":\"actql-acquisition-scope/0.1\"}"
  let body = @run_publication.admit_publication_effect_dependency_body(
    "acquisition_scope", wire, 8192, 1000, 32,
  ).unwrap()
  let roots = [body]
  let prepared = @run_publication.prepare_captured_effect_dependency_inventory(
    [body],
    roots,
    1000,
    32,
    _ => true,
  ).unwrap()
  let legacy = @run_publication.issue_captured_effect_dependency_inventory(
    [body],
    roots,
    {
      max_entries: 1,
      max_total_bytes: 8192,
      max_depth: 64,
      max_references: 65536,
    },
    1000,
    32,
  ).unwrap()
  roots.clear()
  let funded = @run_publication.issue_prepared_captured_effect_dependency_inventory(
    prepared,
    _ => true,
  ).unwrap()
  for inventory in [legacy, funded] {
    assert_true(
      @run_publication.captured_effect_dependency_inventory_matches_roots(
        inventory,
        [body],
      ),
    )
    assert_false(
      @run_publication.captured_effect_dependency_inventory_matches_roots(
        inventory,
        [],
      ),
    )
    assert_false(
      @run_publication.captured_effect_dependency_inventory_matches_roots(
        inventory,
        [body],
        work=Some(_ => false),
      ),
    )
  }
}

///|
test "aligned prepared inventory rechecks the closure when an original Source selects no root" {
  let chain = captured_run_test_chain()
  let preview = final_test_preview(chain)
  let source = final_test_local_source(chain, final_test_source(chain, preview))
  let cid = "sha256:58aca71c9645edf63bfebadb8d0717cccebbc1a7092ad6f12ee9192304401bc3"
  let wire = "{\"self_cid\":\"" +
    cid +
    "\",\"sources\":[],\"version\":\"actql-acquisition-scope/0.1\"}"
  let body = @run_publication.admit_publication_effect_dependency_body(
    "acquisition_scope", wire, 8192, 1000, 32,
  ).unwrap()
  let prepared = @run_publication.prepare_captured_effect_dependency_inventory(
    [body],
    [body],
    1000,
    32,
    _ => true,
  ).unwrap()
  let issued = @run_publication.issue_prepared_captured_effect_dependency_inventory(
    prepared,
    _ => true,
  ).unwrap()
  let legacy = @run_publication.admit_captured_effect_source_dependencies(
    [source],
    @run_publication.captured_effect_dependency_inventory_json(issued),
    8192,
    1000,
    32,
  )
  assert_true(legacy is Err(UnusedDependency))
  assert_true(
    @run_publication.bind_aligned_prepared_effect_dependency_sources(
      prepared,
      [source],
      8192,
      1000,
      32,
    )
    is Err(UnusedDependency),
  )
}
