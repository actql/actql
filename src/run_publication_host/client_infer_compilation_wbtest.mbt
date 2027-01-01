///|
test "Infer compilation reaches the shared Run owner with the checked barrier" {
  for projected in [false, true] {
    let prepared = client_infer_prefix_test_program(
      result_fields=if projected {
        "[\"id\",\"value\"]"
      } else {
        "[\"id\",\"outcome\",\"value\"]"
      },
    )
    let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
    assert_eq(client_infer_occurrence_target_name(occurrence), Some("captured"))
    let graph = issue_installed_client_composed_infer_plan_graph(
      occurrence,
      client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
      run_materials_limits().sequence,
      100000,
      10000,
      100,
    ).unwrap()
    let compilation = issue_prepared_client_multi_infer_compilation(
      prepared,
      [graph],
      run_materials_manifests(),
      client_standard_values_sequence_limits(),
      1000,
      1000,
      100000,
      10000,
      100,
      source_free_policy=None,
    ).unwrap()
    assert_true(
      client_task_compilation_infers(compilation) is [selected] &&
      physical_equal(selected, graph),
    )
    assert_eq(client_task_compilation_result_names(compilation), ["answer"])
    let plan = parse_plan_identity_value(
      client_task_executable_plan_wire(compilation.plan),
      100000,
      10000,
      100,
    ).unwrap()
    let template = parse_plan_identity_value(
      @publication.run_evidence_value_json(compilation.template),
      100000,
      10000,
      100,
    ).unwrap()
    assert_eq(
      @canonical.stringify_value(
        @canonical.object_field(plan, "required_profiles").unwrap(),
        10000,
        1000,
        20,
      ),
      @canonical.stringify_value(
        @canonical.object_field(template, "required_profile_contracts").unwrap(),
        10000,
        1000,
        20,
      ),
    )
    assert_true(
      @canonical.object_field(plan, "required_profiles")
      is Some(@canonical.Array(profiles)) &&
      @canonical.array_values(profiles).length() == 1,
    )
    let compiled = parse_plan_identity_value(
      @publication.publication_contract_json(compilation.compiled_plan),
      100000,
      10000,
      100,
    ).unwrap()
    let aoa = @json.parse(
      "[{\"logical_cid\":\"" +
      graph.input_fragment_cid +
      "\",\"node_id\":\"" +
      graph.input.node_id +
      "\"}]",
    )
    let expected_aoa = @canonical.cid_value(
      @canonical.from_json(aoa, 1000, 100, 10000),
      10000,
      1000,
      100,
    )
    assert_true(
      @canonical.object_field(compiled, "aoa_logical_cid")
      is Some(@canonical.String(actual)) &&
      actual == expected_aoa,
    )
    let admitted = issue_client_task_compiled_run(
      prepared,
      compilation,
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    assert_eq(client_compiled_run_has_infers(admitted), true)
    assert_eq(
      client_compiled_run_has_infers(admitted),
      !client_compiled_run_infers(admitted).is_empty(),
    )
    assert_true(client_compiled_run_matches(admitted, prepared))
    // An egress contract alone cannot authorize Result retention.
    assert_eq(client_compiled_run_infer_observation_policy(admitted), None)
    let policy_wire = "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}"
    let policy_cid = "sha256:" + @sha.hex(@utf8.encode(policy_wire))
    assert_true(
      with_client_infer_result_policy(
        admitted,
        "sha256:" + "0".repeat(64),
        policy_wire,
        10000,
        1000,
        20,
      )
      is Err(InvalidResultPolicy),
    )
    assert_true(
      with_client_infer_result_policy(
        admitted, policy_cid, "{}", 10000, 1000, 20,
      )
      is Err(InvalidResultPolicy),
    )
    assert_true(
      with_client_infer_result_policy(
        admitted, policy_cid, policy_wire, 1, 1000, 20,
      )
      is Err(InvalidResultPolicy),
    )
    let admitted = with_client_infer_result_policy(
      admitted, policy_cid, policy_wire, 10000, 1000, 20,
    ).unwrap()
    assert_eq(
      client_compiled_run_infer_observation_policy(admitted),
      Some(policy_cid),
    )
    assert_true(
      client_compiled_run_source_free_result_policy_body(admitted) is Some(_),
    )
    assert_eq(
      client_compiled_run_evaluation_policy_body(admitted),
      Some(("data_policy", policy_cid, policy_wire)),
    )
    assert_true(
      client_compiled_run_infers(admitted) is [selected] &&
      physical_equal(selected, graph),
    )
    let definition = issue_client_compiled_run_definition(
      admitted, "infer-scope", "infer-run", "2026-10-01T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
    ).unwrap()
    assert_true(
      check_client_compiled_run_definition(admitted, definition) is Ok(_),
    )
    assert_true(
      issue_client_compiled_source_free_task_invocation(
        admitted,
        definition,
        "sha256:" + "c".repeat(64),
        100000,
        10000,
        100,
      )
      is Err(@publication.RunEvidenceReferenceMismatch("model_capture")),
    )
    assert_true(
      issue_client_task_source_free_invocation(
        compilation,
        "sha256:" + "c".repeat(64),
        100000,
        10000,
        100,
      )
      is Err(@publication.RunEvidenceReferenceMismatch("model_capture")),
    )
    assert_true(
      issue_client_task_invocation(
        prepared,
        compilation,
        admitted.admission,
        definition,
        "{}",
        "{}",
        "not-an-admitted-source",
        "sha256:" + "d".repeat(64),
        "sha256:" + "e".repeat(64),
        "sha256:" + "c".repeat(64),
        "2026-10-01T00:00:00.000Z",
        "2026-10-01T00:00:00.000Z",
        100000,
        10000,
        100,
      )
      is Err(@publication.RunEvidenceReferenceMismatch("model_capture")),
    )
    // An acquired-input issuer cannot discharge model capture custody.
    // Empty arrays exercise the early refusal, not acquired INFER support.
    assert_true(
      issue_client_compiled_direct_sources_invocation(
        admitted,
        definition,
        select_client_direct_acquisition_occurrences(prepared, 100000).unwrap(),
        [],
        [],
        [],
        [],
        [],
        "sha256:" + "e".repeat(64),
        "sha256:" + "c".repeat(64),
        "2026-10-01T00:00:00.000Z",
        "2026-10-01T00:00:00.000Z",
        100000,
        10000,
        100,
        retained_source_metadata=0L,
        keyed=None,
      )
      is Err(@publication.RunEvidenceReferenceMismatch("task_run")),
    )
    assert_eq(
      client_compiled_run_result_transformation(admitted, prepared, 0).unwrap()
      is Some(_),
      projected,
    )
    assert_true(
      issue_prepared_client_multi_infer_compilation(
        client_infer_prefix_test_program(),
        [graph],
        run_materials_manifests(),
        client_standard_values_sequence_limits(),
        1000,
        1000,
        100000,
        10000,
        100,
        source_free_policy=None,
      )
      is Err(Graph(UnsupportedGraph)),
    )
  }
}
