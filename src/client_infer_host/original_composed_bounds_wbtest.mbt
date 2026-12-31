///|
test "prepared composed bounds precede Run construction with the same Host and Plan clamps" {
  let prepared = fixture_prepared()
  let (occurrence, _) = original_composed_test_input(prepared)
  let graph = fixture_checked_model_plan(occurrence)
  let bounds = prepared_composed_bounds(occurrence, graph).unwrap()
  let checked = @publication_host.client_infer_plan_graph_item_maximum(graph)
  let policy = @input.client_local_resource_policy()
  let prefix = @input.client_local_materialized_row_ceiling(policy).unwrap()
  let model_items = Int64::min(checked, 4L).to_int()
  assert_true(prefix > 1000)
  assert_eq(bounds.input.rows.max_rows, prefix)
  assert_eq(bounds.mapping.max_items, model_items)
  assert_eq(bounds.mapping.logical.max_input_rows, model_items.to_int64())
  assert_eq(bounds.model.max_items, model_items)
  assert_eq(bounds.model.ledger.holdings, model_items)
  assert_eq(bounds.output_rows, model_items)
  assert_eq(bounds.identity.rows, model_items)
  assert_eq(bounds.model.max_request_bytes, 1000L)
  assert_true(
    @input.client_local_preparation_initial_limits(
      @input.client_local_resource_policy(),
    )
    is Some(_),
  )
  assert_eq(standard_limits().model.max_request_bytes, 65536L)
  assert_eq(bounds.model.max_response_bytes, 65536L)
  assert_eq(bounds.model.ledger.attempts, 4)
  assert_eq(bounds.model.ledger.transfer_bytes, 133072L)
  let task = @environment.model_execution_task(
    @publication_host.client_infer_plan_graph_execution_contract(graph),
  )
  let per_item = @model.durable_model_attempt_retained_bytes(task, 66536L).unwrap()
  let (proof_retained, proof_execution) = @model.durable_model_attempt_proof_bounds(
    task, model_items,
  ).unwrap()
  assert_eq(
    bounds.model.ledger.retained_bytes,
    6553600L +
    bounds.mapping.logical.max_live_value_bytes +
    per_item * model_items.to_int64() +
    proof_retained,
  )
  assert_eq(bounds.model.max_work, bounds.input.max_work)
  assert_eq(
    bounds.model.ledger.execution_bytes,
    6553600L + bounds.identity.wire.max_bytes.to_int64() + proof_execution,
  )
  assert_eq(bounds.input.max_frames, 100)
  let (compiled, definition) = original_input_capacity_run(prepared, graph)
  check_original_composed_preparation(compiled, definition, occurrence, graph).unwrap()
}

///|
test "the original physical Plan reuses prepared bounds and preserves explicit lower ceilings" {
  let prepared = fixture_prepared(
    host_items=2,
    environment_wire=infer_fixture_environment.replace(
      old="\"max_model_request_bytes_per_item\":1000",
      new="\"max_model_request_bytes_per_item\":700",
    ),
  )
  let (occurrence, prefix) = original_composed_test_input(prepared)
  let graph = fixture_checked_model_plan(
    occurrence,
    attempts=2,
    wire_bytes=65536L,
  )
  let prepared_limits = prepared_composed_bounds(occurrence, graph).unwrap()
  assert_eq(prepared_limits.model.max_request_bytes, 700L)
  assert_eq(prepared_limits.model.ledger.attempts, 2)
  assert_eq(prepared_limits.model.ledger.transfer_bytes, 65536L)
  let provider = @model.install_model_provider("models/fixture", _ => {
    abort("bounds comparison must not dispatch")
  }).unwrap()
  let explicit_model = {
    ..prepared_limits.model,
    max_items: 0,
    max_request_bytes: 500L,
    ledger: {
      ..prepared_limits.model.ledger,
      attempts: 1,
      transfer_bytes: 32768L,
      retained_bytes: 4096L,
      execution_bytes: 2048L,
    },
  }
  let inputs = fixture_checked_model_input(
    prepared, occurrence, prepared_limits,
  )
  for
    supplied in [prepared_limits, { ..prepared_limits, model: explicit_model, }] {
    let active = start_composed(
      occurrence, graph, prefix, inputs, provider, supplied,
    ).unwrap()
    assert_eq(active.limits.model.max_items, supplied.model.max_items)
    assert_eq(
      active.limits.model.max_request_bytes,
      supplied.model.max_request_bytes,
    )
    assert_eq(
      active.limits.model.max_response_bytes,
      supplied.model.max_response_bytes,
    )
    assert_eq(active.limits.model.max_work, supplied.model.max_work)
    assert_eq(active.limits.model.ledger, supplied.model.ledger)
    assert_eq(active.limits.input.rows.max_rows, supplied.input.rows.max_rows)
    assert_eq(active.limits.mapping.max_items, supplied.mapping.max_items)
    assert_eq(active.limits.output_rows, supplied.output_rows)
    assert_eq(active.limits.identity.rows, supplied.identity.rows)
    assert_true(cancel(active))
    assert_true(fixture_finish(active) is Stopped(_))
    assert_true(cleanup(active).unwrap())
  }
}

///|
test "prepared bounds and later original binding refuse foreign owners graphs and Run materials" {
  let prepared = fixture_prepared()
  let (occurrence, _) = original_composed_test_input(prepared)
  let graph = fixture_checked_model_plan(occurrence)
  let (compiled, definition) = original_input_capacity_run(prepared, graph)
  let other = fixture_prepared(
    source=infer_fixture_program.replace(old="hello", new="foreign"),
  )
  let (other_occurrence, _) = original_composed_test_input(other)
  let other_graph = fixture_checked_model_plan(other_occurrence)
  let (other_compiled, other_definition) = original_input_capacity_run(
    other, other_graph,
  )
  for
    (actual_occurrence, actual_graph) in [
      (other_occurrence, graph),
      (occurrence, other_graph),
    ] {
    assert_true(
      prepared_composed_bounds(actual_occurrence, actual_graph)
      is Err(OriginalCapacity(@publication_host.ForeignInput)),
    )
  }
  for
    (run, actual_occurrence, actual_graph) in [
      (other_compiled, occurrence, graph),
      (compiled, other_occurrence, graph),
      (compiled, occurrence, other_graph),
    ] {
    assert_true(
      check_original_composed_preparation(
        run, definition, actual_occurrence, actual_graph,
      )
      is Err(OriginalCapacity(@publication_host.ForeignInput)),
    )
  }
  assert_true(
    check_original_composed_preparation(
      compiled, other_definition, occurrence, graph,
    )
    is Err(
      OriginalCapacity(@publication_host.Read(@publication_host.ForeignRun)),
    ),
  )
  assert_true(
    check_original_composed_preparation(
      compiled, other_definition, occurrence, other_graph,
    )
    is Err(OriginalCapacity(@publication_host.ForeignInput)),
  )
}

///|
test "the checked Model Plan funds mapping beside retained proofs and returns both byte axes" {
  // The same fixture Task with max_items=1000 and its independently computed
  // canonical identity. The input author selects the bound on each Plan.
  let environment = infer_fixture_environment
    .replace(old="\"max_items\":2", new="\"max_items\":1000")
    .replace(
      old="sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560",
      new="sha256:329a425ffadf857d6c8aaafac7b2ed57e6d3c5e42a19cc2dd280446e5bd92e68",
    )
  let policy = @input.client_local_resource_policy()
  let physical = @input.client_local_preparation_initial_limits(policy).unwrap()
  let sequence_limits = {
    ..@publication_host.client_standard_values_sequence_limits(),
    max_rows: @input.client_local_materialized_row_ceiling(policy).unwrap(),
  }
  for items in [0, 1, 100, 128, 129, 655, 656, 1000] {
    let rows : Array[String] = []
    for index in 0..<items {
      rows.push("{\"id\":\"" + index.to_string() + "\",\"text\":\"hello\"}")
    }
    let program = infer_fixture_program.replace(
      old="[{\"id\":\"a\",\"text\":\"hello\"}]",
      new="[" + rows.join(",") + "]",
    )
    let prepared = fixture_prepared(
      source=program,
      host_items=if items == 0 { 1000 } else { items },
      environment_wire=environment,
    )
    let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
      prepared,
    ).unwrap()
    let graph = call_identity_plan(
      prepared,
      attempts=1000,
      wire_bytes=67108864L,
      occurrence=Some(occurrence),
      sequence_limits=Some(sequence_limits),
    )
    let bounds = prepared_composed_bounds(occurrence, graph).unwrap()
    let task = @environment.model_execution_task(
      @publication_host.client_infer_plan_graph_execution_contract(graph),
    )
    let (proof_retained, proof_execution) = @model.durable_model_attempt_proof_bounds(
      task, items,
    ).unwrap()
    let per_item = @model.durable_model_attempt_retained_bytes(task, 66536L).unwrap()
    let component = standard_limits().model.ledger
    let attempt_retention = per_item * items.to_int64()
    let startup_retention = Int64::max(100000L, 10000L * items.to_int64())
    let startup_execution = 500000L
    assert_eq(bounds.model.max_items, items)
    assert_eq(bounds.model.ledger.holdings, items)
    assert_eq(bounds.mapping.logical.max_live_value_bytes, startup_retention)
    assert_eq(bounds.identity.wire.max_bytes.to_int64(), startup_execution)
    assert_eq(
      bounds.model.ledger.retained_bytes,
      Int64::min(
        physical.retained_bytes,
        component.retained_bytes +
        startup_retention +
        attempt_retention +
        proof_retained,
      ),
    )
    assert_eq(
      bounds.model.ledger.execution_bytes,
      Int64::min(
        physical.execution_bytes,
        component.execution_bytes + startup_execution + proof_execution,
      ),
    )
    if items == 0 {
      assert_eq((proof_retained, proof_execution), (0L, 0L))
    } else {
      assert_true(proof_execution > proof_retained)
    }
    let ledger = @resources.create_ledger(bounds.model.ledger).unwrap()
    let coheld = @resources.reserve_capacity(
      ledger,
      component.retained_bytes + attempt_retention + proof_retained,
      component.execution_bytes + proof_execution,
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    assert_true(
      @resources.reserve_capacity(
        ledger,
        startup_retention + 1L,
        startup_execution,
      )
      is Err(@resources.RetentionLimit),
    )
    assert_true(
      @resources.reserve_capacity(
        ledger,
        startup_retention,
        startup_execution + 1L,
      )
      is Err(@resources.ExecutionLimit),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    let startup = @resources.reserve_capacity(
      ledger, startup_retention, startup_execution,
    ).unwrap()
    @resources.settle_capacity(ledger, startup).unwrap()
    assert_true(@resources.capacity_reservation_open(coheld))
    let returned = @resources.ledger_usage(ledger)
    assert_eq(
      returned.reserved_retention_bytes,
      before.reserved_retention_bytes,
    )
    assert_eq(
      returned.reserved_execution_bytes,
      before.reserved_execution_bytes,
    )
    @resources.settle_capacity(ledger, coheld).unwrap()
    let cleared = @resources.ledger_usage(ledger)
    assert_eq(cleared.live_reservations, 0)
    assert_eq(cleared.reserved_retention_bytes, 0L)
    assert_eq(cleared.reserved_execution_bytes, 0L)
    assert_eq(cleared.held_bytes, 0L)
    assert_eq(cleared.attempts, 0)
  }
}
