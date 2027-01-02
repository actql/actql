///|
extern "js" fn original_values_two_long_program() -> String =
  #|() => JSON.stringify({version:'actql/0.1',id:'few-long-strings',stages:[{id:'main',inputs:{},steps:[{as:'output',values:{schema:{id:{type:'number',nullable:false},text:{type:'string',nullable:false}},rows:[{id:0,text:{literal:'a'.repeat(524288)}},{id:1,text:{literal:'b'.repeat(524288)}}]}}],results:{rows:{from:'output',fields:['id','text']}}}],results:{answer0:{from:{stage:'main',result:'rows'}}}})

///|
test "original few long Values retain their complete text working demand" {
  let document = original_values_two_long_program()
  assert_true(document.length() > 1048576)
  let input = [1]
  let parent = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  // Follow the actual Native intake/returned-intent handoff. No physical
  // Native Host, file descriptor or installed package is supplied here.
  reserve_request_native_intake_wire(
    parent,
    input,
    document.length() * 6 + 4096,
  ).unwrap()
  // Once selected, the actual managed Run owns this same parent's retirement.
  defer (if parent.phase != Selected && parent.phase != Selecting {
    abort_request_preparation_after_cleanup(parent).unwrap()
  })
  let (environment, publication) = request_query_publication_fixture()
  let writer = @encode.writer(document.length() * 6 + 1024, 4, 2)
  @encode.string_value(writer, document)
  let intent = @publication_host.prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"text\":" +
    @encode.finish(writer) +
    ",\"format\":\"json\"},\"parameters\":null}",
    document.length() * 6 + 1024,
    8192,
    64,
  ).unwrap()
  finish_request_native_intake_wire(parent, input, intent).unwrap()
  retain_request_submitted_intent(parent, input, intent).unwrap()
  reserve_request_retained_intent_source(parent, input).unwrap() |> ignore
  prepare_request_default_source_computation_check(
    parent,
    input,
    request_document_test_source(document, "json"),
    native_json_reader,
    environment,
    publication,
    [],
    None,
    @publication_host.client_standard_effect_computation_limits(),
  ) catch {
    Preparation(issue) => fail("Preparation:" + @debug.to_string(issue))
    CheckOutcome(_) => fail("CheckOutcome")
    Publication(_) => fail("Publication")
    QuerySyntax(_) => fail("QuerySyntax")
    QueryLowering(_) => fail("QueryLowering")
    QueryWithParameterLimit(_) => fail("QueryWithParameterLimit")
  }
  let computation = finish_request_checked_computation(
    parent, input, environment, publication,
  )
  assert_eq(computation, ClientRequestComputationKind::Pure)
  let prepared = parent.compiled_program.unwrap()
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let requirements = prepare_source_free_local_requirements(
    prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_true(
    requirements.capacity_plan.values.max_text_bytes >= 1048576,
    msg="the same two admitted original Values need their complete text extent",
  )
  let plan = requirements.capacity_plan
  let (text, wire, _) = client_local_original_values_text_bound(
    plan.sequences,
    plan.value_node_demand.unwrap(),
    graph=plan.graph,
    graph_offset=plan.graph_offset,
  ).unwrap()
  assert_eq(plan.values.max_text_bytes, text)
  assert_eq(plan.execution.rows.input_values.max_text_bytes, text)
  assert_eq(plan.execution.rows.output_values.max_text_bytes, text)
  assert_true(plan.measurement.max_bytes >= wire)
  assert_true(plan.imports.wire.max_bytes >= wire)
  // The complete logical row uses its selected finite wire/measurement
  // bounds; the independent physical batch window still stays below16MiB.
  let actual_row_wire_bytes = 524288 + "{\"id\":0,\"text\":\"\"}".length()
  assert_true(plan.imports.row.max_bytes >= actual_row_wire_bytes)
  assert_true(plan.imports.row.max_bytes <= plan.imports.wire.max_bytes)
  assert_true(plan.imports.row.max_text_bytes >= text)
  assert_true(plan.imports.max_batch_bytes >= Int32::min(wire, 16777216))
  assert_true(plan.exports.wire.max_bytes >= wire)
  assert_true(plan.exports.max_batch_bytes >= Int32::min(wire, 16777216))
  assert_true(plan.exports.max_batch_bytes <= 16777216)
  assert_true(plan.max_value_bytes >= actual_row_wire_bytes)
  assert_true(plan.max_value_bytes <= plan.imports.row.max_bytes)
  assert_true(plan.max_value_bytes <= plan.measurement.max_bytes)
  assert_true(
    client_local_original_values_text_bound(
      plan.sequences,
      plan.value_node_demand.unwrap(),
      max_work=0,
      graph=plan.graph,
      graph_offset=plan.graph_offset,
    )
    is None,
  )
  let original = prepare_installed_zero_acquisition_plan(
    Pure(prepared),
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    BuiltModels([]),
    NoEffectContent,
  ).unwrap()
  assert_eq(original.capacity_plan.values.max_text_bytes, text)
  assert_eq(original.capacity_plan.imports.values.max_text_bytes, text)
  assert_eq(
    original.capacity_plan.imports.row.max_bytes,
    plan.imports.row.max_bytes,
  )
  assert_true(
    client_local_capacity_plan_matches(
      original.capacity_plan,
      original.sequences,
      @publication_host.prepared_client_values_max_rows(prepared),
    ),
  )
  assert_false(
    @syntax.program_preparation_data(parent.held_program.unwrap()).may_contain_expression_syntax,
  )
  let manifests = request_program_module_manifests()
  let compilation_limits = request_program_compilation_limits(parent, input)
  prepare_request_program_module_body(
    parent,
    input,
    installed,
    manifests~,
    compilation_limits~,
    retained_output=false,
    provider_factory=_ => [],
  ) catch {
    Preparation(issue) => fail("ModulePreparation:" + @debug.to_string(issue))
    Installed(Unsupported) => fail("ModuleInstalled:Unsupported")
    Installed(ForeignOriginal) => fail("ModuleInstalled:ForeignOriginal")
    Installed(_) => fail("ModuleInstalled")
    CapacityExceeded(_) => fail("ModuleCapacityExceeded")
    Construction(_) => fail("ModuleConstruction")
    TaskCompilation(_) => fail("ModuleTaskCompilation")
    _ => fail("ModuleOther")
  }
  assert_true(parent.program_source_free.unwrap().configuration is Some(_))
  assert_eq(
    parent.program_source_free.unwrap().configuration.unwrap().capacity.max_value_bytes,
    plan.max_value_bytes,
  )
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "original-long-values",
  ).unwrap()
  let run = begin_request_program_managed_run(parent, request).unwrap()
  defer {
    retire_installed_managed_run(run).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
  let setup = open_installed_managed_source_free_host(
      run,
      prepared,
      request,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      false,
    )
    .unwrap()
    .unwrap()
  let ledger = run.ledger.unwrap()
  assert_eq(@resources.ledger_limits(ledger).retained_bytes, 536870912L)
  assert_eq(@resources.ledger_limits(ledger).execution_bytes, 536870912L)
  let output = match
    execute_source_free_local_tasks_guarded(setup, 64, 100000, () => true) {
    Ok(value) => value
    Err(failure) => {
      let issue = local_values_execution_failure_issue(failure)
      assert_true(retry_local_values_execution_failure_cleanup(failure))
      fail(
        match issue {
          Driver(original) =>
            match original {
              Configuration(_) => "OriginalValuesExecution:Configuration"
              UnsupportedManagedTask(task, step) =>
                "OriginalValuesExecution:UnsupportedManagedTask:\{task}:\{step}"
              ControlWorkLimit(_) => "OriginalValuesExecution:ControlWorkLimit"
              LogicalWorkLimit(_, _, _) =>
                "OriginalValuesExecution:LogicalWorkLimit"
              CaptureWorkRefusal(_, _, _, _) =>
                "OriginalValuesExecution:CaptureWorkRefusal"
              Preparation(_) => "OriginalValuesExecution:Preparation"
              Dispatch(_) => "OriginalValuesExecution:Dispatch"
              Execution(cause) =>
                match cause {
                  Compute(_) => "OriginalValuesExecution:Compute"
                  Physical(issue) =>
                    "OriginalValuesExecution:Physical:" +
                    @debug.to_string(issue)
                  Read(_) => "OriginalValuesExecution:Read"
                  Binding(_) => "OriginalValuesExecution:Binding"
                  Implementation(_) => "OriginalValuesExecution:Implementation"
                  _ => "OriginalValuesExecution:ExecutionOther"
                }
              Search(_) => "OriginalValuesExecution:Search"
              ManagedValues(Guard(ValueBytes(_, row, column))) =>
                "OriginalValuesExecution:ValueBytes:\{row}:\{column}"
              ManagedValues(Guard(Measurement(_, row, column, _))) =>
                "OriginalValuesExecution:Measurement:\{row}:\{column}"
              ManagedValues(Admission(issue)) =>
                "OriginalValuesExecution:Admission:" + @debug.to_string(issue)
              ManagedValues(_) => "OriginalValuesExecution:ManagedValuesOther"
              ManagedCopy(_) => "OriginalValuesExecution:ManagedCopy"
              ManagedRetention(_) => "OriginalValuesExecution:ManagedRetention"
              ManagedCompletion(_) =>
                "OriginalValuesExecution:ManagedCompletion"
              IdentityExport(_) => "OriginalValuesExecution:IdentityExport"
              CarrierSnapshot(_) => "OriginalValuesExecution:CarrierSnapshot"
              ExecutionCapacityRefusal(cause, needed, available, policy) =>
                "OriginalValuesExecution:ExecutionCapacityRefusal:" +
                @debug.to_string(cause) +
                ":needed=" +
                needed.to_string() +
                ":available=" +
                available.to_string() +
                ":policy=" +
                policy.to_string()
            }
          Estimate(_) => "OriginalValuesExecution:Estimate"
          FinalizationLimit => "OriginalValuesExecution:FinalizationLimit"
          _ => "OriginalValuesExecution:Other"
        },
      )
    }
  }
  defer assert_true(output.close())
  let rows = output.rows().unwrap()
  assert_eq(rows.length(), 2)
  let mut seen_a = false
  let mut seen_b = false
  for row in rows {
    guard @json.parse(row) is Object(fields) &&
      fields.get("text") is Some(String(text)) else {
      fail("original complete Text result required")
    }
    if fields.get("id") == Some(Json::number(0)) {
      assert_false(seen_a)
      seen_a = true
      assert_eq(text, "a".repeat(524288))
    } else {
      assert_eq(fields.get("id"), Some(Json::number(1)))
      assert_false(seen_b)
      seen_b = true
      assert_eq(text, "b".repeat(524288))
    }
  }
  assert_true(seen_a && seen_b)
}

///|
// Same normal Request source/check/module/Run chain, with a supplied Parameter
// or an evaluated Text expression. No installed package or Native FFI is used.
fn original_bound_text_working_case(mode : Int32) -> Unit raise {
  let parameter = mode == 0 || mode == 7
  let (environment, publication) = request_query_publication_fixture()
  let document = if parameter {
    "{\"version\":\"actql/0.1\",\"id\":\"bound-text\",\"params\":{\"p\":{\"type\":\"string\"}},\"stages\":[{\"id\":\"main\",\"inputs\":{},\"steps\":[{\"as\":\"v\",\"values\":{\"schema\":{\"text\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"text\":{\"$param\":\"p\"}}]}}],\"results\":{\"rows\":{\"from\":\"v\",\"fields\":[\"text\"]}}}],\"results\":{\"rows\":{\"from\":{\"stage\":\"main\",\"result\":\"rows\"}}}}"
  } else if mode == 11 {
    original_many_small_text_working_program()
  } else if mode == 2 {
    original_cross_text_working_program()
  } else if mode == 9 || mode == 10 || mode == 11 {
    let columns : Array[String] = []
    for index in 0..<(if mode == 10 { 263 } else { 17 }) {
      columns.push("t AS f" + index.to_string())
    }
    "WITH x AS (SELECT REPEAT('x',64000) AS t) SELECT " +
    columns.join(",") +
    " FROM x"
  } else if mode >= 4 {
    "SELECT REPEAT('x', 150000) AS text"
  } else if mode == 3 {
    "SELECT REPEAT('x', 65537) AS text"
  } else {
    "SELECT REPEAT('x', 20000) AS text"
  }
  let supplied = if parameter {
    Some(
      "{\"p\":\"" + "x".repeat(if mode == 7 { 150000 } else { 20000 }) + "\"}",
    )
  } else {
    None
  }
  let input = [1]
  let parent = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  // Original captured Source plus supplied map: fewer than512 structural
  // values; long Text units do not become nodes in this component's snapshot.
  let nodes = if mode == 2 || mode == 11 { 4096L } else { 512L }
  reserve_request_snapshot(
    parent,
    input,
    document.length().to_int64() +
    supplied.map(s => s.length().to_int64()).unwrap_or(0L) +
    nodes,
    nodes,
  ).unwrap()
  defer (if parent.phase != Selected && parent.phase != Selecting {
    abort_request_preparation_after_cleanup(parent).unwrap()
  })
  prepare_request_default_source_computation_check(
    parent,
    input,
    request_document_test_source(
      document,
      if parameter || mode == 2 || mode == 11 {
        "json"
      } else {
        "sql"
      },
    ),
    native_json_reader,
    environment,
    publication,
    [],
    None,
    @publication_host.client_standard_effect_computation_limits(),
    supplied=supplied.map(request_native_test_value),
  )
  assert_eq(
    finish_request_checked_computation(parent, input, environment, publication),
    ClientRequestComputationKind::Pure,
  )
  let prepared = parent.compiled_program.unwrap()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let manifests = request_program_module_manifests()
  let compilation_limits = request_program_compilation_limits(parent, input)
  let module_result : Result[Unit, ClientRequestProgramPlanIssue] = try {
    prepare_request_program_module_body(
      parent,
      input,
      contracts,
      manifests~,
      compilation_limits~,
      retained_output=false,
      provider_factory=_ => [],
      source_free_max_work=if mode == 9 || mode == 10 {
        Some(30000000)
      } else {
        None
      },
    )
    Ok(())
  } catch {
    issue => Err(issue)
  }
  match module_result {
    Ok(_) => ()
    Err(Installed(issue)) => {
      let detail = match issue {
        InsufficientCapacity => "InsufficientCapacity"
        MetadataCapacityUnavailable => "MetadataCapacityUnavailable"
        ComputeStartup(_) => "ComputeStartup"
        RuntimeFragmentWorkLimit(step, work) =>
          "RuntimeFragmentWorkLimit:" +
          step.to_string() +
          ":" +
          work.to_string()
        Preparation(_) => "Preparation"
        Resource(_) => "Resource"
        Ledger(_) => "Ledger"
        Sequence(SequenceLimit) => "SequenceLimit"
        Sequence(KernelFailure(step, KernelBudgetExceeded)) =>
          "KernelBudgetExceeded:" + step.to_string()
        Sequence(KernelFailure(step, ExpressionFailure(_))) =>
          "KernelExpression:" + step.to_string()
        Sequence(KernelFailure(step, _)) => "KernelOther:" + step.to_string()
        Sequence(_) => "SequenceOther"
        Unsupported => "Unsupported"
        ForeignOriginal => "ForeignOriginal"
        AlreadyBound => "AlreadyBound"
        Retired => "Retired"
        CleanupPending => "CleanupPending"
        SourceAcquisition(_) => "SourceAcquisition"
        SourceRoute(_) => "SourceRoute"
        SourceInputUnavailable(_, _) => "SourceInputUnavailable"
        ModelRead(_) => "ModelRead"
        ModelLayout(_) => "ModelLayout"
        SerializationPrefix(_) => "SerializationPrefix"
        DependencyInventory(_) => "DependencyInventory"
      }
      fail("BoundTextModule.Installed:" + detail)
    }
    Err(issue) => {
      let original : Error = issue
      fail("BoundTextModule:" + @debug.render(Repr(original), max_depth=24))
    }
  }
  let configuration = parent.program_source_free.unwrap().configuration.unwrap()
  if mode == 9 || mode == 10 || mode == 0 {
    let available = @resources.ledger_limits(parent.ledger)
    for task in 0..<@strategy.graph_task_count(configuration.graph) {
      let planned = @local_driver.local_dispatch_preparation_managed_task_capacity(
        configuration.dispatch,
        task,
      ).unwrap()
      assert_true(
        planned.retained_bytes <= available.retained_bytes,
        msg="same finite task=" +
          task.to_string() +
          " retained=" +
          planned.retained_bytes.to_string() +
          " ceiling=" +
          available.retained_bytes.to_string() +
          " execution=" +
          planned.execution_bytes.to_string() +
          " row=" +
          configuration.capacity_plan.imports.row.max_bytes.to_string() +
          " wire=" +
          configuration.capacity_plan.imports.wire.max_bytes.to_string() +
          " text=" +
          configuration.capacity_plan.imports.values.max_text_bytes.to_string() +
          " value=" +
          configuration.capacity_plan.max_value_bytes.to_string(),
      )
      assert_true(
        planned.execution_bytes <= available.execution_bytes,
        msg="same finite task execution: " +
          planned.execution_bytes.to_string() +
          " > " +
          available.execution_bytes.to_string(),
      )
    }
  }
  if mode == 2 || mode == 11 {
    let expected_text = if mode == 11 { 64000 * 263 } else { 4095 * 512 }
    assert_true(
      configuration.capacity_plan.values.max_text_bytes >= expected_text,
    )
    assert_true(
      configuration.capacity_plan.imports.row.max_bytes <=
      configuration.capacity_plan.imports.wire.max_bytes,
    )
    assert_true(configuration.capacity_plan.imports.max_batch_bytes <= 16777216)
  } else {
    let work_limit = if mode == 9 || mode == 10 { 30000000 } else { 2147483647 }
    assert_eq(configuration.capacity_plan.values.max_work, work_limit)
    assert_true(
      configuration.capacity_plan.imports.values.max_text_bytes >=
      configuration.capacity_plan.values.max_text_bytes,
    )
    assert_true(
      configuration.capacity_plan.imports.row.max_bytes <=
      configuration.capacity_plan.imports.wire.max_bytes,
    )
    assert_true(configuration.capacity_plan.imports.max_batch_bytes <= 16777216)
    if !parameter {
      assert_eq(
        configuration.capacity_plan.execution.rows.operation_entries,
        10000,
      )
    }
  }
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "bound-text",
  ).unwrap()
  let run = begin_request_program_managed_run(parent, request).unwrap()
  let primary_failed = Ref(false)
  defer {
    let retired = retire_installed_managed_run(run) is Ok(_)
    if !primary_failed.val {
      assert_true(retired)
    }
    if retired {
      assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    }
  }
  let setup = open_installed_managed_source_free_host(
      run,
      prepared,
      request,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      false,
    )
    .unwrap()
    .unwrap()
  let captured = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  let ledger = @strategy.captured_dag_ledger(captured)
  let tasks = @strategy.graph_task_count(@strategy.captured_dag_graph(captured))
  let blocker : Ref[@resources.CapacityReservation?] = Ref(None)
  let blocker_issue : Ref[@resources.LedgerIssue?] = Ref(None)
  let lost_current = Ref(false)
  let last_task_reserved = Ref(false)
  let last_task_pending = Ref(false)
  defer (if blocker.val is Some(token) {
    @resources.settle_capacity(parent.ledger, token).unwrap()
  })
  let current = fn() {
    let usage = @resources.ledger_usage(ledger)
    let next = @strategy.next_captured_task(captured)
    if next == Some(tasks - 1) {
      last_task_pending.val = true
    }
    // Starting consumes the original pending activation: it is no longer
    // returned by next_captured_task, while its exact reservation is live.
    if last_task_pending.val && next is None && usage.reserved_attempts > 0 {
      last_task_reserved.val = true
      if (mode == 5 || mode == 8) && blocker.val is None {
        let parent_usage = @resources.ledger_usage(parent.ledger)
        let available = @resources.ledger_limits(parent.ledger).execution_bytes -
          parent_usage.reserved_execution_bytes
        let headroom = if mode == 8 { 33554432L } else { 0L }
        if available < headroom {
          blocker_issue.val = Some(@resources.ExecutionLimit)
          return false
        }
        match
          @resources.reserve_capacity(parent.ledger, 0L, available - headroom) {
          Ok(token) => blocker.val = Some(token)
          Err(issue) => {
            blocker_issue.val = Some(issue)
            return false
          }
        }
      }
      if mode == 6 {
        lost_current.val = true
        return false
      }
    }
    true
  }
  let output = match
    execute_source_free_local_tasks_guarded(
      setup,
      if mode == 10 || mode == 11 {
        4096
      } else {
        64
      },
      100000,
      current,
    ) {
    Ok(value) => value
    Err(failure) => {
      let issue = local_values_execution_failure_issue(failure)
      primary_failed.val = true
      let mut cleaned = false
      for _ in 0..<100000 {
        if retry_local_values_execution_failure_cleanup(failure) {
          cleaned = true
          break
        }
      }
      println("BOUND_TEXT_FAILURE mode=\{mode} cleanup=\{cleaned}")
      if mode == 5 {
        if blocker_issue.val is Some(cause) {
          fail("competitor fixture: " + @debug.to_string(cause))
        }
        if blocker.val is Some(token) {
          @resources.settle_capacity(parent.ledger, token).unwrap()
          blocker.val = None
        }
        assert_true(
          last_task_reserved.val,
          msg="the actual final task must be registered before growth refusal",
        )
        guard issue
          is Driver(
            ExecutionCapacityRefusal(
              @resources.ExecutionLimit,
              needed,
              available,
              policy,
            ),
          ) else {
          fail("expected original typed ExecutionLimit reservation refusal")
        }
        assert_true(
          needed > available && available >= 0L && policy >= available,
        )
        assert_true(cleaned)
        primary_failed.val = false
        return ()
      }
      if mode == 6 {
        assert_true(lost_current.val)
        assert_true(cleaned)
        primary_failed.val = false
        return ()
      }
      fail(
        match issue {
          Driver(ManagedValues(Guard(ValueBytes(_, row, column)))) =>
            "BoundTextValueBytes:\{row}:\{column}"
          Driver(Configuration(Execution(Capture(step, cause)))) =>
            "BoundTextCapture:\{step}:" + @debug.to_string(cause)
          Driver(Execution(Physical(cause))) =>
            "BoundTextPhysical:" + @debug.to_string(cause)
          Driver(Configuration(Execution(Rows(_, Evaluation(_, _, cause))))) =>
            "BoundTextEvaluation:" + @debug.to_string(cause.kind)
          Driver(Configuration(Execution(InputSet))) => "BoundTextInputSet"
          Driver(Configuration(InvalidLimits)) => "BoundTextInvalidLimits"
          Driver(IdentityExport(_)) => "BoundTextExport"
          Driver(ManagedValues(Admission(cause))) =>
            "BoundTextManagedAdmission:" + @debug.to_string(cause)
          Driver(ManagedValues(Guard(MeasurementWork))) =>
            "BoundTextManagedMeasurementWork"
          Driver(ManagedValues(Guard(Measurement(_, row, column, _)))) =>
            "BoundTextManagedMeasurement:" +
            row.to_string() +
            ":" +
            column.to_string()
          Driver(ManagedValues(Closed)) => "BoundTextManagedClosed"
          Driver(ManagedValues(MeasurementIndexLimit)) =>
            "BoundTextManagedMeasurementIndex"
          Driver(ManagedValues(ReferenceUnavailable(row, column))) =>
            "BoundTextManagedReference:" +
            row.to_string() +
            ":" +
            column.to_string()
          Driver(ManagedValues(_)) => "BoundTextManagedValues"
          Driver(ManagedCompletion(_)) => "BoundTextCompletion"
          Driver(Configuration(InputUnavailable)) => "BoundTextInputUnavailable"
          Driver(Configuration(ForeignPreparation)) =>
            "BoundTextForeignPreparation"
          Driver(Configuration(Guard(@execution.ValueBytes(_, _, _)))) =>
            "BoundTextGuardValueBytes"
          Driver(Configuration(Guard(_))) => "BoundTextGuard"
          Driver(Configuration(Execution(Rows(step, @execution.RowLimit)))) =>
            "BoundTextRowLimit:" + step.to_string()
          Driver(
            Configuration(Execution(Rows(_, @execution.LogicalRows(cause)))),
          ) => "BoundTextLogical:" + @debug.to_string(cause)
          Driver(Configuration(Execution(_))) => "BoundTextSequence"
          Driver(Configuration(_)) => "BoundTextConfiguration"
          Driver(_) => "BoundTextOtherDriver"
          FinalizationLimit => "BoundTextFinalizationLimit"
          Fenced => "BoundTextFenced"
          _ => "BoundTextExecutionFailed"
        },
      )
    }
  }
  let first_close : Ref[Bool?] = Ref(None)
  defer {
    let first = match first_close.val {
      Some(value) => value
      None => output.close()
    }
    let mut closed = first
    for _ in 0..<100000 {
      if closed {
        break
      }
      closed = output.close()
    }
    println("BOUND_TEXT_CLOSE mode=\{mode} first=\{first} reclaimed=\{closed}")
    assert_true(closed, msg="same original bounded cleanup must finish")
    assert_true(first, msg="first original close must report actual cleanup")
  }
  assert_true(
    mode != 5 && mode != 6,
    msg="refused/current-lost execution cannot publish an output",
  )
  let live_usage = @resources.ledger_usage(parent.ledger)
  let same_limits = @resources.ledger_limits(parent.ledger)
  assert_true(
    live_usage.reserved_execution_bytes <= same_limits.execution_bytes,
  )
  assert_true(
    live_usage.reserved_retention_bytes + live_usage.held_bytes <=
    same_limits.retained_bytes,
  )
  let rows = output.rows().unwrap()
  assert_eq(
    rows.length(),
    if mode == 2 {
      512
    } else if mode == 11 {
      263
    } else {
      1
    },
  )
  let seen = Array::make(if mode == 11 { 263 } else { 512 }, false)
  for row in rows {
    guard @json.parse(row) is Object(fields) else {
      fail("complete original row required")
    }
    if mode == 9 || mode == 10 {
      let count = if mode == 10 { 263 } else { 17 }
      assert_eq(fields.length(), count)
      for index in 0..<count {
        assert_eq(
          fields.get("f" + index.to_string()),
          Some(Json::string("x".repeat(64000))),
        )
      }
      continue
    }
    guard fields.get("text") is Some(String(actual)) else {
      fail("original Text cell required")
    }
    assert_eq(
      actual,
      if mode == 2 {
        "expand:".repeat(585)
      } else if mode == 11 {
        "x".repeat(64000)
      } else {
        "x".repeat(
          if mode >= 4 {
            150000
          } else if mode == 3 {
            65537
          } else {
            20000
          },
        )
      },
    )
    if mode == 2 || mode == 11 {
      guard fields.get("copy") is Some(Number(value, ..)) else {
        fail("original copy key required")
      }
      let copy = value.to_int()
      assert_true(copy >= 0 && copy < seen.length())
      assert_eq(value, copy.to_double())
      assert_false(seen[copy])
      seen[copy] = true
    }
  }
  if mode == 2 || mode == 11 {
    assert_true(seen.all(value => value))
  }
  if mode == 8 {
    assert_true(last_task_reserved.val)
    assert_true(blocker.val is Some(_))
    // The previous CursorRootSlots-per-unit charge alone exceeds this actual
    // remaining capacity. The measured Text payload and its original aliases
    // must instead fit without changing the same parent policy or reservation.
    assert_true(
      @execution.execution_capacity_inventory_add(
        0L,
        CursorRootSlots,
        140000L,
        1,
      ).unwrap() >
      33554432L,
    )
    let first = output.close()
    first_close.val = Some(first)
    assert_true(first)
    @resources.settle_capacity(parent.ledger, blocker.val.unwrap()).unwrap()
    blocker.val = None
  }
}

///|
test "ordinary bound Parameter Text uses its existing selected value policy" {
  original_bound_text_working_case(0)
}

///|
test "ordinary evaluated Text uses its existing selected value policy" {
  original_bound_text_working_case(1)
}

///|
extern "js" fn original_cross_text_working_program() -> String =
  #|() => JSON.stringify({version:'actql/0.1',id:'small-input-large-output',stages:[{id:'main',inputs:{},steps:[{as:'left_rows',values:{schema:{text:{type:'string',nullable:false}},rows:[{text:{literal:'expand:'.repeat(585)}}]}},{as:'right_rows',values:{schema:{copy:{type:'number',nullable:false}},rows:Array.from({length:512},(_,copy)=>({copy}))}},{as:'output',from:'left_rows',cross_join:{with:'right_rows',select:{text:'left.text',copy:'right.copy'}}}],results:{rows:{from:'output',fields:['text','copy']}}}],results:{answer0:{from:{stage:'main',result:'rows'}}}})

///|
test "ordinary expanded original Text retains full cross product output" {
  original_bound_text_working_case(2)
}

///|
test "ordinary evaluated Text crosses the old private row ceiling" {
  original_bound_text_working_case(3)
}

///|
test "copy Text envelope includes Unicode escapes and duplicate projected fields" {
  let payload = "😀é\n\"\\"
  let writer = @encode.writer(1024, 4, 2)
  @encode.string_value(writer, payload)
  let literal = @encode.finish(writer)
  let document = "{\"version\":\"actql/0.1\",\"id\":\"copy-proof\",\"stages\":[{\"id\":\"main\",\"inputs\":{},\"steps\":[{\"as\":\"left\",\"values\":{\"schema\":{\"text\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"text\":{\"literal\":" +
    literal +
    "}}]}},{\"as\":\"right\",\"values\":{\"schema\":{\"copy\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"copy\":0},{\"copy\":1},{\"copy\":2}]}},{\"as\":\"out\",\"from\":\"left\",\"cross_join\":{\"with\":\"right\",\"select\":{\"text\":\"left.text\",\"again\":\"left.text\",\"copy\":\"right.copy\"}}}],\"results\":{\"rows\":{\"from\":\"out\",\"fields\":[\"text\",\"again\",\"copy\"]}}}],\"results\":{\"answer\":{\"from\":{\"stage\":\"main\",\"result\":\"rows\"}}}}"
  let prepared = single_source_free_capacity_prepared(document~)
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let requirements = prepare_source_free_local_requirements(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let plan = requirements.capacity_plan
  let (text, wire, row_wire) = client_local_original_values_text_bound(
    plan.sequences,
    plan.value_node_demand.unwrap(),
    graph=plan.graph,
    graph_offset=plan.graph_offset,
  ).unwrap()
  assert_true(text >= @utf8.encode(payload).length() * 3 * 2)
  assert_true(row_wire >= @utf8.encode(payload).length() * 2)
  assert_true(wire >= row_wire)
  assert_true(
    client_local_original_values_text_bound(
      plan.sequences,
      plan.value_node_demand.unwrap(),
      max_work=0,
      graph=plan.graph,
      graph_offset=plan.graph_offset,
    )
    is None,
  )
}

///|
test "ordinary evaluated Text grows actual workspace on the same task" {
  original_bound_text_working_case(4)
}

///|
test "ordinary Text actual capacity refusal retains original cleanup" {
  original_bound_text_working_case(5)
}

///|
test "ordinary Text current loss cannot construct or publish and cleans up" {
  original_bound_text_working_case(6)
}

///|
test "ordinary bound Parameter crosses the old private transport ceiling" {
  original_bound_text_working_case(7)
}

///|
test "Parameter input limits use original observed geometry and retain explicit Local limits" {
  let (source, tree) = request_native_parameter_input_limits(150010L, 2L).unwrap()
  assert_eq(source.max_input_bytes, 900112)
  assert_eq(source.max_nodes, 2)
  assert_eq(source.max_depth, 2)
  assert_eq(tree.max_string_bytes, 900112)
  assert_eq(tree.max_total_string_bytes, 900112)
  assert_true(source.max_input_bytes < 1000000)
  assert_true(request_native_parameter_input_limits(0L, 1L) is None)
  assert_true(request_native_parameter_input_limits(1L, 2L) is None)
  assert_true(request_native_parameter_input_limits(2147483646L, 2L) is None)
  let (explicit_source, explicit_tree) = @local_preparation.local_parameter_input_limits()
  assert_eq(explicit_source.max_input_bytes, 65536)
  assert_eq(explicit_tree.max_string_bytes, 65536)
  assert_true(
    @local_preparation.admit_captured_local_parameters(
      request_native_test_value("{\"p\":\"" + "x".repeat(150000) + "\"}"),
      native_json_reader,
    )
    is Err(_),
  )
}

///|
test "ordinary measured Text fits actual finite task headroom without per-character nodes" {
  original_bound_text_working_case(8)
}

///|
// Authored public SQL on the existing same Request/module/Run/managed caller.
// No installed binary, public Store/Journal/Saved or physical Native ACK.
test "original managed repeated Text retains all seventeen projected fields" {
  original_bound_text_working_case(9)
}

///|
// Same existing managed Request/module/provider/Run, not a packed or public
// Store/Saved campaign. All cells remain64k; the complete row exceeds16MiB.
test "original managed wide Text row crosses old sixteen MiB without enlarging chunks" {
  original_bound_text_working_case(10)
}

///|
extern "js" fn original_many_small_text_working_program() -> String =
  #|() => JSON.stringify({version:'actql/0.1',id:'many-small-rows-over-sixteen-mib',stages:[{id:'main',inputs:{},steps:[{as:'left_rows',values:{schema:{text:{type:'string',nullable:false}},rows:[{text:{literal:'x'.repeat(64000)}}]}},{as:'right_rows',values:{schema:{copy:{type:'number',nullable:false}},rows:Array.from({length:263},(_,copy)=>({copy}))}},{as:'output',from:'left_rows',cross_join:{with:'right_rows',select:{text:'left.text',copy:'right.copy'}}}],results:{rows:{from:'output',fields:['text','copy']}}}],results:{answer0:{from:{stage:'main',result:'rows'}}}})

///|
test "original many small Text rows cross sixteen MiB total on the same finite owner" {
  original_bound_text_working_case(11)
}

///|
fn original_graph_parallel_requirements(
  document : String,
) -> ClientLocalRequirements raise {
  let assets = @publication_host.client_local_product_assets()
  guard @json.parse(assets.environment) is Object(fields) &&
    fields.get("host_policy_profile") is Some(Object(profile)) &&
    profile.get("capacity") is Some(Object(capacity)) else {
    fail("original product Environment evidence")
  }
  // Same existing no-Model Local Graph defaults as the ordinary Host. These
  // checker obligations do not replace or raise the 512MiB Resource policy.
  for
    name in [
      "max_graph_construction_edges", "max_graph_construction_input_rows", "max_graph_construction_nodes",
    ] {
    if capacity.get(name) is None {
      capacity[name] = Json::number(1000.0)
    }
  }
  fields.remove("evidence_bundle_cid")
  let body = @identity.from_json(Json::object(fields), 10000, 100, 100000)
  let cid = @identity.cid_value(body, 100000, 10000, 100)
  fields["evidence_bundle_cid"] = Json(cid)
  let wire = @identity.stringify_value(
    @identity.from_json(Json::object(fields), 10000, 100, 100000),
    100000,
    10000,
    100,
  )
  let environment = @publication_host.admit_client_check_environment(
    wire,
    cid,
    { text_time: true, veca: true, },
    { rela: true, sga: true, tea: true, calendar: false, text_rank: false, },
    graph=true,
  ).unwrap()
  let prepared = match
    @publication_host.prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Check(diagnostic)) => {
      let issue : Error = @checked.diagnostic_cause(diagnostic)
      fail("OriginalGraphCheck:" + @debug.render(Repr(issue), max_depth=12))
    }
    Err(_) => fail("OriginalGraphPreparation")
  }
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  prepare_source_free_runtime_requirements_result(
    prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
}

///|
test "original Graph parallel inputs derive finite Relation Text from literal originals" {
  let document = publication_test_program_fixture("graph-parallel.program.json")
  let requirements = original_graph_parallel_requirements(document)
  let plan = requirements.capacity_plan
  let bound = client_local_original_values_text_bound(
    plan.sequences,
    plan.value_node_demand.unwrap(),
    graph=plan.graph,
    graph_offset=plan.graph_offset,
  ).unwrap()
  assert_eq(plan.values.max_text_bytes, bound.0)
  assert_eq(plan.execution.rows.input_values.max_text_bytes, bound.0)
  assert_eq(plan.execution.rows.output_values.max_text_bytes, bound.0)
  assert_true(bound.0 > 0 && bound.0 < plan.values.max_work)
  assert_true(plan.imports.row.max_bytes <= plan.imports.wire.max_bytes)
  assert_eq(requirements.maximum_limits().retained_bytes, 536870912L)
  assert_eq(requirements.maximum_limits().execution_bytes, 536870912L)
  assert_true(
    client_local_original_values_text_bound(
      plan.sequences,
      plan.value_node_demand.unwrap(),
      max_work=0,
      graph=plan.graph,
      graph_offset=plan.graph_offset,
    )
    is None,
  )
}

///|
test "Graph Relation Text proof keeps unknown predicate descendants on their original policy" {
  let document = publication_test_program_fixture("graph-parallel.program.json")
  let original = original_graph_parallel_requirements(document).capacity_plan
  let unknown = original_graph_parallel_requirements(
      document.replace(old="key > 0", new="key > 0 AND true"),
    ).capacity_plan
  assert_true(
    client_local_original_values_text_bound(
      unknown.sequences,
      unknown.value_node_demand.unwrap(),
      graph=unknown.graph,
      graph_offset=unknown.graph_offset,
    )
    is None,
  )
  assert_true(
    client_local_original_values_text_bound(
      original.sequences,
      original.value_node_demand.unwrap(),
      graph=unknown.graph,
      graph_offset=original.graph_offset,
    )
    is None,
  )
  assert_true(unknown.values.max_text_bytes > original.values.max_text_bytes)
}
