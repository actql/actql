///|
// Actual existing Request check/compiler/adoption, declared Source and RowRun.
// Physical Account/transport/stop are explicit ports, not normal acceptance.
async test "whole input publication binds the same RowRun originals and one adopted invocation" {
  check_whole_source_publication_fixture(pending=false)
}

///|
async test "cooperative Whole Source attaches its checked input before Compute" {
  check_whole_source_publication_fixture(pending=true)
  check_whole_source_publication_fixture(pending=true, already_supplied=true)
}

///|
async test "publication uses the bound Whole port when the original plan offered Query capture" {
  check_whole_source_publication_fixture(
    pending=true,
    already_supplied=true,
    original_query=true,
  )
}

///|
async test "ordered query publishes only Take and retires the same pending Read" {
  for offset in 0..<4 {
    check_whole_source_publication_fixture(
      pending=true,
      ordered=true,
      offset~,
      host_only=true,
    )
  }
  for (offset, invalid) in [(0, 0), (1, 0), (2, 0), (3, 0), (0, 1), (0, 2)] {
    check_whole_source_publication_fixture(
      pending=true,
      ordered=true,
      offset~,
      invalid~,
    )
  }
}

///|
async test "a refused ordered attempt cannot publish or reacquire its original Take" {
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    ordered_attempt=RefuseOrderedAttempt,
  )
}

///|
async test "the original Whole Read keeps a companion-only capacity refusal and runs its offset once" {
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    offset=1,
    host_only=true,
    companion_tight=true,
  )
}

///|
async test "an ordered receipt stops at its single commit notification" {
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    ordered_attempt=StopAfterOrderedAttempt,
  )
}

///|
async test "an earlier residual Filter prevents warehouse Sort and Take delegation" {
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    earlier_filter=true,
  )
}

///|
async test "warehouse validation retains the full Int64 count under the slice row limit" {
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    full_rows=9223372036854775807L,
  )
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    full_rows=9223372036854775807L,
    invalid=2,
  )
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    full_rows=9L,
    offset=9,
  )
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    full_rows=9L,
    take_count=9,
  )
  check_whole_source_publication_fixture(
    pending=true,
    ordered=true,
    full_rows=9L,
    take_count=9,
    offset=8,
  )
}

///|
test "published SQL and Pipe share the checked Source ordered slice" {
  let declaration = ordered_source_test_declaration()
  let environment = pure_provider_environment(declaration)
  let view = declaration.views[0]
  let publication : Json = {
    "environmentCid": Json::string(
      @checked.checking_environment_cid(environment),
    ),
    "aliases": [
      {
        "name": "records",
        "sourceRef": Json::string(view.source_ref),
        "sourceViewContractCid": Json::string(view.view_cid),
        "schemaContractCid": Json::string(view.carrier_schema_cid),
      },
    ],
  }
  let selected = @source_publication.prepare_published_query_environment(
    environment,
    publication.stringify(),
  ).unwrap()
  let inputs : Array[(@frontend.Format, String, Bool)] = [
    (
      @frontend.Sql,
      "SELECT id, score FROM records ORDER BY score ASC NULLS LAST LIMIT 1 |> RESULT chosen",
      true,
    ),
    (
      @frontend.Text,
      "FROM records |> SELECT id, score |> ORDER BY score ASC NULLS LAST |> LIMIT 1 |> RESULT chosen",
      true,
    ),
    (
      @frontend.Sql,
      "SELECT id FROM records ORDER BY score ASC NULLS LAST LIMIT 1 |> RESULT chosen",
      true,
    ),
    (
      @frontend.Sql,
      "SELECT id, score AS grade FROM records ORDER BY grade ASC NULLS LAST LIMIT 1 |> RESULT chosen",
      false,
    ),
    (
      @frontend.Text,
      "FROM records |> SELECT id, score, score IS NULL AS mark |> ORDER BY score ASC NULLS LAST |> LIMIT 1 |> RESULT chosen",
      false,
    ),
  ]
  for (format, text, delegates) in inputs {
    let (lowered, catalog) = @source_publication.lower_prepared_published_query(
      selected,
      environment,
      text,
      format,
      None,
      public_primary=true,
    ).unwrap()
    let prepared = @publication_host.prepare_parsed_effect_free_client_program(
      lowered.program.unwrap(),
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
      source_catalog=Some(catalog),
    ).unwrap()
    let graph = @publication_host.prepared_client_graph(prepared)
    assert_eq(@strategy.graph_task_count(graph), 1)
    guard test_select_checked_installed_source_input(prepared, 0, 0, 10000)
      is @sourceviews.WholeInputRoute(original) else {
      fail("ordered reads must keep the Whole Source proof")
    }
    let prefix = @sourceviews.source_acquisition_unary_steps(original, 10000).unwrap()
    match @query.ordered_source_steps(original, prefix) {
      Some(ordered) => {
        assert_true(delegates)
        assert_true(
          ordered.sort < ordered.take && ordered.take <= ordered.output,
        )
      }
      None => assert_false(delegates)
    }
    let program = @strategy.graph_program(graph)
    let mode = @sourceviews.source_acquisition_mode(original)
    let declaration = @context.program_identity_source_pushdown(
      @checked.source_identity(program),
      @sourceviews.selected_contract(@sourceviews.mode_input(mode)),
    )
    let limits : @planning.SourcePushdownLimits = {
      work: 10000,
      bindings: 20,
      name_bytes: 1000,
      expression: {
        max_work: 10000,
        max_nodes: 100,
        max_depth: 10,
        max_literal_nodes: 100,
        max_literal_text_bytes: 1000,
      },
    }
    let capability : @planning.SourcePushdownCapability = {
      declaration,
      assess: requirement => {
        match requirement {
          OrderKeys(_) | LimitRows(..) => Exact
          _ => Residual(SemanticMismatch)
        }
      },
    }
    let direct = installed_direct_occurrences_owned(Pure(prepared)).unwrap()
    for installed in [None, Some(capability)] {
      let assessment = @planning.assess_checked_source_pushdown(
        WholeInputRoute(original),
        @strategy.graph_task_owner(graph, 0).unwrap(),
        installed,
        limits,
      ).unwrap()
      let bound = @publication_host.plan_client_source_decisions(
          direct,
          [OriginalRead(original, assessment)],
          10000,
        )
        .unwrap()
        .bind()
        .unwrap()
      let entry = bound.bound_source_decisions().unwrap().at(0).unwrap()
      let supply = match entry.delivery {
        OrderedCandidate(candidate) => {
          assert_true(delegates && installed is Some(_))
          assert_eq(candidate.output.task, 0)
          assert_eq(
            candidate.output.target,
            @pipeline.Step(candidate.take.output_step),
          )
          assert_eq(candidate.prefix.at_receipt, candidate.take.output_step)
          candidate.supply
        }
        Supply(ports) => {
          assert_true(!delegates || installed is None)
          ports
        }
        _ => fail("an ordered candidate must retain its original input")
      }
      assert_eq(supply.length(), 1)
      assert_eq(supply[0].consumer, 0)
      assert_eq(supply[0].input, 0)
      assert_eq(entry.residual_unary_steps().to_owned(), prefix)
      assert_eq(bound.task_source_decisions(0).unwrap().to_owned(), [0])
    }
  }
}

///|
fn ordered_source_test_declaration() -> @row_source_host.RowDeclaration {
  let schema =
    #|{"id":{"nullable":false,"type":"int64"},"score":{"nullable":true,"type":"int64"}}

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
        facts_wire: Some("{\"relation_keys\":{\"candidate_keys\":[[\"id\"]]}}"),
        acquisition_wire: None,
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 2,
    },
    pushdown=Some([[OrderBy, Limit]]),
  ).unwrap()
}

///|
priv enum OrderedAttemptFixture {
  AllowOrderedAttempt
  RefuseOrderedAttempt
  StopAfterOrderedAttempt
}

///|
async fn check_whole_source_publication_fixture(
  pending~ : Bool,
  already_supplied~ : Bool = false,
  ordered~ : Bool = false,
  offset~ : Int32 = 0,
  invalid~ : Int32 = 0,
  full_rows~ : Int64 = 3L,
  take_count~ : Int32 = 1,
  host_only~ : Bool = false,
  companion_tight~ : Bool = false,
  earlier_filter~ : Bool = false,
  original_query~ : Bool = false,
  ordered_attempt~ : OrderedAttemptFixture = AllowOrderedAttempt,
) -> Unit {
  let declaration = if ordered {
    ordered_source_test_declaration()
  } else if original_query {
    let schema =
      #|{"id":{"nullable":false,"type":"number"}}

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
          facts_wire: None,
          acquisition_wire: None,
          request_schema_wire: None,
        },
      ],
      {
        max_bytes: 1000000,
        max_nodes: 100000,
        max_depth: 100,
        max_views: 1,
        max_fields: 1,
      },
      pushdown=Some([[Filter, Projection]]),
    ).unwrap()
  } else {
    pure_provider_declaration()
  }
  let document =
    #|{"version":"actql/0.1","id":"whole-source-plan","stages":[{"id":"read","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"out":{"from":{"stage":"read","result":"out"}}}}
  let document = if ordered {
    document.replace_all(
      old="{\"select\":[\"id\"]",
      new="{\"sort\":[{\"score\":\"asc\"}],\"as\":\"sorted\"},{\"take\":{\"count\":\{take_count},\"offset\":\{offset}}",
    )
  } else {
    document
  }
  let document = if earlier_filter {
    document.replace_all(
      old="\"steps\":[",
      new="\"steps\":[{\"filter\":{\"is_null\":{\"field\":\"score\"}}},",
    )
  } else {
    document
  }
  let document = if original_query {
    document.replace(
      old="\"steps\":[",
      new="\"steps\":[{\"filter\":\"id > 0\"},",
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
  if earlier_filter {
    let original = match
      test_select_installed_source_input(prepared, request, 0, 0) {
      @sourceviews.WholeInputRoute(value) => value
      @sourceviews.QueryRoute(query) =>
        @sourceviews.derive_source_acquisition(
          @sourceviews.query_acquisition_owner(query),
          @sourceviews.query_acquisition_source_index(query),
          10000,
        ).unwrap()
    }
    let prefix = @sourceviews.source_acquisition_unary_steps(original, 10000).unwrap()
    assert_eq(prefix, [0, 1, 2])
    assert_true(@query.ordered_source_steps(original, prefix) is None)
    return
  }
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
    if ordered {
      2
    } else {
      1
    },
    3,
  ).unwrap()
  let selected = test_select_installed_source_input(prepared, request, 0, 0)
  // At this public root the installed selector chooses Whole. The
  // underlying checked occurrence can still have offered a Query capture.
  guard selected is @sourceviews.WholeInputRoute(original) else {
    fail("the existing publication must select its Whole Source")
  }
  assert_eq(
    @strategy.graph_captured_prefix(
      @publication_host.prepared_client_graph(prepared),
    ),
    1,
  )
  let row_limit = if ordered { 8 } else { 128 }
  let page : @row_source_host.RowPageLimits = {
    max_bytes: 4096,
    max_nodes: 1000,
    max_depth: 20,
    max_rows: row_limit,
  }
  let source = prepare_installed_whole_source_capacity(
    prepared,
    original,
    declaration,
    contracts,
    {
      max_rows: row_limit,
      page,
      retention: {
        max_nodes: 10000,
        max_text_bytes: 10000,
        max_depth: 20,
        max_work: 1000000,
      },
      wire: {
        max_columns: if ordered {
          2
        } else {
          1
        },
        max_order_work: 10000,
        max_bytes: 20000,
        max_nodes: 10000,
        max_depth: 20,
      },
    },
    Some(provider),
  ).unwrap()
  let source = if ordered {
    // Test transport is supplied below. The admitted AsyncQuery reader is
    // the same physical kind as the warehouse's validation/slice reader.
    source.with_adopted_http_reader(AsyncQuery(_ => Err(InvalidResponse)))
  } else {
    source
  }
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
  if original_query {
    assert_eq(
      @publication_host.client_direct_acquisition_binding_at(
        plan.direct_occurrences.unwrap(),
        0,
      ),
      Some(@publication_host.CaptureTask(0)),
    )
    assert_true(installed_plan_query_capacity(plan, 0) is None)
    guard plan.graph.direct_source_decision(0) is Ok(decision) &&
      decision.whole_read_ports(source.original) is Some(ports) else {
      fail("the admitted Whole Read must own the actual receiver")
    }
    assert_eq(ports.length(), 1)
    assert_eq((ports[0].consumer, ports[0].input), (0, 0))
  }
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
  @row_source_host.begin_row_run_with_page_limits(run, page, row_limit).unwrap()
  let responses = @row_source_host.borrow_row_input_run_responses(
    run, acquisition,
  ).unwrap()
  @row_source_host.bind_row_run_response_borrow_cleanup(responses, () => {
    stopped.val
  }).unwrap()
  let expected_rows = if ordered {
    Int64::min(
      take_count.to_int64(),
      Int64::max(0L, full_rows - offset.to_int64()),
    ).to_int()
  } else {
    1
  }
  let score_wire = if offset == 2 { "null" } else { "\"4\"" }
  let expected_row = "{\"id\":\"\{offset + 1}\",\"score\":\{score_wire}}"
  let pushed = ordered && !host_only
  if host_only {
    let selected = installed_http_source_read_selection(
      OriginalWholeRead(read, original, acquisition, source),
      "remote",
      "sha256:" + "6".repeat(64),
    )
    let prepared_order = selected.prepare_ordered_query().unwrap().unwrap()
    if companion_tight {
      let ledger = parent.ledger
      let before = @resources.ledger_usage(ledger)
      let remaining = @resources.ledger_limits(ledger).execution_bytes -
        before.reserved_execution_bytes
      let quote = @execution.execution_capacity(0L, remaining + 1L).unwrap()
      guard @row_source_host.reserve_row_input_companion(
          run,
          acquisition,
          quote,
          () => true,
        )
        is Err(Physical(ExecutionLimit) as issue) else {
        return fail(
          "expected only the optional companion reservation to refuse",
        )
      }
      let steps = prepared_order.decision.pushdown_steps()
      retain_installed_source_order_fallback(
        read,
        run,
        steps,
        OrderedCompanionCapacity(issue),
      ).unwrap()
      assert_true(
        read.order_residual
        is Some(
          { stopped_by: OrderedCompanionCapacity(Physical(ExecutionLimit)), .. },
        ),
      )
      assert_eq(@resources.ledger_usage(ledger), before)
    } else {
      assert_true(
        prepared_order.render(
          "SELECT id, score FROM selected_records",
          {
            identifier: name => name,
            field_projection: (name, _) => Ok((None, name)),
            comparable: _ => false,
            witness_projection: (name, _) => name,
          },
          8192,
        )
        is Ok(None),
      )
    }
    guard read.order_residual.bind(installed_source_order_residual_steps)
      is Some(steps) else {
      fail("the original whole Read must retain the fallback reason")
    }
    assert_eq(
      steps[0].decision,
      Residual(
        if companion_tight {
          ImplementationUnavailable
        } else {
          SemanticMismatch
        },
      ),
    )
    assert_true(steps[1].decision is Residual(EarlierResidual))
  }
  if pushed {
    let selected = installed_http_source_read_selection(
      OriginalWholeRead(read, original, acquisition, source),
      "remote",
      "sha256:" + "6".repeat(64),
    )
    let prepared_order = selected.prepare_ordered_query().unwrap().unwrap()
    guard plan.graph.direct_source_decision(0).unwrap().delivery
      is OrderedCandidate(candidate) else {
      fail("the installed plan must bind the original ordered candidate")
    }
    assert_true(
      physical_equal(
        prepared_order.decision,
        plan.graph.direct_source_decision(0).unwrap(),
      ),
    )
    let dialect : @environment.OrderedSqlDialect = {
      identifier: name => "\"" + name + "\"",
      field_projection: (name, _) => Ok((None, name)),
      comparable: _ => true,
      witness_projection: (name, _) => name,
    }
    let projection = "SELECT \"id\", \"score\" FROM selected_records"
    assert_true(
      prepared_order.render(
        projection,
        { ..dialect, comparable: _ => false, },
        8192,
      )
      is Ok(None),
    )
    assert_true(
      @planning.assess_checked_source_pushdown(
        WholeInputRoute(original),
        @row_source_host.row_input_bound_owner(acquisition),
        Some(
          installed_validated_source_pushdown(
            original,
            @row_source_host.row_input_program(acquisition),
          ),
        ),
        { ..prepared_order.limits, work: 0, },
      )
      is Err(PlanningLimit),
    )
    let insufficient = {
      ..prepared_order,
      limits: {
        ..prepared_order.limits,
        expression: { ..prepared_order.limits.expression, max_work: 0, },
      },
    }
    assert_true(
      insufficient.render(projection, dialect, 8192)
      is Err(OrderPlanningRefused(PlanningLimit)),
    )
    let plan = prepared_order
      .render(projection, dialect, 8192)
      .unwrap()
      .unwrap()
    assert_eq(candidate.take.take_step, plan.take.take_step)
    assert_eq(candidate.take.count, plan.take.count)
    assert_eq(candidate.take.offset, plan.take.offset)
    assert_eq(candidate.output.target, @pipeline.Step(plan.take.output_step))
    let completed = plan.take.completed_prefix().unwrap()
    assert_eq(completed.at_source, Some(1))
    assert_eq(completed.at_receipt, 1)
    let statement = plan.sql.projection.statement
    assert_eq(plan.sql.projection.original_statement, projection)
    assert_true(statement.contains("PARTITION BY __actql_order_probe, \"id\""))
    assert_true(
      statement.contains(
        "CASE WHEN \"score\" IS NULL THEN 1 ELSE 0 END, \"score\" ASC, CASE WHEN \"id\" IS NULL THEN 1 ELSE 0 END, \"id\" ASC",
      ),
    )
    assert_true(statement.contains("__actql_order_multiplicity <> 1 THEN 2"))
    assert_true(
      statement.has_suffix(
        "ORDER BY __actql_order_position LIMIT \{take_count}",
      ),
    )
    let witness = installed_http_order_witness_columns()
    let number = witness[1].1
    let physical_cell = @contract.with_nullability(number, true)
    let integer = (value, contract) => {
      let source = @source.parse_json("\"\{value}\"", {
        max_input_bytes: 64,
        max_nodes: 1,
        max_depth: 1,
      }).unwrap()
      let cursor = @decode.admit(source, {
        max_nodes: 1,
        max_depth: 1,
        max_string_bytes: 64,
        max_total_string_bytes: 64,
      }).unwrap()
      @admitted.admit_wire(contract, cursor, {
        max_nodes: 1,
        max_depth: 1,
        max_text_bytes: 64,
      }).unwrap()
    }
    let boolean = value => {
      @admitted.checked_boolean_value(value, witness[0].1).unwrap()
    }
    let missing = @admitted.checked_null_value(physical_cell).unwrap()
    let rows = if expected_rows == 1 && invalid == 0 {
      [
        [
          integer((offset + 1).to_int64(), physical_cell),
          if offset == 2 {
            missing
          } else {
            integer(4L, physical_cell)
          },
          boolean(false),
          integer(full_rows, number),
          integer(0L, number),
          integer((offset + 1).to_int64(), number),
        ],
      ]
    } else {
      [
        [
          missing,
          missing,
          boolean(true),
          integer(full_rows, number),
          integer(invalid.to_int64(), number),
          integer(0L, number),
        ],
      ]
    }
    let state = { plan, full: None, received: 0, output: None, }
    let sent = []
    let evidence = []
    let result : Result[Unit, InstalledHttpSourceIssue[Unit, Unit]] = drive_installed_http_source_pages(
      responses,
      AsyncQuery(
        {
          ordered: Some(plan),
          request: (phase, handle, _) => {
            guard phase is SubmitQuery && handle is None else { return Err(()) }
            Ok({
              operation: "read",
              path: "/query",
              body: @utf8.encode(statement),
            })
          },
          consume: (phase, handle, reply, _) => {
            guard phase is SubmitQuery &&
              handle is None &&
              reply.body() == b"mock ordered query reply" else {
              return Err(())
            }
            Ok(
              Projected({
                handle: "ordered",
                progress: PageAccepted(None),
                response: {
                  projection: TypedRows({
                    columns: ["id", "score"] + witness.map(field => field.0),
                    rows,
                    row_keys: None,
                    position: Done,
                  }),
                  observed_rows: rows.length(),
                },
              }),
            )
          },
        },
        observation => {
          match observation {
            BeforeSend(_) => evidence.push("submit")
            Accepted("ordered", "receipt") => evidence.push("accepted")
            _ => return false
          }
          true
        },
        (_, _) => Ok(@execution.execution_capacity(0L, 0L).unwrap()),
      ),
      request => {
        Some({
          operation: request.operation,
          verb: Post,
          path: request.path,
          headers: [],
          response_headers: [],
          body: request.body,
          max_request_bytes: 8192,
          max_response_bytes: 4096,
        })
      },
      (request, ordinal, enter, charge) => {
        guard ordinal == 0 && enter() else { return Err(()) }
        sent.push(request.body)
        let body = b"mock ordered query reply"
        Ok(
          (
            {
              response: {
                response: { accepted: true, status: 200, headers: [], body, },
                use_cid: "receipt",
              },
              retry_after: None,
              observed_at_ms: 1000L,
              authorised_until_ms: 2000L,
            },
            charge(body).unwrap(),
          ),
        )
      },
      {
        page,
        max_rows: row_limit,
        max_pages: 1,
        max_responses: 1,
        transfer_bytes: 4096L,
        execution_bytes: 4096L,
      },
      Some(provider),
      () => check_installed_source_read_current(read) is Ok(_),
      _ => Err(()),
      false,
      None,
      () => true,
      ordered=Some(state),
    )
    assert_eq(sent, [@utf8.encode(statement)])
    assert_eq(evidence, ["submit", "accepted"])
    if invalid != 0 || expected_rows > row_limit {
      assert_true(
        if expected_rows > row_limit {
          result is Err(RowLimit)
        } else if invalid == 2 {
          result is Err(DuplicateKey)
        } else {
          result is Err(ForeignResponse)
        },
      )
      assert_true(@row_source_host.capture_row_run(run) is Err(_))
      assert_true(state.output is None)
      return
    }
    match result {
      Ok(_) => ()
      Err(Row(Physical(issue))) => fail(@debug.to_string(issue))
      Err(Row(Source(Capture(issue)))) => fail(@debug.to_string(issue))
      Err(Row(InvalidSpecification)) => fail("invalid selected specification")
      Err(Row(_)) => fail("row owner refusal at offset \{offset}")
      Err(ForeignResponse) =>
        fail("foreign selected response at offset \{offset}")
      Err(_) => fail("other selected refusal at offset \{offset}")
    }
    assert_eq(rows.length(), 1)
    assert_eq(state.full, Some(full_rows))
    assert_eq(state.received, expected_rows)
  } else {
    let body = if host_only {
      b"[{\"id\":\"3\",\"score\":null},{\"id\":\"2\",\"score\":\"4\"},{\"id\":\"1\",\"score\":\"4\"}]"
    } else {
      b"[{\"id\":2},{\"id\":1}]"
    }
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
  if pushed {
    assert_true(
      @row_source_host.retire_row_run_response_workspace(responses)
      is Err(InvalidState),
    )
  }
  let capture = capture_installed_whole_source_read(read).unwrap()
  if pushed {
    let before = @resources.ledger_usage(parent.ledger)
    assert_true(
      @row_source_host.retire_row_run_response_workspace(responses)
      is Err(Evidence(UnverifiedTransport)),
    )
    assert_eq(@resources.ledger_usage(parent.ledger), before)
    stopped.val = true
    @row_source_host.retire_row_run_response_workspace(responses).unwrap()
    let retired = @resources.ledger_usage(parent.ledger)
    assert_true(
      retired.reserved_execution_bytes < before.reserved_execution_bytes,
    )
    @row_source_host.retire_row_run_response_workspace(responses).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger), retired)
  }
  let captured = @row_source_host.row_capture_source(capture).unwrap()
  assert_eq(
    @query.captured_source_row_count(captured),
    Some(if pushed { expected_rows } else if host_only { 3 } else { 2 }),
  )
  if pushed {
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
  let logical = if pushed {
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
  let authority = if pushed {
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
  assert_true(physical_equal(owner.publication_definition.unwrap(), definition))
  assert_true(physical_equal(owner.publication_invocation.unwrap(), invocation))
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
  let (setup, dag, _) = if pending {
    open_installed_managed_pending_capture_host(
      owner,
      prepared,
      request,
      keyed=None,
    )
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
  let observed = []
  if ordered {
    @strategy.install_managed_strategy_recorder(dag, (run, task, choice) => {
      guard physical_equal(run, dag) && task == 0 else {
        return Err(ForeignCapture)
      }
      match choice {
        OrderedSource(decision) if pushed => {
          guard decision.steps
            is [
              { step: 0, operation: OrderBy, decision: Exact, },
              { step: 1, operation: Limit, decision: Exact, },
            ] else {
            return Err(ForeignCapture)
          }
          observed.push("ordered")
          if ordered_attempt is RefuseOrderedAttempt {
            return Err(ForeignCapture)
          }
        }
        ManagedComputeSourceResidual(_, [{ acquisition: 0, steps, }]) if !pushed &&
          steps[0].decision ==
          Residual(
            if companion_tight {
              ImplementationUnavailable
            } else {
              SemanticMismatch
            },
          ) &&
          steps[1].decision is Residual(EarlierResidual) =>
          observed.push("residual")
        _ => return Err(ForeignCapture)
      }
      Ok(())
    }).unwrap()
  }
  assert_false(@strategy.captured_task_completed(dag, 0))
  assert_eq(@strategy.next_captured_task(dag), Some(0))
  let capture_plan = installed_managed_capture_plan(owner, prepared, request).unwrap()
  if already_supplied {
    guard capture_plan.graph.task_source_decisions(0).unwrap().to_owned()
      is [decision] else {
      return fail("expected one checked Source occurrence")
    }
    complete_installed_pending_source_capture(
      owner,
      dag,
      0,
      decision,
      OriginalRows(capture),
    ).unwrap()
    assert_true(@strategy.captured_task_has_prepared_supplied_input(dag, 0, 0))
  }
  if pushed {
    assert_false(
      installed_source_captures_match_run(
        capture_plan,
        dag,
        [captured],
        after_completion=true,
      ),
    )
  }
  if pending && !pushed {
    assert_eq(
      installed_source_captures_match_receipts(capture_plan, dag, [captured], task => {
        @strategy.captured_task_completed(dag, task)
      }),
      already_supplied,
    )
  }
  let execute_pending = async fn() -> LocalValuesExecution? {
    let acquired : Array[(Int32, Int32, Int32, Int32)] = []
    let refused : Array[ClientInstalledPendingCaptureIssue] = []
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
        Ok((OriginalRows(capture), ()))
      },
      issue => {
        refused.push(issue)
        MissingOutput
      },
      capture_received=(_, _) => Ok(()),
      keyed=None,
      scheduled_model=None,
      prepare_source_predecessors=None,
      prepare_task=None,
    ).unwrap()
    let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
    let committed : Array[Int32] = []
    let notifications : Array[Int32] = []
    let boundaries : Ref[Int32] = Ref(0)
    let after_commit : async (Int32) -> Bool noraise = task => {
      guard @strategy.captured_task_completed(dag, task) else { return false }
      committed.push(task)
      !(ordered_attempt is StopAfterOrderedAttempt)
    }
    let outcome = drive_scheduled_local_task_execution(
      tasks,
      1,
      authorize,
      () => 0.0,
      () => true,
      observe_task=Some((task, elapsed) => {
        if elapsed is Some(_) {
          notifications.push(task)
        }
      }),
      with_task_boundary_turn=Some((task, enter) => {
        guard task == 0 else { return false }
        boundaries.val += 1
        enter()
        true
      }),
      after_commit=Some(after_commit),
    )
    // The original RowRun was already captured. The scheduled Task must
    // receive that capture without entering physical acquisition again.
    assert_eq(acquired, [])
    if ordered_attempt is RefuseOrderedAttempt {
      guard outcome is Err((failure, None)) else {
        return fail("a refused ordered attempt must not finish the task")
      }
      assert_true(
        local_values_execution_failure_issue(failure) is MissingOutput,
      )
      assert_eq(observed, ["ordered"])
      assert_eq(committed, [])
      assert_eq(notifications, [])
      assert_true(refused is [PendingWholeInput(Run(ForeignCapture))])
      assert_false(@strategy.captured_task_completed(dag, 0))
      assert_true(
        @strategy.captured_task_output(dag, 0, @pipeline.Step(1)) is None,
      )
      assert_false(@strategy.ordered_query_dag_matches(dag, 0, captured))
      assert_true(@row_source_host.row_capture_source(capture) is Ok(_))
      return None
    }
    // An ordered receipt crosses only commit. Whole input also starts the
    // checked host task, where the same Sort/Take runs once.
    assert_eq(boundaries.val, if pushed { 1 } else { 2 })
    assert_eq(committed, [0])
    assert_eq(notifications, [0])
    if ordered_attempt is StopAfterOrderedAttempt {
      guard outcome is Err((failure, None)) else {
        return fail("the stopped scope must not publish a Result")
      }
      assert_true(local_values_execution_failure_issue(failure) is Fenced)
      assert_eq(observed, ["ordered"])
      assert_true(@strategy.captured_managed_task_strategy(dag, 0) is None)
      return None
    }
    let executed = outcome.unwrap().0
    assert_true(
      installed_source_captures_match_run(
        capture_plan,
        dag,
        [captured],
        after_completion=true,
      ),
    )
    assert_true(
      installed_source_captures_match_receipts(capture_plan, dag, [captured], task => {
        @strategy.captured_task_completed(dag, task)
      }),
    )
    if ordered {
      assert_eq(observed, [if pushed { "ordered" } else { "residual" }])
    }
    if pushed {
      let saved = @strategy.captured_task_output(dag, 0, @pipeline.Step(1)).unwrap()
      assert_eq(@execution.completed_row_count(saved), expected_rows)
      if expected_rows == 1 {
        assert_eq(
          @execution.completed_output_row_wire(saved, 0, 4096, 100, 20).unwrap(),
          expected_row,
        )
      }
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
      assert_eq(exported.stream.row_count().unwrap(), expected_rows)
      exported.close()
      assert_true(@strategy.ordered_query_dag_matches(dag, 0, captured))
      assert_false(
        installed_source_captures_match_run(capture_plan, dag, [captured]),
      )
      assert_false(
        @strategy.captured_source_input_original_matches(
          dag,
          0,
          1,
          captured,
          after_completion=true,
        ),
      )
    } else if host_only {
      let expected = if expected_rows == 0 { [] } else { [expected_row] }
      assert_eq(executed.rows().unwrap(), expected)
      assert_false(@strategy.ordered_query_dag_matches(dag, 0, captured))
    } else {
      let actual = executed.rows().unwrap()
      actual.sort()
      assert_eq(actual, ["{\"id\":1}", "{\"id\":2}"])
    }
    Some(executed)
  }
  let executed = if pending {
    execute_pending()
  } else {
    @row_source_host.check_row_input_compute_binding(capture, dag, 0).unwrap()
    None
  }
  assert_true(
    installed_managed_publication_limits(owner, prepared, 100000) is Some(_),
  )
  if !pushed {
    assert_true(retire_installed_source_read(read) is Err(_))
  }
  assert_true(@resources.ledger_usage(parent.ledger).live_reservations > 0)
  // The transport acknowledgement alone cannot return a backing still
  // borrowed by the admitted task. Close that consumer before its RowRun.
  stopped.val = true
  if executed is Some(value) {
    if pushed {
      assert_true(
        retire_installed_source_read(read) is Err(Acquisition(InvalidState)),
      )
      assert_true(@resources.ledger_usage(parent.ledger).live_reservations > 0)
    }
    assert_true(value.close())
  }
  let mut retired = false
  for _ in 0..<10000 {
    if retire_installed_source_read(read) is Ok(_) {
      retired = true
      break
    }
  }
  assert_true(retired)
  if ordered {
    let selection = installed_http_source_read_selection(
      OriginalWholeRead(read, original, acquisition, source),
      "remote",
      "sha256:" + "6".repeat(64),
    )
    assert_true(
      selection.prepare_ordered_query() is Err(OrderReadRefused(Retired)),
    )
  }
  if pushed || original_query {
    assert_false(
      installed_source_captures_match_run(
        capture_plan,
        dag,
        [captured],
        after_completion=true,
      ),
    )
  }
  assert_true(retire_installed_managed_run(owner) is Err(CleanupPending))
  @resources.return_preparation_body_borrow(holder).unwrap() |> ignore
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "bound ordered readers keep Whole supply for two independently eligible Sources" {
  let declaration = ordered_source_test_declaration()
  let environment = pure_provider_environment(declaration)
  let stage =
    #|{"id":"STAGE","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"sort":[{"score":"asc"}],"as":"sorted"},{"take":{"count":1},"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","score"]}}}
  let first = stage.replace(old="STAGE", new="first")
  let next = stage.replace(old="STAGE", new="next")
  for second in [false, true] {
    let stages = if second { first + "," + next } else { first }
    let root =
      #|"first":{"from":{"stage":"first","result":"out"}}
    let next_root =
      #|,"next":{"from":{"stage":"next","result":"out"}}
    let roots = if second { root + next_root } else { root }
    let document = "{\"version\":\"actql/0.1\",\"id\":\"bound-order-scope\",\"stages\":[" +
      stages +
      "],\"results\":{" +
      roots +
      "}}"
    let prepared = @publication_host.prepare_effect_free_client_program(
      document,
      @syntax.Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
    let direct = installed_direct_occurrences_owned(Pure(prepared)).unwrap()
    let limits = installed_row_input_policy(8, 4096, 1000, 20, 8)
    let materials = []
    let count = @publication_host.client_direct_acquisition_occurrence_count(
      direct,
    )
    assert_eq(count, if second { 2 } else { 1 })
    let originals = []
    for slot in 0..<count {
      let (stage, input, task) = @publication_host.client_direct_acquisition_occurrence_at(
        direct, slot,
      ).unwrap()
      let original = @publication_host.prepare_client_source_acquisition(
        prepared, stage, input,
      ).unwrap()
      materials.push(
        InstalledWholeMaterial(stage, original, limits, ValidatedSlice),
      )
      originals.push((original, task))
    }
    let (bound, _) = installed_capture_source_decisions(
      Pure(prepared),
      direct,
      materials.iter(),
    ).unwrap()
    for slot, (original, task) in originals {
      let decision = bound.direct_source_decision(slot).unwrap()
      assert_true(decision.matches_whole_read(original))
      if second {
        guard decision.delivery is @graph.Supply(ports) else {
          fail("each unsupported ordered completion must keep its Whole port")
        }
        assert_eq(ports.length(), 1)
        assert_eq(ports[0].consumer, task)
        assert_true(decision.stopped_by is Residual(ImplementationUnavailable))
      } else {
        assert_true(decision.delivery is @graph.OrderedCandidate(_))
      }
    }
  }
}
