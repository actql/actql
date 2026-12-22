///|
fn ordering_test_cid(digit : String) -> String {
  "sha256:" + digit.repeat(64)
}

///|
fn ordering_test_definition() -> @run_publication.PublicationContract {
  @run_publication.result_definition_contract(
    @run_publication.prepare_result_definition(ordering_test_cid("1"), "result").unwrap(),
  )
}

///|
fn ordering_test_derivation(
  definition : @run_publication.PublicationContract,
  logical : String,
  schema : String,
  policy : String,
) -> @run_publication.PublicationContract {
  @run_publication.seal_publication_contract(
    "derivation_evidence",
    "{\"version\":\"actql-acquisition-derivation-evidence/0.1\"," +
    "\"producer_contract_cid\":\"" +
    @run_publication.publication_contract_identity(definition) +
    "\",\"computation_contract_cid\":\"" +
    ordering_test_cid("2") +
    "\",\"input_relation_cids\":[],\"logical_value_cid\":\"" +
    logical +
    "\",\"relation_schema_cid\":\"" +
    schema +
    "\",\"scope_cid\":\"" +
    ordering_test_cid("5") +
    "\",\"effective_data_policy_cid\":\"" +
    policy +
    "\",\"ordering\":{\"kind\":\"occurrence\",\"terms\":[]}," +
    "\"issuer_id\":\"common-host\",\"authority_scope_cid\":\"" +
    ordering_test_cid("6") +
    "\"}",
    8192,
    64,
    5,
  ).unwrap()
}

///|
fn ordering_test_ordering(
  definition : @run_publication.PublicationContract,
  derivation : @run_publication.PublicationContract,
) -> @run_publication.PublicationContract {
  @run_publication.seal_publication_contract(
    "ordering_evidence",
    "{\"version\":\"actql-acquisition-ordering/0.1\"," +
    "\"producer_contract_cid\":\"" +
    @run_publication.publication_contract_identity(definition) +
    "\",\"kind\":\"occurrence\",\"terms\":[]," +
    "\"witness_evidence\":[{\"kind\":\"derivation\",\"cid\":\"" +
    @run_publication.publication_contract_identity(derivation) +
    "\"}]}",
    8192,
    64,
    5,
  ).unwrap()
}

///|
test "Result ordering requires its exact admitted derivation witness" {
  let definition = ordering_test_definition()
  let logical = ordering_test_cid("3")
  let schema = ordering_test_cid("4")
  let policy = ordering_test_cid("7")
  let derivation = ordering_test_derivation(definition, logical, schema, policy)
  let ordering = ordering_test_ordering(definition, derivation)
  let evidence = @run_publication.validate_result_occurrence_ordering_evidence(
    definition, derivation, ordering, logical, schema, policy,
  ).unwrap()
  let producer = @run_publication.publication_contract_identity(definition)
  assert_true(
    @run_publication.result_ordering_evidence_matches_output(
      evidence, producer, logical, schema,
    ),
  )
  assert_false(
    @run_publication.result_ordering_evidence_matches_output(
      evidence,
      ordering_test_cid("0"),
      logical,
      schema,
    ),
  )
  assert_false(
    @run_publication.result_ordering_evidence_matches_output(
      evidence,
      producer,
      ordering_test_cid("8"),
      schema,
    ),
  )
  assert_false(
    @run_publication.result_ordering_evidence_matches_output(
      evidence,
      producer,
      logical,
      ordering_test_cid("8"),
    ),
  )
  assert_eq(
    @run_publication.result_ordering_evidence_cid(evidence),
    @run_publication.publication_contract_identity(ordering),
  )
  assert_eq(
    @run_publication.result_ordering_derivation_cid(evidence),
    @run_publication.publication_contract_identity(derivation),
  )
  assert_true(
    @run_publication.validate_result_occurrence_ordering_evidence(
      definition,
      derivation,
      ordering,
      ordering_test_cid("8"),
      schema,
      policy,
    )
    is Err(LogicalValueMismatch),
  )
  let retention = @run_publication.seal_publication_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\"," +
    "\"retention_contract_cid\":\"" +
    ordering_test_cid("8") +
    "\",\"effective_data_policy_cid\":\"" +
    policy +
    "\",\"available_until\":\"2026-09-18T01:00:00.000Z\"," +
    "\"delete_by\":\"2026-09-18T02:00:00.000Z\"," +
    "\"extension_ceiling_at\":\"2026-09-18T03:00:00.000Z\"," +
    "\"metadata_retention_policy_cid\":\"" +
    ordering_test_cid("9") +
    "\",\"metadata_delete_by\":\"2026-09-18T04:00:00.000Z" +
    "\",\"clock_contract_cid\":\"" +
    ordering_test_cid("a") +
    "\"}",
    8192,
    64,
    5,
  ).unwrap()
  let artifact = @run_publication.seal_publication_contract(
    "result_artifact",
    "{\"version\":\"actql-result-artifact/0.1\"," +
    "\"result_definition_cid\":\"" +
    @run_publication.publication_contract_identity(definition) +
    "\",\"invocation_cid\":\"" +
    ordering_test_cid("b") +
    "\",\"logical_result_cid\":\"" +
    logical +
    "\",\"result_schema_cid\":\"" +
    schema +
    "\",\"ordering_evidence_cid\":\"" +
    @run_publication.result_ordering_evidence_cid(evidence) +
    "\",\"actual_row_count\":2,\"actual_completeness\":\"complete\"," +
    "\"effective_data_policy_cid\":\"" +
    policy +
    "\",\"effective_retention_policy_cid\":\"" +
    @run_publication.publication_contract_identity(retention) +
    "\",\"provenance_evidence_cids\":[\"" +
    @run_publication.result_ordering_derivation_cid(evidence) +
    "\"]}",
    16384,
    128,
    5,
  ).unwrap()
  assert_eq(
    @run_publication.validate_result_artifact_evidence(
      definition, artifact, evidence, retention,
    ),
    Ok(()),
  )
  assert_eq(
    @run_publication.validate_result_evidence_set(
      [definition],
      [artifact],
      [@run_publication.result_ordering_derivation_contract(evidence)],
      [@run_publication.result_ordering_evidence_contract(evidence)],
      [retention],
    ),
    Ok(()),
  )
  let second_definition = @run_publication.result_definition_contract(
    @run_publication.prepare_result_definition(ordering_test_cid("1"), "second").unwrap(),
  )
  let second_derivation = ordering_test_derivation(
    second_definition,
    ordering_test_cid("c"),
    schema,
    policy,
  )
  let second_ordering = ordering_test_ordering(
    second_definition, second_derivation,
  )
  let second_artifact = @run_publication.seal_publication_contract(
    "result_artifact",
    "{\"version\":\"actql-result-artifact/0.1\"," +
    "\"result_definition_cid\":\"" +
    @run_publication.publication_contract_identity(second_definition) +
    "\",\"invocation_cid\":\"" +
    ordering_test_cid("b") +
    "\",\"logical_result_cid\":\"" +
    ordering_test_cid("c") +
    "\",\"result_schema_cid\":\"" +
    schema +
    "\",\"ordering_evidence_cid\":\"" +
    @run_publication.publication_contract_identity(second_ordering) +
    "\",\"actual_row_count\":1,\"actual_completeness\":\"complete\"," +
    "\"effective_data_policy_cid\":\"" +
    policy +
    "\",\"effective_retention_policy_cid\":\"" +
    @run_publication.publication_contract_identity(retention) +
    "\",\"provenance_evidence_cids\":[\"" +
    @run_publication.publication_contract_identity(second_derivation) +
    "\"]}",
    16384,
    128,
    5,
  ).unwrap()
  assert_eq(
    @run_publication.validate_result_evidence_set(
      [definition, second_definition],
      [artifact, second_artifact],
      [
        @run_publication.result_ordering_derivation_contract(evidence),
        second_derivation,
      ],
      [
        @run_publication.result_ordering_evidence_contract(evidence),
        second_ordering,
      ],
      [retention],
    ),
    Ok(()),
  )
  assert_true(
    @run_publication.validate_result_evidence_set(
      [definition, second_definition],
      [artifact, second_artifact],
      [
        @run_publication.result_ordering_derivation_contract(evidence),
        second_derivation,
      ],
      [
        @run_publication.result_ordering_evidence_contract(evidence),
        second_ordering,
      ],
      [retention, retention],
    )
    is Err(ResultEvidenceDuplicate),
  )
  assert_true(
    @run_publication.validate_result_evidence_set(
      [definition],
      [artifact],
      [],
      [@run_publication.result_ordering_evidence_contract(evidence)],
      [retention],
    )
    is Err(ResultEvidenceCount),
  )
}

///|
test "ordering contracts reject unsupported or noncanonical witnesses" {
  assert_true(
    @run_publication.seal_publication_contract(
      "ordering_evidence",
      "{\"version\":\"actql-acquisition-ordering/0.1\"," +
      "\"producer_contract_cid\":\"" +
      ordering_test_cid("1") +
      "\",\"kind\":\"occurrence\",\"terms\":[{" +
      "\"field\":\"id\",\"dir\":\"asc\",\"nulls\":\"last\"}]," +
      "\"witness_evidence\":[{\"kind\":\"derivation\",\"cid\":\"" +
      ordering_test_cid("2") +
      "\"}]}",
      8192,
      64,
      5,
    )
    is Err(ConditionalField("terms")),
  )
  assert_true(
    @run_publication.seal_publication_contract(
      "ordering_evidence",
      "{\"version\":\"actql-acquisition-ordering/0.1\"," +
      "\"producer_contract_cid\":\"" +
      ordering_test_cid("1") +
      "\",\"kind\":\"occurrence\",\"terms\":[]," +
      "\"witness_evidence\":[" +
      "{\"kind\":\"source\",\"cid\":\"" +
      ordering_test_cid("3") +
      "\"},{\"kind\":\"derivation\",\"cid\":\"" +
      ordering_test_cid("2") +
      "\"}]}",
      8192,
      64,
      5,
    )
    is Err(InvalidField("witness_evidence")),
  )
}
