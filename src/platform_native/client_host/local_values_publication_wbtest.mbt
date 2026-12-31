///|
// Matching Native compilation only until a separately allocated physical gate.
fn local_values_publication_context_fixture() -> (
  @host.ClientRequestIdentity,
  @host.ClientCompiledRun,
  @publication.PublicationContract,
  @native_publication.NativeCapturedResultPublicationContext,
  @native_publication.NativeRunPublicationIntent,
) {
  let (request, _, compiled, definition) = journal_test_run(
    "values-publication", "values-publication-run",
  )
  let policy = "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"
  let result : @native_publication.NativeCapturedResultPublicationContext = {
    retention: @publication.seal_publication_contract(
      "result_retention_policy",
      "{\"version\":\"actql-result-retention-policy/0.1\",\"retention_contract_cid\":\"" +
      policy +
      "\",\"effective_data_policy_cid\":\"" +
      policy +
      "\",\"available_until\":\"2099-01-01T00:00:00.000Z\",\"delete_by\":\"2099-01-02T00:00:00.000Z\",\"extension_ceiling_at\":\"2099-01-02T00:00:00.000Z\",\"metadata_retention_policy_cid\":\"" +
      policy +
      "\",\"metadata_delete_by\":\"2099-01-03T00:00:00.000Z\",\"clock_contract_cid\":\"" +
      policy +
      "\"}",
      65536,
      8192,
      64,
    ).unwrap(),
    computation_contract_cid: @publication.publication_contract_identity(
      @host.client_compiled_run_plan(compiled),
    ),
    input_relation_cids: [],
    scope_cid: @publication.publication_contract_identity(definition),
    effective_data_policy_cid: policy,
    store_authority_cid: "sha256:" + "c".repeat(64),
    material_generation_cid: "sha256:" + "d".repeat(64),
    max_payload_bytes: 65536L,
  }
  let intent : @native_publication.NativeRunPublicationIntent = {
    namespace_id: "local-test",
    authority_scope_cid: @host.client_request_authority_scope_cid(request),
    publication_policy_cid: "sha256:" + "b".repeat(64),
    publication_target_cid: result.store_authority_cid,
    requested_at: "2026-10-12T00:00:00.000Z",
  }
  (request, compiled, definition, result, intent)
}

///|
test "Native Values publication binds the original plan Run policy and complete Result count" {
  let (request, compiled, definition, result, intent) = local_values_publication_context_fixture()
  assert_true(
    local_values_publication_context_matches(
      compiled,
      definition,
      request,
      result.effective_data_policy_cid,
      None,
      [result],
      intent,
    ),
  )
  for results in [[], [result, result]] {
    assert_false(
      local_values_publication_context_matches(
        compiled,
        definition,
        request,
        result.effective_data_policy_cid,
        None,
        results,
        intent,
      ),
    )
  }
}

///|
test "Native Values publication refuses a fabricated external input and replacement policy" {
  let (request, compiled, definition, result, intent) = local_values_publication_context_fixture()
  for
    foreign in [
      { ..result, input_relation_cids: ["sha256:" + "f".repeat(64)], },
      { ..result, effective_data_policy_cid: "sha256:" + "f".repeat(64), },
    ] {
    assert_false(
      local_values_publication_context_matches(
        compiled,
        definition,
        request,
        result.effective_data_policy_cid,
        None,
        [foreign],
        intent,
      ),
    )
  }
}

///|
test "Native Values publication refuses foreign Run plan and authority scope" {
  let (request, compiled, definition, result, intent) = local_values_publication_context_fixture()
  for
    foreign in [
      { ..result, scope_cid: "sha256:" + "f".repeat(64), },
      { ..result, computation_contract_cid: "sha256:" + "f".repeat(64), },
    ] {
    assert_false(
      local_values_publication_context_matches(
        compiled,
        definition,
        request,
        result.effective_data_policy_cid,
        None,
        [foreign],
        intent,
      ),
    )
  }
  assert_false(
    local_values_publication_context_matches(
      compiled,
      definition,
      request,
      result.effective_data_policy_cid,
      None,
      [result],
      { ..intent, authority_scope_cid: "sha256:" + "f".repeat(64), },
    ),
  )
}

///|
test "Native Values original policy is required rather than synthesized" {
  let (_, prepared, compiled, _) = journal_test_run(
    "values-policy-missing", "values-policy-missing-run",
  )
  assert_true(
    run_policy_originals_wire(prepared, compiled~)
    is Err(PublicationPolicy(@checked.MissingDependency)),
  )
}

///|
test "Native Values original policy roundtrips the exact admitted body" {
  let (_, prepared, compiled, _) = journal_test_run(
    "values-policy-original", "values-policy-original-run",
  )
  let cid = "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"
  let body = "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}"
  let compiled = @host.with_client_source_free_result_policy(
    compiled, cid, body, 65536, 8192, 64,
  ).unwrap()
  let original = run_policy_originals_wire(prepared, compiled~).unwrap()
  let restored = read_run_policy_originals(original).unwrap()
  assert_eq(restored.length(), 1)
  assert_eq(@publication.captured_effect_dependency_body_cid(restored[0]), cid)
  assert_eq(
    @publication.captured_effect_dependency_body_json(restored[0]),
    body,
  )
  assert_eq(run_policy_originals_wire(prepared, compiled~).unwrap(), original)
}

///|
test "Native Values original packet refuses foreign physical preparation" {
  let (_, prepared, _, _) = journal_test_run(
    "values-policy-one", "values-policy-one-run",
  )
  let (_, _, other, _) = journal_test_run(
    "values-policy-two", "values-policy-two-run",
  )
  assert_true(
    run_policy_originals_wire(prepared, compiled=other) is Err(ForeignRun),
  )
}

///|
test "Native Values export refuses authority lost while building the original bridge" {
  let database = epoch_test_database("values-export-current")
  defer database.close_checked().unwrap()
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "values-export-current", "values-export-current-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let assets = @host.client_local_product_assets()
  let fragment = Some(assets.fragment)
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    fragment,
    assets.ordered,
  ).unwrap()
  let requirements = @local.prepare_source_free_local_requirements(
    prepared,
    contracts,
    assets.values,
    fragment,
    assets.ordered,
  ).unwrap()
  let ledger = @resources.create_ledger(requirements.maximum_limits()).unwrap()
  let export_checks = Ref(None)
  let current = () => {
    match export_checks.val {
      None => true
      Some(checks) => {
        export_checks.val = Some(checks + 1)
        checks == 0
      }
    }
  }
  let work = match
    open_native_client_local_values_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      contracts,
      assets.values,
      fragment,
      assets.ordered,
      64,
      1000,
      current,
      ledger=Some(ledger),
      requirements=Some(requirements),
    ) {
    Ok(work) => work
    Err(failure) => {
      failure.close() |> ignore
      fail("original Values Work failed to open")
    }
  }
  let (rows, limits) = requirements.publication_limits(prepared, 65536).unwrap()
  let (entries, name_bytes) = requirements
    .publication_entry_limits(prepared)
    .unwrap()
  // Both attempts borrow the same retained completion. Only the latter loses
  // the original caller's authority after the production exporter opens it.
  let before = @resources.ledger_usage(ledger)
  let admitted = work
    .prepare_result_export(0, rows, entries, name_bytes, limits)
    .unwrap()
  admitted.close()
  export_checks.val = Some(0)
  assert_true(
    work.prepare_result_export(0, rows, entries, name_bytes, limits)
    is Err(Start(AuthorizationDenied)),
  )
  assert_eq(export_checks.val, Some(2))
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(work.close())
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "Content Result cites its checked task input and policy rather than the original Source relation" {
  let (request, compiled, definition, result, intent) = local_values_publication_context_fixture()
  let graph = @host.prepared_client_graph(compiled.owner)
  let task = @strategy.graph_result_task(graph, 0).unwrap()
  let original_result = @strategy.graph_result_occurrence(graph, 0).unwrap()
  let target = @results.target(
    @results.port_result(
      @execution.managed_result_occurrence_port(original_result),
    ),
  )
  let source_policy = result.effective_data_policy_cid
  let source_input = "sha256:" + "a".repeat(64)
  let content_input = "sha256:" + "b".repeat(64)
  let content_policy = "sha256:" + "f".repeat(64)
  let original : NativeFileModelContentResult = {
    task,
    target,
    input: content_input,
    policy: content_policy,
  }
  let generated = {
    ..result,
    input_relation_cids: [content_input],
    effective_data_policy_cid: content_policy,
  }
  assert_true(
    local_values_publication_context_matches(
      compiled,
      definition,
      request,
      source_policy,
      Some([source_input]),
      [generated],
      intent,
      content=Some(original),
    ),
  )
  let unknown_port = { ..original, target: @pipeline_typing.Input(-1), }
  assert_false(
    local_values_publication_context_matches(
      compiled,
      definition,
      request,
      source_policy,
      Some([source_input]),
      [generated],
      intent,
      content=Some(unknown_port),
    ),
  )
  for
    foreign in [
      { ..generated, input_relation_cids: [source_input], },
      { ..generated, effective_data_policy_cid: source_policy, },
    ] {
    assert_false(
      local_values_publication_context_matches(
        compiled,
        definition,
        request,
        source_policy,
        Some([source_input]),
        [foreign],
        intent,
        content=Some(original),
      ),
    )
  }
  assert_false(
    local_values_publication_context_matches(
      compiled,
      definition,
      request,
      source_policy,
      Some([source_input]),
      [generated],
      intent,
      content=Some({ ..original, task: task + 1, }),
    ),
  )
}
