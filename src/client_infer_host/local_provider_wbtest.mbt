///|
test "Model capacity inventory keeps output text wire and measurement simultaneous" {
  let prepared = fixture_prepared()
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let prefix = @input.prepare_client_composed_infer_prefix(
    prepared,
    occurrence,
    infer_fixture_installed_contracts(),
    infer_fixture_values,
  ).unwrap()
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
  let prefix = @input.prepare_client_composed_infer_prefix(
    prepared,
    occurrence,
    infer_fixture_installed_contracts(),
    infer_fixture_values,
  ).unwrap()
  let suffix = @input.prepare_client_composed_infer_suffix(
    prepared,
    occurrence,
    infer_fixture_installed_contracts(),
    infer_fixture_values,
  ).unwrap()
  let contracts = @relation.admit_relation_registry(
    @canonical.from_json(
      @json.parse(infer_fixture_registry),
      10000,
      100,
      100000,
    ),
    @canonical.from_json(@json.parse(infer_fixture_values), 10000, 100, 100000),
    { max_body_bytes: 100000, max_body_nodes: 10000, max_body_depth: 100, },
  ).unwrap()
  let generated = @relation.prepare_generated_sequence(
    contracts,
    @relation.generated_prepared_sequence(suffix),
    [],
    Array::makei(@relation.generated_retained_count(suffix), index => {
      @relation.generated_retained_at(suffix, index).unwrap()
    }),
    100000,
    10000,
  )
  let sequence = if retained_prefix {
    @relation.select_generated_sequence_range(
      generated.unwrap(),
      0,
      @publication_host.client_infer_occurrence_output_step(occurrence).unwrap(),
    ).unwrap()
  } else {
    generated.unwrap()
  }
  let calls = Ref(0)
  let starts = Ref(0)
  let owner : Ref[Execution?] = Ref(None)
  let capture_owner : Ref[OutputUse?] = Ref(None)
  let completions = Ref(0)
  let provider = @model.install_model_provider("models/fixture", _ => {
    calls.val += 1
    Ok({
      value: @admitted.object_value([
        ("reason", @admitted.null_value()),
        ("risk", @admitted.text_value("high", 100).unwrap()),
      ]).unwrap(),
      provider_model: "fixture",
      provider_request_id: calls.val.to_string(),
      input_tokens: 1L,
      output_tokens: 2L,
      observed_at: "2026-10-03T00:00:00.000Z",
    })
  }).unwrap()
  let limits = standard_limits()
  let family = composed_local_provider(
    occurrence,
    limits,
    (_, inputs) => {
      starts.val += 1
      let active = start_composed(
        occurrence,
        if retained_prefix {
          call_identity_plan(prepared, occurrence=Some(occurrence))
        } else {
          call_identity_plan(prepared)
        },
        prefix,
        inputs,
        provider,
        limits,
      ).unwrap()
      owner.val = Some(active)
      bind_compute_suffix(active, suffix).unwrap()
      Ok(active)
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
    input_prefix=Some(prefix),
  )
  assert_true(@local.managed_provider_accepts(family, sequence))
  assert_true(!@local.managed_provider_accepts(family, prefix))
  assert_true(!@local.managed_provider_accepts(family, suffix))
  assert_true(
    !@local.managed_provider_accepts(
      family,
      @relation.select_generated_sequence_step(sequence, 2).unwrap(),
    ),
  )
  let foreign_prepared = fixture_prepared(source~)
  let foreign_occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    foreign_prepared,
  ).unwrap()
  let foreign_suffix = @input.prepare_client_composed_infer_suffix(
    foreign_prepared,
    foreign_occurrence,
    infer_fixture_installed_contracts(),
    infer_fixture_values,
  ).unwrap()
  let foreign = @relation.prepare_generated_sequence(
    contracts,
    @relation.generated_prepared_sequence(foreign_suffix),
    [],
    Array::makei(@relation.generated_retained_count(foreign_suffix), index => {
      @relation.generated_retained_at(foreign_suffix, index).unwrap()
    }),
    100000,
    10000,
  ).unwrap()
  assert_true(!@local.managed_provider_accepts(family, foreign))
  assert_true(@local.managed_provider_capacity(family, foreign) is None)
  let root_capacity = keyed_root_capacity(
    occurrence,
    prefix,
    Some(suffix),
    limits,
  ).unwrap()
  let prefix_capacity = composed_local_capacity(
    prefix,
    limits,
    TaskModelAndRows,
  ).unwrap()
  let suffix_capacity = @relation.generated_sequence_capacity(
    suffix,
    limits.input,
    limits.measurement,
  ).unwrap()
  assert_eq(
    @relation.execution_capacity_retained_bytes(root_capacity),
    @relation.execution_capacity_retained_bytes(prefix_capacity) +
    @relation.execution_capacity_retained_bytes(suffix_capacity),
  )
  assert_eq(
    @relation.execution_capacity_execution_bytes(root_capacity),
    @relation.execution_capacity_execution_bytes(prefix_capacity) +
    @relation.execution_capacity_execution_bytes(suffix_capacity),
  )
  assert_true(keyed_root_capacity(occurrence, prefix, None, limits) is None)
  assert_true(
    keyed_root_capacity(occurrence, suffix, Some(suffix), limits) is None,
  )
  assert_true(
    keyed_root_capacity(occurrence, prefix, Some(foreign_suffix), limits)
    is None,
  )
  assert_true(
    keyed_root_capacity(foreign_occurrence, prefix, Some(suffix), limits)
    is None,
  )
  assert_true(
    @local.start_managed_provider_with_inputs_and_execution(
      family,
      suffix,
      [],
      100,
      500000,
      limits.input,
    )
    is Err(_),
  )
  assert_eq(starts.val, 0)
  let capacity = @local.managed_provider_capacity(family, sequence).unwrap()
  let base = @relation.generated_sequence_capacity(
    sequence,
    limits.input,
    limits.measurement,
  ).unwrap()
  assert_true(
    @relation.execution_capacity_retained_bytes(capacity) >=
    @relation.execution_capacity_retained_bytes(base) +
    limits.model.ledger.retained_bytes,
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
    assert_true(
      keyed_root_capacity(occurrence, prefix, Some(suffix), impossible) is None,
    )
  }
  if retained_prefix {
    let sequences = @input.prepare_client_local_sequences(
      prepared,
      infer_fixture_installed_contracts(),
      infer_fixture_values,
      None,
      None,
    ).unwrap()
    let run = @strategy.open_source_free_dag(
      @publication_host.prepared_client_graph(prepared),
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
    let module_for = fn(selected_family) {
      @local.prepare_local_compute_module(
        registry,
        registration,
        [sequence],
        limits.input,
        limits.measurement,
        1000,
        1,
        managed_providers=[selected_family],
      ).unwrap()
    }
    let original_module = module_for(family)
    assert_eq(
      @relation.generated_sequence_step_count(prefix),
      @publication_host.client_infer_occurrence_coordinates(occurrence).2,
    )
    assert_true(
      @local.local_module_bounded_values_obligation(original_module, 0, 0),
    )
    assert_true(
      @local.local_module_bounded_relation_obligation(
        original_module,
        0,
        1,
        @local.Assertion,
      ),
    )
    let unproven = @local.managed_provider_with_inputs(
      actual => @local.managed_provider_accepts(family, actual),
      actual => @local.managed_provider_capacity(family, actual),
      (actual, inputs, rows, bytes, execution) => {
        @local.start_managed_provider_with_inputs_and_execution(
          family, actual, inputs, rows, bytes, execution,
        )
      },
    )
    assert_false(
      @local.local_module_bounded_values_obligation(module_for(unproven), 0, 0),
    )
    assert_false(
      @local.local_module_bounded_relation_obligation(
        module_for(unproven),
        0,
        1,
        @local.Assertion,
      ),
    )
    let foreign_prefix = @input.prepare_client_composed_infer_prefix(
      foreign_prepared,
      foreign_occurrence,
      infer_fixture_installed_contracts(),
      infer_fixture_values,
    ).unwrap()
    let boundary = @publication_host.client_infer_occurrence_coordinates(
        occurrence,
      ).2
    for
      candidate in [
        @local.managed_provider_with_infer_relation_prefix(
          unproven,
          foreign_prefix,
          boundary,
          limits.input,
          limits.measurement,
        ),
        @local.managed_provider_with_infer_relation_prefix(
          unproven,
          prefix,
          boundary + 1,
          limits.input,
          limits.measurement,
        ),
        @local.managed_provider_with_infer_relation_prefix(
          unproven,
          @relation.select_generated_sequence_step(sequence, 0).unwrap(),
          boundary,
          limits.input,
          limits.measurement,
        ),
        @local.managed_provider_with_infer_relation_prefix(
          unproven,
          prefix,
          boundary,
          limits.input,
          { ..limits.measurement, max_nodes: -1, },
        ),
      ] {
      assert_false(
        @local.local_module_bounded_values_obligation(
          module_for(candidate),
          0,
          0,
        ),
      )
    }
    let foreign_sequences = @input.prepare_client_local_sequences(
      foreign_prepared,
      infer_fixture_installed_contracts(),
      infer_fixture_values,
      None,
      None,
    ).unwrap()
    assert_true(
      @local_driver.prepare_local_dispatch_module(
        @host_driver.open_dispatch_driver(run),
        registry,
        registration,
        foreign_sequences,
        limits.input,
        limits.measurement,
        1000,
        managed_providers=[family],
      )
      is Err(@local_driver.Configuration(@connector.ForeignPreparation)),
    )
    assert_true(
      @local_driver.prepare_local_dispatch_module(
        @host_driver.open_dispatch_driver(run),
        registry,
        registration,
        [sequences[0]],
        limits.input,
        limits.measurement,
        1000,
        managed_providers=[family],
      )
      is Err(@local_driver.Configuration(@connector.ForeignPreparation)),
    )
    // Exercise the real installation consumer, which selects this original
    // prefix exactly once. Raw sequence preparation is not that selection.
    let configured = @local_driver.prepare_local_dispatch_module(
      @host_driver.open_dispatch_driver(run),
      registry,
      registration,
      sequences,
      limits.input,
      limits.measurement,
      1000,
      managed_capacity={
        contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
        max_rows: 100,
        max_value_bytes: 500000,
        common_fragment: None,
      },
      managed_providers=[family],
    )
    match configured {
      Ok(installed) => {
        // The real Model family executes this original Values prefix through
        // Local's bounded Relation owner before entering its Model boundary.
        // Whole-family acceptance alone must not be its publication witness.
        assert_eq(@local_driver.local_dispatch_rejection(installed, 0), None)
        let imported = @input.client_local_import_limits(
          {
            contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
            max_rows: 100,
            max_value_bytes: 10000,
            common_fragment: None,
          },
          limits.input.rows.input_values,
        )
        @local_driver.configure_local_retained_inputs(
          installed,
          imported,
          Some(0L),
        ).unwrap()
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
          @local_driver.estimate_local_dispatch_offer(installed, 0, [], 1000)
          is Ok(_),
        )
      }
      Err(@local_driver.Configuration(@connector.ForeignPreparation)) =>
        abort("the original prefix is rejected during driver selection")
      Err(_) => abort("another Local driver installation failure")
    }
    assert_eq(starts.val, 0)
    assert_eq(calls.val, 0)
    @strategy.stop_captured_dag(run)
    @strategy.refresh_captured_retention(run) |> ignore
  }
  let child = @local.start_managed_provider_with_inputs_and_execution(
    family,
    sequence,
    [],
    100,
    500000,
    limits.input,
  ).unwrap()
  assert_eq(starts.val, 1)
  assert_eq(calls.val, 0)
  assert_true(
    @local.start_managed_provider_with_inputs_and_execution(
      family,
      sequence,
      [],
      100,
      500000,
      limits.input,
    )
    is Err(_),
  )
  assert_eq(starts.val, 1)
  let mut output = None
  for _ in 0..<5000 {
    match @local.advance_managed_provider(child, 1).unwrap() {
      @local.Continue(work~, ..) => assert_true(work >= 0L && work <= 1L)
      @local.Complete(value, work~, ..) => {
        assert_true(work >= 0L && work <= 1L)
        output = Some(value)
        break
      }
      _ => abort("original Model component must finish the selected Local Unit")
    }
  }
  let output = output.unwrap()
  assert_eq(calls.val, 2)
  assert_eq(completions.val, 1)
  assert_eq(@relation.completed_row_count(output), 2)
  assert_eq(@relation.completed_column_count(output), 2)
  assert_eq(@relation.completed_column_name(output, 0), Some("id"))
  assert_eq(@relation.completed_column_name(output, 1), Some("outcome"))
  assert_true(
    @relation.completed_cell(output, 0, 0) is Some(@relation.Text("a")),
  )
  assert_true(
    @relation.completed_cell(output, 1, 0) is Some(@relation.Text("b")),
  )
  assert_true(
    @relation.completed_cell(output, 0, 1) is Some(@relation.Text("ok")),
  )
  if retained_prefix {
    let sequences = @input.prepare_client_local_sequences(
      prepared,
      infer_fixture_installed_contracts(),
      infer_fixture_values,
      None,
      None,
    ).unwrap()
    assert_eq(sequences.length(), 2)
    // The checked owner still contains the independent projection, but this
    // task lowers only its original Result prefix.
    assert_eq(@relation.generated_sequence_step_count(sequences[0]), 4)
    let physical_prefix = @relation.select_generated_sequence_prefix(
      sequences[0],
      3,
    ).unwrap()
    assert_eq(@relation.generated_sequence_step_count(physical_prefix), 4)
    assert_true(
      @relation.select_generated_sequence_prefix(physical_prefix, 3) is None,
    )
    assert_eq(
      @relation.generated_sequence_step_index_at(sequences[1], 0),
      Some(4),
    )
    let suffix_child = @input.start_client_infer_suffix(
      sequences[1],
      [output],
      limits.input,
      limits.measurement,
    ).unwrap()
    let mut later = None
    for _ in 0..<5000 {
      match @local.advance_managed_provider(suffix_child, 1).unwrap() {
        @local.Continue(..) => ()
        @local.Complete(value, ..) => {
          later = Some(value)
          break
        }
        _ =>
          abort(
            "original selected suffix must complete without another Model call",
          )
      }
    }
    let later = later.unwrap()
    assert_eq(@relation.completed_row_count(later), 2)
    assert_eq(@relation.completed_column_count(later), 1)
    assert_eq(@relation.completed_column_name(later, 0), Some("id"))
    assert_true(
      @relation.completed_cell(later, 0, 0) is Some(@relation.Text("a")),
    )
    assert_eq(calls.val, 2)
    assert_true(@local.cleanup_managed_provider(suffix_child).unwrap())
  }
  let held = capture_owner.val.unwrap()
  assert_true(!@local.cleanup_managed_provider(child).unwrap())
  assert_true(release_output(held))
  assert_true(@local.cleanup_managed_provider(child).unwrap())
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
  let installed = infer_fixture_installed_contracts()
  let prefix = @input.prepare_client_composed_infer_prefix(
    prepared, occurrence, installed, infer_fixture_values,
  ).unwrap()
  let suffix = @input.prepare_client_composed_infer_suffix(
    prepared, occurrence, installed, infer_fixture_values,
  ).unwrap()
  let sequence = @input.prepare_client_local_sequences(
      prepared,
      installed,
      infer_fixture_values,
      None,
      None,
    ).unwrap()[0]
  assert_false(@publication_host.client_infer_occurrence_terminal(occurrence))
  let plan = call_identity_plan(prepared, occurrence=Some(occurrence))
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
  let open = (task_sequence, inputs) => {
    guard @relation.borrow_generated_component_workspace(task_sequence, prefix)
      is Some(prefix) &&
      @relation.borrow_generated_component_workspace(task_sequence, suffix)
      is Some(suffix) else {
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
        occurrence, plan, prefix, inputs, provider, limits, compiled, definition,
        consumer, read_retained, read_execution, 100L, 5L,
      ).bind(active => bind_compute_suffix(active, suffix).map(_ => active))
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
    input_prefix=Some(prefix),
  )
  let original = composed_local_provider(
    occurrence,
    limits,
    open,
    project,
    OriginalRunModel(_ => Ok(()), (_, _) => Ok(())),
    input_prefix=Some(prefix),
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
    @relation.borrow_generated_component_workspace(sequence, prefix) is None,
  )
  assert_true(
    @relation.borrow_generated_component_workspace(working, sequence)
    is Some(original) &&
    physical_equal(working, original),
  )
  let started = @local.start_managed_provider_with_inputs_and_execution(
    original,
    working,
    [],
    limits.output_rows,
    500000,
    limits.input,
  )
  guard started is Ok(child) else {
    match refusal.val {
      Some(Input(@input.Local(@connector.ComputeUnsupported))) =>
        abort("the selected Local prefix was unsupported")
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
      [],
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
