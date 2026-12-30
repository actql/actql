///|
#cfg(target="js")
test "grouped Model Read return keeps its progress when the next Read cannot be returned" {
  let fixture = request_two_model_plan_fixture(
    request_two_model_document(),
    None,
  )
  let { parent, input, compiled, definition, graphs, request, .. } = fixture
  let plan = prepare_request_models_source_free_plan(
    parent,
    input,
    fixture.selected_module,
    request,
    compiled,
    definition,
    fixture.occurrences,
    graphs,
    [effect_model_plan_limits, effect_model_plan_limits],
    [7L, 9L],
    [5L, 6L],
    40,
    40,
    40,
  ).unwrap()
  let scopes = prepare_request_models_read_scopes(parent, input, plan).unwrap()
  complete_request_model_preparation(parent, input, plan).unwrap()
  assert_false(
    @resources.return_preparation_body_borrow(fixture.holder).unwrap(),
  )
  let run = begin_request_model_managed_run(
    parent,
    request,
    scopes[0],
    scopes=Some(scopes),
  ).unwrap()
  let first = @publication_host.prepare_client_model_read(scopes[0], 7L, 5L).unwrap()
  let second = @publication_host.prepare_client_model_read(scopes[1], 9L, 6L).unwrap()
  let reads = [Some(first), Some(second)]
  let before = @resources.ledger_usage(parent.ledger)
  let close_reads = confirmed => {
    @publication_host.finish_client_model_work_reads(
      compiled, definition, graphs, scopes, reads, confirmed,
    )
  }
  let available = (read, index) => {
    @publication_host.client_model_read_available(
      read,
      compiled,
      definition,
      graphs[index],
    )
  }

  assert_true(
    close_reads(false)
    is Err(@publication_host.Resource(@resources.CleanupPending)),
  )
  assert_true(reads[0] is Some(original) && physical_equal(original, first))
  assert_false(available(first, 0))
  assert_true(available(second, 1))
  assert_eq(@resources.ledger_usage(parent.ledger), before)

  // A misplaced acknowledgement of the first Read cannot return the second
  // Read. The completed first return still belongs to the original group.
  reads[1] = Some(first)
  assert_true(close_reads(true) is Err(@publication_host.ForeignRun))
  assert_true(reads[0] is None)
  assert_true(available(second, 1))
  let partial = @resources.ledger_usage(parent.ledger)
  assert_true(partial.reserved_retention_bytes > 0L)
  assert_true(partial.reserved_execution_bytes > 0L)
  assert_eq(partial.peak_retention_bytes, before.peak_retention_bytes)
  assert_eq(partial.attempts, 0)

  reads[1] = Some(second)
  assert_true(close_reads(true).unwrap())
  assert_true(reads[0] is None && reads[1] is None)
  assert_false(available(second, 1))
  retire_installed_managed_run(run).unwrap()
  let finished = @resources.ledger_usage(parent.ledger)
  assert_eq(finished.live_reservations, 0)
  assert_eq(finished.reserved_retention_bytes, 0L)
  assert_eq(finished.reserved_execution_bytes, 0L)
  assert_eq(finished.peak_retention_bytes, before.peak_retention_bytes)
  assert_eq(finished.attempts, 0)
}
