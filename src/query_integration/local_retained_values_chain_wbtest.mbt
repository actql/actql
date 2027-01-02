///|
test "retained source-free Values chain admits the exact bounded producer" {
  let (_, environment, limits) = local_effect_export_fixture()
  let document =
    #|{"version":"actql/0.1","id":"retained-values-chain","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":3},{"id":1},{"id":2}]},"as":"seed"},{"filter":"id >= 2","as":"kept"},{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  let prepared = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    limits.program,
  ).unwrap()
  let run = @publication_host.open_prepared_source_free_client_run(prepared, {
    planning_work: 100000,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 500000L,
    retained_bytes: 200000000L,
    execution_bytes: 268435456L,
  }).unwrap()
  let sequence_limits : @lower.SequenceLimits = {
    max_steps: 100,
    max_rows: 100,
    max_cells: 10000,
    max_bindings: 100,
    max_name_bytes: 10000,
    expressions: {
      max_nodes: 10000,
      max_work: 100000,
      max_depth: 100,
      max_literal_nodes: 10000,
      max_literal_text_bytes: 10000,
    },
  }
  let graph = @strategy.captured_dag_graph(run)
  let sequence = prepared_sequence(
    @strategy.graph_task_owner(graph, 0).unwrap(),
  )
  let generated = @publication_host.prepare_client_task_sequence(
    prepared,
    0,
    registered_relation_contracts(),
    [sequence_fragment_context(sequence, 1, 10L)],
    sequence_limits,
    100000,
    10000,
    prepared_sequence=Some(sequence),
  ).unwrap()
  assert_eq(@strategy.graph_task_count(@strategy.captured_dag_graph(run)), 1)
  assert_eq(@execution.generated_sequence_step_count(generated), 3)
  let registry = search_registry()
  let dispatch_limits = dispatch_test_limits()
  let implementation = @local_connector.prepare_local_compute_module(
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    [generated],
    dispatch_limits.local_execution,
    dispatch_limits.guards,
    dispatch_limits.candidate_work,
    1,
  ).unwrap()
  assert_true(
    @local_connector.local_module_managed_provider(implementation, 0, generated)
    is Some(_),
  )
  assert_true(
    @local_connector.local_module_bounded_values_obligation(
      implementation, 0, 0,
    ),
  )
  assert_false(
    @local_connector.local_module_bounded_values_obligation(
      implementation, 0, 1,
    ),
  )
  assert_false(
    @local_connector.local_module_bounded_values_obligation(
      implementation, 1, 0,
    ),
  )
  // The compatibility reader deliberately remains a single-step reader.
  assert_false(
    @local_connector.local_module_bounded_values_publication(implementation, 0),
  )
  let installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    [generated],
    dispatch_limits.local_execution,
    dispatch_limits.guards,
    dispatch_limits.candidate_work,
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: dispatch_limits.local_execution.rows.input_values,
      wire: retained_attempt_wire_limits(),
      row: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
      max_batch_bytes: 64,
    },
    None,
  ).unwrap()
  @local_driver.configure_local_retained_output(
    installed,
    {
      max_rows: 100,
      values: dispatch_limits.local_execution.rows.output_values,
      wire: retained_attempt_wire_limits(),
      max_batch_bytes: 64,
    },
    None,
  ).unwrap()
  assert_eq(@local_driver.local_dispatch_rejection(installed, 0), None)
  let full = @local_connector.local_module_capacity(implementation, 0).unwrap()
  let startup = @local_connector.local_module_metered_output_start_capacity(
    implementation, 0, generated,
  ).unwrap()
  assert_true(startup.retained_bytes < full.retained_bytes)
  let offer = @local_driver.estimate_local_dispatch_offer(
    installed,
    0,
    [{ work_slots: [0, 1, 2, 3, 4], milliseconds: Some(1L), }],
    100,
  ).unwrap()
  let planned = @local_driver.local_dispatch_preparation_task_capacity(
    @local_driver.local_dispatch_original_preparation(installed).unwrap(),
    0,
  ).unwrap()
  @strategy.configure_strategy_search(run, {
    max_offers: 1,
    max_strategies: 1,
    max_work: 1000,
    max_revisions: 1,
  }).unwrap()
  @strategy.revise_strategy(run, [offer], registry, None).unwrap() |> ignore
  let assessed = @strategy.strategy_report_at(run, 0).unwrap()
  // This exact owned default provider carries before-commit growth into both
  // preparation and the installed offer. Full output custody remains in its
  // original recipe; unknown/injected constructors keep their fallback path.
  assert_eq(assessed.retained_bytes, planned.retained_bytes)
  assert_eq(assessed.execution_bytes, planned.execution_bytes)
  assert_eq(
    @resources.ledger_usage(@strategy.captured_dag_ledger(run)).attempts,
    0,
  )
  @strategy.stop_captured_dag(run)
}

///|
fn retained_values_chain_source() -> String {
  "[{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"id\":3},{\"id\":1},{\"id\":2}]},\"as\":\"seed\"},{\"filter\":\"id >= 2\",\"as\":\"kept\"},{\"select\":[\"id\"],\"as\":\"selected\"}]"
}

///|
test "source-free scalar chain uses independent exact work and workspace limits" {
  // Three one-column rows and filter true have no data-dependent search.
  // Values: one name + three (begin/cell/row-charge) + finish = 20.
  // Row-charge is start/name/scalar-value/commit = four steps, replacing
  // the old synchronous one-step commit. Its three extra steps per row
  // account for the complete change from 11 to 20, not resume overhead.
  // Filter: six input steps + three retained roots + three seven-step
  // rows (begin/snapshot/two literal steps/build/check/commit) + finish = 31.
  // Select: six input steps + three four-step output rows + finish = 19.
  // Values still scans its fixed completion ID/names. Selected Filter and
  // Select reuse admitted metadata and perform no separate name scans.
  // These quantities are independent of the meter; handoffs cost one each.
  // Each child's semantic control charges also fit the chain ceiling.
  // Filter workspace peaks at three metadata entries + three input roots
  // + one snapshot + two predicate slots = 9; Values and Select need less.
  let defaults = dispatch_test_limits()
  let values_work = 1 + 3 * (1 + 1 + (1 + 1 + 1 + 1)) + 1
  let filter_work = 6 + 3 + 3 * 7 + 1
  let select_work = 6 + 3 * 4 + 1
  let preparation = expected_ascii_completion_port_work("values_0", ["id"])
  let total = values_work + filter_work + select_work + preparation + 2
  let exact = Int32::max(
    values_work + preparation,
    Int32::max(filter_work + 1, select_work + 1),
  )
  assert_eq((preparation, total), (31, 103))
  let registry = search_registry()
  let generated = task_test_generated(
    zero_input_request_owner(
      retained_values_chain_source().replace(old="id >= 2", new="true"),
    ),
  )
  assert_source_free_child_work(generated, [
    values_work + 31,
    filter_work,
    select_work,
  ])
  for quantum in [1, 7, 256] {
    for
      (max_work, max_entries, expected) in [
        // Former physical-scan budgets remain admitted compatibility cases.
        (162, 9, "complete"),
        (161, 9, "complete"),
        (134, 9, "complete"),
        (133, 9, "complete"),
        (exact, 9, "complete"),
        (exact - 1, 9, "work"),
        (162, 8, "workspace"),
        (exact, 8, "workspace"),
      ] {
      let limits : @execution.SequenceExecutionLimits = {
        ..defaults.local_execution,
        max_work,
        rows: {
          ..defaults.local_execution.rows,
          operation_entries: max_entries,
        },
      }
      let installed = @local_connector.prepare_local_compute_module(
        registry,
        @connector.capability_registration_at(registry, 0).unwrap(),
        [generated],
        limits,
        defaults.guards,
        defaults.candidate_work,
        1,
      ).unwrap()
      let provider = @local_connector.local_module_managed_provider(
        installed, 0, generated,
      ).unwrap()
      let active = @local_connector.start_managed_provider_with_inputs_and_execution(
        provider,
        generated,
        [],
        100,
        10000,
        limits,
      ).unwrap()
      let mut outcome = ""
      let mut work = 0L
      // Productive quantum-one steps plus child/terminal observations.
      for _ in 0..<(total + 4) {
        if outcome != "" {
          break
        }
        match
          @local_connector.advance_managed_provider(active, quantum).unwrap() {
          @local_connector.Continue(work=charged, ..) => {
            assert_true(charged <= quantum.to_int64())
            work += charged
          }
          @local_connector.Complete(output, work=charged, ..) => {
            work += charged
            assert_true(charged <= quantum.to_int64())
            assert_eq(work, total.to_int64())
            assert_eq(@execution.completed_row_count(output), 3)
            for row, value in [3.0, 1.0, 2.0] {
              guard @execution.completed_cell(output, row, 0)
                is Some(Number(actual)) else {
                fail("scalar chain output has the wrong value type")
              }
              assert_eq(actual, value)
            }
            outcome = "complete"
          }
          @local_connector.Failed(
            @connector.Execution(@execution.InputLimit),
            ..
          ) => outcome = "work"
          @local_connector.Failed(
            @connector.Execution(@execution.Rows(_, @execution.RowLimit)),
            ..
          ) => outcome = "workspace"
          _ => fail("scalar chain failed for an unrelated reason")
        }
      }
      assert_eq(outcome, expected)
      assert_true(@local_connector.managed_provider_stopped(active))
      assert_true(@local_connector.cleanup_managed_provider(active).unwrap())
      assert_true(@local_connector.cleanup_managed_provider(active).unwrap())
    }
  }
}

///|
fn retained_values_client_preparation(
  nonlinear : Bool,
) -> @publication_host.PreparedClientProgram {
  let (_, environment, limits) = local_effect_export_fixture()
  let source = if nonlinear {
    retained_values_chain_source().replace(
      old="{\"select\":[\"id\"],\"as\":\"selected\"}",
      new="{\"from\":\"seed\",\"select\":[\"id\"],\"as\":\"selected\"}",
    )
  } else {
    retained_values_chain_source()
  }
  @publication_host.prepare_effect_free_client_program(
    "{\"version\":\"actql/0.1\",\"id\":\"retained-values-client\",\"stages\":[{\"id\":\"source\",\"inputs\":{},\"steps\":" +
    source +
    ",\"results\":{\"out\":{\"from\":\"selected\",\"fields\":[\"id\"]}}}],\"results\":{\"published\":{\"from\":{\"stage\":\"source\",\"result\":\"out\"}}}}",
    Json,
    environment,
    None,
    limits.program,
  ).unwrap()
}

///|
test "product source-free retained factory executes its exact bounded chain" {
  // resource-case-id: retained_source_free_product_configuration
  let prepared = retained_values_client_preparation(false)
  let setup = @client_local_host.open_source_free_local_retained_host(
    prepared,
    registered_installed_sequence_contracts(),
    @identity.stringify_value(registered_values(), 100000, 10000, 100),
    1L,
    0L,
    0L,
    0L,
    fragment_body=Some(
      @identity.stringify_value(registered_fragment(), 100000, 10000, 100),
    ),
  ).unwrap()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  assert_eq(@strategy.captured_compute_first_task(run), 0)
  assert_eq(@strategy.graph_task_count(@strategy.captured_dag_graph(run)), 1)
  // Source-free configuration binds the original module without future offers.
  assert_true(@strategy.captured_dag_strategy(run) is None)
  assert_eq(
    @local_driver.local_dispatch_rejection(
      @builtin.configured_local_module(@builtin.configured_host_modules(setup)).unwrap(),
      0,
    ),
    None,
  )
  assert_false(@strategy.captured_task_completed(run, 0))
  let ledger = @strategy.captured_dag_ledger(run)
  let execution = @client_local_host.execute_source_free_local_tasks_guarded(
    setup,
    16,
    10000,
    () => true,
  ).unwrap()
  assert_true(physical_equal(@strategy.captured_dag_ledger(run), ledger))
  assert_true(@strategy.captured_task_completed(run, 0))
  assert_eq(execution.rows().unwrap(), ["{\"id\":3}", "{\"id\":2}"])
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_true(execution.close())
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts, 1)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
test "product retained factory admits the exact earlier Values producer of a checked branch" {
  // resource-case-id: retained_source_free_product_branch_admission
  let prepared = retained_values_client_preparation(true)
  let setup = @client_local_host.open_source_free_local_retained_host(
    prepared,
    registered_installed_sequence_contracts(),
    @identity.stringify_value(registered_values(), 100000, 10000, 100),
    1L,
    0L,
    0L,
    0L,
    fragment_body=Some(
      @identity.stringify_value(registered_fragment(), 100000, 10000, 100),
    ),
  ).unwrap()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  assert_eq(@strategy.graph_task_count(@strategy.captured_dag_graph(run)), 1)
  assert_eq(
    @local_driver.local_dispatch_rejection(
      @builtin.configured_local_module(@builtin.configured_host_modules(setup)).unwrap(),
      0,
    ),
    None,
  )
  assert_false(@strategy.captured_task_completed(run, 0))
  let ledger = @strategy.captured_dag_ledger(run)
  let execution = @client_local_host.execute_source_free_local_tasks_guarded(
    setup,
    16,
    10000,
    () => true,
  ).unwrap()
  assert_true(physical_equal(@strategy.captured_dag_ledger(run), ledger))
  assert_true(@strategy.captured_task_completed(run, 0))
  assert_eq(execution.rows().unwrap(), [
    "{\"id\":3}", "{\"id\":1}", "{\"id\":2}",
  ])
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_true(execution.close())
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts, 1)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
test "Values publication rejects wrong children and shadowing providers" {
  // resource-case-id: retained_source_free_chain_rejection
  let limits = dispatch_test_limits()
  let registry = search_registry()
  let generated = task_test_generated(
    zero_input_request_owner(retained_values_chain_source()),
  )
  let values = @execution.select_generated_sequence_step(generated, 0).unwrap()
  let single = @local_connector.prepare_local_compute_module(
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    [values],
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
    1,
  ).unwrap()
  assert_true(
    @local_connector.local_module_bounded_values_publication(single, 0),
  )
  assert_true(
    @local_connector.local_module_bounded_values_obligation(single, 0, 0),
  )
  let shadow = @local_connector.managed_provider_with_inputs(
    _ => true,
    sequence => {
      @execution.generated_sequence_capacity(
        sequence,
        limits.local_execution,
        limits.guards,
      )
    },
    (_, _, _, _, _) => Err(@connector.InvalidLimits),
  )
  let cases = [
    (generated, [shadow]),
    (@execution.select_generated_sequence_step(generated, 1).unwrap(), []),
  ]
  for (sequence, family) in cases {
    let installed = @local_connector.prepare_local_compute_module(
      registry,
      @connector.capability_registration_at(registry, 0).unwrap(),
      [sequence],
      limits.local_execution,
      limits.guards,
      limits.candidate_work,
      1,
      managed_providers=family,
    ).unwrap()
    assert_false(
      @local_connector.local_module_bounded_values_obligation(installed, 0, 0),
    )
  }
}

///|
test "source-free Values chains preserve ordered results and cancellation custody" {
  // resource-case-id: retained_source_free_branch_execution_and_cancellation
  for branched in [false, true] {
    let limits = dispatch_test_limits()
    let registry = search_registry()
    let generated = task_test_generated(
      zero_input_request_owner(
        if branched {
          retained_values_chain_source().replace(
            old="{\"select\":[\"id\"],\"as\":\"selected\"}",
            new="{\"from\":\"seed\",\"select\":[\"id\"],\"as\":\"selected\"}",
          )
        } else {
          retained_values_chain_source()
        },
      ),
    )
    let installed = @local_connector.prepare_local_compute_module(
      registry,
      @connector.capability_registration_at(registry, 0).unwrap(),
      [generated],
      limits.local_execution,
      limits.guards,
      limits.candidate_work,
      1,
    ).unwrap()
    let provider = @local_connector.local_module_managed_provider(
      installed, 0, generated,
    ).unwrap()
    for cancel in [false, true] {
      let active = @local_connector.start_managed_provider_with_inputs_and_execution(
        provider,
        generated,
        [],
        100,
        10000,
        limits.local_execution,
      ).unwrap()
      let mut terminal = false
      let mut work = 0L
      let mut cancelled = false
      for _ in 0..<1000 {
        if terminal {
          break
        }
        // Cancel during bounded execution without treating a poll as completed
        // output. The original cancellation threshold remains a negative case.
        if cancel && !cancelled && work >= 13L {
          assert_true(@local_connector.cancel_managed_provider(active))
          cancelled = true
        }
        match @local_connector.advance_managed_provider(active, 1).unwrap() {
          @local_connector.Continue(work=charged, ..) => {
            assert_true(charged <= 1L)
            work += charged
          }
          @local_connector.Complete(output, work=charged, ..) => {
            assert_false(cancel)
            assert_true(charged <= 1L)
            let expected = if branched { [3.0, 1.0, 2.0] } else { [3.0, 2.0] }
            assert_eq(@execution.completed_row_count(output), expected.length())
            for row, value in expected {
              guard @execution.completed_cell(output, row, 0)
                is Some(Number(actual)) else {
                fail("the selected original producer must retain Number cells")
              }
              assert_eq(actual, value)
            }
            terminal = true
          }
          @local_connector.Stopped(work=charged, ..) => {
            assert_true(cancelled)
            assert_true(charged <= 1L)
            terminal = true
          }
          _ => fail("source-free chain did not reach its bounded completion")
        }
      }
      assert_true(terminal)
      assert_true(@local_connector.cleanup_managed_provider(active).unwrap())
      assert_true(@local_connector.cleanup_managed_provider(active).unwrap())
    }
  }
}
