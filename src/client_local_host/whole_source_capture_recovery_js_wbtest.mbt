///|
// Actual checked Effect, two complete Direct Source inputs in one task, the
// existing admitted managed parent, two RowRuns and the same physical host.
#cfg(target="js")
test "Whole Source snapshots restore exact original Inputs and execute the same Effect host" {
  let plan = effect_operation_source_plan_fixture(whole_inputs=true)
  let bound = effect_parent_bound_run(plan.prepared)
  assert_eq(plan.captures.length(), 0)
  assert_eq(plan.whole_sources.length(), 2)
  assert_eq(@strategy.graph_captured_prefix(plan.graph), 0)
  let coordinates = plan.direct_occurrences.unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_at(coordinates, 0),
    Some((0, 0, 0)),
  )
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_at(coordinates, 1),
    Some((0, 1, 0)),
  )
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  for occurrence in 0..<plan.whole_sources.length() {
    assert_true(
      installed_effect_received_source_ledger(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      )
      is Err(ForeignOriginal),
    )
  }
  let snapshots = []
  for occurrence in 0..<2 {
    let (declaration, source) = plan.whole_sources[occurrence].unwrap()
    assert_true(source.provider is None)
    assert_eq(
      installed_effect_managed_source_input_kind(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      ).unwrap(),
      WholeSourceInput,
    )
    let (read, original, acquisition, selected) = begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      occurrence,
    ).unwrap()
    assert_true(physical_equal(selected, source))
    assert_true(physical_equal(original, source.original))
    assert_true(read.requirement is None && read.acquisition is None)
    assert_true(
      begin_installed_effect_managed_whole_source_read(
        owner,
        plan.prepared,
        plan.request,
        declaration,
        occurrence,
      )
      is Err(AlreadyBound),
    )
    let run = match
      start_installed_whole_source_read_rows(
        read,
        acquisition,
        "effect-whole-" + occurrence.to_string(),
        _ => true,
        1024L,
        2048L,
      ) {
      Ok(value) => value
      Err(Acquisition(Physical(issue))) =>
        fail("WholeSource physical admission: " + @debug.to_string(issue))
      Err(Acquisition(_)) => fail("WholeSource row admission")
      Err(_) => fail("WholeSource managed read")
    }
    @row_source_host.begin_row_run_with_page_limits(
      run,
      { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
      3,
    ).unwrap()
    let body = @utf8.encode("[{\"id\":3}]")
    let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
    @row_source_host.accept_charged_row_run_page(run, charge, body).unwrap()
    |> ignore
    @row_source_host.finish_row_run(run).unwrap()
    @row_source_host.begin_row_capture(run).unwrap()
    let mut complete = false
    for _ in 0..<10000 {
      if @row_source_host.advance_row_capture(run, 256).unwrap().0 {
        complete = true
        break
      }
    }
    assert_true(complete)
    let capture = @row_source_host.capture_row_run(run).unwrap()
    let actual = @row_source_host.row_capture_source(capture).unwrap()
    assert_true(
      @query.captured_source_matches_input_acquisition(actual, original),
    )
    let binding = "same-run-source-" + occurrence.to_string()
    let (identity, schema, rows_cid, wires) = export_client_whole_source_capture(
      actual, source, binding,
    ).unwrap()
    assert_true(
      export_client_whole_source_capture(
        actual,
        plan.whole_sources[1 - occurrence].unwrap().1,
        binding,
      )
      is Err(BindingMismatch),
    )
    snapshots.push((identity, schema, rows_cid, wires))
    retire_installed_source_read(read).unwrap()
    assert_false(@query.captured_source_available(actual))
  }
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  // Cold receiving admission reuses the same checked Plan/Request and bound
  // Run, with no new acquisition, Check or source provider call.
  // The immutable saved rows are already known BEFORE this receiving parent
  // is admitted. Keep their actual receiver holdings/workspace alongside the
  // unchanged Compute requirement; live input startup now quotes only its
  // initial controls, not every future row or this distinct cold receiver.
  let receiving_quote = prepared_installed_effect_managed_requirements(plan)
  for occurrence in 0..<2 {
    let selected = plan.whole_sources[occurrence].unwrap().1
    let (_, _, _, wires) = snapshots[occurrence]
    let receiving = whole_source_capture_restoration_capacity(selected, wires).unwrap()
    receiving_quote[4] += @execution.execution_capacity_retained_bytes(
      receiving,
    )
    receiving_quote[5] += @execution.execution_capacity_execution_bytes(
      receiving,
    )
  }
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan, receiving_quote,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let sibling = @resources.reserve_capacity(ledger, 0L, 1L).unwrap()
  let sources = []
  let restored = []
  let custody = Ref(true)
  for occurrence in 0..<2 {
    let source = plan.whole_sources[occurrence].unwrap().1
    let binding = "same-run-source-" + occurrence.to_string()
    let (identity, schema, rows_cid, wires) = snapshots[occurrence]
    let before = @resources.ledger_usage(ledger)
    assert_true(
      restore_accounted_client_whole_source_capture(
        source,
        binding,
        "foreign",
        identity,
        schema,
        rows_cid,
        wires,
        ledger,
        () => true,
      )
      is Err(BindingMismatch),
    )
    assert_true(
      restore_accounted_client_whole_source_capture(
        plan.whole_sources[1 - occurrence].unwrap().1,
        binding,
        binding,
        identity,
        schema,
        rows_cid,
        wires,
        ledger,
        () => true,
      )
      is Err(BindingMismatch),
    )
    assert_true(
      restore_accounted_client_whole_source_capture(
        source,
        binding,
        binding,
        identity,
        schema,
        rows_cid,
        wires,
        ledger,
        () => false,
      )
      is Err(CustodyUnavailable),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    let saved = restore_accounted_client_whole_source_capture(
      source,
      binding,
      binding,
      identity,
      schema,
      rows_cid,
      wires,
      ledger,
      () => custody.val,
    ).unwrap()
    let restored_source = accounted_client_source_capture_source(saved).unwrap()
    let again = export_client_whole_source_capture(
      restored_source, source, binding,
    ).unwrap()
    assert_eq(again, (identity, schema, rows_cid, wires))
    sources.push(restored_source)
    restored.push(saved)
  }
  assert_true(
    open_installed_effect_managed_host(owner, bound, [sources[1], sources[0]])
    is Err(ForeignOriginal),
  )
  let (host, captured, _) = open_installed_effect_managed_host(
      owner, bound, sources,
    )
    .unwrap()
    .unwrap()
  let dag = @strategy.captured_effect_run_dag(captured)
  assert_false(@strategy.captured_task_completed(dag, 0))
  assert_eq(@strategy.next_captured_task(dag), Some(0))
  for value in restored {
    assert_true(
      retain_accounted_client_source_capture_task(value, dag, 0)
      is Err(BindingMismatch),
    )
    assert_true(
      retain_accounted_client_source_capture_input(value, dag, 1)
      is Err(BindingMismatch),
    )
    retain_accounted_client_source_capture_input(value, dag, 0).unwrap()
    assert_true(
      retain_accounted_client_source_capture_input(value, dag, 0)
      is Err(BindingMismatch),
    )
  }
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(host),
  ).unwrap()
  let operations : Array[@local_driver.LocalManagedDispatchOperations[Int32]] = []
  let output_live = Ref(true)
  let mut available : Array[@local_driver.LocalManagedAvailableOutput[Int32]] = [
    @local_driver.local_managed_supplied_relation_input(),
    @local_driver.local_managed_supplied_relation_input(),
  ]
  for task in 0..<2 {
    let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed,
        available,
        @execution.process_managed_obligations(
          @strategy.graph_task_owner(plan.graph, task).unwrap(),
        ),
        0L,
      )
      .unwrap()
      .unwrap()
    @strategy.select_captured_managed_registration(
      dag,
      task,
      @local_driver.local_dispatch_registration(installed),
    ).unwrap()
    let original = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
    if task == 0 {
      assert_true(original.inputs.is_empty())
    }
    for transfer in original.inputs {
      (transfer.append)((operations[task - 1].output_row)(0).unwrap()).unwrap()
      (transfer.finish)().unwrap()
    }
    match (original.execute)() {
      Ok(_) => ()
      Err(Configuration(InputUnavailable)) =>
        fail("Whole Source Compute input unavailable")
      Err(Configuration(ComputeUnsupported)) =>
        fail("Whole Source Compute unsupported")
      Err(Configuration(Execution(InputOwnership))) =>
        fail("Whole Source sequence input ownership")
      Err(Configuration(Execution(InputSet))) =>
        fail("Whole Source sequence input set")
      Err(Configuration(Execution(InputLimit))) =>
        fail("Whole Source sequence input limit")
      Err(Configuration(Execution(MixedExecutionConfiguration))) =>
        fail("Whole Source sequence mixed configuration")
      Err(Configuration(Execution(_))) => fail("Whole Source sequence other")
      Err(Configuration(_)) => fail("Whole Source Compute configuration")
      Err(Execution(Physical(issue))) =>
        fail("Whole Source Compute physical: " + @debug.to_string(issue))
      Err(_) => fail("Whole Source Compute other")
    }
    (original.prepare_finalization)(task, original.storage_bytes, () => {
      output_live.val
    }).unwrap()
    let mut finalized = false
    for _ in 0..<10000 {
      if (original.advance_finalization)(256).unwrap().complete {
        finalized = true
        break
      }
    }
    assert_true(finalized)
    let _ = (original.settle)().unwrap()
    let completed = (original.complete)(task, original.storage_bytes, () => {
      output_live.val
    }).unwrap()
    assert_eq(@execution.managed_completed_output_row_count(completed), 1)
    assert_eq((original.output_row)(0).unwrap(), "{\"id\":3}")
    operations.push(original)
    available = [@local_driver.local_managed_relation_output(completed)]
  }
  assert_true(@strategy.captured_task_completed(dag, 0))
  assert_true(@strategy.captured_task_completed(dag, 1))
  // The installed Compute still owns its physical cleanup until its
  // original operations below acknowledge it.
  let before_return = @resources.ledger_usage(ledger)
  assert_false(close_accounted_client_source_capture(restored[0], quantum=1))
  assert_true(accounted_client_source_capture_cleanup_pending(restored[0]))
  assert_eq(
    @resources.ledger_usage(ledger).held_bytes,
    before_return.held_bytes,
  )
  output_live.val = false
  for original in operations {
    (original.close)()
  }
  let mut retired = false
  for _ in 0..<10000 {
    for original in operations {
      (original.cleanup_refresh)() |> ignore
    }
    if retire_installed_effect_captured_consumers(owner).unwrap() {
      retired = true
      break
    }
  }
  assert_true(retired)
  let first = restored[0]
  assert_true(
    advance_accounted_client_source_capture_return(first, 1) is ReclaimingRows,
  )
  assert_true(accounted_client_source_capture_cleanup_pending(first))
  assert_true(accounted_client_source_capture_source(first) is None)
  assert_true(accounted_client_source_original_read(first) is None)
  assert_true(accounted_client_source_capture_source(restored[1]) is Some(_))
  for value in restored {
    let mut closed = false
    for _ in 0..<10000 {
      if close_accounted_client_source_capture(value, quantum=1) {
        closed = true
        break
      }
    }
    assert_true(closed)
    assert_false(accounted_client_source_capture_cleanup_pending(value))
  }
  custody.val = false
  for occurrence in 0..<plan.whole_sources.length() {
    assert_true(
      installed_effect_received_source_ledger(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      )
      is Err(ForeignOriginal),
    )
  }
  @resources.settle_capacity(ledger, sibling).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
#cfg(target="js")
fn whole_source_saved_input_fixture(
  rows_count~ : Int32 = 128,
  source_width~ : Int32 = 1,
) -> (
  ClientInstalledEffectManagedPlan,
  (Array[String], String, String, Array[String]),
) raise {
  let base = installed_row_input_policy(128, 2097152, 10000, 32, 128)
  let policy = {
    ..base,
    wire: { ..base.wire, max_columns: Int32::max(100, source_width), },
  }
  let plan = effect_operation_source_plan_fixture(
    whole_inputs=true,
    source_width~,
    whole_policy=Some(policy),
  )
  let declaration = plan.whole_sources[0].unwrap().0
  let over_rows = false
  let mut snapshot : (Array[String], String, String, Array[String])? = None
  {
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (read, _, acquisition, _) = begin_installed_effect_managed_whole_source_read(
      owner,
      plan.prepared,
      plan.request,
      declaration,
      0,
    ).unwrap()
    assert_eq(@row_source_host.row_input_acquisition_max_rows(acquisition), 128)
    let run = start_installed_whole_source_read_rows(
      read,
      acquisition,
      "configured-whole-policy",
      _ => true,
      2097152L,
      2097152L,
    ).unwrap()
    assert_true(
      @row_source_host.begin_row_run_with_page_limits(run, policy.page, 129)
      is Err(Source(InvalidPage)),
    )
    assert_true(
      @row_source_host.begin_row_run_with_page_limits(
        run,
        { ..policy.page, max_bytes: 2097153, },
        128,
      )
      is Err(Source(InvalidPage)),
    )
    @row_source_host.begin_row_run_with_page_limits(run, policy.page, 128).unwrap()
    let count = if over_rows { 129 } else { rows_count }
    let body = @utf8.encode(
      "[" +
      Array::makei(count, index => {
        let fields = ["\"id\":" + (index + 1).to_string()]
        for column in 1..<source_width {
          fields.push(
            "\"field_" + column.to_string() + "\":" + column.to_string(),
          )
        }
        "{" + fields.join(",") + "}"
      }).join(",") +
      "]",
    )
    let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
    let received = @row_source_host.accept_charged_row_run_page(
      run, charge, body,
    )
    if over_rows {
      assert_true(received is Err(_))
      assert_true(@row_source_host.capture_row_run(run) is Err(_))
    } else {
      assert_eq(received.unwrap(), rows_count)
      @row_source_host.finish_row_run(run).unwrap()
      @row_source_host.begin_row_capture(run).unwrap()
      let mut complete = false
      for _ in 0..<10000 {
        if @row_source_host.advance_row_capture(run, 256).unwrap().0 {
          complete = true
          break
        }
      }
      assert_true(complete)
      let source = @row_source_host.row_capture_source(
        @row_source_host.capture_row_run(run).unwrap(),
      ).unwrap()
      assert_eq(@query.captured_source_row_count(source), Some(rows_count))
      snapshot = Some(
        export_client_whole_source_capture(
          source,
          plan.whole_sources[0].unwrap().1,
          "same-cold-capture",
        ).unwrap(),
      )
    }
    let mut retired = false
    for _ in 0..<10000 {
      match retire_installed_source_read(read) {
        Ok(_) => {
          retired = true
          break
        }
        Err(CleanupPending) => ()
        Err(_) => fail("configured original Source cleanup failed")
      }
    }
    assert_true(retired)
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
  (plan, snapshot.unwrap())
}

///|
#cfg(target="js")
test "Whole restoration preserves configured 128 rows and revokes only its receiving custody" {
  let (plan, (identity, schema, rows_cid, rows)) = whole_source_saved_input_fixture()
  assert_eq(rows.length(), 128)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let selected = plan.whole_sources[0].unwrap().1
  let current = Ref(true)
  let sibling = @resources.reserve_capacity(ledger, 0L, 1L).unwrap()
  let restored = restore_accounted_client_whole_source_capture(
    selected,
    "same-cold-capture",
    "same-cold-capture",
    identity,
    schema,
    rows_cid,
    rows,
    ledger,
    () => current.val,
  ).unwrap()
  let source = accounted_client_source_capture_source(restored).unwrap()
  let read = accounted_client_source_original_read(restored).unwrap()
  let input = accounted_client_source_capture_input(restored).unwrap()
  let original = @row_source_host.row_captured_input_original_read(input).unwrap()
  assert_true(@execution.supplied_relation_read_same_binding(original, read))
  assert_eq(@query.captured_source_row_count(source), Some(128))
  assert_eq(@execution.supplied_relation_read_row_count(read), 128)
  assert_eq(
    export_client_whole_source_capture(source, selected, "same-cold-capture").unwrap(),
    (identity, schema, rows_cid, rows),
  )
  current.val = false
  assert_true(accounted_client_source_capture_source(restored) is None)
  assert_true(accounted_client_source_original_read(restored) is None)
  assert_true(@row_source_host.row_captured_input_original_read(input) is None)
  assert_false(@execution.supplied_relation_read_available(original))
  assert_false(@query.captured_source_available(source))
  assert_false(@execution.supplied_relation_read_available(read))
  assert_true(
    advance_accounted_client_source_capture_return(restored, 1)
    is ReclaimingRows,
  )
  assert_true(accounted_client_source_capture_cleanup_pending(restored))
  assert_true(@resources.capacity_reservation_open(sibling))
  let mut closed = false
  for _ in 0..<10000 {
    if close_accounted_client_source_capture(restored, quantum=1) {
      closed = true
      break
    }
  }
  assert_true(closed)
  assert_false(accounted_client_source_capture_cleanup_pending(restored))
  assert_true(@resources.capacity_reservation_open(sibling))
  @resources.settle_capacity(ledger, sibling).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
#cfg(target="js")
test "Whole restoration rejects altered rows schema expired policy and retired receiving parent" {
  let (plan, (identity, schema, rows_cid, rows)) = whole_source_saved_input_fixture()
  let selected = plan.whole_sources[0].unwrap().1
  for variant in 0..<6 {
    let current = Ref(true)
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
      current=() => effect_parent_test_require_current(current.val),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    if variant == 4 {
      current.val = false
    }
    if variant == 5 {
      retire_installed_managed_run(owner).unwrap()
    }
    let result = restore_accounted_client_whole_source_capture(
      selected,
      "same-cold-capture",
      "same-cold-capture",
      identity,
      if variant == 1 {
        "sha256:" + "a".repeat(64)
      } else {
        schema
      },
      rows_cid,
      if variant == 0 {
        ["{\"id\":999}"]
      } else if variant == 2 {
        Array::make(129, rows[0])
      } else if variant == 3 {
        [" ".repeat(1000001)]
      } else {
        rows
      },
      ledger,
      () => true,
    )
    if variant >= 4 {
      assert_true(result is Err(Physical(_)))
    } else {
      assert_true(result is Err(Original(InvalidBinding)))
    }
    assert_eq(@resources.ledger_usage(ledger).holdings, 0)
    assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
    current.val = true
    if variant != 5 {
      retire_installed_managed_run(owner).unwrap()
    }
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
#cfg(target="js")
test "tiny Whole restore needs only actual demand under large finite policy ceilings" {
  let (plan, (identity, schema, rows_cid, rows)) = whole_source_saved_input_fixture(
    rows_count=1,
  )
  let original = plan.whole_sources[0].unwrap().1
  let base = @row_source_host.row_input_acquisition_limits(original.acquisition)
  let large : @row_source_host.RowInputLimits = {
    ..base,
    max_rows: 1000000000,
    page: {
      max_rows: 1000000000,
      max_bytes: 1000000000,
      max_nodes: 1000000000,
      max_depth: 1000000000,
    },
    wire: {
      max_columns: 1000000000,
      max_order_work: 1000000000,
      max_bytes: 1000000000,
      max_nodes: 1000000000,
      max_depth: 1000000000,
    },
  }
  let selected = prepare_installed_effect_whole_source_capacity(
    plan.prepared,
    0,
    0,
    original.original,
    plan.whole_sources[0].unwrap().0,
    plan.installed_contracts,
    NoRowCapacity,
    large,
    1000000000L,
    plan.sequences,
  ).unwrap()
  let actual = whole_source_capture_restoration_capacity(selected, rows).unwrap()
  let before = whole_source_capture_restoration_capacity(original, rows).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(actual)
  let execution = @execution.execution_capacity_execution_bytes(actual)
  assert_eq(retained, @execution.execution_capacity_retained_bytes(before))
  assert_eq(execution, @execution.execution_capacity_execution_bytes(before))
  assert_true(retained < 1000000L)
  assert_true(execution < 1000000L)
  // The receiving owner uses exactly these actual body/schema resources. One
  // byte short in either dimension refuses before any capture owner escapes.
  for shortage in 0..<3 {
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 1,
      transfer_bytes: 0L,
      retained_bytes: retained - (if shortage == 1 { 1L } else { 0L }),
      execution_bytes: execution - (if shortage == 2 { 1L } else { 0L }),
    }).unwrap()
    let result = restore_accounted_client_whole_source_capture(
      selected,
      "same-cold-capture",
      "same-cold-capture",
      identity,
      schema,
      rows_cid,
      rows,
      ledger,
      () => true,
    )
    if shortage == 0 {
      let restored = result.unwrap()
      let source = accounted_client_source_capture_source(restored).unwrap()
      assert_eq(@query.captured_source_row_count(source), Some(1))
      assert_eq(@resources.ledger_usage(ledger).held_bytes, retained)
      assert_eq(
        export_client_whole_source_capture(
          source, selected, "same-cold-capture",
        ).unwrap(),
        (identity, schema, rows_cid, rows),
      )
      let mut closed = false
      for _ in 0..<100 {
        if close_accounted_client_source_capture(restored, quantum=1) {
          closed = true
          break
        }
      }
      assert_true(closed)
    } else if shortage == 1 {
      assert_true(result is Err(Physical(RetentionLimit)))
    } else {
      assert_true(result is Err(Physical(ExecutionLimit)))
    }
    assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
    assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
    assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
    assert_eq(@resources.ledger_usage(ledger).holdings, 0)
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
#cfg(target="js")
test "Whole restored width follows its original acquisition above one hundred and refuses foreign capacity" {
  let (plan, (identity, schema, rows_cid, rows)) = whole_source_saved_input_fixture(
    rows_count=1,
    source_width=102,
  )
  let selected = plan.whole_sources[0].unwrap().1
  let foreign = plan.whole_sources[1].unwrap().1
  assert_eq(
    @row_source_host.row_input_acquisition_column_count(selected.acquisition),
    102,
  )
  let receiving = whole_source_capture_restoration_capacity(selected, rows).unwrap()
  let requirements = prepared_installed_effect_managed_requirements(plan)
  requirements[4] += @execution.execution_capacity_retained_bytes(receiving)
  requirements[5] += @execution.execution_capacity_execution_bytes(receiving)
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan, requirements,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let current = Ref(true)
  let restored = restore_accounted_client_whole_source_capture(
    selected,
    "same-cold-capture",
    "same-cold-capture",
    identity,
    schema,
    rows_cid,
    rows,
    ledger,
    () => current.val,
  ).unwrap()
  let source = accounted_client_source_capture_source(restored).unwrap()
  assert_eq(
    client_whole_source_capture_schema_columns(source, selected),
    Some(102),
  )
  assert_eq(client_whole_source_capture_schema_columns(source, foreign), None)
  assert_eq(
    export_client_whole_source_capture(source, selected, "same-cold-capture").unwrap(),
    (identity, schema, rows_cid, rows),
  )
  current.val = false
  assert_eq(client_whole_source_capture_schema_columns(source, selected), None)
  let mut closed = false
  for _ in 0..<10000 {
    if close_accounted_client_source_capture(restored, quantum=64) {
      closed = true
      break
    }
  }
  assert_true(closed)
  retire_installed_managed_run(owner).unwrap()
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.live_reservations, 0)
  assert_eq(usage.held_bytes, 0L)
}

///|
#cfg(target="js")
test "Whole listing preserves the original 256 rows under exact receiving capacity" {
  let count = 256
  let bytes = 262144
  let declaration = whole_listing_effect_declaration(
    catalog_maximum=Some(count),
    listing_bytes=bytes,
  )
  let policy = installed_row_input_policy(count, bytes, 12000, 20, count)
  let plan = effect_operation_source_plan_fixture(
    whole_inputs=true,
    whole_source_count=1,
    source_request=Some("{\"paths\":null,\"glob\":null}"),
    source_declaration=Some(declaration),
    whole_policy=Some(policy),
    host_listing_items=Some(count),
  )
  let quote = prepared_installed_effect_managed_requirements(plan)
  quote[4] = 536870912L
  quote[5] = 536870912L
  let (input, initial, ledger, capacity) = effect_parent_test_preparation(
    plan, quote,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let (read, _, acquisition, selected) = begin_installed_effect_managed_whole_source_read(
    owner,
    plan.prepared,
    plan.request,
    declaration,
    0,
  ).unwrap()
  let provider = "sha256:" + "a".repeat(64)
  let authority = "sha256:" + "b".repeat(64)
  let boundary = "sha256:" + "c".repeat(64)
  let issuer = @admitted.bind_scoped_resource_reference_issuer(
    {
      provider_namespace: "fixture",
      resource_kind: "file",
      provider_identity_cid: provider,
      authority_scope_cid: authority,
      boundary_cid: boundary,
    },
    _ => true,
  )
  let run = start_installed_whole_source_read_rows(
    read,
    acquisition,
    "saved-listing",
    _ => true,
    bytes.to_int64(),
    bytes.to_int64(),
  ).unwrap()
  @row_source_host.begin_row_run_with_page_limits(
    run,
    policy.page,
    count,
    reference_issuer=Some(issuer),
  ).unwrap()
  @row_source_host.begin_row_run_listing_request(run, None, 0L).unwrap()
  let items : Array[Json] = Array::makei(count, index => {
    let name = "entry-" + index.to_string() + ".txt"
    let identity = "sha256:" + @sha.hex(@utf8.encode(name))
    {
      "id": Json::number(index.to_double()),
      "resource": {
        "$actql_ref": "resource",
        "version": "actql-resource-ref/0.1",
        "resource_kind": "file",
        "provider_namespace": "fixture",
        "provider_identity_cid": Json::string(provider),
        "authority_scope_cid": Json::string(authority),
        "boundary_cid": Json::string(boundary),
        "identity_cid": Json::string(identity),
      },
      "name": Json::string(name),
      "path": Json::string(name),
      "version": Json::string(identity),
      "media_type": "text/plain",
      "size_bytes": Json::number(if index == 0 { 1.0 } else { 0.0 }),
      "modified_at": null,
    }
  })
  let page : Json = {
    "items": Json::array(items),
    "request_token": null,
    "next_token": null,
  }
  let body = @utf8.encode(page.stringify())
  let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
  @row_source_host.begin_charged_row_run_listing_page(run, charge, body, 1L).unwrap()
  while @row_source_host.advance_row_run_listing_page(run, 256, 1L).unwrap()
        is ListingPageContinue(_) {

  }
  @row_source_host.finish_row_run(run).unwrap()
  @row_source_host.begin_row_capture(run).unwrap()
  while !@row_source_host.advance_row_capture(run, 256).unwrap().0 {

  }
  let source = @row_source_host.row_capture_source(
    @row_source_host.capture_row_run(run).unwrap(),
  ).unwrap()
  let binding = "saved-listing/0"
  let (identity, schema, rows_cid, rows) = export_client_whole_source_capture(
    source, selected, binding,
  ).unwrap()
  assert_eq(rows.length(), count)
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  let receiving = whole_source_capture_restoration_capacity(selected, rows).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(receiving)
  let execution = @execution.execution_capacity_execution_bytes(receiving)
  // The original signed LIST_FILES Run's existing prepared-body reservation.
  let occupied_retained = 170969694L
  let occupied_execution = 222684350L
  assert_true(retained <= 536870912L - occupied_retained)
  assert_true(execution <= 536870912L - occupied_execution)
  let open = (short_retention, short_execution) => {
    @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 1,
      transfer_bytes: 0L,
      retained_bytes: retained + occupied_retained - short_retention,
      execution_bytes: execution + occupied_execution - short_execution,
    }).unwrap()
  }
  let current = Ref(true)
  let receive = restored_ledger => {
    restore_accounted_client_whole_source_capture(
      selected,
      binding,
      binding,
      identity,
      schema,
      rows_cid,
      rows,
      restored_ledger,
      () => current.val,
      reference_issuer=issuer,
    )
  }
  for
    (short_retention, short_execution, refusal) in [
      (1L, 0L, @resources.RetentionLimit),
      (0L, 1L, @resources.ExecutionLimit),
    ] {
    let short = open(short_retention, short_execution)
    let original_work = @resources.reserve_capacity(
      short, occupied_retained, occupied_execution,
    ).unwrap()
    let before = @resources.ledger_usage(short)
    assert_true(receive(short) is Err(Physical(issue)) && issue == refusal)
    let after = @resources.ledger_usage(short)
    assert_eq(after.held_bytes, before.held_bytes)
    assert_eq(after.live_reservations, before.live_reservations)
    assert_eq(after.reserved_retention_bytes, occupied_retained)
    assert_eq(after.reserved_execution_bytes, occupied_execution)
    assert_eq(after.transferred_bytes, 0L)
    @resources.settle_capacity(short, original_work).unwrap()
    assert_false(
      @resources.ledger_usage_has_pending_resources(
        @resources.ledger_usage(short),
      ),
    )
  }
  let restored_ledger = open(0L, 0L)
  let original_work = @resources.reserve_capacity(
    restored_ledger, occupied_retained, occupied_execution,
  ).unwrap()
  let capture = match receive(restored_ledger) {
    Ok(value) => value
    Err(Physical(issue)) =>
      fail("Original listing reservation: " + @debug.to_string(issue))
    Err(Original(Admission(Value(field)))) =>
      fail("Original listing row field: " + field)
    Err(Original(InvalidBinding)) => fail("Original listing row binding")
    Err(Original(Wire(_))) => fail("Original listing row wire")
    Err(_) => fail("Original listing custody")
  }
  let usage = @resources.ledger_usage(restored_ledger)
  assert_eq(usage.held_bytes, retained)
  assert_eq(usage.reserved_retention_bytes, occupied_retained)
  assert_eq(usage.reserved_execution_bytes, occupied_execution)
  assert_eq(usage.transferred_bytes, 0L)
  let restored = accounted_client_source_capture_source(capture).unwrap()
  assert_eq(
    export_client_whole_source_capture(restored, selected, binding).unwrap(),
    (identity, schema, rows_cid, rows),
  )
  current.val = false
  assert_true(accounted_client_source_capture_source(capture) is None)
  let quantum = whole_file_current_work()
  assert_false(close_accounted_client_source_capture(capture, quantum=0))
  assert_eq(@resources.ledger_usage(restored_ledger).held_bytes, retained)
  assert_true(
    advance_accounted_client_source_capture_return(capture, quantum)
    is ReclaimingRows,
  )
  assert_eq(@resources.ledger_usage(restored_ledger).held_bytes, retained)
  assert_true(close_accounted_client_source_capture(capture, quantum~))
  let returned = @resources.ledger_usage(restored_ledger)
  assert_eq(returned.held_bytes, 0L)
  assert_eq(returned.reserved_retention_bytes, occupied_retained)
  assert_eq(returned.reserved_execution_bytes, occupied_execution)
  @resources.settle_capacity(restored_ledger, original_work).unwrap()
  assert_false(
    @resources.ledger_usage_has_pending_resources(
      @resources.ledger_usage(restored_ledger),
    ),
  )
  println(
    "listing receiving retained=\{retained} execution=\{execution}, occupied retained=\{occupied_retained} execution=\{occupied_execution}",
  )
}
