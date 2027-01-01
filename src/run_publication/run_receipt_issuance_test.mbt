///|
test "Effect-only computation Receipt retains an exact empty public Manifest" {
  let program = ordering_test_cid("8")
  let template = receipt_test_template(program)
  let admission = receipt_test_admission(template, program)
  let run = @run_publication.issue_run_definition(
    admission,
    "scope",
    "run",
    ordering_test_cid("0"),
    "2026-09-18T00:00:00.000Z",
    "2026-09-18T04:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let observation = receipt_test_observation(template)
  let invocation = @run_publication.issue_run_invocation_from_originals(
    template,
    observation,
    @run_publication.NoModelSlots,
    @run_publication.NoContentGenerations,
    65536,
    4096,
    32,
  ).unwrap()
  let manifest = @run_publication.issue_result_manifest(
    run,
    invocation,
    [],
    [],
    65536,
    4096,
    32,
  ).unwrap()
  let outcome = @run_publication.issue_effect_free_run_receipt(
    admission,
    run,
    invocation,
    observation,
    [],
    [],
    manifest,
    receipt_test_journal(),
    [],
    [],
    [],
    [],
    [],
    65536,
    4096,
    32,
  )
  let receipt = match outcome {
    Ok(value) => value
    Err(issue) => {
      debug_inspect(issue, content="No receipt issuance failure")
      fail("Receipt issuance failed")
    }
  }
  assert_true(
    @run_publication.publication_contract_json(receipt).contains(
      "\"result_artifacts\":{}",
    ),
  )
}

///|
fn receipt_test_template(program : String) -> @run_publication.RunEvidenceValue {
  @run_publication.seal_run_evidence_value(
    "bound_invocation_template",
    "{\"version\":\"actql-bound-invocation-template/0.1\"," +
    "\"program_definition_cid\":\"" +
    program +
    "\",\"parameter_values_cid\":\"" +
    ordering_test_cid("2") +
    "\",\"invocation_bindings_cid\":\"" +
    ordering_test_cid("3") +
    "\",\"check_environment_cid\":\"" +
    ordering_test_cid("4") +
    "\",\"grammar_manifest_cid\":\"" +
    ordering_test_cid("5") +
    "\",\"required_profile_contracts\":[]," +
    "\"barrier_contract_manifest_cid\":\"" +
    ordering_test_cid("6") +
    "\",\"source_evidence\":\"unbound\"}",
    65536,
    1024,
    12,
  ).unwrap()
}

///|
fn receipt_test_admission(
  template : @run_publication.RunEvidenceValue,
  program : String,
) -> @run_publication.RunPublicationAdmission {
  let plan = admission_test_plan(program)
  let prepared = @run_publication.seal_run_evidence_value(
    "prepared_invocation",
    "{\"version\":\"actql-prepared-invocation/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @run_publication.run_evidence_value_identity(template) +
    "\",\"compiled_plan_cid\":\"" +
    @run_publication.publication_contract_identity(plan) +
    "\",\"execution_context_cid\":\"" +
    ordering_test_cid("2") +
    "\",\"host_policy_cid\":\"" +
    ordering_test_cid("3") +
    "\",\"policy_decision\":\"allow\"," +
    "\"expires_at\":\"2026-09-18T05:00:00.000Z\"}",
    65536,
    1024,
    12,
  ).unwrap()
  let authorization = @run_publication.seal_run_evidence_value(
    "run_authorization",
    "{\"version\":\"actql-run-authorization/0.1\"," +
    "\"prepared_invocation_cid\":\"" +
    @run_publication.run_evidence_value_identity(prepared) +
    "\",\"execution_context_cid\":\"" +
    ordering_test_cid("2") +
    "\",\"host_policy_cid\":\"" +
    ordering_test_cid("3") +
    "\",\"decision\":\"allowed\"}",
    65536,
    1024,
    12,
  ).unwrap()
  @run_publication.admit_run_publication(
    template, prepared, authorization, plan,
  ).unwrap()
}

///|
fn receipt_test_observation(
  template : @run_publication.RunEvidenceValue,
) -> @run_publication.RunEvidenceValue {
  @run_publication.seal_run_evidence_value(
    "observation_set",
    "{\"version\":\"actql-observation-set/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @run_publication.run_evidence_value_identity(template) +
    "\",\"source_evidence_cids\":[]," +
    "\"captured_input_artifact_cids\":[]," +
    "\"consistency\":\"no_external_sources\"," +
    "\"capture_started_at\":null,\"capture_completed_at\":null," +
    "\"replayability\":{\"materialized\":false," +
    "\"availability_evidence_cids\":[]}," +
    "\"data_policy_cid\":\"" +
    ordering_test_cid("e") +
    "\"}",
    65536,
    1024,
    12,
  ).unwrap()
}

///|
fn receipt_test_journal() -> @run_publication.RunEvidenceValue {
  @run_publication.seal_run_evidence_value(
    "normalization_journal",
    "{\"version\":\"actql-normalization-journal/0.1\"," +
    "\"rule_catalog_cid\":\"" +
    ordering_test_cid("d") +
    "\",\"entries\":[]}",
    65536,
    1024,
    12,
  ).unwrap()
}

///|
fn receipt_test_model_evidence(
  artifact : @run_publication.PublicationContract,
) -> @run_publication.RunEvidenceValue {
  @run_publication.seal_run_evidence_value(
    "model_invocation_evidence",
    "{\"version\":\"actql-model-invocation-evidence/0.1\"," +
    "\"model_task_contract_cid\":\"" +
    ordering_test_cid("0") +
    "\",\"semantic_request_cid\":\"" +
    ordering_test_cid("1") +
    "\",\"model_call_slot_cid\":\"" +
    ordering_test_cid("2") +
    "\",\"input_result_artifact_cid\":\"" +
    @run_publication.publication_contract_identity(artifact) +
    "\",\"input_row_identity_cid\":\"" +
    ordering_test_cid("3") +
    "\",\"input_row_identity\":\"row-1\"," +
    "\"authored_model_selector\":\"primary\"," +
    "\"provider_reported_model_id\":\"model-1\"," +
    "\"provider_request_id\":\"request-1\",\"attempt\":1," +
    "\"structured_response_artifact_cid\":\"" +
    ordering_test_cid("4") +
    "\",\"validated_structured_output_cid\":\"" +
    ordering_test_cid("5") +
    "\",\"input_tokens\":1,\"output_tokens\":1," +
    "\"finish_reason\":\"stop\"," +
    "\"observed_at\":\"2026-09-18T00:00:00.000Z\"}",
    65536,
    1024,
    12,
  ).unwrap()
}

///|
test "Run Receipt issuer embeds exact admitted evidence and Result inventory" {
  let program = ordering_test_cid("8")
  let template = receipt_test_template(program)
  let admission = receipt_test_admission(template, program)
  let run = @run_publication.issue_run_definition(
    admission,
    "scope",
    "run",
    ordering_test_cid("0"),
    "2026-09-18T00:00:00.000Z",
    "2026-09-18T04:00:00.000Z",
    65536,
    1024,
    12,
  ).unwrap()
  let observation = receipt_test_observation(template)
  let invocation = @run_publication.issue_run_invocation_from_originals(
    template,
    observation,
    @run_publication.NoModelSlots,
    @run_publication.NoContentGenerations,
    65536,
    1024,
    12,
  ).unwrap()
  let policy = ordering_test_cid("e")
  let retention = manifest_test_retention(policy)
  let (definition, evidence, artifact) = manifest_test_result(
    "answer",
    ordering_test_cid("f"),
    invocation,
    retention,
    policy,
  )
  let manifest = @run_publication.issue_result_manifest(
    run,
    invocation,
    [definition],
    [artifact],
    65536,
    1024,
    12,
  ).unwrap()
  let receipt = @run_publication.issue_effect_free_run_receipt(
    admission,
    run,
    invocation,
    observation,
    [definition],
    [artifact],
    manifest,
    receipt_test_journal(),
    ["program"],
    ["c".repeat(64)],
    [],
    [],
    [],
    65536,
    1024,
    12,
  ).unwrap()
  for refusal in [0, 1, 2] {
    let called : Array[Int32] = []
    let mut slots = -1L
    let mut geometry : (Int32, Int32, Int32)? = None
    let sources : Array[@run_publication.RunEvidenceValue] = []
    let unrelated = receipt_test_journal()
    let funded = @run_publication.issue_effect_free_run_receipt(
      admission,
      run,
      invocation,
      observation,
      [definition],
      [artifact],
      manifest,
      receipt_test_journal(),
      ["program"],
      ["c".repeat(64)],
      sources,
      [],
      [],
      65536,
      1024,
      12,
      funding=Some(
        (
          count => {
            slots = count
            called.push(1)
            refusal != 1
          },
          (bytes, nodes, depth, _, _) => {
            geometry = Some((bytes, nodes, depth))
            called.push(2)
            sources.push(unrelated)
            refusal != 2
          },
        ),
      ),
    )
    assert_true(slots >= 4L)
    assert_eq(called, if refusal == 1 { [1] } else { [1, 2] })
    if refusal == 0 {
      let value = funded.unwrap()
      let (bytes, nodes, depth) = geometry.unwrap()
      assert_eq(
        @run_publication.publication_contract_wire_usage(value),
        Some((bytes + 97, nodes + 1, depth)),
      )
      assert_eq(
        @run_publication.publication_contract_identity(value),
        @run_publication.publication_contract_identity(receipt),
      )
      assert_eq(
        @run_publication.publication_contract_json(value),
        @run_publication.publication_contract_json(receipt),
      )
    } else {
      assert_true(funded is Err(ReceiptIssuanceEncoding))
    }
  }
  let wire = @run_publication.publication_contract_json(receipt)
  assert_true(wire.contains("\"version\":\"actql-run-receipt/0.1\""))
  assert_true(
    wire.contains(
      "\"result_manifest_cid\":\"" +
      @run_publication.publication_contract_identity(manifest) +
      "\"",
    ),
  )
  assert_true(
    wire.contains(
      "\"artifact_derivation_evidence_cids\":[\"" +
      @run_publication.publication_contract_identity(
        @run_publication.result_ordering_derivation_contract(evidence),
      ) +
      "\"]",
    ),
  )
}

///|
test "Run Receipt final Effect references are all present or all absent" {
  let chain = captured_run_test_chain()
  let original = @run_publication.publication_contract_json(chain.receipt)
  let body = @json.object_without_field(
    captured_test_value(original),
    "receipt_identity_cid",
  ).unwrap()
  let base = captured_test_wire(body)
  let preview = "\"effect_preview_cid\":\"" + ordering_test_cid("1") + "\","
  let applied = "\"effect_set_apply_receipt_cid\":\"" +
    ordering_test_cid("2") +
    "\","
  let captured = "\"captured_run_cid\":\"" + ordering_test_cid("3") + "\","
  for
    prefix in [
      preview,
      applied,
      captured,
      preview + applied,
      preview + captured,
      applied + captured,
    ] {
    let incomplete = base.replace(
      old="{\"aoa_ir_version\":",
      new="{" + prefix + "\"aoa_ir_version\":",
    )
    assert_true(
      @run_publication.seal_publication_contract(
        "run_receipt", incomplete, 65536, 4096, 32,
      )
      is Err(_),
    )
  }
  let final_body = base.replace(
    old="{\"aoa_ir_version\":",
    new="{" + preview + applied + captured + "\"aoa_ir_version\":",
  )
  let final_receipt = @run_publication.seal_publication_contract(
    "run_receipt", final_body, 65536, 4096, 32,
  ).unwrap()
  assert_true(
    @run_publication.publication_contract_identity(final_receipt) !=
    @run_publication.publication_contract_identity(chain.receipt),
  )
  assert_true(
    @run_publication.publication_contract_json(final_receipt).contains(
      ordering_test_cid("3"),
    ),
  )
}

///|
test "Run Receipt issuer rejects a foreign captured ObservationSet" {
  let program = ordering_test_cid("8")
  let template = receipt_test_template(program)
  let admission = receipt_test_admission(template, program)
  let run = @run_publication.issue_run_definition(
    admission,
    "scope",
    "run",
    ordering_test_cid("0"),
    "2026-09-18T00:00:00.000Z",
    "2026-09-18T04:00:00.000Z",
    65536,
    1024,
    12,
  ).unwrap()
  let observation = receipt_test_observation(template)
  let invocation = @run_publication.issue_run_invocation_from_originals(
    template,
    observation,
    @run_publication.NoModelSlots,
    @run_publication.NoContentGenerations,
    65536,
    1024,
    12,
  ).unwrap()
  let retention = manifest_test_retention(ordering_test_cid("e"))
  let (definition, _, artifact) = manifest_test_result(
    "answer",
    ordering_test_cid("f"),
    invocation,
    retention,
    ordering_test_cid("e"),
  )
  let manifest = @run_publication.issue_result_manifest(
    run,
    invocation,
    [definition],
    [artifact],
    65536,
    1024,
    12,
  ).unwrap()
  let foreign = receipt_test_observation(
    receipt_test_template(ordering_test_cid("9")),
  )
  assert_true(
    @run_publication.issue_effect_free_run_receipt(
      admission,
      run,
      invocation,
      foreign,
      [definition],
      [artifact],
      manifest,
      receipt_test_journal(),
      [],
      [],
      [],
      [],
      [],
      65536,
      1024,
      12,
    )
    is Err(ReceiptIssuanceReferenceMismatch("invocation")),
  )
}

///|
test "a listing Receipt embeds sealed Source evidence within the adopted record extent" {
  let program = ordering_test_cid("8")
  let template = receipt_test_template(program)
  let admission = receipt_test_admission(template, program)
  let run = @run_publication.issue_run_definition(
    admission,
    "scope",
    "listed-run",
    ordering_test_cid("0"),
    "2026-09-18T00:00:00.000Z",
    "2026-09-18T04:00:00.000Z",
    65536,
    8192,
    64,
  ).unwrap()
  let policy = ordering_test_cid("e")
  let source_contract = ordering_test_cid("a")
  let input = @run_publication.seal_run_evidence_value(
    "source_input_logical",
    "{\"completeness\":\"complete\",\"logical_relation_cid\":\"" +
    ordering_test_cid("1") +
    "\",\"ordering_evidence\":{\"keys\":[],\"stable\":false},\"relation_schema_cid\":\"" +
    ordering_test_cid("2") +
    "\",\"source_contract_cid\":\"" +
    source_contract +
    "\",\"version\":\"actql-source-input-logical/0.1\"}",
    4096,
    128,
    16,
  ).unwrap()
  let reports : Array[@run_publication.CompletedFileListingReportRow] = Array::makei(
    256,
    index => {
      let suffix = index.to_string()
      {
        row_ordinal: index,
        resource_ref_cid: "sha256:" + "0".repeat(64 - suffix.length()) + suffix,
        version: Some(ordering_test_cid("4")),
        reported_media_type: Some("text/csv"),
        media_type: Some("text/csv"),
      }
    },
  )
  let source = @run_publication.seal_completed_file_listing_observation(
    {
      input,
      source_ref: "connector://local/files#records",
      source_contract_cid: source_contract,
      schema_evidence_cid: ordering_test_cid("2"),
      capability_evidence_cid: ordering_test_cid("5"),
      authority_scope_cid: ordering_test_cid("6"),
      source_data_policy_cid: policy,
      data_classification: "internal",
      source_view_contract_cid: ordering_test_cid("7"),
      observed_at: "2026-09-18T00:00:01.000Z",
      snapshot_ref: ordering_test_cid("9"),
    },
    reports.length(),
    reports,
    max_bytes=1048576,
  ).unwrap()
  let source_cid = @run_publication.run_evidence_value_identity(source)
  let observation = @run_publication.seal_run_evidence_value(
    "observation_set",
    "{\"version\":\"actql-observation-set/0.1\",\"invocation_template_cid\":\"" +
    @run_publication.run_evidence_value_identity(template) +
    "\",\"source_evidence_cids\":[\"" +
    source_cid +
    "\"],\"captured_input_artifact_cids\":[],\"consistency\":\"independent_snapshots\"," +
    "\"capture_started_at\":\"2026-09-18T00:00:00.000Z\"," +
    "\"capture_completed_at\":\"2026-09-18T00:00:01.000Z\"," +
    "\"replayability\":{\"materialized\":false,\"availability_evidence_cids\":[]}," +
    "\"data_policy_cid\":\"" +
    policy +
    "\"}",
    65536,
    8192,
    64,
  ).unwrap()
  let invocation = @run_publication.issue_run_invocation_from_originals(
    template,
    observation,
    @run_publication.NoModelSlots,
    @run_publication.NoContentGenerations,
    65536,
    8192,
    64,
  ).unwrap()
  let (definition, _, artifact) = manifest_test_result(
    "answer",
    ordering_test_cid("f"),
    invocation,
    manifest_test_retention(policy),
    policy,
  )
  let manifest = @run_publication.issue_result_manifest(
    run,
    invocation,
    [definition],
    [artifact],
    65536,
    8192,
    64,
  ).unwrap()
  let measured : Ref[Int32] = Ref(0)
  let issue = (limit, reserve) => {
    @run_publication.issue_effect_free_run_receipt(
      admission,
      run,
      invocation,
      observation,
      [definition],
      [artifact],
      manifest,
      receipt_test_journal(),
      [],
      [],
      [source],
      [],
      [],
      limit,
      8192,
      64,
      funding=Some(
        (
          slots => slots > 0L,
          (bytes, _, _, _, _) => {
            measured.val = bytes
            reserve
          },
        ),
      ),
    )
  }
  assert_true(issue(65536, true) is Err(ReceiptIssuanceEncoding))
  assert_eq(measured.val, 0)
  assert_true(issue(1048576, false) is Err(ReceiptIssuanceEncoding))
  assert_true(measured.val > 65536)
  let receipt = issue(1048576, true).unwrap()
  let (bytes, _, _) = @run_publication.publication_contract_wire_usage(receipt).unwrap()
  assert_true(
    @run_publication.publication_contract_json(receipt).contains(
      @run_publication.run_evidence_value_json(source),
    ),
  )
  assert_eq(
    @run_publication.publication_contract_identity(issue(bytes, true).unwrap()),
    @run_publication.publication_contract_identity(receipt),
  )
  assert_true(issue(bytes - 1, true) is Err(_))
}
