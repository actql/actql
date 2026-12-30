///|
test "prepared composed bounds precede Run construction with the same Host and Plan clamps" {
  let prepared = fixture_prepared()
  let (occurrence, _) = original_composed_test_input(prepared)
  let graph = call_identity_plan(prepared)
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
  let per_proof = @model.durable_model_attempt_proof_retained_bytes(task).unwrap()
  assert_eq(
    bounds.model.ledger.retained_bytes,
    6553600L + (per_item + per_proof) * model_items.to_int64(),
  )
  assert_eq(bounds.model.max_work, bounds.input.max_work)
  assert_eq(bounds.model.ledger.execution_bytes, 6553600L)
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
  let (occurrence, _) = original_composed_test_input(prepared)
  let graph = call_identity_plan(prepared, attempts=2, wire_bytes=65536L)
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
  for
    supplied in [prepared_limits, { ..prepared_limits, model: explicit_model, }] {
    let active = start(
      prepared,
      2,
      infer_fixture_installed_contracts(),
      infer_fixture_values,
      provider,
      @publication_host.client_infer_plan_graph_request_cid(graph),
      supplied,
      plan=Some(graph),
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
  let graph = call_identity_plan(prepared)
  let (compiled, definition) = original_input_capacity_run(prepared, graph)
  let other = fixture_prepared(
    source=infer_fixture_program.replace(old="hello", new="foreign"),
  )
  let (other_occurrence, _) = original_composed_test_input(other)
  let other_graph = call_identity_plan(other)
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
