///|
test "owned flat Ranking constructor preserves full holding and real bounded execution" {
  let source = ranking_name_source(["bucket", "id", "rank"])
  let owner = ranking_name_owner(source, ["bucket"], "id", "rank")
  let generated = task_test_generated(owner)
  let values : @execution.ValueLimits = {
    max_nodes: 2000,
    max_text_bytes: 20000000,
    max_depth: 100,
    max_work: 20000000,
  }
  let limits = {
    ..compute_test_limits(),
    rows: {
      ..compute_test_limits().rows,
      input_values: values,
      output_values: values,
      operation_entries: 10000,
      retained_entries: 10000,
      metadata_entries: 10000,
    },
    max_work: 20000000,
  }
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_nodes: 20000,
    max_bytes: 120058033,
    max_depth: 100,
    max_work: 20000000,
  }
  let full = @execution.generated_sequence_capacity(
    generated, limits, measurement,
  ).unwrap()
  let bounded = @execution.generated_bounded_ranking_capacity(
    generated, limits, measurement, 10000,
  ).unwrap()
  assert_eq(bounded.retained_bytes, full.retained_bytes)
  assert_true(bounded.execution_bytes < full.execution_bytes)
  assert_true(bounded.retained_bytes + bounded.execution_bytes < 536870912L)
  let records : @record_storage.Limits = {
    max_input_records: 100,
    max_records: 100,
    max_fields_per_record: 100,
    max_value_bytes: 10000,
    max_total_value_bytes: 100000,
    max_retained_value_bytes: 100000,
    max_value_nodes: 10000,
    max_value_depth: 100,
    max_contract_work: 10000,
    max_work: 100000,
    max_workspace_slots: 10000,
  }
  let provider = @local_veca_provider.provider(records, 100000L, full)
  let selected = @local_connector.managed_provider_capacity_for_execution(
    provider, generated, limits, measurement,
  ).unwrap()
  assert_eq(selected.retained_bytes, full.retained_bytes)
  assert_eq(selected.execution_bytes, bounded.execution_bytes)
  assert_eq(
    @local_connector.managed_provider_capacity(provider, generated).unwrap().execution_bytes,
    full.execution_bytes,
  )
  assert_true(
    @execution.generated_bounded_ranking_capacity(
      generated, limits, measurement, -1,
    )
    is None,
  )
  let recursive = ranking_name_source(["bucket", "id", "rank"], unused=Some(1))
  let recursive_owner = ranking_name_owner(recursive, ["bucket"], "id", "rank")
  assert_true(
    @execution.generated_bounded_ranking_capacity(
      task_test_generated(recursive_owner),
      limits,
      measurement,
      10000,
    )
    is None,
  )
  let populated = ranking_name_output(source, "id", "rank", false)
  let empty = ranking_name_output(source, "id", "rank", true)
  let inputs = [populated, empty].mapi((index, output) => {
    @execution.prepare_producer_read(
      owner,
      @execution.bind_completed_input(owner, index, source, output).unwrap(),
      1000,
      10000,
    ).unwrap()
  })
  let active = @local_connector.start_managed_provider_with_execution(
    provider, generated, inputs, 10, 10000, limits,
  ).unwrap()
  let mut result : @execution.CompletedOutput? = None
  for _ in 0..<1000 {
    match @local_connector.advance_managed_provider(active, 1).unwrap() {
      Complete(output, ..) => {
        result = Some(output)
        break
      }
      Continue(..) => ()
      _ => fail("original flat Ranking did not complete")
    }
  }
  let output = result.unwrap()
  assert_eq(@execution.completed_row_count(output), 1)
  assert_true(@local_connector.cleanup_managed_provider(active).unwrap())
  assert_true(@execution.completed_output_available(output))
  for input in inputs {
    assert_true(@execution.producer_read_available(input))
  }
}

///|
fn prepaid_capacity_request(
  owner : @lower.BoundPrepared,
  source : @lower.BoundPrepared,
  outputs : Array[@execution.CompletedOutput],
  capacity : @connector.FixedComputeCapacity,
) -> @connector.ManagedFixedComputeRequest[Int32] {
  let bindings = outputs.mapi((port, output) => {
    let read = @execution.prepare_producer_read(
      owner,
      @execution.bind_completed_input(owner, port, source, output).unwrap(),
      1000,
      10000,
    ).unwrap()
    @execution.managed_input_binding_for_operation(
      @execution.ordinary_relation_input_binding(read),
      owner,
      0,
      port,
    ).unwrap()
  })
  let obligations = @execution.prepare_managed_obligations(
    owner,
    [],
    ManagedUse,
    MaterialBinding,
    0,
  ).unwrap()
  @connector.prepare_managed_fixed_compute_request_for_bindings(
    owner,
    Array::makei(outputs.length(), port => @execution.OperationOperand(0, port))[:],
    bindings,
    capacity,
    obligations,
  ).unwrap()
}

///|
test "prepaid Local Ranking uses original rows and declines foreign or unsupported receipts" {
  let source = ranking_name_source(["bucket", "id", "rank"])
  let owner = ranking_name_owner(source, ["bucket"], "id", "rank")
  let sequence = task_test_generated(owner)
  let values : @execution.ValueLimits = {
    max_nodes: 41943040,
    max_text_bytes: 500000,
    max_depth: 100,
    max_work: 20000000,
  }
  let execution = {
    ..compute_test_limits(),
    rows: {
      max_rows: 2097152,
      input_values: values,
      output_values: values,
      operation_entries: 10000,
      retained_entries: 10000,
      metadata_entries: 10000,
    },
  }
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_nodes: 41943040,
    max_bytes: 327155742,
    max_depth: 100,
    max_work: 20000000,
  }
  let full = @execution.generated_sequence_capacity(
    sequence, execution, measurement,
  ).unwrap()
  let storage : @record_storage.Limits = {
    max_input_records: 100,
    max_records: 100,
    max_fields_per_record: 100,
    max_value_bytes: 10000,
    max_total_value_bytes: 100000,
    max_retained_value_bytes: 100000,
    max_value_nodes: 10000,
    max_value_depth: 100,
    max_contract_work: 10000,
    max_work: 100000,
    max_workspace_slots: 10000,
  }
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let prepare_module = fn(workspace) {
    @local_connector.prepare_local_compute_module(
      registry,
      registration,
      [sequence],
      execution,
      measurement,
      100000,
      1,
      managed_providers=[
        @local_veca_provider.provider(
          { ..storage, max_workspace_slots: workspace, },
          100000L,
          full,
        ),
      ],
    ).unwrap()
  }
  let installed = prepare_module(storage.max_workspace_slots)
  let capacity = @local_connector.local_module_managed_capacity(installed)
  let inputs = [
    ranking_name_output(source, "id", "rank", false),
    ranking_name_output(source, "id", "rank", false),
  ]
  let request = prepaid_capacity_request(owner, source, inputs, capacity)
  let (quote, _) = @local_connector.local_module_prepaid_capacity(
    installed,
    0,
    sequence,
    request,
    None,
  ).unwrap()
  assert_true(full.retained_bytes > 536870912L)
  assert_true(quote.retained_bytes < 10000000L)
  assert_true(quote.retained_bytes + quote.execution_bytes < 536870912L)
  // The installed carrier ceiling can span the entire execution budget.
  // Its two actual receiving occurrences still need the same workspace.
  let wide = prepare_module(
    (full.execution_bytes / @execution.execution_capacity_node_bytes()).to_int(),
  )
  let (observed, _) = @local_connector.local_module_prepaid_capacity(
    wide,
    0,
    sequence,
    prepaid_capacity_request(
      owner,
      source,
      inputs,
      @local_connector.local_module_managed_capacity(wide),
    ),
    None,
  ).unwrap()
  assert_eq(observed.retained_bytes, quote.retained_bytes)
  assert_eq(observed.execution_bytes, quote.execution_bytes)
  let ledger = @resources.create_ledger({
    planning_work: 1,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 0L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  let execution_bytes = quote.execution_bytes + quote.retained_bytes
  let reservation = @resources.reserve_attempt(
    ledger,
    0L,
    quote.retained_bytes,
    execution_bytes,
  ).unwrap()
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.reserved_retention_bytes, quote.retained_bytes)
  assert_eq(usage.reserved_execution_bytes, execution_bytes)
  @resources.settle_reservation(ledger, reservation).unwrap()
  let returned = @resources.ledger_usage(ledger)
  assert_eq(returned.reserved_retention_bytes, 0L)
  assert_eq(returned.reserved_execution_bytes, 0L)
  let uncaptured = prepaid_capacity_request(
    ranking_name_owner(source, ["bucket"], "id", "rank"),
    source,
    inputs,
    capacity,
  )
  let (fallback, _) = @local_connector.local_module_prepaid_capacity(
    installed,
    0,
    sequence,
    uncaptured,
    None,
  ).unwrap()
  let original = @local_connector.local_module_capacity_for_sequence(
    installed, 0, sequence,
  ).unwrap()
  assert_eq(fallback.retained_bytes, original.retained_bytes)
  assert_eq(fallback.execution_bytes, original.execution_bytes)
  assert_eq(original.retained_bytes, full.retained_bytes)
  let standing = @execution.generated_bounded_ranking_capacity(
    sequence,
    execution,
    measurement,
    storage.max_workspace_slots,
  ).unwrap()
  assert_eq(original.execution_bytes, standing.execution_bytes)
  assert_true(
    @resources.reserve_attempt(
      ledger,
      0L,
      fallback.retained_bytes,
      fallback.execution_bytes + fallback.retained_bytes,
    )
    is Err(RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), returned)
}

///|
test "Local Ranking chain uses complete received rows when its default startup quote is absent" {
  let source = ranking_name_source(["bucket", "id", "rank"])
  let owner = ranking_name_owner(
    source,
    ["bucket"],
    "id",
    "rank",
    tail=(
      #|,{"sort":[{"field":"id","dir":"asc","nulls":"first"}]},{"select":["id"]}
    ),
  )
  let sequence = task_test_generated(owner)
  let initial = compute_test_limits()
  let execution = { ..initial, rows: { ..initial.rows, max_rows: 2097152, }, }
  let measurement : @execution.FixedInputGuardMeasureLimits = {
    max_nodes: 20000,
    max_bytes: 1000000,
    max_depth: 100,
    max_work: 100000,
  }
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let output = ranking_name_output(source, "id", "rank", false)
  let family_ceiling = @execution.execution_capacity(4096L, 1073741824L).unwrap()
  for has_default in [true, false] {
    let execution = if has_default {
      // The standing Rank+Sort+Select envelope needs only a small root
      // inventory. Leave space to observe repricing while retaining it.
      { ..execution, rows: { ..execution.rows, retained_entries: 64, }, }
    } else {
      let rows = execution.rows
      {
        ..execution,
        rows: {
          ..rows,
          output_values: { ..rows.output_values, max_nodes: 167772160, },
        },
      }
    }
    let writer_values = Ref(None)
    let family = @local_connector.managed_provider_with_priced_relation_inputs(
      selected => {
        @execution.generated_sequence_step_count(selected) == 1 &&
        @execution.generated_sequence_step_at(selected, 0)
        is Some(@lower.VectorStep(_))
      },
      _ => Some(family_ceiling),
      (_, _, _, _, active) => {
        writer_values.val = Some(active.rows.output_values)
        Err(@connector.InvalidLimits)
      },
      (_, priced, _, received) => {
        if received is Some(rows) && rows.ports is [1, 1] {
          let output_nodes = priced.rows.output_values.max_nodes.to_int64()
          @execution.execution_capacity(
            Int64::min(4096L, output_nodes * 64L),
            16384L,
          )
        } else if has_default && received is None {
          @execution.execution_capacity(4096L, 15L * 512L * 1024L)
        } else {
          None
        }
      },
    )
    let installed = @local_connector.prepare_local_compute_module(
      registry,
      registration,
      [sequence],
      execution,
      measurement,
      100000,
      1,
      managed_providers=[family],
    ).unwrap()
    let request = prepaid_capacity_request(
      owner,
      source,
      [output, output],
      @local_connector.local_module_managed_capacity(installed),
    )
    let inputs = @connector.managed_fixed_compute_request_bindings(request)
    let default = @local_connector.local_module_metered_output_start_capacity(
      installed, 0, sequence,
    )
    assert_eq(default is Some(_), has_default)
    let unknown = @local_connector.local_module_managed_start_capacity(
      installed,
      0,
      sequence,
      inputs=[inputs[0]],
    ).map(start => start.capacity.execution_bytes)
    assert_eq(unknown, default.map(capacity => capacity.execution_bytes))
    let known = @local_connector.local_module_managed_start_capacity(
      installed,
      0,
      sequence,
      inputs~,
    ).unwrap()
    let full = @local_connector.local_module_capacity_for_sequence(
      installed, 0, sequence,
    ).unwrap()
    assert_eq(known.operation_entries, execution.rows.operation_entries)
    if has_default {
      assert_eq(known.capacity.retained_bytes, full.retained_bytes)
      assert_true(
        known.prepaid_output_nodes is Some(nodes) &&
        nodes < execution.rows.output_values.max_nodes,
      )
    } else {
      assert_true(full.retained_bytes > 536870912L)
      assert_true(known.capacity.retained_bytes < 536870912L)
      assert_true(known.capacity.execution_bytes < 536870912L)
      let nodes = known.prepaid_output_nodes.unwrap()
      let limits = execution.rows.output_values
      assert_true(nodes < limits.max_nodes)
      let completion = @execution.generated_task_completion_preparation(
        sequence,
        owner,
        [],
      ).unwrap()
      let priced = @execution.bind_generated_task_completion_inputs(
        sequence,
        completion,
        Some(nodes),
      ).unwrap()
      // A standalone provider sees the same written-node bound as a child.
      @local_connector.start_managed_provider_with_inputs_and_execution(
        family,
        priced,
        [],
        1,
        1024,
        execution,
      )
      |> ignore
      assert_eq(writer_values.val, Some({ ..limits, max_nodes: nodes, }))
    }
    let ceiling = default.unwrap_or(full)
    assert_true(known.capacity.execution_bytes < ceiling.execution_bytes)
  }
  @connector.close_capability_registry(registry)
}
