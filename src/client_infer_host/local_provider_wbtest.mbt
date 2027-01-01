///|
test "Model capacity inventory keeps output text wire and measurement simultaneous" {
  let prepared = fixture_prepared()
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let prefix = fixture_model_segments(prepared, occurrence).0
  let original = standard_limits()
  // Independent inventory units only, not an operational Model profile or
  // permission to run a provider with these synthetic byte allowances.
  let limits : Limits = {
    ..original,
    model: {
      ..original.model,
      ledger: {
        ..original.model.ledger,
        retained_bytes: 7L,
        execution_bytes: 11L,
      },
    },
    output_values: {
      ..original.output_values,
      max_nodes: 2,
      max_text_bytes: 3,
    },
    identity: {
      ..original.identity,
      logical_wire: { ..original.identity.logical_wire, max_bytes: 5, },
    },
    measurement: { ..original.measurement, max_nodes: 7, max_bytes: 11, },
  }
  let base = @relation.generated_sequence_capacity(
    prefix,
    limits.input,
    limits.measurement,
  ).unwrap()
  let composed = composed_local_capacity(prefix, limits, TaskModelAndRows).unwrap()
  // Seven quoted retained bytes + two nodes + three text bytes + five wire
  // bytes: 583. They coexist with eleven quoted execution bytes, seven
  // measurement nodes and eleven wire bytes: another 1891.
  assert_eq(
    @relation.execution_capacity_retained_bytes(composed) -
    @relation.execution_capacity_retained_bytes(base),
    583L,
  )
  assert_eq(
    @relation.execution_capacity_execution_bytes(composed) -
    @relation.execution_capacity_execution_bytes(base) -
    @relation.execution_capacity_retained_bytes(base),
    2474L,
  )
}

///|
fn local_provider_successor(
  graph : @strategy.CheckedDAG,
  unit : Int32,
  producer : Int32,
  step : Int32,
) -> Int32 raise {
  let consumer = @strategy.graph_stage_operation_task(graph, unit, step).unwrap()
  assert_not_eq(producer, consumer)
  let mut received = 0
  for port in @strategy.graph_task_output_ports(graph, producer).unwrap() {
    if port is TaskDataOutput(edge) &&
      @strategy.data_edge_consumer(edge) == consumer &&
      @strategy.data_edge_input_origin(edge) ==
      @relation.OperationOperand(step, 0) {
      assert_eq(@strategy.data_edge_target(edge), @pipeline.Step(step - 1))
      assert_eq(
        @strategy.graph_task_input_origin_at(
          graph,
          consumer,
          @strategy.data_edge_input(edge),
        ),
        Some(@relation.OperationOperand(step, 0)),
      )
      received += 1
    }
  }
  assert_eq(received, 1)
  consumer
}

///|
fn local_provider_complete(
  child : @local.ManagedProviderExecution,
) -> @relation.CompletedOutput raise {
  for _ in 0..<5000 {
    match @local.advance_managed_provider(child, 1).unwrap() {
      @local.Continue(work~, ..) => assert_true(work >= 0L && work <= 1L)
      @local.Complete(value, work~, ..) => {
        assert_true(work >= 0L && work <= 1L)
        return value
      }
      _ => abort("the checked Local Task must complete")
    }
  }
  abort("the checked Local Task exceeded the fixture work allowance")
}

///|
fn check_original_local_dispatch(
  graph : @strategy.CheckedDAG,
  sequences : Array[@relation.GeneratedSequence],
  foreign : Array[@relation.GeneratedSequence],
  predecessor : Int32,
  model : Int32,
  step : Int32,
  family : @local.ManagedProvider,
  limits : Limits,
) -> Unit raise {
  let run = @strategy.open_source_free_dag(
    graph,
    @resources.create_ledger({
      planning_work: 100000,
      attempts: 32,
      holdings: 32,
      transfer_bytes: 1000000L,
      retained_bytes: 1000000000L,
      execution_bytes: 1000000000L,
    }).unwrap(),
  ).unwrap()
  let bundle : @connector.CapabilityBundle[Unit, Unit, Unit] = {
    name: "local",
    acquisition: None,
    fixed_compute: Some((_, _) => ()),
    effect: None,
  }
  let bundles = @connector.install_bundles([bundle], 1, 100).unwrap()
  let registry = @connector.installed_bundle_registry(bundles)
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let local_module = @local.prepare_local_compute_module(
    registry,
    registration,
    sequences,
    limits.input,
    limits.measurement,
    1000,
    sequences.length(),
    managed_providers=[family],
  ).unwrap()
  // The original Values and unique-key obligations now belong to the
  // predecessor's selected bounded children, before the Model opens.
  assert_true(
    @local.local_module_bounded_values_obligation(local_module, predecessor, 0),
  )
  assert_true(
    @local.local_module_bounded_relation_obligation(
      local_module,
      predecessor,
      step - 1,
      @local.Assertion,
    ),
  )
  assert_false(
    @local.local_module_bounded_values_obligation(local_module, model, 0),
  )
  assert_false(
    @local.local_module_bounded_relation_obligation(
      local_module,
      model,
      step - 1,
      @local.Assertion,
    ),
  )
  let driver = @host_driver.open_dispatch_driver(run)
  let capacity : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
    max_rows: 100,
    max_value_bytes: 500000,
    common_fragment: None,
  }
  let install = chosen => {
    @local_driver.prepare_local_dispatch_module(
      driver,
      registry,
      registration,
      chosen,
      limits.input,
      limits.measurement,
      1000,
      managed_capacity=capacity,
      managed_providers=[family],
    )
  }
  assert_true(
    install(foreign)
    is Err(@local_driver.Configuration(@connector.ForeignPreparation)),
  )
  assert_true(
    install([sequences[predecessor]])
    is Err(@local_driver.Configuration(@connector.ForeignPreparation)),
  )
  let installed = install(sequences).unwrap()
  assert_eq(
    @local_driver.local_dispatch_rejection(installed, predecessor),
    None,
  )
  let imported = @input.client_local_import_limits(
    { ..capacity, max_value_bytes: 10000, },
    limits.input.rows.input_values,
  )
  @local_driver.configure_local_retained_inputs(installed, imported, Some(0L)).unwrap()
  @local_driver.configure_local_retained_output(
    installed,
    {
      max_rows: imported.max_rows,
      values: limits.input.rows.output_values,
      wire: imported.wire,
      max_batch_bytes: imported.max_batch_bytes,
    },
    Some(0L),
  ).unwrap()
  assert_true(
    @local_driver.estimate_local_dispatch_offer(
      installed,
      predecessor,
      [],
      1000,
    )
    is Ok(_),
  )
  @strategy.stop_captured_dag(run)
  @strategy.refresh_captured_retention(run) |> ignore
}

///|
fn exercise_original_local_infer_provider(retained_prefix : Bool) -> Unit raise {
  let source = infer_fixture_program
    .replace(
      old="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"}]",
      new="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"},{\"id\":\"b\",\"text\":\"second\"}]",
    )
    .replace(
      old="\"as\":\"captured\"}],",
      new="\"as\":\"captured\"},{\"select\":[\"id\",\"outcome\"],\"as\":\"projected\"}],",
    )
    .replace(
      old="\"from\":\"captured\",\"fields\":[\"id\",\"outcome\",\"value\"]",
      new="\"from\":\"projected\",\"fields\":[\"id\",\"outcome\"]",
    )
  let source = if retained_prefix {
    source.replace(
      old="\"as\":\"projected\"}],",
      new="\"as\":\"projected\"},{\"select\":[\"id\"],\"as\":\"later_effect_input\"}],",
    )
  } else {
    source
  }
  let prepared = fixture_prepared(source~)
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  let (model, unit, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let predecessor = @strategy.graph_stage_operation_task(graph, unit, step - 1).unwrap()
  assert_eq(local_provider_successor(graph, unit, predecessor, step), model)
  let projected = local_provider_successor(graph, unit, model, step + 1)
  assert_true(
    @strategy.graph_task_output_ports(graph, projected)
    .unwrap()
    .iter()
    .any(port => port is TaskNamedOutput(_)),
  )
  let contracts = infer_fixture_installed_contracts()
  let sequences = @input.prepare_client_local_sequences(
    prepared,
    contracts,
    infer_fixture_values,
    None,
    None,
  ).unwrap()
  let sequence = sequences[model]
  let foreign_prepared = fixture_prepared(source~)
  let foreign = @input.prepare_client_local_sequences(
    foreign_prepared,
    contracts,
    infer_fixture_values,
    None,
    None,
  ).unwrap()
  let (model_input, suffix) = @input.select_installed_model_component(
    sequence, occurrence,
  ).unwrap()
  assert_true(suffix is None)
  assert_true(physical_equal(model_input, sequence))
  let limits = standard_limits()
  let plan = fixture_checked_model_plan(occurrence)
  let calls = Ref(0)
  let starts = Ref(0)
  let owner : Ref[Execution?] = Ref(None)
  let capture_owner : Ref[OutputUse?] = Ref(None)
  let completions = Ref(0)
  let provider = original_funded_start_provider(calls)
  let family = composed_local_provider(
    occurrence,
    limits,
    (selected, inputs) => {
      starts.val += 1
      start_composed(occurrence, plan, selected, inputs, provider, limits).map(active => {
        owner.val = Some(active)
        active
      })
    },
    _ => @connector.ComputeUnsupported,
    PrepaidModel,
    retain_completed=active => {
      if !physical_equal(active, owner.val.unwrap()) {
        return false
      }
      completions.val += 1
      capture_owner.val = acquire_output(active)
      capture_owner.val is Some(_)
    },
    boundary_only=true,
  )
  assert_true(@local.managed_provider_accepts(family, sequence))
  for wrong in [sequences[predecessor], sequences[projected], foreign[model]] {
    assert_false(@local.managed_provider_accepts(family, wrong))
    assert_true(@local.managed_provider_capacity(family, wrong) is None)
    assert_true(
      @local.start_managed_provider_with_inputs_and_execution(
        family,
        wrong,
        [],
        100,
        500000,
        limits.input,
      )
      is Err(@connector.ComputeUnsupported),
    )
  }
  let capacity = @local.managed_provider_capacity(family, sequence).unwrap()
  let model_quote = composed_local_capacity(sequence, limits, TaskModelAndRows).unwrap()
  assert_eq(
    (capacity.retained_bytes, capacity.execution_bytes),
    (
      @relation.execution_capacity_retained_bytes(model_quote),
      @relation.execution_capacity_execution_bytes(model_quote),
    ),
  )
  let base = @relation.generated_sequence_capacity(
    sequence,
    limits.input,
    limits.measurement,
  ).unwrap()
  assert_true(
    capacity.retained_bytes >=
    @relation.execution_capacity_retained_bytes(base) +
    limits.model.ledger.retained_bytes,
  )
  let successor_quote = @relation.generated_bounded_sequence_capacity_for_input(
    sequences[projected],
    limits.input,
    limits.measurement,
    None,
  ).unwrap()
  let successor_provider = @local.local_bounded_relation_provider(
    limits.input,
    limits.measurement,
    sequences[projected],
  ).unwrap()
  let successor_capacity = @local.managed_provider_capacity(
    successor_provider,
    sequences[projected],
  ).unwrap()
  assert_eq(
    (successor_capacity.retained_bytes, successor_capacity.execution_bytes),
    (
      @relation.execution_capacity_retained_bytes(successor_quote),
      @relation.execution_capacity_execution_bytes(successor_quote),
    ),
  )
  for bytes in [-1L, 9223372036854775807L] {
    let impossible : Limits = {
      ..limits,
      model: {
        ..limits.model,
        ledger: { ..limits.model.ledger, retained_bytes: bytes, },
      },
    }
    assert_true(
      composed_local_capacity(sequence, impossible, TaskModelAndRows) is None,
    )
  }
  let invalid_measurement = {
    ..limits,
    measurement: { ..limits.measurement, max_nodes: -1, },
  }
  assert_true(
    composed_local_capacity(sequence, invalid_measurement, TaskModelAndRows)
    is None,
  )
  if retained_prefix {
    check_original_local_dispatch(
      graph, sequences, foreign, predecessor, model, step, family, limits,
    )
  }
  assert_eq(starts.val, 0)
  assert_eq(calls.val, 0)
  let inputs = fixture_checked_model_input(prepared, occurrence, limits)
  let start = () => {
    @local.start_managed_provider_with_inputs_and_execution(
      family,
      sequence,
      inputs,
      100,
      500000,
      limits.input,
    )
  }
  let child = start().unwrap()
  assert_eq(starts.val, 1)
  assert_eq(calls.val, 0)
  assert_true(start() is Err(@connector.ComputeUnsupported))
  let completed_model = local_provider_complete(child)
  assert_eq(calls.val, 2)
  assert_eq(completions.val, 1)
  let held = capture_owner.val.unwrap()
  let borrowed = output(held).unwrap()
  assert_true(physical_equal(borrowed, completed_model))
  assert_false(@local.cleanup_managed_provider(child).unwrap())
  let projection = @input.start_client_infer_suffix(
    sequences[projected],
    [borrowed],
    limits.input,
    limits.measurement,
  ).unwrap()
  let rows = local_provider_complete(projection)
  assert_eq(@relation.completed_row_count(rows), 2)
  assert_eq(@relation.completed_column_count(rows), 2)
  assert_eq(@relation.completed_column_name(rows, 0), Some("id"))
  assert_eq(@relation.completed_column_name(rows, 1), Some("outcome"))
  for row, id in ["a", "b"] {
    assert_true(
      @relation.completed_cell(rows, row, 0) is Some(@relation.Text(actual)) &&
      actual == id,
    )
    assert_true(
      @relation.completed_cell(rows, row, 1) is Some(@relation.Text("ok")),
    )
  }
  if retained_prefix {
    let later = local_provider_successor(graph, unit, projected, step + 2)
    let project_later = @input.start_client_infer_suffix(
      sequences[later],
      [rows],
      limits.input,
      limits.measurement,
    ).unwrap()
    let later_rows = local_provider_complete(project_later)
    assert_eq(@relation.completed_row_count(later_rows), 2)
    assert_eq(@relation.completed_column_count(later_rows), 1)
    assert_eq(@relation.completed_column_name(later_rows, 0), Some("id"))
    for row, id in ["a", "b"] {
      assert_true(
        @relation.completed_cell(later_rows, row, 0)
        is Some(@relation.Text(actual)) &&
        actual == id,
      )
    }
    assert_true(@local.cleanup_managed_provider(project_later).unwrap())
    assert_eq(@relation.completed_column_name(rows, 1), Some("outcome"))
  }
  assert_true(@local.cleanup_managed_provider(projection).unwrap())
  assert_false(@local.cleanup_managed_provider(child).unwrap())
  assert_true(release_output(held))
  assert_true(@local.cleanup_managed_provider(child).unwrap())
  assert_eq(starts.val, 1)
  assert_eq(calls.val, 2)
}

///|
test "Local selects the original whole INFER Unit and retains its Model owner" {
  exercise_original_local_infer_provider(false)
}

///|
test "Local retains the original INFER Result prefix before a later independent projection" {
  exercise_original_local_infer_provider(true)
}

///|
test "composed Model Task leaves the checked Model allowance on its original Run Ledger" {
  let source = infer_fixture_program
    .replace(
      old="\"as\":\"captured\"}],",
      new="\"as\":\"captured\"},{\"select\":[\"id\",\"outcome\",\"value\"],\"as\":\"projected\"}],",
    )
    .replace(old="\"from\":\"captured\"", new="\"from\":\"projected\"")
  let prepared = fixture_prepared(source~)
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  let (model, unit, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let successor = local_provider_successor(graph, unit, model, step + 1)
  assert_true(@publication_host.client_infer_occurrence_terminal(occurrence))
  let installed = infer_fixture_installed_contracts()
  let sequences = @input.prepare_client_local_sequences(
    prepared,
    installed,
    infer_fixture_values,
    None,
    None,
  ).unwrap()
  let sequence = sequences[model]
  let successor_sequence = sequences[successor]
  let (model_input, in_task_suffix) = @input.select_installed_model_component(
    sequence, occurrence,
  ).unwrap()
  assert_true(physical_equal(model_input, sequence))
  assert_true(in_task_suffix is None)
  let plan = fixture_checked_model_plan(occurrence)
  let limits = prepared_composed_bounds(occurrence, plan).unwrap()
  let (compiled, definition) = original_input_capacity_run(prepared, plan)
  let standard = @input.client_local_preparation_initial_limits(
    @input.client_local_resource_policy(),
  ).unwrap()
  let ledger = @resources.create_ledger(standard).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
  let scope = @publication_host.begin_client_model_read_scope(
    compiled, definition, plan, ledger, bootstrap, 8, 2, 0,
  ).unwrap()
  let read_retained = 7L
  let read_execution = 5L
  let entered : Ref[@publication_host.ClientModelReadConsumer?] = Ref(None)
  let calls = Ref(0)
  let provider = original_funded_start_provider(calls)
  let original_inputs = fixture_checked_model_input(
    prepared, occurrence, limits,
  )
  let open = (task_sequence, inputs) => {
    guard @relation.borrow_generated_component_workspace(
        task_sequence, sequence,
      )
      is Some(model_input) else {
      return Err(InvalidAdvance)
    }
    // Capture the original Ledger only after the scheduler has admitted Task
    // capacity, as the installed provider does before opening a consumer.
    @publication_host.prepare_claimed_client_model_read(
      scope,
      compiled,
      definition,
      plan,
      read_retained,
      read_execution,
      _ => (),
    )
    .map_err(issue => OriginalCapacity(@publication_host.Read(issue)))
    .bind(pair => {
      let (_, consumer) = pair
      entered.val = Some(consumer)
      start_original_composed(
        occurrence, plan, model_input, inputs, provider, limits, compiled, definition,
        consumer, read_retained, read_execution, 100L, 5L,
      )
    })
  }
  let refusal : Ref[Issue?] = Ref(None)
  let project = issue => {
    refusal.val = Some(issue)
    @connector.ComputeUnsupported
  }
  let prepaid = composed_local_provider(
    occurrence,
    limits,
    open,
    project,
    PrepaidModel,
    boundary_only=true,
  )
  let original = composed_local_provider(
    occurrence,
    limits,
    open,
    project,
    OriginalRunModel(_ => Ok(()), (_, _) => Ok(())),
    boundary_only=true,
  )
  assert_true(!@local.managed_provider_accepts(original, successor_sequence))
  assert_true(
    @local.managed_provider_capacity(original, successor_sequence) is None,
  )
  let successor_provider = @local.local_bounded_relation_provider(
    limits.input,
    limits.measurement,
    successor_sequence,
  ).unwrap()
  assert_true(
    @local.managed_provider_capacity(successor_provider, successor_sequence)
    is Some(_),
  )
  let full = @local.managed_provider_capacity(prepaid, sequence).unwrap()
  let task = @local.managed_provider_capacity(original, sequence).unwrap()
  assert_eq(
    full.retained_bytes - task.retained_bytes,
    limits.model.ledger.retained_bytes,
  )
  // An earlier producer still holds a reservation. Leave room for one Model
  // attempt and its proof alongside the task, but not for its full allowance.
  let model_task = @environment.model_execution_task(
    @publication_host.client_infer_plan_graph_execution_contract(plan),
  )
  let (proof_retained, _) = @model.durable_model_attempt_proof_bounds(
    model_task, 1,
  ).unwrap()
  let model_retained = @model.durable_model_attempt_retained_bytes(
      model_task,
      limits.model.max_request_bytes + limits.model.max_response_bytes,
    ).unwrap() +
    proof_retained
  let usage = @resources.ledger_usage(ledger)
  let sibling = @resources.reserve_capacity(
    ledger,
    standard.retained_bytes -
    usage.held_bytes -
    usage.reserved_retention_bytes -
    task.retained_bytes -
    model_retained -
    read_retained,
    0L,
  ).unwrap()
  let one_byte_short = @resources.reserve_capacity(
    ledger,
    model_retained + read_retained + 1L,
    0L,
  ).unwrap()
  let short_usage = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_attempt(
      ledger,
      0L,
      task.retained_bytes,
      task.execution_bytes,
    )
    is Err(RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), short_usage)
  @resources.settle_capacity(ledger, one_byte_short).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_attempt(
      ledger,
      0L,
      full.retained_bytes,
      full.execution_bytes,
    )
    is Err(RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  let task_reservation = @resources.reserve_attempt(
    ledger,
    0L,
    task.retained_bytes,
    task.execution_bytes,
  ).unwrap()
  let working = @relation.bind_generated_workspace_growth(
    sequence,
    limits.input,
    standard.execution_bytes,
    extra => {
      @resources.grow_execution_reservation_capacity(
        ledger,
        task_reservation,
        task.retained_bytes,
        task.execution_bytes + extra,
      ).map_err(issue => {
        match issue {
          @resources.ExecutionLimit => @relation.WorkspaceBudgetUnavailable
          _ => @relation.WorkspaceUnavailable
        }
      })
    },
  ).unwrap()
  assert_true(
    @relation.borrow_generated_component_workspace(working, successor_sequence)
    is None,
  )
  assert_true(
    @relation.borrow_generated_component_workspace(working, sequence)
    is Some(original) &&
    physical_equal(working, original),
  )
  let started = @local.start_managed_provider_with_inputs_and_execution(
    original,
    working,
    original_inputs,
    limits.output_rows,
    500000,
    limits.input,
  )
  guard started is Ok(child) else {
    match refusal.val {
      Some(Input(@input.Local(@connector.ComputeUnsupported))) =>
        abort("the checked Local Model input was unsupported")
      Some(Input(_)) => abort("the original input refused")
      Some(OriginalCapacity(issue)) =>
        abort("the original Model Read refused: " + @debug.to_string(issue))
      Some(InvalidAdvance) =>
        abort("the opened component did not bind its original Run")
      Some(_) =>
        abort("the opened Model failed before entering its original Run")
      None =>
        abort("the provider rejected the selected sequence before opening")
    }
  }
  assert_true(
    @local.start_managed_provider_with_inputs_and_execution(
      original,
      sequence,
      original_inputs,
      limits.output_rows,
      500000,
      limits.input,
    )
    is Err(@connector.ComputeUnsupported),
  )
  assert_true(@local.cancel_managed_provider(child))
  for _ in 0..<5000 {
    if @local.advance_managed_provider(child, 1).unwrap() is @local.Stopped(..) {
      break
    }
  }
  assert_true(@local.cleanup_managed_provider(child).unwrap())
  @resources.settle_reservation(ledger, task_reservation).unwrap()
  assert_eq(calls.val, 0)
  assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 0L)
  assert_true(@resources.capacity_reservation_open(sibling))
  @resources.settle_capacity(ledger, sibling).unwrap()
  original_composed_test_release(ledger, entered.val.unwrap())
}
