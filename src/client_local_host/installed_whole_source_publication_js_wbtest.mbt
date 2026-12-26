///|
// Actual existing Request check/compiler/adoption, declared Source and RowRun.
// Physical Account/transport/stop are explicit ports, not normal acceptance.
async test "whole input publication binds the same RowRun originals and one adopted invocation" {
  check_whole_source_publication_fixture(pending=false)
}

///|
async test "cooperative Whole Source attaches its checked input before Compute" {
  check_whole_source_publication_fixture(pending=true)
}

///|
async test "ordered query publishes only Take and retires the same pending Read" {
  check_whole_source_publication_fixture(pending=true, ordered=true)
}

///|
async fn check_whole_source_publication_fixture(
  pending~ : Bool,
  ordered~ : Bool = false,
) -> Unit {
  let declaration = if ordered {
    let schema = "{\"id\":{\"nullable\":false,\"type\":\"number\"}}"
    @row_source_host.generate_relation_row_declaration(
      "pure-provider",
      "fixture",
      "fixture/0.1",
      [
        {
          resource: "records",
          resource_kind: "record",
          schema_wire: schema,
          schema_cid: "sha256:" + @sha.text_hex(schema).unwrap(),
          request_schema_wire: None,
          facts_wire: Some(
            "{\"relation_keys\":{\"candidate_keys\":[[\"id\"]]}}",
          ),
          acquisition_wire: None,
        },
      ],
      {
        max_bytes: 1000000,
        max_nodes: 100000,
        max_depth: 100,
        max_views: 1,
        max_fields: 1,
      },
    ).unwrap()
  } else {
    pure_provider_declaration()
  }
  let document =
    #|{"version":"actql/0.1","id":"whole-source-plan","stages":[{"id":"read","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"out":{"from":{"stage":"read","result":"out"}}}}
  let document = if ordered {
    document.replace_all(
      old="{\"select\":[\"id\"]",
      new="{\"sort\":[{\"id\":\"asc\"}],\"as\":\"sorted\"},{\"take\":{\"count\":1}",
    )
  } else {
    document
  }
  let (parent, child, _, input) = registration_parent_fixture(
    text=document,
    environment=Some(pure_provider_environment(declaration)),
  )
  guard finish_program_check_preparation(child) is @checked.Checked(_) else {
    fail("unfiltered whole Source must check")
  }
  let prepared = compile_program_check_preparation(
    child,
    @publication_host.client_standard_program_preparation_limits(),
  )
  assert_true(
    physical_equal(
      continue_request_program_preparation(parent, input).unwrap(),
      prepared,
    ),
  )
  reserve_request_program_plan(parent, input).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "whole-source-plan",
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let provider = installed_json_source_reader_capacity(
    [4, 6, 3, 4, 2, 3, 2, 2, 5, 7, 8, 2, 9, 10, 11, 4],
    1,
    3,
  ).unwrap()
  let selected = select_installed_source_input(prepared, request, 0, 0).unwrap()
  guard selected is @sourceviews.WholeInputRoute(original) else {
    fail("unfiltered Source must select whole input before Plan construction")
  }
  assert_eq(
    @strategy.graph_captured_prefix(
      @publication_host.prepared_client_graph(prepared),
    ),
    1,
  )
  let source = prepare_installed_whole_source_capacity(
    prepared,
    original,
    declaration,
    contracts,
    {
      max_rows: 128,
      page: { max_bytes: 4096, max_nodes: 1000, max_depth: 20, max_rows: 128, },
      retention: {
        max_nodes: 10000,
        max_text_bytes: 10000,
        max_depth: 20,
        max_work: 1000000,
      },
      wire: {
        max_columns: 1,
        max_order_work: 10000,
        max_bytes: 20000,
        max_nodes: 10000,
        max_depth: 20,
      },
    },
    Some(provider),
  ).unwrap()
  let plan = prepare_installed_managed_whole_source_plan(
    prepared,
    request,
    source,
    4096L,
    4096L,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    retained_output=true,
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
      | ModelQuery(_)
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
        Graph(_) => "Graph"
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
    Err(ValuesCompilation(_)) => fail("whole module: ValuesCompilation")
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
  let (read, original, acquisition, _) = begin_installed_managed_whole_source_read(
    owner, prepared, request, declaration,
  ).unwrap()
  assert_true(physical_equal(original, source.original))
  assert_true(physical_equal(acquisition, source.acquisition))
  let stopped = Ref(false)
  let run = start_installed_whole_source_read_rows(
    read,
    acquisition,
    "whole-input-plan",
    _ => true,
    4096L,
    4096L,
  ).unwrap()
  @row_source_host.begin_row_run_with_page_limits(
    run,
    { max_bytes: 4096, max_nodes: 1000, max_depth: 20, max_rows: 128, },
    128,
  ).unwrap()
  let responses = @row_source_host.borrow_row_input_run_responses(
    run, acquisition,
  ).unwrap()
  @row_source_host.bind_row_run_response_borrow_cleanup(responses, () => {
    stopped.val
  }).unwrap()
  if ordered {
    let limits = @row_source_host.row_input_acquisition_limits(acquisition)
    let generated = @row_source_host.row_input_ordered_output_context(
      acquisition, 1,
    ).unwrap()
    let sequence = @execution.completion_preparation_sequence(generated)
    guard @lower.sequence_step(sequence, 1) is Some(@lower.RowStep(take)) else {
      fail("no Take")
    }
    let buffer = @execution.prepare_bounded_admitted_output(
      @lower.sequence_owner(sequence),
      @pipeline.Step(1),
      1,
      limits.retention,
    ).unwrap()
    let companion = @row_source_host.reserve_row_input_companion(
      run,
      acquisition,
      @execution.execution_capacity(4096L, 8192L).unwrap(),
      () => @execution.finish_admitted_output_reclamation(buffer),
    ).unwrap()
    @execution.append_admitted_output_wire(buffer, "{\"id\":1}", {
      max_bytes: 4096,
      max_nodes: 100,
      max_depth: 20,
      max_text_bytes: 4096,
    }).unwrap()
    let rows = @execution.finish_admitted_output(buffer).unwrap()
    let port = @execution.prepare_trusted_output_port(
      generated,
      @pipeline.Step(1),
      1,
      4096,
      fn(_ : Unit) { Some(rows) },
    ).unwrap()
    let output = @execution.complete_trusted_output(port, ()).unwrap()
    @row_source_host.finish_ordered_row_query(
      run,
      acquisition,
      companion,
      {
        fields_cid: "sha256:" + "3".repeat(64),
        validation_cid: "sha256:" + "4".repeat(64),
        result_cid: "sha256:" + "5".repeat(64),
        count: 1L,
        offset: 0L,
        validated_rows: 2,
        transfer_bytes: 16L,
      },
      @publication_host.client_request_identity_record_wire(request).unwrap(),
      @publication_host.client_request_authority_scope_cid(request),
      live => {
        @query.capture_trusted_ordered_query(
          original,
          @row_source_host.row_input_program(acquisition),
          sequence,
          take,
          10000,
          output,
          2,
          limits.wire,
          {
            registration: "fixture",
            steps: [
              @environment.SourcePushdownStepDecision::{
                step: 0,
                operation: OrderBy,
                decision: Exact,
              },
              { step: 1, operation: Limit, decision: Exact, },
            ][:],
          },
          live,
        )
      },
    ).unwrap()
  } else {
    let body = @utf8.encode("[{\"id\":2},{\"id\":1}]")
    let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
    @row_source_host.accept_charged_row_run_page(run, charge, body).unwrap()
    |> ignore
    @row_source_host.finish_row_run(run).unwrap()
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
  }
  let capture = @row_source_host.capture_row_run(run).unwrap()
  let captured = @row_source_host.row_capture_source(capture).unwrap()
  assert_eq(
    @query.captured_source_row_count(captured),
    Some(if ordered { 1 } else { 2 }),
  )
  if ordered {
    assert_true(@row_source_host.row_capture_original_read(capture) is None)
    assert_true(@row_source_host.capture_row_run(run) is Err(_))
  }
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
  let identity = @query.identify_captured_source_relation(
    captured,
    128,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  ).unwrap()
  let logical = if ordered {
    assert_true(
      @publication_host.issue_captured_whole_source_input_logical(
        plan.graph,
        captured,
        identity,
        original,
      )
      is Err(_),
    )
    @publication_host.issue_selected_source_logical(
      plan.graph,
      captured,
      identity,
      original,
    ).unwrap()
  } else {
    @publication_host.issue_captured_whole_source_input_logical(
      plan.graph,
      captured,
      identity,
      original,
    ).unwrap()
  }
  let authority = if ordered {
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
  let tight = @utf8.encode(@publication.run_evidence_value_json(evidence)).length() -
    1
  assert_true(
    @publication_host.issue_client_compiled_whole_source_invocation(
      compiled, definition, captured, identity, original, evidence, logical, authority,
      policy, "2026-10-30T00:00:00.000Z", "2026-10-30T00:00:01.000Z", tight, 8192,
      64,
    )
    is Err(_),
  )
  let (observation, invocation) = issue_program_whole_source_publication_invocation(
    owner, prepared, compiled, definition, capture, identity, evidence, logical,
    authority, policy, "2026-10-30T00:00:00.000Z", "2026-10-30T00:00:01.000Z", 65536,
    8192, 64,
  ).unwrap()
  assert_true(physical_equal(owner.publication_definition.unwrap(), definition))
  assert_true(physical_equal(owner.publication_invocation.unwrap(), invocation))
  assert_true(
    @publication.run_evidence_value_json(observation).contains(
      @publication.run_evidence_value_identity(evidence),
    ),
  )
  assert_true(
    issue_program_whole_source_publication_invocation(
      owner, prepared, compiled, definition, capture, identity, evidence, logical,
      authority, policy, "2026-10-30T00:00:00.000Z", "2026-10-30T00:00:01.000Z",
      65536, 8192, 64,
    )
    is Err(WrongPhase),
  )
  let (setup, dag, _) = if pending {
    open_installed_managed_pending_capture_host(owner, prepared, request)
  } else {
    open_installed_managed_capture_host(owner, prepared, request, [captured])
  }
  match reserve_program_publication(owner, prepared) {
    Ok(_) => ()
    Err(ForeignOriginal) => fail("reserve publication: ForeignOriginal")
    Err(WrongPhase) => fail("reserve publication: WrongPhase")
    Err(Policy) => fail("reserve publication: Policy")
    Err(Capacity(_)) => fail("reserve publication: Capacity")
    Err(CapacityExceeded(_)) => fail("reserve publication: CapacityExceeded")
    Err(_) => fail("reserve publication: Other")
  }
  assert_false(@strategy.captured_task_completed(dag, 0))
  assert_eq(@strategy.next_captured_task(dag), Some(0))
  let executed = if pending {
    let acquired : Array[(Int32, Int32, Int32, Int32)] = []
    let tasks = prepare_installed_pending_source_scope(
      owner,
      prepared,
      request,
      setup,
      1,
      10000,
      () => true,
      async fn(slot, original, ledger) noraise {
        @async.pause()
        let { task, occurrence, subject, } = slot
        guard physical_equal(original, owner) &&
          physical_equal(ledger, parent.ledger) &&
          @strategy.next_captured_task(dag) == Some(task) &&
          !@strategy.captured_task_completed(dag, task) else {
          return Err(UnsupportedGraph)
        }
        acquired.push((task, occurrence, subject.stage, subject.input))
        Ok(capture)
      },
      _ => MissingOutput,
    ).unwrap()
    let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
    let (executed, _) = drive_scheduled_local_task_execution(
      tasks,
      1,
      authorize,
      () => 0.0,
      () => true,
    ).unwrap()
    assert_eq(acquired, [(0, 0, 0, 0)])
    if ordered {
      let saved = @strategy.captured_task_output(dag, 0, @pipeline.Step(1)).unwrap()
      assert_eq(@execution.completed_row_count(saved), 1)
      assert_eq(
        @execution.completed_output_row_wire(saved, 0, 4096, 100, 20).unwrap(),
        "{\"id\":1}",
      )
      let exported = executed
        .prepare_result_export(
          0,
          {
            max_bytes: 4096,
            max_nodes: 100,
            max_depth: 20,
            max_text_bytes: 4096,
          },
          1,
          4096,
          limits,
        )
        .unwrap()
      while true {
        let (progress, _, _, issue) = exported.stream.advance_whole_rows(32, 1)
        assert_true(issue is None)
        if progress.unwrap().complete {
          break
        }
      }
      exported.stream.finish().unwrap() |> ignore
      assert_eq(exported.stream.row_count().unwrap(), 1)
      exported.close()
      assert_true(@strategy.ordered_query_dag_matches(dag, 0, captured))
    } else {
      let actual = executed.rows().unwrap()
      actual.sort()
      assert_eq(actual, ["{\"id\":1}", "{\"id\":2}"])
    }
    Some(executed)
  } else {
    @row_source_host.check_row_input_compute_binding(capture, dag, 0).unwrap()
    None
  }
  assert_true(
    installed_managed_publication_limits(owner, prepared, 100000) is Some(_),
  )
  assert_true(retire_installed_source_read(read) is Err(_))
  assert_true(@resources.ledger_usage(parent.ledger).live_reservations > 0)
  stopped.val = true
  let mut retired = false
  for _ in 0..<10000 {
    if retire_installed_source_read(read) is Ok(_) {
      retired = true
      break
    }
  }
  assert_true(retired)
  if executed is Some(value) {
    assert_true(value.close())
  }
  assert_true(retire_installed_managed_run(owner) is Err(CleanupPending))
  @resources.return_preparation_body_borrow(holder).unwrap() |> ignore
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}
