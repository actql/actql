///|
fn original_keyed_content_workspace() -> ClientSerializationWorkspaceLimits {
  // This three-row Content fixture supplies its own finite export bounds.
  // The independent tiny capacity fixture (schema bytes17, value bytes7) is
  // unchanged and is not a valid generation envelope for these reference rows.
  {
    generation_bytes: 4470,
    generation_nodes: 1000,
    generation_depth: 32,
    generation_frames: 100,
    identity_slots: 10000,
    reference_bytes: 16384,
    reference_nodes: 256,
    reference_depth: 32,
    contract_bytes: 100000,
    contract_nodes: 10000,
    contract_depth: 100,
    export_limits: {
      max_rows: 3,
      values: source_capture_values(),
      payload_wire: {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
        max_columns: 20,
        max_order_work: 10000,
      },
      logical_wire: {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
        max_columns: 20,
        max_order_work: 10000,
      },
      schema: {
        max_fields: 20,
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
      },
      max_batch_bytes: 16384,
      max_result_fields: 20,
      max_result_mapping_work: 10000,
      max_result_order_work: 10000,
      max_result_workspace_entries: 1000,
    },
  }
}

///|
fn original_keyed_terminal_content_document() -> String raise {
  let authored = original_keyed_run_document(false, true, false, 4470)
  guard @json.parse(authored) is Object(program) &&
    program.get("stages") is Some(Array([Object(stage)])) &&
    stage.get("steps") is Some(Array(steps)) else {
    fail("the original keyed Content stage")
  }
  let prefix = []
  for step in steps {
    prefix.push(step)
    if step is Object(operation) && operation.get("serialize") is Some(_) {
      break
    }
  }
  guard prefix.last() is Some(Object(terminal)) &&
    terminal.get("serialize") is Some(_) else {
    fail("the original terminal Content operation")
  }
  stage["steps"] = Json::array(prefix)
  let result =
    #|{"rows":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}
  stage["results"] = @json.parse(result)
  Json::object(program).stringify()
}

///|
test "Pure keyed Content family retains the actual checked boundary without entering Store during capacity selection" {
  let body = original_keyed_terminal_content_document()
  let (_, environment) = original_keyed_declaration_environment(
    relation_versions=true,
  )
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  let entries = Ref(0)
  let ports : ClientTerminalModelContentPorts = {
    physical: {
      cancel: () => {
        entries.val += 1
        true
      },
      stopped: () => {
        entries.val += 1
        true
      },
      cleanup: () => {
        entries.val += 1
        Ok(true)
      },
    },
    retain: (_, _) => {
      entries.val += 1
      true
    },
  }
  let prepare = () => {
    let (root, access, admission, parent, input) = backed_request_fixture()
    let before = @resources.ledger_usage(root)
    let frame = @resources.backed_preparation_original_frame(admission, input).unwrap()
    let prepared = prepare_original_keyed_join_request(
      parent, input, body, environment,
    )
    let keyed = @publication_host.select_client_single_keyed_acquisition(
        prepared,
      )
      .unwrap()
      .unwrap()
    guard @publication_host.prepared_client_serialization_occurrences(prepared)
      is [(task, step)] else {
      fail("the original checked terminal Content occurrence")
    }
    let holder = borrow_request_content_plan_input(parent, input).unwrap()
    let graph = prepare_request_acquired_serialization_graph(
      parent,
      input,
      task,
      step,
      3,
      4470,
      true,
      contracts,
      manifests~,
      compilation_limits~,
    )
    assert_eq(graph.max_rows, 3)
    assert_eq(graph.max_bytes, 4470)
    let compilation = prepare_request_serialization_compilation(
      parent,
      input,
      graph,
      contracts,
      manifests~,
      compilation_limits~,
    )
    let authority = "sha256:" + "a".repeat(64)
    let compiled = @publication_host.issue_client_task_compiled_run(
      prepared,
      compilation,
      authority,
      "sha256:" + "b".repeat(64),
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let definition = @publication_host.issue_client_compiled_run_definition(
      compiled, "keyed-content-family", "original", "2026-12-30T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let request = @publication_host.prepare_source_free_client_request_identity(
      prepared, authority, "keyed-content-family",
    ).unwrap()
    let terminal = prepare_request_terminal_content_provider(
      parent,
      input,
      prepared,
      (request, compiled, definition),
      contracts,
      ports,
    )
    assert_true(physical_equal(terminal.output_bounds.component, graph))
    let (values, fragment, ordered) = installed_sequence_bodies(contracts)
    let sequences = prepare_client_local_sequences(
      prepared, contracts, values, fragment, ordered,
    ).unwrap()
    let boundary = @execution.select_generated_sequence_step(
      sequences[task],
      step,
    ).unwrap()
    assert_true(
      @execution.generated_sequence_step_at(boundary, 0)
      is Some(@lower.SerializationBoundary(actual)) &&
      actual == step,
    )
    let cleanup = () => {
      assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
      retire_backed_request_preparation_payload(parent).unwrap()
      assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
      assert_eq(@resources.ledger_usage(root), before)
      @resources.report_imported_child_ledger(frame).unwrap()
      @resources.retire_backed_execution_live_child_after_owner_ack(
        access, input,
      ).unwrap()
      abort_request_preparation_after_cleanup(parent).unwrap()
      assert_true(parent.phase == Closed)
    }
    (prepared, keyed, terminal.provider, boundary, cleanup)
  }
  let (prepared, keyed, provider, boundary, cleanup) = prepare()
  let capacity = @local.managed_provider_capacity(provider, boundary).unwrap()
  assert_true(@execution.execution_capacity_retained_bytes(capacity) > 0L)
  assert_true(@execution.execution_capacity_execution_bytes(capacity) > 0L)
  let (foreign, foreign_keyed, _, foreign_boundary, foreign_cleanup) = prepare()
  assert_true(
    @publication_host.client_keyed_acquisition_matches_program(keyed, prepared),
  )
  assert_false(
    @publication_host.client_keyed_acquisition_matches_program(keyed, foreign),
  )
  assert_false(
    @publication_host.client_keyed_acquisition_matches_program(
      foreign_keyed, prepared,
    ),
  )
  assert_true(
    @local.managed_provider_capacity(provider, foreign_boundary) is None,
  )
  assert_eq(entries.val, 0)
  foreign_cleanup()
  cleanup()
  assert_eq(entries.val, 0)
}
