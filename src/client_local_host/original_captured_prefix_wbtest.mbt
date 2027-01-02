///|
// Accounted Row capture and borrowing under the same original Read scope.
priv struct OriginalCapturedPrefixFixture {
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  plan : @publication_host.ClientInferPlanGraph
  scope : @publication_host.ClientModelReadScope
  ledger : @resources.Ledger
  bootstrap : @resources.CapacityReservation
  run : @row_source_host.RowRun
  capture : @row_source_host.RowSourceCapture
  verify_hook : Ref[(() -> Unit)?]
}

///|
fn original_borrowed_row_fixture() -> OriginalCapturedPrefixFixture raise {
  let (prepared, compiled, definition, plan) = original_prefix_execution_fixture(
    source=true,
  )
  let requirement = original_row_requirement(prepared)
  let acquisition = original_row_acquisition_fixture(requirement)
  let page = @utf8.encode(
    "[{\"id\":2,\"amount\":null},{\"id\":1,\"amount\":7}]",
  )
  // Existing Row/provider allowances plus independent bootstrap/read lifetime
  // fixture amounts. These are not new physical allocation coefficients.
  let ledger = @resources.create_ledger({
    planning_work: 3,
    attempts: 3,
    holdings: 1,
    transfer_bytes: page.length().to_int64(),
    retained_bytes: @row_source_host.row_acquisition_retained_capacity(
      acquisition,
    ) +
    3L +
    7L,
    execution_bytes: @row_source_host.row_acquisition_execution_capacity(
      acquisition,
    ) +
    128L +
    2L +
    5L,
  }).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
  let scope = @publication_host.begin_client_model_read_scope(
    compiled, definition, plan, ledger, bootstrap, 3, 1, 0,
  ).unwrap()
  let verify_hook : Ref[(() -> Unit)?] = Ref(None)
  let run = start_client_original_row_acquisition(
    scope,
    compiled,
    definition,
    plan,
    prepared,
    acquisition,
    "original-captured-prefix",
    _ => {
      if verify_hook.val is Some(hook) {
        // A one-shot test hook exercises synchronous reentry in the original
        // verifier, without changing its transport acknowledgement meaning.
        verify_hook.val = None
        hook()
      }
      true
    },
    page.length().to_int64(),
    128L,
  ).unwrap()
  @row_source_host.begin_row_run(run, 128, 2, 2).unwrap()
  assert_eq(@row_source_host.accept_row_run_page(run, page).unwrap(), 2)
  @row_source_host.finish_row_run(run).unwrap()
  @row_source_host.begin_row_capture(run).unwrap()
  let mut completed = false
  for _ in 0..<10000 {
    if @row_source_host.advance_row_capture(run, 7).unwrap().0 {
      completed = true
      break
    }
  }
  assert_true(completed)
  let capture = @row_source_host.capture_row_run(run).unwrap()
  {
    compiled,
    definition,
    plan,
    scope,
    ledger,
    bootstrap,
    run,
    capture,
    verify_hook,
  }
}

///|
fn original_captured_prefix_close(
  value : OriginalCapturedPrefixFixture,
) -> Unit raise {
  @row_source_host.close_accounted_row_run(value.run).unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      value.scope,
      value.compiled,
      value.definition,
      value.plan,
      true,
    ).unwrap(),
  )
  assert_false(@resources.capacity_reservation_open(value.bootstrap))
  assert_eq(@resources.ledger_usage(value.ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(value.ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(value.ledger).reserved_execution_bytes, 0L)
}

///|
test "borrowed Row requirement keeps its exact live allocation beside a same Run child" {
  let value = original_borrowed_row_fixture()
  let original = @row_source_host.row_capture_original_prefix_requirement(
    value.capture,
    value.ledger,
  ).unwrap()
  let sibling = @resources.reserve_attempt(value.ledger, 0L, 0L, 0L).unwrap()
  let before = @resources.ledger_usage(value.ledger)
  assert_true(
    @row_source_host.row_capture_original_prefix_requirement(
      value.capture,
      value.ledger,
    )
    is None,
  )
  let borrowed = @row_source_host.row_capture_original_borrowed_requirement(
    value.capture,
    value.ledger,
  ).unwrap()
  assert_true(physical_equal(borrowed, original))
  assert_eq(@resources.ledger_usage(value.ledger), before)
  @resources.settle_reservation(value.ledger, sibling).unwrap()
  original_captured_prefix_close(value)
  assert_true(
    @row_source_host.row_capture_original_borrowed_requirement(
      value.capture,
      value.ledger,
    )
    is None,
  )
}

///|
test "borrowed Row requirement refuses foreign Ledger and current callback cleanup" {
  let value = original_borrowed_row_fixture()
  let other = original_borrowed_row_fixture()
  assert_true(
    @row_source_host.row_capture_original_borrowed_requirement(
      value.capture,
      other.ledger,
    )
    is None,
  )
  value.verify_hook.val = Some(fn() {
    @row_source_host.close_row_run(value.run)
  })
  assert_true(
    @row_source_host.row_capture_original_borrowed_requirement(
      value.capture,
      value.ledger,
    )
    is None,
  )
  original_captured_prefix_close(value)
  original_captured_prefix_close(other)
}
