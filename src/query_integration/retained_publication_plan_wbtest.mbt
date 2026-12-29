///|
/// This publication fixture retains three independent task envelopes at the
/// frontier: compute_a survives through compute_c, while b and c are sinks.
/// Preserve the captured-input allowance and quote the same installed IO policy;
/// neither the global fixture policy nor any product limit is widened.
fn native_publication_retained_local_plan(
  checked_program~ : @program_check.CheckedProgram? = None,
  retained_bytes~ : Int64? = None,
  pressure~ : Ref[@resources.CapacityReservation?]? = None,
) -> (
  @strategy.CapturedDAG,
  @dbhost.StrategyHostDispatch,
  @mock.MockQueryIssuer,
  @strategy.StrategyDecision,
  @execution.RowWireLimits,
) raise {
  let limits = dispatch_test_limits()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 32,
  }
  let imports : @local_connector.LocalImportLimits = {
    max_rows: 100,
    values: limits.local_execution.rows.input_values,
    wire,
    row: {
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 32,
      max_text_bytes: 10000,
    },
    max_batch_bytes: 4096,
  }
  let output : @local_connector.LocalExportLimits = {
    max_rows: 100,
    values: limits.local_execution.rows.input_values,
    wire,
    max_batch_bytes: 4096,
  }
  let rows = limits.local_execution.rows
  // The original two-operation sequence retains its wiring/metadata roots,
  // output values and text. Reuse common units rather than measured output.
  let base = @execution.execution_capacity_inventory_bytes([
    {
      unit: CursorRootSlots,
      count: rows.retained_entries.to_int64() + rows.metadata_entries.to_int64(),
      copies: 1,
    },
    {
      unit: ValueNodeSlots,
      count: rows.output_values.max_nodes.to_int64(),
      copies: 1,
    },
    {
      unit: DecodedTextBytes,
      count: rows.output_values.max_text_bytes.to_int64(),
      copies: 1,
    },
  ]).unwrap()
  let task_retention = base +
    @local_connector.local_import_retention_capacity(imports).unwrap() +
    @local_connector.local_export_retention_capacity(output).unwrap()
  let captured_input_allowance = 32000000L
  let (run, issuer) = captured_graph_fixture(
    checked_program~,
    ledger_limits=Some({
      planning_work: 10000,
      attempts: 10,
      holdings: 10,
      transfer_bytes: 300000L,
      retained_bytes: retained_bytes.unwrap_or(
        captured_input_allowance + 3L * task_retention,
      ),
      execution_bytes: 134217728L,
    }),
  )
  let registry = search_registry()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let host = @dbhost.configure_strategy_dispatch(
    run,
    registry,
    registration,
    @connector.capability_registration_at(registry, 1).unwrap(),
    dispatch_test_generated(run),
    limits,
  ).unwrap()
  @dbhost.configure_dispatch_local_retained_output(
    host,
    imports,
    output,
    Some(1L),
  ).unwrap()
  @strategy.configure_strategy_search(run, {
    max_offers: 3,
    max_strategies: 8,
    max_work: 1000,
    max_revisions: 4,
  }).unwrap()
  let offers = Array::makei(3, index => {
    @dbhost.prepare_dispatch_local_offer(host, index + 1, Some(1L)).unwrap()
  })
  if pressure is Some(destination) {
    // Price the actual three offers without committing a strategy. The
    // default owned constructors can grow before decode; their full fallback
    // ceilings above remain a Native fixture policy, not an admission oracle.
    let choices = @strategy.prepare_strategy_choices(
      run,
      offers,
      registry,
      None,
    ).unwrap()
    let required = @strategy.strategy_choice_assessment(choices, 0).unwrap().retained_bytes
    let ledger = @strategy.captured_dag_ledger(run)
    let usage = @resources.ledger_usage(ledger)
    let available = @resources.ledger_admission_limits(ledger).retained_bytes -
      usage.held_bytes -
      usage.reserved_retention_bytes
    assert_true(required > 0L && required <= available)
    destination.val = Some(
      @resources.reserve_capacity(ledger, available - required + 1L, 0L).unwrap(),
    )
    let pressured = @resources.ledger_usage(ledger)
    assert_eq(
      @resources.ledger_admission_limits(ledger).retained_bytes -
      pressured.held_bytes -
      pressured.reserved_retention_bytes,
      required - 1L,
    )
  }
  let decision = @strategy.revise_strategy(run, offers, registry, None).unwrap()
  (run, host, issuer, decision, wire)
}

///|
fn close_retained_publication_plan(
  run : @strategy.CapturedDAG,
  dispatch : @dbhost.StrategyHostDispatch,
  issuer : @mock.MockQueryIssuer,
  pressure~ : @resources.CapacityReservation? = None,
) -> Unit raise {
  @dbhost.stop_strategy_dispatch(dispatch)
  for task in 0..<@strategy.graph_task_count(@strategy.captured_dag_graph(run)) {
    @strategy.close_captured_task_output(run, task)
  }
  if pressure is Some(reservation) {
    @resources.settle_capacity(@strategy.captured_dag_ledger(run), reservation).unwrap()
  }
  @mock.close_mock_query_issuer(issuer)
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.held_bytes, 0L)
}

///|
test "retained Local publication planning rejects the unfunded three-offer envelope" {
  let pressure = Ref(None)
  let (run, dispatch, issuer, decision, _) = native_publication_retained_local_plan(
    retained_bytes=Some(32000000L),
    pressure=Some(pressure),
  )
  assert_true(decision is NoFeasible)
  assert_true(@strategy.captured_dag_strategy(run) is None)
  assert_eq(@strategy.strategy_history_count(run), 0)
  assert_eq(@strategy.strategy_report_count(run), 1)
  assert_eq(
    @strategy.strategy_report_at(run, 0).unwrap().rejection,
    Some(@resources.RetentionLimit),
  )
  assert_eq(
    @resources.ledger_usage(@strategy.captured_dag_ledger(run)).attempts,
    0,
  )
  for task in 1..<4 {
    assert_false(@strategy.captured_task_completed(run, task))
  }
  close_retained_publication_plan(run, dispatch, issuer, pressure=pressure.val)
}

///|
test "retained Local publication planning selects the same three offers under the quoted envelope" {
  let (run, dispatch, issuer, decision, _) = native_publication_retained_local_plan(
    retained_bytes=Some(32000000L),
  )
  guard decision is Selected(revision) else {
    abort("retained Local plan must select")
  }
  assert_true(
    physical_equal(@strategy.captured_dag_strategy(run).unwrap(), revision),
  )
  assert_eq(@strategy.strategy_history_count(run), 1)
  assert_eq(@strategy.strategy_report_count(run), 1)
  assert_eq(@strategy.strategy_assessment(revision).rejection, None)
  let ledger = @strategy.captured_dag_ledger(run)
  let usage = @resources.ledger_usage(ledger)
  assert_true(@strategy.strategy_assessment(revision).retained_bytes > 0L)
  assert_true(
    @strategy.strategy_assessment(revision).retained_bytes <=
    @resources.ledger_admission_limits(ledger).retained_bytes -
    usage.held_bytes -
    usage.reserved_retention_bytes,
  )
  assert_eq(
    @resources.ledger_usage(@strategy.captured_dag_ledger(run)).attempts,
    0,
  )
  for task in 1..<4 {
    assert_true(
      physical_equal(
        @strategy.strategy_registration(revision, task).unwrap(),
        @dbhost.dispatch_local_registration(dispatch),
      ),
    )
    assert_false(@strategy.captured_task_completed(run, task))
  }
  close_retained_publication_plan(run, dispatch, issuer)
}

///|
// Keep the physical payload, outer width and depth fixed. Only the number of
// pending contracts changes during the reference-free proof.
fn local_export_schema_peak(
  fields : Int32,
  blocking : Bool,
  room : Int64?,
  refuse : Bool,
) -> Int64 raise {
  let prefix =
    #|{"version":"actql/0.1","id":"local-schema","params":{"minimum":{"type":"number","nullable":false}},"stages":[{"id":"a","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > $minimum","as":"filtered"},{"select":["id"],"as":"captured"}],"results":{"r":{"from":"captured","fields":["id"]}}},{"id":"values_a","inputs":{},"steps":[{"values":{"schema":{"payload":{"type":"object","nullable":true,"fields":{
  let nested = Array::makei(fields, i => {
    "\"x" + i.to_string() + "\":{\"type\":\"number\",\"nullable\":false}"
  }).join(",")
  let suffix =
    #|}}},"rows":[{"payload":null}]},"as":"out"}],"results":{"r":{"from":"out","fields":["payload"]}}},{"id":"b","inputs":{"x":{"result":{"stage":"values_a","result":"r"}}},"steps":[{"select":["payload"],"as":"out"}],"results":{"r":{"from":"out","fields":["payload"]}}},{"id":"c","inputs":{"x":{"result":{"stage":"values_a","result":"r"}}},"steps":[{"select":["payload"],"as":"out"}],"results":{"r":{"from":"out","fields":["payload"]}}}],"results":{"source":{"from":{"stage":"a","result":"r"}}}}
  let program = query_checked_program_fixture(
    program_text=Some(prefix + nested + suffix),
  )
  let (run, host, issuer, decision, _) = native_publication_retained_local_plan(
    checked_program=Some(program),
  )
  guard decision is Selected(revision) else { fail("no Local strategy") }
  let task = @dbhost.prepare_selected_dispatch(host, 1, revision).unwrap()
  let ops = @dbhost.take_local_dispatch(task).unwrap()
  let output = ops.output.unwrap()
  let released = Ref(false)
  (output.install)(() => released.val).unwrap()
  (ops.execute)().unwrap()
  (output.begin)().unwrap()
  let ledger = @strategy.captured_dag_ledger(run)
  let pressure = room.map(bytes => {
    let free = @resources.ledger_admission_limits(ledger).execution_bytes -
      @resources.ledger_usage(ledger).reserved_execution_bytes
    @resources.reserve_capacity(ledger, 0L, free - bytes).unwrap()
  })
  let before = @resources.ledger_usage(ledger)
  let result = if blocking {
    (output.next)().map(_ => ())
  } else {
    (output.prepare)(64).map(_ => ())
  }
  let after = @resources.ledger_usage(ledger)
  let growth = after.reserved_execution_bytes - before.reserved_execution_bytes
  if refuse {
    guard result
      is Err(ExecutionCapacityRefusal(ExecutionLimit, needed, available, _)) else {
      fail("expected the original Task execution limit")
    }
    assert_eq(needed, available + 1L)
    assert_true(growth <= room.unwrap())
    assert_true((output.finish)() is Err(_))
  } else {
    result.unwrap()
    if room is Some(bytes) {
      assert_eq(growth, bytes)
    }
  }
  assert_false(@strategy.captured_task_completed(run, 1))
  (ops.settle)().unwrap()
  (ops.close)()
  released.val = true
  assert_true((ops.cleanup_refresh)())
  close_retained_publication_plan(run, host, issuer, pressure~)
  growth
}

///|
test "Local retained metadata funds nested schema width before prepare and blocking next" {
  let small = local_export_schema_peak(1, false, None, false)
  let peak = local_export_schema_peak(32, false, None, false)
  assert_true(peak > small)
  for blocking in [false, true] {
    local_export_schema_peak(32, blocking, Some(peak), false) |> ignore
    local_export_schema_peak(32, blocking, Some(peak - 1L), true) |> ignore
  }
}
