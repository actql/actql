///|
// Original installed Local Values dispatcher and an explicit Core test Ledger.
// This supplies no normal Native backing, authorization or Provider resource.
fn values_effect_export_fixture(
  empty~ : Bool = false,
  require_current~ : () -> Bool = () => true,
) -> (
  @strategy.CapturedEffectRunDAG,
  @strategy.CapturedEffectInputs,
  @client_local_host.LocalValuesExecution,
) raise {
  open_values_effect_export_fixture(
    local_effect_dispatch_fixture(empty~),
    require_current,
  )
}

///|
fn open_values_effect_export_fixture(
  fixture : (
    @publication_host.PreparedClientEffectRun,
    @strategy.CapturedEffectRunDAG,
    @client_local_host.ClientInstalledSequenceContracts,
    String,
    String?,
  ),
  require_current : () -> Bool,
) -> (
  @strategy.CapturedEffectRunDAG,
  @strategy.CapturedEffectInputs,
  @client_local_host.LocalValuesExecution,
) {
  let (bound, captured, registry, values, fragment) = fixture
  let setup = @client_local_host.configure_source_free_effect_local_retained_host(
    bound,
    captured,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let execution = @client_local_host.open_retained_effect_local_tasks_guarded(
      setup,
      captured,
      64,
      1000,
      require_current,
      acquire_input=(_, _) => None,
    )
    .bind(@client_local_host.drive_local_task_execution_scope)
    .unwrap()
  let inputs = @strategy.pin_captured_effect_sources(captured, 2).unwrap()
  (captured, inputs, execution)
}

///|
test "single-task Local Effect refuses borrow outside the original Request" {
  let request_active = Ref(true)
  let (captured, inputs, execution) = values_effect_export_fixture(require_current=() => {
    request_active.val
  })
  let original = @strategy.captured_effect_input_at(inputs, 0).unwrap()
  request_active.val = false
  assert_true(@strategy.captured_effect_input_at(inputs, 0) is None)
  assert_true(
    @strategy.pin_captured_effect_sources(captured, 2) is Err(NotReady),
  )
  assert_true(@strategy.captured_effect_input_retained(inputs, 0, original))
  request_active.val = true
  assert_true(
    physical_equal(
      @strategy.captured_effect_input_at(inputs, 0).unwrap(),
      original,
    ),
  )
  assert_true(@strategy.release_captured_effect_inputs(inputs))
  assert_true(execution.close())
}

///|
fn values_effect_export_test_finish(
  exported : @strategy.CapturedEffectLocalResultExport,
) -> (@execution.CompletedRelationExportReceipt, Array[String]) raise {
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    exported,
  )
  let mut complete = false
  for _ in 0..<100 {
    if @execution.advance_completed_result_relation_export(preparation, 64).unwrap().0 {
      complete = true
      break
    }
  }
  assert_true(complete)
  let stream = @execution.finish_completed_result_relation_export_preparation(
    preparation,
  ).unwrap()
  let rows : Array[String] = []
  while @execution.next_completed_output_export_canonical_row(
          stream, 1000, 20, 1000,
        ).unwrap()
        is Some((_, _, row)) {
    rows.push(@identity.stringify_value(row, 10000, 1000, 20))
  }
  let (receipt, _) = @execution.finish_completed_relation_export(stream).unwrap()
  (receipt, rows)
}

///|
test "Local Values Effect export binds each original local Result and keeps empty Relation schema" {
  for empty in [false, true] {
    let (captured, inputs, execution) = values_effect_export_fixture(empty~)
    let (rows, limits) = @mapped.export_limits()
    for name in ["out", "other"] {
      let index = @mapped.result_index(inputs, name)
      let value = execution
        .prepare_effect_result_export(
          captured, inputs, index, rows, 100, 10000, limits,
        )
        .unwrap()
      let exported = value.captured_export().unwrap()
      assert_true(
        @strategy.captured_effect_local_result_export_retained(inputs, exported),
      )
      let (receipt, actual) = values_effect_export_test_finish(exported)
      assert_eq(actual, if empty { [] } else { ["{\"value\":1}"] })
      assert_eq(
        @execution.completed_relation_export_measurement(receipt).row_count,
        if empty {
          0
        } else {
          1
        },
      )
      assert_true(
        @strategy.captured_effect_local_result_export_matches_receipt(
          inputs, exported, receipt,
        ),
      )
      value.close()
      value.close()
      assert_true(value.captured_export() is None)
      assert_false(
        @strategy.captured_effect_local_result_export_matches_receipt(
          inputs, exported, receipt,
        ),
      )
      @execution.cancel_completed_relation_export_receipt(receipt)
      assert_true(@strategy.captured_effect_inputs_match_run(inputs, captured))
      assert_eq(
        execution.rows().unwrap(),
        if empty {
          []
        } else {
          ["{\"value\":1}"]
        },
      )
    }
    @mapped.close(captured, inputs, execution)
  }
}

///|
test "Effect members keep opposite orders of the same producer and the original wire roots" {
  let (document, environment, limits) = local_effect_export_fixture()
  let program = document
    .replace(
      old="\"rows\":[{\"value\":1}]",
      new="\"rows\":[{\"value\":2},{\"value\":1}]",
    )
    .replace(
      old="\"out\":{\"from\":\"selected\",\"fields\":[\"value\"]}",
      new="\"out\":{\"from\":\"selected\",\"fields\":[\"value\"],\"order_by\":[{\"value\":\"asc\"}]}",
    )
    .replace(
      old="\"other\":{\"from\":\"selected\",\"fields\":[\"value\"]}",
      new="\"other\":{\"from\":\"selected\",\"fields\":[\"value\"],\"order_by\":[{\"value\":\"desc\"}]}",
    )
  let prepared = @publication_host.prepare_client_effect_computation(
    Unsubmitted,
    program,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let (compilation, _, definition, bound) = compile_local_effect_dispatch_fixture(
    prepared,
  )
  let checked = @publication_host.prepared_client_effect_run_graph(bound)
  assert_eq(@strategy.checked_effect_run_source_count(checked), 2)
  let first = @strategy.checked_effect_run_source_at(checked, 0).unwrap()
  let second = @strategy.checked_effect_run_source_at(checked, 1).unwrap()
  let task = @strategy.checked_effect_source_task(first)
  assert_eq(@strategy.checked_effect_source_task(second), task)

  let plan = @publication_host.client_effect_compilation_plan(compilation)
  let wire = @publication_host.client_task_executable_plan_wire(plan)
  guard @json.parse(wire) is Object(executable) &&
    executable.get("root_refs") is Some(Array(roots)) else {
    fail("missing executable root references")
  }
  let names : Array[String] = []
  let output_ports : Array[String] = []
  for entry in roots {
    guard entry is Object(root) &&
      root.get("role") is Some(String("effect_result")) else {
      continue
    }
    guard root.get("name") is Some(String(name)) &&
      root.get("ref") is Some(Object(reference)) &&
      reference.get("node_id") is Some(String(node)) &&
      reference.get("port") is Some(String(port)) else {
      fail("an Effect root must refer to its original producer output")
    }
    assert_eq(node, "task_" + task.to_string())
    names.push(name)
    output_ports.push(port)
  }
  assert_eq(names.length(), 2)
  assert_true(names.contains("save") && names.contains("copy"))
  assert_eq(output_ports[0], output_ports[1])

  let (captured, registry, values, fragment) = open_local_effect_dispatch_fixture(
    prepared, bound,
  )
  let (captured, inputs, execution) = open_values_effect_export_fixture(
    (bound, captured, registry, values, fragment),
    () => true,
  )
  assert_false(@strategy.captured_effect_inputs_share_view(inputs, 0, 1))
  let (rows, limits) = @mapped.export_limits()
  let asc = execution
    .prepare_effect_result_export(
      captured,
      inputs,
      @mapped.result_index(inputs, "out"),
      rows,
      100,
      10000,
      limits,
    )
    .unwrap()
  let desc = execution
    .prepare_effect_result_export(
      captured,
      inputs,
      @mapped.result_index(inputs, "other"),
      rows,
      100,
      10000,
      limits,
    )
    .unwrap()
  let asc_export = asc.captured_export().unwrap()
  let desc_export = desc.captured_export().unwrap()
  let (asc_receipt, asc_rows) = values_effect_export_test_finish(asc_export)
  let (desc_receipt, desc_rows) = values_effect_export_test_finish(desc_export)
  assert_eq(asc_rows, ["{\"value\":1}", "{\"value\":2}"])
  assert_eq(desc_rows, ["{\"value\":2}", "{\"value\":1}"])
  assert_true(
    @strategy.captured_effect_local_result_export_matches_receipt(
      inputs, asc_export, asc_receipt,
    ),
  )
  assert_true(
    @strategy.captured_effect_local_result_export_matches_receipt(
      inputs, desc_export, desc_receipt,
    ),
  )
  assert_false(
    @strategy.captured_effect_local_result_export_matches_receipt(
      inputs, asc_export, desc_receipt,
    ),
  )
  assert_false(
    @strategy.captured_effect_local_result_export_matches_receipt(
      inputs, desc_export, asc_receipt,
    ),
  )
  asc.close()
  assert_true(
    @strategy.captured_effect_local_result_export_matches_receipt(
      inputs, desc_export, desc_receipt,
    ),
  )
  desc.close()
  @execution.cancel_completed_relation_export_receipt(asc_receipt)
  @execution.cancel_completed_relation_export_receipt(desc_receipt)
  @mapped.close(captured, inputs, execution)

  // Compare the same frozen fixture across builds without printing plan data.
  let executable_digest = @sha.hex(@utf8.encode(wire))
  let compiled_cid = @publication.publication_contract_identity(
    @publication_host.client_effect_compilation_compiled_plan(compilation),
  )
  let run_cid = @publication.publication_contract_identity(definition)
  println(
    "ACTQL_EFFECT_ORDER_IDENTITY " +
    executable_digest +
    " " +
    compiled_cid +
    " " +
    run_cid,
  )
}

///|
test "Local Values Effect export refuses a same-byte foreign Run or pin set before borrowing rows" {
  let (captured, inputs, execution) = values_effect_export_fixture()
  let (foreign, foreign_inputs, foreign_execution) = values_effect_export_fixture()
  let (rows, limits) = @mapped.export_limits()
  assert_true(
    execution.prepare_effect_result_export(
      foreign, foreign_inputs, 0, rows, 100, 10000, limits,
    )
    is Err(@client_local_host.ForeignInput),
  )
  assert_true(
    execution.prepare_effect_result_export(
      captured, foreign_inputs, 0, rows, 100, 10000, limits,
    )
    is Err(@client_local_host.ForeignInput),
  )
  assert_true(
    execution.prepare_effect_result_export(
      captured, inputs, -1, rows, 100, 10000, limits,
    )
    is Err(@client_local_host.MissingResult),
  )
  assert_eq(execution.rows().unwrap(), ["{\"value\":1}"])
  assert_eq(foreign_execution.rows().unwrap(), ["{\"value\":1}"])
  @mapped.close(captured, inputs, execution)
  @mapped.close(foreign, foreign_inputs, foreign_execution)
}

///|
test "Local Values Effect export observes original alias retirement without closing Compute" {
  let (captured, inputs, execution) = values_effect_export_fixture()
  let (rows, limits) = @mapped.export_limits()
  let index = @mapped.result_index(inputs, "out")
  let value = execution
    .prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    .unwrap()
  let exported = value.captured_export().unwrap()
  let borrow = @strategy.captured_effect_local_result_borrow(
    @strategy.captured_effect_local_result_export_result(exported),
  )
  assert_true(@strategy.release_captured_any_result_borrow(borrow))
  // inputs.live alone remains true. The callback-free original pin fence must
  // observe retirement of this exact consumer instead of trusting that flag.
  assert_true(@strategy.captured_effect_inputs_match_run(inputs, captured))
  assert_false(
    @strategy.captured_effect_local_result_export_retained(inputs, exported),
  )
  assert_true(value.captured_export() is None)
  assert_eq(execution.rows().unwrap(), ["{\"value\":1}"])
  value.close()
  @mapped.close(captured, inputs, execution)
}

///|
test "Local Values Effect export keeps original row and field bounds without losing the completed Run" {
  let (captured, inputs, execution) = values_effect_export_fixture()
  let (rows, limits) = @mapped.export_limits()
  let index = @mapped.result_index(inputs, "out")
  assert_true(
    execution.prepare_effect_result_export(
      captured,
      inputs,
      index,
      { ..rows, max_bytes: 1, },
      100,
      10000,
      limits,
    )
    is Err(@client_local_host.Bridge(_)),
  )
  assert_true(
    execution.prepare_effect_result_export(
      captured,
      inputs,
      index,
      rows,
      100,
      10000,
      { ..limits, max_result_fields: 0, },
    )
    is Err(@client_local_host.Export(_)),
  )
  let value = execution
    .prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    .unwrap()
  let (receipt, actual) = values_effect_export_test_finish(
    value.captured_export().unwrap(),
  )
  assert_eq(actual, ["{\"value\":1}"])
  @execution.cancel_completed_relation_export_receipt(receipt)
  value.close()
  @mapped.close(captured, inputs, execution)
  assert_true(
    execution.prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    is Err(@client_local_host.MissingOutput),
  )
}

///|
test "Local Values ordinary Named Result export preserves its canonical payload after shared bridge extraction" {
  let (captured, inputs, execution) = values_effect_export_fixture()
  let (rows, limits) = @mapped.export_limits()
  let value = match
    execution.prepare_result_export(0, rows, 100, 10000, limits) {
    Ok(value) => value
    Err(issue) => {
      let cause = match issue {
        Compute(_) => "Compute"
        MissingOutput => "MissingOutput"
        UnknownResult => "UnknownResult"
        Bridge(_) => "Bridge"
        Export(Retain(_)) => "Retain"
        Export(Output(_)) => "Output"
        Export(_) => "Export"
        Transformation(ForeignSelection) => "Transformation.ForeignSelection"
        Transformation(InvalidState) => "Transformation.InvalidState"
        Transformation(_) => "Transformation.Other"
        Selection(_) => "Selection"
        Preparation(ForeignOriginal) => "Preparation.ForeignOriginal"
        Preparation(Policy) => "Preparation.Policy"
        Preparation(Capacity(_)) => "Preparation.Capacity"
        Preparation(_) => "Preparation.Other"
      }
      fail("Original ordinary Named Result export: " + cause)
    }
  }
  let stream = value.output_export()
  let mut wire = ""
  while stream.next().unwrap() is Some(batch) {
    wire += batch
  }
  wire += stream.finish().unwrap()
  assert_eq(wire, "[{\"value\":1}]")
  assert_eq(
    stream.content_cid().unwrap(),
    "sha256:" + @sha.hex(@utf8.encode("[{\"value\":1}]")),
  )
  value.close()
  assert_eq(execution.rows().unwrap(), ["{\"value\":1}"])
  @mapped.close(captured, inputs, execution)
}

///|
// A completed predecessor has no operation in a later managed suffix. Its
// original cell pin, rather than that suffix's task inventory, selects export.
test "Result exporter selection keeps an original Cells completion independent of managed suffix" {
  let (run, issuer) = captured_graph_fixture()
  let graph = @strategy.captured_dag_graph(run)
  for task in 1..<@strategy.graph_task_count(graph) {
    captured_graph_local(run, task).unwrap()
  }
  let task = @strategy.graph_result_task(graph, 0).unwrap()
  let occurrence = @strategy.graph_result_occurrence(graph, 0).unwrap()
  let borrow = @strategy.borrow_captured_any_result_output(
    run, task, occurrence, 1,
  ).unwrap()
  let before = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_false(
    @strategy.captured_any_result_borrow_requires_managed_export(borrow),
  )
  assert_eq(@resources.ledger_usage(@strategy.captured_dag_ledger(run)), before)
  @strategy.close_captured_task_output(run, task)
  assert_true(
    @strategy.captured_any_result_borrow_cell_output(borrow) is Some(_),
  )
  let (_, limits) = @mapped.export_limits()
  let preparation = @strategy.start_captured_any_result_borrow_export(
    borrow,
    {
      max_fields: limits.max_result_fields,
      max_mapping_work: limits.max_result_mapping_work,
      max_order_work: limits.max_result_order_work,
      max_workspace_entries: limits.max_result_workspace_entries,
    },
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  ).unwrap()
  assert_true(@strategy.release_captured_any_result_borrow(borrow))
  // The representation is immutable; it cannot grant liveness after release.
  assert_false(
    @strategy.captured_any_result_borrow_requires_managed_export(borrow),
  )
  assert_true(@strategy.captured_any_result_borrow_cell_output(borrow) is None)
  assert_true(
    @execution.advance_completed_result_relation_export(preparation, 64)
    is Err(ResultView(Unavailable)),
  )
  @execution.cancel_completed_result_relation_export(preparation) |> ignore
  @strategy.stop_captured_dag(run)
  for task in 0..<@strategy.graph_task_count(graph) {
    @strategy.close_captured_task_output(run, task)
  }
  @mock.close_mock_query_issuer(issuer)
  assert_eq(
    @resources.ledger_usage(@strategy.captured_dag_ledger(run)).held_bytes,
    0L,
  )
}

///|
test "Result exporter selection keeps Resident bridge ownership and revoked pins fail closed" {
  let (captured, inputs, execution) = values_effect_export_fixture()
  let (rows, limits) = @mapped.export_limits()
  let index = @mapped.result_index(inputs, "out")
  let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap()
  let borrow = @strategy.captured_effect_local_result_borrow(result)
  assert_true(
    @strategy.captured_any_result_borrow_requires_managed_export(borrow),
  )
  assert_true(@strategy.captured_any_result_borrow_cell_output(borrow) is None)
  assert_true(
    @strategy.start_captured_effect_local_result_export(
      inputs,
      index,
      {
        max_fields: limits.max_result_fields,
        max_mapping_work: limits.max_result_mapping_work,
        max_order_work: limits.max_result_order_work,
        max_workspace_entries: limits.max_result_workspace_entries,
      },
      limits.max_rows,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      limits.max_batch_bytes,
    )
    is Err(
      @strategy.CapturedEffectLocalResultExportIssue::Export(
        NotCellRepresentation,
      ),
    ),
  )
  let managed = execution
    .prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    .unwrap()
  let exported = managed.captured_export().unwrap()
  assert_true(
    @strategy.captured_effect_local_result_export_retained(inputs, exported),
  )
  assert_true(@strategy.release_captured_any_result_borrow(borrow))
  assert_true(
    @strategy.captured_any_result_borrow_requires_managed_export(borrow),
  )
  assert_true(managed.captured_export() is None)
  managed.close()
  assert_eq(execution.rows().unwrap(), ["{\"value\":1}"])
  @mapped.close(captured, inputs, execution)
}

///|
test "Effect export refuses a pin retired inside availability without retiring Compute" {
  let mut retire : (() -> Unit)? = None
  let (captured, inputs, execution) = values_effect_export_fixture(require_current=() => {
    if retire is Some(release) {
      retire = None
      release()
    }
    true
  })
  let (rows, limits) = @mapped.export_limits()
  let index = @mapped.result_index(inputs, "out")
  let value = execution
    .prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    .unwrap()
  let mut released = false
  retire = Some(() => {
    released = @strategy.release_captured_effect_inputs(inputs)
  })
  // The current Request is consulted when borrowing the input. The export
  // subsequently checks the lifetime of that same pin.
  assert_true(@strategy.captured_effect_input_at(inputs, 0) is None)
  assert_true(value.captured_export() is None)
  assert_true(released)
  value.close()
  assert_false(@strategy.release_captured_effect_inputs(inputs))
  assert_false(@strategy.captured_effect_inputs_match_run(inputs, captured))
  assert_eq(execution.rows().unwrap(), ["{\"value\":1}"])
  @mapped.close(captured, inputs, execution)
}
