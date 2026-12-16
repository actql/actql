///|
fn manifest_test_run(template : String) -> @run_publication.PublicationContract {
  @run_publication.seal_publication_contract(
    "run_definition",
    "{\"version\":\"actql-run-definition/0.1\"," +
    "\"scope_id\":\"scope\",\"run_id\":\"run\"," +
    "\"compiled_plan_cid\":\"" +
    ordering_test_cid("1") +
    "\",\"invocation_template_cid\":\"" +
    template +
    "\",\"authorization_context_cid\":\"" +
    ordering_test_cid("2") +
    "\",\"input_artifact_set_cid\":\"" +
    ordering_test_cid("3") +
    "\",\"created_at\":\"2026-09-18T00:00:00.000Z\"," +
    "\"valid_until\":\"2026-09-18T04:00:00.000Z\"}",
    8192,
    64,
    5,
  ).unwrap()
}

///|
fn manifest_test_invocation(
  template : String,
) -> @run_publication.PublicationContract {
  @run_publication.seal_publication_contract(
    "run_invocation",
    "{\"version\":\"actql-run-invocation/0.1\"," +
    "\"invocation_template_cid\":\"" +
    template +
    "\",\"observation_set_cid\":\"" +
    ordering_test_cid("4") +
    "\"}",
    8192,
    64,
    5,
  ).unwrap()
}

///|
test "Effect-only Manifest is an exact empty inventory, not a hidden Result" {
  let template = ordering_test_cid("1")
  let run = manifest_test_run(template)
  let invocation = manifest_test_invocation(template)
  let manifest = @run_publication.issue_result_manifest(
    run,
    invocation,
    [],
    [],
    8192,
    64,
    5,
  ).unwrap()
  // Independently hashed from the fixed run/invocation bodies above, not
  // obtained from the Manifest issuer or its output.
  assert_eq(
    @run_publication.publication_contract_identity(run),
    "sha256:ba43e5152870093950a1f9429f85ef2567cece738226e7c45ab4f81560171584",
  )
  assert_eq(
    @run_publication.publication_contract_identity(invocation),
    "sha256:728611beedc6bb4daa8f225c2ccbb21e41078e8448b47fbf018d9eb56106d288",
  )
  assert_eq(
    @run_publication.publication_contract_identity(manifest),
    "sha256:316b1059d931be7a41fd71f622fdd314d402f41051a195dcfe4f43b306941523",
  )
  let expected_wire =
    #|{"invocation_cid":"sha256:728611beedc6bb4daa8f225c2ccbb21e41078e8448b47fbf018d9eb56106d288","result_manifest_cid":"sha256:316b1059d931be7a41fd71f622fdd314d402f41051a195dcfe4f43b306941523","results":{},"run_definition_cid":"sha256:ba43e5152870093950a1f9429f85ef2567cece738226e7c45ab4f81560171584","version":"actql-result-manifest/0.1"}
  assert_eq(@run_publication.publication_contract_json(manifest), expected_wire)
  assert_eq(
    @run_publication.validate_run_publication_chain(
      run,
      invocation,
      [],
      [],
      manifest,
      8192,
      64,
      5,
    ),
    Ok(()),
  )
  let definition = @run_publication.result_definition_contract(
    @run_publication.prepare_result_definition(ordering_test_cid("2"), "hidden").unwrap(),
  )
  assert_true(
    @run_publication.issue_result_manifest(
      run,
      invocation,
      [definition],
      [],
      8192,
      64,
      5,
    )
    is Err(ManifestIssuanceInventoryMismatch),
  )
  assert_true(
    @run_publication.validate_run_publication_chain(
      run,
      invocation,
      [definition],
      [],
      manifest,
      8192,
      64,
      5,
    )
    is Err(_),
  )
}

///|
fn manifest_test_retention(
  policy : String,
  available_until~ : String = "2026-09-18T01:00:00.000Z",
  metadata_delete_by~ : String = "2026-09-18T04:00:00.000Z",
) -> @run_publication.PublicationContract {
  @run_publication.seal_publication_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\"," +
    "\"retention_contract_cid\":\"" +
    ordering_test_cid("5") +
    "\",\"effective_data_policy_cid\":\"" +
    policy +
    "\",\"available_until\":\"" +
    available_until +
    "\"," +
    "\"delete_by\":\"2026-09-18T02:00:00.000Z\"," +
    "\"extension_ceiling_at\":\"2026-09-18T03:00:00.000Z\"," +
    "\"metadata_retention_policy_cid\":\"" +
    ordering_test_cid("6") +
    "\",\"metadata_delete_by\":\"" +
    metadata_delete_by +
    "\",\"clock_contract_cid\":\"" +
    ordering_test_cid("7") +
    "\"}",
    8192,
    64,
    5,
  ).unwrap()
}

///|
fn manifest_test_result(
  name : String,
  logical : String,
  invocation : @run_publication.PublicationContract,
  retention : @run_publication.PublicationContract,
  policy : String,
) -> (
  @run_publication.PublicationContract,
  @run_publication.ResultOrderingEvidence,
  @run_publication.PublicationContract,
) {
  let definition = @run_publication.result_definition_contract(
    @run_publication.prepare_result_definition(ordering_test_cid("8"), name).unwrap(),
  )
  let evidence = @run_publication.issue_result_occurrence_evidence(
    definition,
    ordering_test_cid("9"),
    logical,
    ordering_test_cid("a"),
    [],
    ordering_test_cid("b"),
    policy,
    "actql-common-host",
    ordering_test_cid("c"),
    16384,
    128,
    8,
  ).unwrap()
  let artifact = @run_publication.issue_complete_result_artifact(
    definition, invocation, evidence, retention, 2, 32768, 256, 8,
  ).unwrap()
  (definition, evidence, artifact)
}

///|
test "Result Manifest issuer fixes every declared Result in name order" {
  let template = ordering_test_cid("d")
  let run = manifest_test_run(template)
  let invocation = manifest_test_invocation(template)
  let policy = ordering_test_cid("e")
  let retention = manifest_test_retention(policy)
  let (zeta_definition, zeta_evidence, zeta_artifact) = manifest_test_result(
    "zeta",
    ordering_test_cid("f"),
    invocation,
    retention,
    policy,
  )
  let (answer_definition, answer_evidence, answer_artifact) = manifest_test_result(
    "answer",
    ordering_test_cid("0"),
    invocation,
    retention,
    policy,
  )
  let manifest = @run_publication.issue_result_manifest(
    run,
    invocation,
    [zeta_definition, answer_definition],
    [zeta_artifact, answer_artifact],
    65536,
    1024,
    12,
  ).unwrap()
  let expected = "{\"invocation_cid\":\"" +
    @run_publication.publication_contract_identity(invocation) +
    "\",\"result_manifest_cid\":\"" +
    @run_publication.publication_contract_identity(manifest) +
    "\",\"results\":{\"answer\":" +
    @run_publication.publication_contract_json(answer_artifact) +
    ",\"zeta\":" +
    @run_publication.publication_contract_json(zeta_artifact) +
    "},\"run_definition_cid\":\"" +
    @run_publication.publication_contract_identity(run) +
    "\",\"version\":\"actql-result-manifest/0.1\"}"
  assert_eq(@run_publication.publication_contract_json(manifest), expected)
  assert_eq(
    @run_publication.validate_result_evidence_set(
      [zeta_definition, answer_definition],
      [zeta_artifact, answer_artifact],
      [
        @run_publication.result_ordering_derivation_contract(zeta_evidence),
        @run_publication.result_ordering_derivation_contract(answer_evidence),
      ],
      [
        @run_publication.result_ordering_evidence_contract(zeta_evidence),
        @run_publication.result_ordering_evidence_contract(answer_evidence),
      ],
      [retention],
    ),
    Ok(()),
  )
}

///|
test "Result Manifest issuer rejects incomplete or foreign inventories" {
  let template = ordering_test_cid("d")
  let run = manifest_test_run(template)
  let invocation = manifest_test_invocation(template)
  let policy = ordering_test_cid("e")
  let retention = manifest_test_retention(policy)
  let (first_definition, _, first_artifact) = manifest_test_result(
    "first",
    ordering_test_cid("f"),
    invocation,
    retention,
    policy,
  )
  let (second_definition, _, second_artifact) = manifest_test_result(
    "second",
    ordering_test_cid("0"),
    invocation,
    retention,
    policy,
  )
  assert_true(
    @run_publication.issue_result_manifest(
      run,
      invocation,
      [first_definition, second_definition],
      [first_artifact],
      65536,
      1024,
      12,
    )
    is Err(ManifestIssuanceInventoryMismatch),
  )
  assert_true(
    @run_publication.issue_result_manifest(
      run,
      invocation,
      [first_definition, second_definition],
      [first_artifact, first_artifact],
      65536,
      1024,
      12,
    )
    is Err(ManifestIssuanceInventoryMismatch),
  )
  let foreign_invocation = manifest_test_invocation(ordering_test_cid("c"))
  assert_true(
    @run_publication.issue_result_manifest(
      run,
      foreign_invocation,
      [first_definition, second_definition],
      [first_artifact, second_artifact],
      65536,
      1024,
      12,
    )
    is Err(ManifestIssuanceChain(ChainInvocationTemplateMismatch)),
  )
}
