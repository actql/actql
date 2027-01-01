///|
// Actual existing Request check/compiler/adoption, declared Source and RowRun.
// Physical Account/transport/stop are explicit ports, not normal acceptance.
fn whole_source_result_publication_fixture(
  retained_output : Bool,
  selected_result~ : Bool = false,
  filtered_root~ : Bool = false,
  filtered_rows~ : Bool = false,
  native_geometry~ : Bool = false,
  native_execution~ : Bool = false,
  numeric_case~ : Bool = false,
  source_free_refusal~ : Bool = false,
  native_identity~ : Bool = false,
  native_retention~ : Bool = false,
  producer_result~ : Bool = false,
  projected_file~ : Bool = false,
  projection_rows~ : Int32 = 4096,
  file_query~ : (String, String)? = None,
) -> Unit raise {
  let declaration = if numeric_case {
    installed_usage_table_declaration(
      connector="warehouse",
      fixture="fixture",
      revision="fixture/0.1",
    )
  } else {
    pure_provider_declaration()
  }
  let document = if file_query is Some((query, _)) {
    query
  } else if numeric_case {
    "SELECT SUM(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS total, AVG(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS average FROM warehouse.usage_30d"
  } else if producer_result {
    (
      #|{"version":"actql/0.1","id":"whole-source-plan","stages":[{"id":"read","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"derive":{"copy":"id"},"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","copy"]}}},{"id":"final","inputs":{"prior":{"result":{"stage":"read","result":"out"}}},"steps":[{"from":"prior","select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"out":{"from":{"stage":"final","result":"out"}}}}
    )
  } else if filtered_rows {
    (
      #|{"version":"actql/0.1","id":"whole-source-plan","stages":[{"id":"read","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"filter":"id > 1","as":"eligible"},{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"out":{"from":{"stage":"read","result":"out"}}}}
    )
  } else if filtered_root {
    (
      #|{"version":"actql/0.1","id":"whole-source-plan","stages":[{"id":"read","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"filter":"true","as":"eligible"},{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"out":{"from":{"stage":"read","result":"out"}}}}
    )
  } else {
    (
      #|{"version":"actql/0.1","id":"whole-source-plan","stages":[{"id":"read","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"out":{"from":{"stage":"read","result":"out"}}}}
    )
  }
  let backed = if producer_result {
    Some(backed_request_fixture())
  } else {
    None
  }
  let backed_frame = backed.map(value => {
    @resources.backed_preparation_original_frame(value.2, value.4).unwrap()
  })
  let (parent, prepared, input) = if numeric_case {
    // Same shipped profile selected by the actual Native default entrance;
    // this existing fixed CID also pins the original numeric task fixtures.
    let environment = pure_provider_environment(
      declaration,
      numeric_profile_cid=Some(
        "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
      ),
    )
    let view = declaration.views[0]
    let wire : Json = {
      "environmentCid": Json::string(
        @checked.checking_environment_cid(environment),
      ),
      "aliases": [
        {
          "name": "warehouse.usage_30d",
          "sourceRef": Json::string(view.source_ref),
          "sourceViewContractCid": Json::string(view.view_cid),
          "schemaContractCid": Json::string(view.carrier_schema_cid),
        },
      ],
    }
    let publication = @source_publication.prepare_published_query_environment(
      environment,
      wire.stringify(),
    ).unwrap()
    let captured : Json = { "format": "sql", "text": Json::string(document) }
    let captured = captured.stringify()
    let (parent, input) = native_driver_parent(captured)
    let checked = Ok(
      prepare_request_native_source_computation(
        parent,
        input,
        request_native_test_value(captured),
        native_json_reader,
        environment,
        publication,
        [],
        @publication_host.client_standard_program_preparation_limits(),
        @publication_host.client_standard_effect_computation_limits(),
      ),
    ) catch {
      issue => Err(issue)
    }
    match checked {
      Ok(Pure) => ()
      Ok(_) => fail("original CASE must retain Pure computation")
      Err(original) => {
        let cause : Error = original
        fail("original CASE Request: " + @debug.to_string(cause))
      }
    }
    let prepared = parent.compiled_program.unwrap()
    assert_eq(
      @strategy.graph_task_count(
        @publication_host.prepared_client_graph(prepared),
      ),
      2,
    )
    (parent, prepared, input)
  } else {
    let (parent, child, _, input) = registration_parent_fixture(
      text=document,
      environment=Some(pure_provider_environment(declaration)),
      original_parent=backed.map(value => (value.3, value.4)),
    )
    guard finish_program_check_preparation(child) is @checked.Checked(_) else {
      fail("unfiltered whole Source must check")
    }
    let prepared = compile_program_check_preparation(
      child,
      @publication_host.client_standard_program_preparation_limits(),
    )
    (parent, prepared, input)
  }
  if !numeric_case {
    assert_true(
      physical_equal(
        continue_request_program_preparation(parent, input).unwrap(),
        prepared,
      ),
    )
  }
  reserve_request_program_plan(parent, input).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "whole-source-plan",
  ).unwrap()
  let assets = @publication_host.client_local_product_assets()
  let (registry_body, values_body, fragment_body, ordered_body) = if numeric_case {
    (assets.registry, assets.values, Some(assets.fragment), assets.ordered)
  } else {
    (
      source_query_original_registry,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    )
  }
  let contracts = prepare_installed_sequence_contracts(
    registry_body, values_body, fragment_body, ordered_body,
  ).unwrap()
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
    1,
    3,
  ).unwrap()
  let selected = test_select_installed_source_input(prepared, request, 0, 0)
  guard selected is @sourceviews.WholeInputRoute(original) else {
    fail("unfiltered Source must select whole input before Plan construction")
  }
  assert_eq(
    @strategy.graph_captured_prefix(
      @publication_host.prepared_client_graph(prepared),
    ),
    1,
  )
  let transport_bytes = if native_identity { 1048576L } else { 4096L }
  let projection_window : @row_source_host.RowPageLimits = {
    max_bytes: 4096,
    max_nodes: 28,
    max_depth: 32,
    max_rows: 24,
  }
  let source = prepare_installed_whole_source_capacity(
    prepared,
    original,
    declaration,
    contracts,
    if projected_file {
      installed_projected_file_input_policy({
        ..projection_window,
        max_rows: projection_rows,
      })
    } else if native_identity {
      // The actual Native mock File profile, through its existing policy.
      installed_row_input_policy(100, 1048576, 4096, 32, 100)
    } else {
      {
        max_rows: 128,
        page: {
          max_bytes: 4096,
          max_nodes: 1000,
          max_depth: 20,
          max_rows: 128,
        },
        retention: {
          max_nodes: 10000,
          max_text_bytes: 10000,
          max_depth: 20,
          max_work: 1000000,
        },
        wire: {
          max_columns: if numeric_case {
            3
          } else {
            1
          },
          max_order_work: 10000,
          max_bytes: 20000,
          max_nodes: 10000,
          max_depth: 20,
        },
      }
    },
    Some(provider),
    projected_document=numeric_case,
  ).unwrap()
  let input_limits = @row_source_host.row_input_acquisition_limits(
    installed_whole_source_acquisition(source),
  )
  if projected_file {
    assert_eq(
      input_limits.wire.max_bytes,
      client_local_retained_byte_ceiling().to_int(),
    )
    assert_eq(installed_whole_source_dependency_body_limit(source), 1000000)
  } else {
    assert_eq(
      installed_whole_source_dependency_body_limit(source),
      input_limits.wire.max_bytes,
    )
  }
  let plan = prepare_installed_managed_whole_source_plan(
    prepared,
    request,
    source,
    transport_bytes,
    transport_bytes,
    contracts,
    values_body,
    fragment_body,
    ordered_body,
    retained_output~,
    provider_factory=_ => [],
  ).unwrap()
  assert_eq(@strategy.graph_captured_prefix(plan.graph), 0)
  assert_eq(plan.captures.length(), 0)
  let holder = borrow_request_program_plan_input(parent, input).unwrap()
  let body_result = Ok(
    prepare_request_capture_module_body(
      parent,
      input,
      plan,
      manifests=request_program_module_manifests(),
      compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
      provider_factory=_ => [],
    ),
  ) catch {
    issue => Err(issue)
  }
  match body_result {
    Ok(_) => ()
    Err(Preparation(_)) => fail("whole module: Preparation")
    Err(CapacityExceeded(_)) =>
      fail("whole module: unexpected source-free capacity refusal")
    Err(QueryTime(_)) => fail("whole module: QueryTime")
    Err(
      ModelGraph(_)
      | SerializationGraph(_)
      | ModelBinding(_)
      | ModelSource(_)
      | ContentQuery(_)
      | ContentSource(_)
      | EffectMaterials(_)
      | InferMaterials(_)
      | TaskMaterials(_),
    ) => fail("whole module: unexpected domain constructor")
    Err(Installed(_)) => fail("whole module: Installed")
    Err(Construction(issue)) => {
      let label = match issue {
        InvalidLimits => "InvalidLimits"
        TaskGraph(Fragment(Pipeline(Sequence(_)))) =>
          "TaskGraph.Fragment.Pipeline.Sequence"
        TaskGraph(Fragment(Pipeline(_))) => "TaskGraph.Fragment.Pipeline"
        TaskGraph(Fragment(_)) => "TaskGraph.Fragment"
        TaskGraph(_) => "TaskGraph"
        Material(_) => "Material"
        Facts(_) => "Facts"
        Witnesses(_) => "Witnesses"
        FactManifest(_) => "FactManifest"
        Encoding => "Encoding"
      }
      fail("whole module: Construction." + label)
    }
    Err(TaskCompilation(issue)) => {
      let label = match issue {
        Plan(TaskGraph(UnsupportedGraph)) => "Plan.TaskGraph.UnsupportedGraph"
        Plan(TaskGraph(Fragment(Pipeline(Sequence(_))))) =>
          "Plan.TaskGraph.Fragment.Pipeline.Sequence"
        Plan(TaskGraph(Fragment(Pipeline(_)))) =>
          "Plan.TaskGraph.Fragment.Pipeline"
        Plan(TaskGraph(Fragment(_))) => "Plan.TaskGraph.Fragment"
        Plan(TaskGraph(Root(_))) => "Plan.TaskGraph.Root"
        Plan(TaskGraph(_)) => "Plan.TaskGraph"
        Plan(Material(_)) => "Plan.Material"
        Plan(Facts(_)) => "Plan.Facts"
        Plan(Witnesses(_)) => "Plan.Witnesses"
        Plan(FactManifest(_)) => "Plan.FactManifest"
        Plan(_) => "Plan.Other"
        Material(_) => "Material"
        Graph(_) => "Graph"
        Template(_) => "Template"
        CompiledPlan(_) => "CompiledPlan"
        Encoding => "Encoding"
        ForeignInferOwner => "ForeignInferOwner"
        ForeignSerializationOwner => "ForeignSerializationOwner"
      }
      fail("whole module: TaskCompilation." + label)
    }
  }
  let owner = begin_request_capture_managed_run(parent, request).unwrap()
  if producer_result {
    let ledger = owner.ledger.unwrap()
    let admission = installed_managed_preparation_admission_original(
      owner, prepared, request,
    ).unwrap()
    let (retained, executing) = @resources.prepared_run_native_capacity(
      admission, prepared, ledger,
    ).unwrap()
    @resources.reserve_prepared_run_native_work_capacity(
      admission, prepared, ledger, retained, executing,
    ).unwrap()
  }
  if native_geometry {
    let before = @resources.ledger_usage(owner.ledger.unwrap())
    let (physical, rows, entries, evidence_entries) = installed_managed_capture_publication_geometry_original(
      owner, prepared, request,
    ).unwrap()
    assert_true(physical_equal(physical, plan.graph))
    assert_true(physical_equal(rows, plan.capacity_plan.imports.row))
    assert_eq(entries, plan.capacity_plan.execution.rows.metadata_entries)
    assert_eq(
      evidence_entries,
      plan.capacity_plan.execution.rows.retained_entries,
    )
    assert_eq(@strategy.graph_captured_prefix(physical), 0)
    assert_eq(@resources.ledger_usage(owner.ledger.unwrap()), before)
    assert_true(
      installed_managed_capture_publication_geometry_original(
        { ..owner, },
        prepared,
        request,
      )
      is None,
    )
    let foreign = @publication_host.prepare_source_free_client_request_identity(
      prepared,
      "sha256:" + "a".repeat(64),
      "foreign-native-geometry",
    ).unwrap()
    assert_true(
      installed_managed_capture_publication_geometry_original(
        owner, prepared, foreign,
      )
      is None,
    )
    assert_eq(
      @row_source_host.row_input_acquisition_target_resource(source.acquisition),
      if numeric_case {
        "usage_30d"
      } else {
        "records"
      },
    )
    let tasks = @strategy.graph_task_count(physical).to_int64()
    let ports = @strategy.graph_data_count(physical).to_int64()
    // The live task table and ordered ports must fit independently of the
    // fixed number of references in the Host's entry and return wrappers.
    let live_entries = @execution.preparation_representation_cost({
      record_headers: 12L * tasks + 2L * ports,
      reference_slots: 16L * tasks + 4L * ports,
      scalar_words: 4L * tasks + ports,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
    let controller = source_input_local_tasks_control_capacity(physical).unwrap()
    let retained = @execution.execution_capacity_retained_bytes(controller)
    assert_true(retained > live_entries)
    assert_eq(
      @execution.execution_capacity_execution_bytes(controller),
      retained,
    )
    assert_true(retained_effect_local_tasks_control_capacity(physical) is None)
  }
  let (read, original, acquisition, _) = if native_geometry {
    assert_true(
      begin_installed_managed_whole_source_read_on_ledger(
        owner,
        prepared,
        request,
        declaration,
        source,
        owner.ledger.unwrap(),
        transport_bytes - 1L,
        transport_bytes,
      )
      is Err(ForeignOriginal),
    )
    assert_true(owner.reads[0] is None)
    begin_installed_managed_whole_source_read_on_ledger(
      owner,
      prepared,
      request,
      declaration,
      source,
      owner.ledger.unwrap(),
      transport_bytes,
      transport_bytes,
    ).unwrap()
  } else {
    begin_installed_managed_whole_source_read(
      owner, prepared, request, declaration,
    ).unwrap()
  }
  assert_true(physical_equal(original, source.original))
  assert_true(physical_equal(acquisition, source.acquisition))
  let stopped = Ref(false)
  let run = start_installed_whole_source_read_rows(
    read,
    acquisition,
    "whole-input-plan",
    _ => true,
    transport_bytes,
    transport_bytes,
  ).unwrap()
  @row_source_host.begin_row_run_with_page_limits(
    run,
    @row_source_host.row_input_acquisition_limits(acquisition).page,
    @row_source_host.row_input_acquisition_limits(acquisition).max_rows,
  ).unwrap()
  let responses = @row_source_host.borrow_row_input_run_responses(
    run, acquisition,
  ).unwrap()
  @row_source_host.bind_row_run_response_borrow_cleanup(responses, () => {
    stopped.val
  }).unwrap()
  let body = @utf8.encode(
    if numeric_case {
      whole_native_numeric_source_document
    } else {
      "[{\"id\":2},{\"id\":1}]"
    },
  )
  let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
  if numeric_case {
    let window = if projected_file {
      // The full decoder cannot hold all document nodes in this window.
      assert_true(
        @row_source_host.admit_relation_document(
          body, projection_window, 10000000,
        )
        is Err(_),
      )
      projection_window
    } else {
      { max_bytes: 4096, max_nodes: 1000, max_depth: 20, max_rows: 128, }
    }
    let prepared_contract = @row_source_host.prepare_relation_document_contract(
      declaration,
      "usage_30d",
      "account_id",
      { ..window, max_nodes: 4096, },
    ).unwrap()
    assert_eq(
      @row_source_host.accept_charged_projected_relation_input(
        responses,
        charge,
        input_limits.retention.max_work,
        prepared_contract,
        body,
        ["warehouse", "usage_30d", "rows"],
        Some(["warehouse", "usage_30d", "key"]),
        window,
      ).unwrap(),
      2,
    )
    @row_source_host.finish_row_run(run).unwrap()
    let ledger = owner.ledger.unwrap()
    let before_return = @resources.ledger_usage(ledger)
    assert_true(
      @row_source_host.retire_row_run_response_workspace(responses)
      is Err(Evidence(UnverifiedTransport)),
    )
    assert_eq(@resources.ledger_usage(ledger), before_return)
    stopped.val = true
    @row_source_host.retire_row_run_response_workspace(responses).unwrap()
    let returned = @resources.ledger_usage(ledger)
    @row_source_host.retire_row_run_response_workspace(responses).unwrap()
    assert_eq(@resources.ledger_usage(ledger), returned)
  } else {
    @row_source_host.accept_charged_row_run_page(run, charge, body).unwrap()
    |> ignore
    @row_source_host.finish_row_run(run).unwrap()
  }
  @row_source_host.begin_row_capture(run).unwrap()
  let mut ready = false
  for _ in 0..<10000 {
    let (done, _) = @row_source_host.advance_row_capture(run, 1).unwrap()
    if done {
      ready = true
      break
    }
  }
  assert_true(ready)
  let capture = @row_source_host.capture_row_run(run).unwrap()
  let captured = @row_source_host.row_capture_source(capture).unwrap()
  assert_eq(@query.captured_source_row_count(captured), Some(2))
  assert_eq(
    installed_managed_publication_source_kind(owner, prepared).unwrap(),
    "whole-input",
  )
  let compiled = match
    installed_managed_run_compilation_original(owner, prepared).unwrap() {
    @publication_host.Tasks(compilation) =>
      @publication_host.issue_client_task_compiled_run(
        prepared,
        compilation,
        "sha256:" + "a".repeat(64),
        "sha256:" + "b".repeat(64),
        "2099-01-01T00:00:00.000Z",
      ).unwrap()
    _ => fail("whole input must retain actual Tasks compilation")
  }
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "whole-source-publication", "whole-input-plan", "2026-10-30T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let limits = original_keyed_content_workspace().export_limits
  let prepare_source_evidence = () => {
    let identity = if native_identity {
      // Exact Native caller's incremental identity arguments from the SAME
      // original acquisition. This is not the generic Result export profile.
      let bounds = @row_source_host.row_input_acquisition_limits(acquisition)
      let scan = match
        @query.start_captured_source_cell_identity(
          captured,
          bounds.max_rows,
          bounds.retention,
          bounds.wire,
          bounds.wire,
          {
            max_fields: bounds.wire.max_columns,
            max_bytes: bounds.wire.max_bytes,
            max_nodes: bounds.wire.max_nodes,
            max_depth: bounds.wire.max_depth,
          },
          bounds.retention.max_work,
          @query.captured_source_cell_identity_workspace_slots(
            captured,
            bounds.retention,
            bounds.wire,
            bounds.wire,
          ).unwrap(),
          if projected_file {
            0
          } else {
            installed_whole_source_dependency_body_limit(source)
          },
        ) {
        Ok(scan) => scan
        Err(@query.Export(@execution.Admission(@execution.CaptureLimit))) =>
          fail("Native Source identity: Export.Admission.CaptureLimit")
        Err(_) => fail("Native Source identity: another original refusal")
      }
      @query.drive_captured_source_cell_identity(
        scan,
        _ => Ok(()),
        () => "capacity",
        _ => "identity",
      ).unwrap()
      @query.finish_captured_source_cell_identity(scan).unwrap()
    } else {
      @query.identify_captured_source_relation(
        captured,
        128,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        limits.max_batch_bytes,
      ).unwrap()
    }
    let logical = @publication_host.issue_captured_whole_source_input_logical(
      plan.graph,
      captured,
      identity,
      original,
    ).unwrap()
    let authority = if native_retention {
      @publication_host.client_request_authority_scope_cid(request)
    } else {
      "sha256:" + "2".repeat(64)
    }
    let policy = @publication_host.prepared_client_publication_data_policy_cid(
      prepared,
    ).unwrap()
    let facts = @row_source_host.row_input_acquisition_facts(acquisition)
    let evidence = @row_source_host.issue_row_input_source_evidence(
      acquisition,
      capture,
      identity,
      logical,
      authority,
      facts.source_data_policy_cid,
      "2026-10-30T00:00:01.000Z",
    ).unwrap()
    let binding = "same-Run/file-input/0"
    let started = "2026-10-30T00:00:00.000Z"
    let completed = "2026-10-30T00:00:01.000Z"
    assert_true(
      capture_client_whole_source_snapshot(
        captured,
        source,
        binding,
        evidence,
        logical,
        started,
        completed,
        _ => false,
      )
      is Err(_),
    )
    let saved_source = capture_client_whole_source_snapshot(
      captured,
      source,
      binding,
      evidence,
      logical,
      started,
      completed,
      _ => true,
    ).unwrap()
    let restored_source = read_client_whole_source_snapshot(
      saved_source,
      source,
      binding,
      (_, _, _) => Ok(()),
    ).unwrap()
    assert_true(
      read_client_whole_source_snapshot(
        saved_source,
        source,
        "same-Run/file-input/1",
        (_, _, _) => Ok(()),
      )
      is Err(BindingMismatch),
    )
    assert_true(
      read_client_whole_source_snapshot(saved_source, source, binding, (_, _, _) => {
        Err(RecoveryRequestFunding(Capacity(Resource(ExecutionLimit))))
      })
      is Err(RecoveryRequestFunding(Capacity(Resource(ExecutionLimit)))),
    )
    let (source_identity, schema_cid, rows_cid, rows) = export_client_whole_source_capture(
      captured, source, binding,
    ).unwrap()
    assert_eq(restored_source.identity, source_identity)
    assert_eq(restored_source.schema_cid, schema_cid)
    assert_eq(restored_source.rows_cid, rows_cid)
    assert_eq(restored_source.rows, rows)
    assert_eq(
      restored_source.input_logical,
      @publication.run_evidence_value_json(logical),
    )
    assert_eq(
      restored_source.source_evidence,
      @publication.run_evidence_value_json(evidence),
    )
    assert_eq(
      (restored_source.started, restored_source.completed),
      (started, completed),
    )
    let tight = @utf8.encode(@publication.run_evidence_value_json(evidence)).length() -
      1
    assert_true(
      @publication_host.issue_client_compiled_whole_source_invocation(
        compiled,
        definition,
        plan.direct_occurrences.unwrap(),
        captured,
        identity,
        original,
        evidence,
        logical,
        authority,
        policy,
        "2026-10-30T00:00:00.000Z",
        "2026-10-30T00:00:01.000Z",
        tight,
        8192,
        64,
        retained_source_metadata=0L,
      )
      is Err(_),
    )
    let (observation, invocation) = issue_program_whole_source_publication_invocation(
      owner,
      prepared,
      compiled,
      definition,
      capture,
      identity,
      evidence,
      logical,
      authority,
      policy,
      "2026-10-30T00:00:00.000Z",
      "2026-10-30T00:00:01.000Z",
      65536,
      8192,
      64,
      retained_source_metadata=0L,
    ).unwrap()
    assert_true(
      physical_equal(owner.publication_definition.unwrap(), definition),
    )
    assert_true(
      physical_equal(owner.publication_invocation.unwrap(), invocation),
    )
    assert_true(
      @publication.run_evidence_value_json(observation).contains(
        @publication.run_evidence_value_identity(evidence),
      ),
    )
    assert_true(
      issue_program_whole_source_publication_invocation(
        owner,
        prepared,
        compiled,
        definition,
        capture,
        identity,
        evidence,
        logical,
        authority,
        policy,
        "2026-10-30T00:00:00.000Z",
        "2026-10-30T00:00:01.000Z",
        65536,
        8192,
        64,
        retained_source_metadata=0L,
      )
      is Err(WrongPhase),
    )
    (
      authority,
      policy,
      evidence,
      invocation,
      @query.captured_source_relation_logical_cid(identity),
    )
  }
  // Native retains the same completed Compute output before issuing Source
  // identity/evidence; the legacy fixture keeps its original earlier order.
  let early_evidence = if native_identity {
    None
  } else {
    Some(prepare_source_evidence())
  }
  let (host, dag, _) = open_installed_managed_capture_host(
    owner,
    prepared,
    request,
    [captured],
  )
  if source_free_refusal {
    let before = @resources.ledger_usage(owner.ledger.unwrap()).attempts
    let rejected = execute_source_free_local_tasks_guarded(host, 64, 10000, () => {
      true
    })
    guard rejected is Err(original) else {
      fail("a Whole input cannot supply the Source-free entrance")
    }
    assert_true(
      local_values_execution_failure_issue(original) is UnsupportedGraph,
    )
    assert_true(retry_local_values_execution_failure_cleanup(original))
    assert_false(@strategy.captured_task_completed(dag, 0))
    assert_eq(@resources.ledger_usage(owner.ledger.unwrap()).attempts, before)
    assert_true(stopped.val)
    let mut retired = false
    for _ in 0..<10000 {
      if retire_installed_source_read(read) is Ok(_) {
        retired = true
        break
      }
    }
    assert_true(retired)
    let returned = @resources.ledger_usage(parent.ledger)
    retire_installed_source_read(read).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger), returned)
    assert_true(retire_installed_managed_run(owner) is Err(CleanupPending))
    @resources.return_preparation_body_borrow(holder).unwrap() |> ignore
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    return
  }
  let early_publication = if native_identity {
    None
  } else {
    Some(reserve_program_publication(owner, prepared).unwrap())
  }
  let prepared_tasks = []
  let producer_export = Ref(None)
  let unit_results = Ref(None)
  let producer_cut = Ref("not-entered")
  let refused_bookings = Ref(0)
  let successful_bookings = Ref(0)
  let driven = []
  if native_execution {
    let foreign = { ..owner, }
    let callbacks = Ref(0)
    let check = () => {
      callbacks.val = callbacks.val + 1
      true
    }
    let copied = prepare_retained_file_fixture_scope(
      foreign,
      prepared,
      request,
      host,
      64,
      10000,
      check,
      drive_task=Some((index, _) => {
        driven.push(index)
        Err(Fenced)
      }),
    ).bind(drive_local_task_execution_scope)
    assert_true(
      copied is Err(original) &&
      local_values_execution_failure_issue(original) is UnsupportedGraph,
    )
    let bound = owner.source_free_captured
    owner.source_free_captured = None
    let unbound = prepare_retained_file_fixture_scope(
      owner, prepared, request, host, 64, 10000, check,
    ).bind(drive_local_task_execution_scope)
    owner.source_free_captured = bound
    assert_true(
      unbound is Err(original) &&
      local_values_execution_failure_issue(original) is UnsupportedGraph,
    )
    assert_eq(callbacks.val, 0)
    assert_true(driven.is_empty())
    assert_eq(@strategy.next_captured_task(dag), Some(0))
  }
  let execution = match
    (if native_execution {
      prepare_retained_file_fixture_scope(
        owner,
        prepared,
        request,
        host,
        64,
        10000,
        () => true,
        prepare_task=Some((index, original) => {
          guard local_task_preparation_matches(original, dag, index) &&
            !local_task_preparation_matches(original, dag, index + 1) &&
            !driven.contains(index) else {
            return Err(Fenced)
          }
          prepared_tasks.push(index)
          if producer_result && index == 1 {
            producer_cut.val = "pin"
            guard @strategy.pin_captured_completed_unit_results(dag, 0, 1, 2)
              is Ok(results) else {
              return Err(MissingOutput)
            }
            unit_results.val = Some(results)
            producer_cut.val = "refused-booking"
            guard prepare_local_unit_result_export(
                original,
                owner,
                request,
                0,
                results,
                0,
                64,
                1000,
                capacity => {
                  if book_whole_fixture_producer_capacity(
                      owner,
                      prepared,
                      request,
                      capacity,
                      one_short=true,
                    ) {
                    refused_bookings.val += 1
                  }
                  false
                },
              )
              is Err(Capacity) else {
              return Err(MissingOutput)
            }
            producer_cut.val = "booked-export"
            let outcome = prepare_local_unit_result_export(
              original,
              owner,
              request,
              0,
              results,
              0,
              64,
              1000,
              capacity => {
                if !book_whole_fixture_producer_capacity(
                    owner,
                    prepared,
                    request,
                    capacity,
                    one_short=false,
                  ) {
                  producer_cut.val = "physical-grow-refused"
                  return false
                }
                successful_bookings.val += 1
                true
              },
            )
            let opened = match outcome {
              Ok(value) => value
              Err(issue) => {
                if producer_cut.val == "booked-export" {
                  producer_cut.val = match issue {
                    ForeignOriginal => "foreign-original"
                    Capacity => "capacity"
                    Bridge(Completion(issue)) =>
                      "bridge.completion." + @debug.to_string(issue)
                    Bridge(Admission(_)) => "bridge.admission"
                    Bridge(Wire(InputLimit)) => "bridge.wire.input-limit"
                    Bridge(Wire(ShapeLimit)) => "bridge.wire.shape-limit"
                    Bridge(Wire(InvalidLimits)) => "bridge.wire.invalid-limits"
                    Bridge(Wire(InvalidShape)) => "bridge.wire.invalid-shape"
                    Bridge(Wire(InvalidJson)) => "bridge.wire.invalid-json"
                    Bridge(Wire(Decode(issue))) =>
                      "bridge.wire.decode." + @debug.to_string(issue)
                    Bridge(Wire(Value(_, issue))) =>
                      "bridge.wire.value." + @debug.to_string(issue)
                    Bridge(Wire(Presence(_))) => "bridge.wire.presence"
                    Bridge(_) => "bridge.other"
                    Export(Admission(issue)) =>
                      "export.admission." + @debug.to_string(issue)
                    Export(ResultView(Limit)) => "export.view.limit"
                    Export(ResultView(ForeignOccurrence)) =>
                      "export.view.foreign"
                    Export(ResultView(_)) => "export.view.other"
                    Export(Wire(InvalidLimits)) => "export.wire.invalid-limits"
                    Export(Wire(_)) => "export.wire.other"
                    Export(Schema(_)) => "export.schema"
                    Export(NotFinished) => "export.not-finished"
                    Export(_) => "export.other"
                    Handoff(_) => "handoff"
                  }
                }
                return Err(MissingOutput)
              }
            }
            producer_export.val = Some(opened)
            producer_cut.val = "stage"
            guard opened.handoff() is Some(handoff) &&
              @strategy.retain_captured_completed_unit_result_input(
                handoff, 0, 1000, 20000,
              )
              is Ok((_, reader)) &&
              @execution.producer_read_has_cell_access(reader) else {
              return Err(MissingOutput)
            }
          }
          Ok(())
        }),
        drive_task=Some((index, operations) => {
          if prepared_tasks.last() != Some(index) {
            return Err(Fenced)
          }
          if producer_result && index == 1 && !operations.inputs.is_empty() {
            return Err(MissingOutput)
          }
          driven.push(index)
          (operations.execute)().map_err(issue => Driver(issue))
        }),
      ).bind(drive_local_task_execution_scope)
    } else {
      prepare_retained_file_fixture_scope(
        owner,
        prepared,
        request,
        host,
        64,
        10000,
        () => true,
      ).bind(drive_local_task_execution_scope)
    }) {
    Ok(value) => value
    Err(original) => {
      let label = match local_values_execution_failure_issue(original) {
        InvalidLimits => "InvalidLimits"
        Fenced => "Fenced"
        ModelApprovalPending(_) => "Model approval pending"
        ModelActivationRefused => "Model activation refused"
        ModelDispatchRefused(_) => "Model dispatch refused"
        Compute(_) => "Compute"
        ReturnAfterFailure(_, _) => "ReturnAfterFailure"
        UnsupportedGraph => "UnsupportedGraph"
        MissingLocalModule => "MissingLocalModule"
        Driver(Configuration(InputUnavailable)) =>
          "Driver.Configuration.InputUnavailable"
        Driver(Configuration(_)) => "Driver.Configuration"
        Driver(Execution(ActivationNotAuthorized)) =>
          "Driver.Execution.ActivationNotAuthorized"
        Driver(Execution(UnsupportedGraph)) =>
          "Driver.Execution.UnsupportedGraph"
        Driver(Execution(ForeignCapture)) => "Driver.Execution.ForeignCapture"
        Driver(Execution(ForeignCandidate)) =>
          "Driver.Execution.ForeignCandidate"
        Driver(Execution(NotReady)) => "Driver.Execution.NotReady"
        Driver(Execution(Read(_))) => "Driver.Execution.Read"
        Driver(Execution(Physical(issue))) =>
          match issue {
            AttemptLimit => "Driver.Execution.Physical.AttemptLimit"
            TransferLimit => "Driver.Execution.Physical.TransferLimit"
            RetentionLimit => "Driver.Execution.Physical.RetentionLimit"
            ExecutionLimit => "Driver.Execution.Physical.ExecutionLimit"
            InvalidLimits => "Driver.Execution.Physical.InvalidLimits"
            IdentityOverflow => "Driver.Execution.Physical.IdentityOverflow"
            PlanningLimit => "Driver.Execution.Physical.PlanningLimit"
            HoldingLimit => "Driver.Execution.Physical.HoldingLimit"
            TokenLimit => "Driver.Execution.Physical.TokenLimit"
            CostLimit => "Driver.Execution.Physical.CostLimit"
            DurationLimit => "Driver.Execution.Physical.DurationLimit"
            ForeignOwner => "Driver.Execution.Physical.ForeignOwner"
            ClosedReservation => "Driver.Execution.Physical.ClosedReservation"
            ClosedHolding => "Driver.Execution.Physical.ClosedHolding"
            InvalidCharge => "Driver.Execution.Physical.InvalidCharge"
            ResourceParked => "Driver.Execution.Physical.ResourceParked"
            ChildFundingUnavailable =>
              "Driver.Execution.Physical.ChildFundingUnavailable"
          }
        Driver(Execution(_)) => "Driver.Execution.Other"
        Driver(ManagedValues(_)) => "Driver.ManagedValues"
        Driver(ManagedCompletion(_)) => "Driver.ManagedCompletion"
        Driver(_) => "Driver.Other"
        FinalizationLimit => "FinalizationLimit"
        Estimate(_) => "Estimate"
        MissingOutput => "MissingOutput"
      }
      fail("whole result execution: " + label + " (" + producer_cut.val + ")")
    }
  }
  if producer_result {
    let graph = @strategy.captured_dag_graph(dag)
    let producer_port = @graph.checked_unit_result_port(graph, 0, "out").unwrap()
    let receiving_port = @graph.graph_result_input_port(graph, 0)
      .unwrap()
      .unwrap()
    assert_true(physical_equal(receiving_port, producer_port))
    assert_eq(@results.port_projection_count(producer_port), 2)
    assert_eq(
      @results.publication_strategy(@results.port_order(receiving_port)),
      @results.ProjectedFields,
    )
    assert_eq(refused_bookings.val, 1)
    assert_true(successful_bookings.val > 1)
    let opened = producer_export.val.unwrap()
    assert_true(opened.handoff() is Some(_))
    opened.close()
    assert_true(opened.handoff() is None)
    assert_true(
      @strategy.release_captured_completed_unit_results(
        unit_results.val.unwrap(),
      ),
    )
  }
  if native_execution {
    assert_eq(
      driven,
      Array::makei(
        @strategy.graph_task_count(@strategy.captured_dag_graph(dag)),
        index => index,
      ),
    )
  }
  let expected_rows = file_query
    .map(query => query.1)
    .unwrap_or("[{\"total\":16,\"average\":8}]")
  if numeric_case {
    // Match the original File observer's independent JSON value oracle.
    assert_eq(
      Json::array(execution.rows().unwrap().map(row => @json.parse(row))),
      @json.parse(expected_rows),
    )
  } else {
    assert_eq(
      execution.rows().unwrap(),
      if filtered_rows {
        ["{\"id\":2}"]
      } else if producer_result {
        // The consumer reads the checked Result order through the pinned handoff.
        ["{\"id\":1}", "{\"id\":2}"]
      } else {
        ["{\"id\":2}", "{\"id\":1}"]
      },
    )
  }
  assert_true(@strategy.captured_task_completed(dag, 0))
  let (authority, policy, evidence, invocation, input_cid) = match
    early_evidence {
    Some(value) => value
    None => prepare_source_evidence()
  }
  let publication = match early_publication {
    Some(value) => value
    None => reserve_program_publication(owner, prepared).unwrap()
  }
  let export_limits = installed_managed_publication_limits(
    owner, prepared, 10000000,
  ).unwrap()
  let (bridge, output) = execution
    .prepare_publication_bridge(
      plan.capacity_plan.imports.row,
      plan.capacity_plan.metadata.bridge_entries,
      plan.capacity_plan.metadata.name_bytes,
      export_limits,
    )
    .unwrap()
  let transformation = if selected_result {
    let original_graph = @publication_host.prepared_client_graph(prepared)
    let physical_graph = @strategy.captured_dag_graph(dag)
    assert_false(physical_equal(original_graph, physical_graph))
    assert_true(
      physical_equal(
        @strategy.graph_program(original_graph),
        @strategy.graph_program(physical_graph),
      ),
    )
    assert_true(
      physical_equal(
        @strategy.graph_result_occurrence(original_graph, 0).unwrap(),
        @strategy.graph_result_occurrence(physical_graph, 0).unwrap(),
      ),
    )
    let selection = @publication_host.prepare_client_compiled_result_transformation(
      compiled, 0, 65536, 8192, 64,
    ).unwrap()
    assert_true(
      @publication_host.client_result_transformation_matches(
        selection, prepared, 0,
      ),
    )
    match
      @publication_host.start_captured_managed_result_transformation(
        selection,
        dag,
        0,
        execution.completed_output().unwrap(),
        bridge,
        output,
        export_limits,
      ) {
      Ok(value) => value
      Err(
        @publication_host.CapturedClientResultTransformationIssue::ForeignSelection,
      ) =>
        fail(
          "same original Source Result selection refused as ForeignSelection",
        )
      Err(_) =>
        fail(
          "same original Source Result selection refused at another boundary",
        )
    }
  } else {
    @publication_host.start_captured_managed_result_publication_export(
      dag,
      0,
      execution.completed_output().unwrap(),
      bridge,
      output,
      export_limits,
    ).unwrap()
  }
  let mut transformed = false
  for _ in 0..<10000 {
    let (done, work) = transformation.advance(64).unwrap()
    assert_true(work <= 64)
    if done {
      transformed = true
      break
    }
  }
  assert_true(transformed)
  let stream = transformation.finish().unwrap()
  let wire = StringBuilder()
  while stream.next().unwrap() is Some(chunk) {
    wire.write_string(chunk)
  }
  wire.write_string(stream.finish().unwrap())
  // No authored/inherited order exists: the checked Result uses its
  // canonical field ordering, independently of physical input arrival.
  if numeric_case {
    assert_eq(@json.parse(wire.to_string()), @json.parse(expected_rows))
  } else {
    assert_eq(
      wire.to_string(),
      if filtered_rows {
        "[{\"id\":2}]"
      } else {
        "[{\"id\":1},{\"id\":2}]"
      },
    )
  }
  assert_true(physical_equal(publication.run.unwrap(), dag))
  stream
  .issue_result_evidence(
    if native_retention {
      @publication.publication_contract_identity(
        @publication_host.client_compiled_run_plan(compiled),
      )
    } else {
      authority
    },
    if native_retention {
      [input_cid]
    } else {
      [@publication.run_evidence_value_identity(evidence)]
    },
    @publication.publication_contract_identity(definition),
    policy,
    if native_retention {
      authority
    } else {
      "sha256:" + "5".repeat(64)
    },
    65536,
    8192,
    64,
  )
  .unwrap()
  let retention = if native_retention {
    let originals = @publication_host.client_local_product_common_originals(
      "/Users/operator/.actql-local",
      "2026-11-11T00:00:00.000Z",
      @publication_host.client_local_product_assets(),
    ).unwrap()
    let wire = @utf8.decode(originals.retention_policy) catch {
      _ => fail("original Native retention must be UTF-8")
    }
    let original = @publication.admit_publication_contract(
      "result_retention_policy", wire, 65536, 8192, 64,
    ).unwrap()

    // The unchanged issuer must reject the original baseline policy before
    // the same existing projection binds the actual resolved Source policy.
    assert_true(
      stream.issue_artifact(invocation, original, 65536, 8192, 64)
      is Err(
        @publication_host.Artifact(@publication.ArtifactIssuancePolicyMismatch),
      ),
    )
    let selected = @publication.issue_result_retention_for_data_policy(
      original, policy, 8192, 64, 8,
    ).unwrap()
    assert_true(@publication.result_retention_bounds_equal(original, selected))
    selected
  } else {
    @publication.seal_publication_contract(
      "result_retention_policy",
      "{\"version\":\"actql-result-retention-policy/0.1\",\"retention_contract_cid\":\"sha256:" +
      "8".repeat(64) +
      "\",\"effective_data_policy_cid\":\"" +
      policy +
      "\",\"available_until\":\"2099-01-01T00:00:00.000Z\",\"delete_by\":\"2099-01-02T00:00:00.000Z\",\"extension_ceiling_at\":\"2099-01-03T00:00:00.000Z\",\"metadata_retention_policy_cid\":\"sha256:" +
      "9".repeat(64) +
      "\",\"metadata_delete_by\":\"2099-01-04T00:00:00.000Z\",\"clock_contract_cid\":\"sha256:" +
      "a".repeat(64) +
      "\"}",
      65536,
      8192,
      64,
    ).unwrap()
  }
  match stream.issue_artifact(invocation, retention, 65536, 8192, 64) {
    Ok(_) => ()
    Err(@publication_host.Artifact(@publication.ArtifactIssuancePolicyMismatch)) =>
      fail("original Native Source retention: ArtifactIssuancePolicyMismatch")
    Err(_) => fail("original Native Source retention: another refusal")
  }

  // The backed Native fixture has already observed its output through
  // the physical export above. This snapshot is the Node retained-input path.
  if !producer_result {
    let snapshot = begin_program_snapshot(publication, stream).unwrap()
    let mut snapshot_done = false
    for _ in 0..<10000 {
      let (done, work) = advance_program_snapshot(snapshot, 64).unwrap()
      assert_true(work <= 64)
      if done {
        snapshot_done = true
        break
      }
    }
    assert_true(snapshot_done)
    let retained_result = finish_program_snapshot(snapshot).unwrap()
    assert_true(
      physical_equal(publication.completed_snapshots[0], retained_result),
    )
    assert_true(finish_program_snapshot(snapshot) is Err(ForeignOriginal))
  }
  stream.cancel()
  @execution.close_managed_publication_bridge(bridge)
  assert_true(execution.close())
  assert_true(
    installed_managed_publication_limits(owner, prepared, 100000) is Some(_),
  )
  if !numeric_case {
    assert_true(retire_installed_source_read(read) is Err(_))
    assert_true(@resources.ledger_usage(parent.ledger).live_reservations > 0)
    stopped.val = true
  }
  let mut retired = false
  for _ in 0..<10000 {
    if retire_installed_source_read(read) is Ok(_) {
      retired = true
      break
    }
  }
  assert_true(retired)
  assert_true(retire_installed_managed_run(owner) is Err(CleanupPending))
  @resources.return_preparation_body_borrow(holder).unwrap() |> ignore
  if backed is Some((_, access, _, _, _)) {
    assert_true(
      retire_installed_managed_run(owner) is Err(Resource(Unavailable)),
    )
    @resources.report_imported_child_ledger(backed_frame.unwrap()).unwrap()
    @resources.retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
  }
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "whole Source executes its authored root and publishes the same original Result before release" {
  whole_source_result_publication_fixture(true)
}

///|
test "whole Source ordinary publication completes with non-retained output on the same parent" {
  whole_source_result_publication_fixture(false)
}

///|
test "whole Source compiled Result selection follows its original physical graph view" {
  whole_source_result_publication_fixture(false, selected_result=true)
}

///|
test "filtered root Source selects complete input before Plan and publishes its same original Result" {
  whole_source_result_publication_fixture(
    false,
    selected_result=true,
    filtered_root=true,
  )
}

///|
test "root Source preserves its actual filter and Result while acquiring the complete original input" {
  whole_source_result_publication_fixture(
    false,
    selected_result=true,
    filtered_rows=true,
  )
}

///|
test "Native Whole bridge borrows its SAME physical Plan geometry and task-loop inventory" {
  whole_source_result_publication_fixture(false, native_geometry=true)
}

///|
test "Native Whole execution retains its bound Plan and refuses copied or unbound Runs" {
  whole_source_result_publication_fixture(
    false,
    native_geometry=true,
    native_execution=true,
  )
}

///|
test "original Native File CASE16 and AVG8 executes both Whole tasks through publication and cleanup" {
  whole_source_result_publication_fixture(
    false,
    selected_result=true,
    native_geometry=true,
    native_execution=true,
    numeric_case=true,
  )
}

///|
test "original Whole input cannot enter Source-free task execution or spend another attempt" {
  whole_source_result_publication_fixture(
    false,
    selected_result=true,
    native_geometry=true,
    numeric_case=true,
    source_free_refusal=true,
  )
}

///|
// Exercise the actual same-body resize with the fixture's explicit backed
// region. The held blocker leaves exactly one retained byte short.
fn book_whole_fixture_producer_capacity(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  capacity : @execution.ExecutionCapacity,
  one_short~ : Bool,
) -> Bool {
  let quote_r = @execution.execution_capacity_retained_bytes(capacity)
  let quote_e = @execution.execution_capacity_execution_bytes(capacity)
  guard installed_managed_preparation_admission_original(
      owner, prepared, request,
    )
    is Some(admission) &&
    owner.ledger is Some(ledger) &&
    @resources.prepared_run_native_capacity(admission, prepared, ledger)
    is Ok((r, e)) &&
    @execution.checked_preparation_add_product(r, quote_r, 1L) is Some(target_r) &&
    @execution.checked_preparation_add_product(r, quote_e, 1L) is Some(peak) else {
    return false
  }
  let target_e = Int64::max(e, peak)
  let before = @resources.ledger_usage(ledger)
  if one_short {
    let available = @resources.ledger_limits(ledger).retained_bytes -
      before.held_bytes -
      before.reserved_retention_bytes
    guard available >= quote_r &&
      @resources.reserve_capacity(ledger, available - quote_r + 1L, 0L)
      is Ok(blocker) else {
      return false
    }
    let full = @resources.ledger_usage(ledger)
    let result = @resources.grow_prepared_run_native_work_capacity(
      admission, prepared, ledger, target_r, target_e,
    )
    let unchanged = @resources.ledger_usage(ledger) == full
    let retired = @resources.settle_capacity(ledger, blocker) is Ok(_)
    return result is Err(Resource(RetentionLimit)) && unchanged && retired
  }
  guard @resources.grow_prepared_run_native_work_capacity(
      admission, prepared, ledger, target_r, target_e,
    )
    is Ok(_) &&
    @resources.prepared_run_native_capacity(admission, prepared, ledger)
    is Ok((reserved_r, reserved_e)) else {
    return false
  }
  reserved_r == target_r && reserved_e == target_e
}

///|
test "installed Whole receiver consumes a wider funded producer Result before dispatch" {
  whole_source_result_publication_fixture(
    false,
    native_geometry=true,
    native_execution=true,
    producer_result=true,
  )
}

///|
test "Native original CASE16 AVG8 incremental Source identity reaches publication and cleanup" {
  whole_source_result_publication_fixture(
    false,
    selected_result=true,
    native_geometry=true,
    native_execution=true,
    numeric_case=true,
    native_identity=true,
  )
}

///|
test "declared File projection returns its original response workspace before Whole validation" {
  whole_source_result_publication_fixture(
    false,
    selected_result=true,
    native_geometry=true,
    native_execution=true,
    numeric_case=true,
    native_identity=true,
    projected_file=true,
  )
}

///|
test "declared File controls use the source window without prepaying the full output policy" {
  for
    query in [
      (
        "SELECT trend, 1 AS n FROM warehouse.usage_30d", "[{\"trend\":\"down\",\"n\":1},{\"trend\":\"flat\",\"n\":1}]",
      ),
      ("SELECT COUNT(*) AS n FROM warehouse.usage_30d", "[{\"n\":2}]"),
      (
        "SELECT SUM(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS total FROM warehouse.usage_30d",
        "[{\"total\":16}]",
      ),
      (
        "SELECT AVG(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS average FROM warehouse.usage_30d",
        "[{\"average\":8}]",
      ),
      (
        "SELECT SUM(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS total, AVG(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS average FROM warehouse.usage_30d",
        "[{\"total\":16,\"average\":8}]",
      ),
    ] {
    let ceiling = client_local_materialized_row_ceiling(
      client_local_resource_policy(),
    ).unwrap()
    for projection_rows in [4096, ceiling] {
      whole_source_result_publication_fixture(
        false,
        selected_result=true,
        native_geometry=true,
        native_execution=true,
        numeric_case=true,
        native_identity=true,
        projected_file=true,
        projection_rows~,
        file_query=Some(query),
      )
    }
  }
}

///|
test "Native original CASE16 AVG8 retains original finite bounds under resolved Source policy" {
  whole_source_result_publication_fixture(
    false,
    selected_result=true,
    native_geometry=true,
    native_execution=true,
    numeric_case=true,
    native_identity=true,
    native_retention=true,
  )
}

///|
// Exact authored mock/data.json from the tracked churn-risk-mock template.
let whole_native_numeric_source_document : String = "{\n  \"crm\": {\n    \"Account\": {\n      \"key\": [\n        \"id\"\n      ],\n      \"rows\": [\n        {\n          \"id\": \"001Acme\",\n          \"name\": \"Acme Corp\",\n          \"description\": \"Evaluating a competitor; usage down since June.\",\n          \"Churn_Risk__c\": \"low\",\n          \"Risk_Reason__c\": null\n        },\n        {\n          \"id\": \"001Globex\",\n          \"name\": \"Globex Inc\",\n          \"description\": \"Several support tickets about the new pricing.\",\n          \"Churn_Risk__c\": \"medium\",\n          \"Risk_Reason__c\": null\n        }\n      ]\n    }\n  },\n  \"warehouse\": {\n    \"usage_30d\": {\n      \"key\": [\n        \"account_id\"\n      ],\n      \"rows\": [\n        {\n          \"account_id\": \"001Acme\",\n          \"active_users\": 4,\n          \"trend\": \"down\"\n        },\n        {\n          \"account_id\": \"001Globex\",\n          \"active_users\": 12,\n          \"trend\": \"flat\"\n        }\n      ]\n    }\n  }\n}\n"

///|
/// Already supplied test inputs use the installed receiver. The task-order
/// fixture also drives the same configured kernel explicitly to inspect its
/// operation inputs.
fn prepare_retained_file_fixture_scope(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  quantum : Int32,
  rounds : Int32,
  current : () -> Bool,
  scheduled_model~ : LocalScheduledModelDriver? = None,
  drive_task~ : ((Int32, @local_driver.LocalManagedDispatchOperations[Int32]) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
  prepare_task~ : ((Int32, LocalTaskPreparation) -> Result[
    Unit,
    LocalValuesExecutionIssue,
  ])? = None,
) -> Result[
  LocalValuesTaskExecutionScope[LocalValuesExecution],
  LocalValuesExecutionFailure,
] {
  if drive_task is None {
    return prepare_installed_pending_source_scope(
      owner,
      prepared,
      request,
      setup,
      quantum,
      rounds,
      current,
      (_, _, _) => Err(UnsupportedGraph),
      _ => UnsupportedGraph,
      capture_received=(_, _entry : Unit) => Err(UnsupportedGraph),
      keyed=None,
      scheduled_model~,
      prepare_source_predecessors=None,
      prepare_task~,
    )
  }
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  guard installed_managed_preparation_admission_original(
      owner, prepared, request,
    )
    is Some(_) &&
    owner.captured_preparation is Some(plan) &&
    owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    physical_equal(plan.graph, @strategy.captured_dag_graph(run)) else {
    return Err(failed_local_values_execution(UnsupportedGraph))
  }
  let whole = !plan.whole_sources.is_empty()
  prepare_local_tasks_guarded(
    setup,
    quantum,
    rounds,
    current,
    finish_local_values_execution,
    first=@strategy.graph_captured_prefix(plan.graph),
    prepare_source_receipt=(_, _) => Ok(None),
    whole_source=if whole { Some(plan) } else { None },
    captured_source=if whole { None } else { Some(plan) },
    scheduled_model~,
    drive_task~,
    prepare_task~,
  )
}
