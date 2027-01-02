///|
fn original_model_read_custody_fixture() -> (
  ClientModelReadScope,
  ClientCompiledRun,
  @publication.PublicationContract,
  ClientInferPlanGraph,
  @resources.Ledger,
) {
  let (compiled, definition, plan) = client_model_read_test_run("original-read")
  let ledger = @resources.create_ledger({
    planning_work: 3,
    attempts: 2,
    holdings: 1,
    transfer_bytes: 0L,
    retained_bytes: 20L,
    execution_bytes: 12L,
  }).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
  let scope = begin_client_model_read_scope(
    compiled, definition, plan, ledger, bootstrap, 3, 1, 0,
  ).unwrap()
  (scope, compiled, definition, plan, ledger)
}

///|
test "original Model read binds the nominal Program Run and checked Model coordinates" {
  let (scope, compiled, definition, plan, ledger) = original_model_read_custody_fixture()
  let (foreign, foreign_definition, foreign_plan) = client_model_read_test_run(
    "foreign-read",
  )
  let original = plan.occurrence
  let (task, stage, step) = client_infer_occurrence_coordinates(original)
  assert_eq(
    @strategy.graph_stage_operation_task(original.owner.graph, stage, step),
    Some(task),
  )
  assert_true(
    client_infer_plan_graph_matches_occurrence(plan, original.owner, step),
  )
  assert_false(
    client_infer_plan_graph_matches_occurrence(plan, original.owner, step + 1),
  )
  assert_false(
    client_infer_plan_graph_matches_occurrence(plan, foreign_plan.owner, step),
  )
  let before = @resources.ledger_usage(ledger)
  let retained = Ref(None)
  let retain = read => retained.val = Some(read)
  for
    (run, contract, component) in [
      (foreign, definition, plan),
      (compiled, foreign_definition, plan),
      (compiled, definition, foreign_plan),
    ] {
    assert_true(
      prepare_claimed_client_model_read(
        scope, run, contract, component, 7L, 5L, retain,
      )
      is Err(ForeignRun),
    )
  }
  assert_true(retained.val is None)
  assert_eq(@resources.ledger_usage(ledger), before)
  let (read, _) = prepare_claimed_client_model_read(
    scope, compiled, definition, plan, 7L, 5L, retain,
  ).unwrap()
  assert_true(retained.val is Some(original) && physical_equal(original, read))
  settle_client_model_read_checked(read, compiled, definition, plan, true).unwrap()
  assert_true(
    finish_client_model_read_scope(scope, compiled, definition, plan, true).unwrap(),
  )
}

///|
test "original Model read refuses a second descriptor or a closed scope before funding" {
  let (scope, compiled, definition, plan, ledger) = original_model_read_custody_fixture()
  let read = prepare_client_model_read(scope, 7L, 5L).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    prepare_client_model_read(scope, 7L, 5L)
    is Err(Resource(@resources.SpentClaim)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  settle_client_model_read_checked(read, compiled, definition, plan, true).unwrap()
  assert_true(
    finish_client_model_read_scope(scope, compiled, definition, plan, true).unwrap(),
  )
  assert_true(
    prepare_client_model_read(scope, 7L, 5L)
    is Err(Resource(@resources.IncompleteInventory)),
  )
}

///|
test "original Model read keeps failed child cleanup and never reissues the issued read" {
  let (scope, compiled, definition, plan, ledger) = original_model_read_custody_fixture()
  let (read, _) = prepare_claimed_client_model_read(
    scope,
    compiled,
    definition,
    plan,
    7L,
    5L,
    _ => (),
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    settle_client_model_read_checked(read, compiled, definition, plan, false)
    is Err(Resource(@resources.CleanupPending)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(
    prepare_client_model_read(scope, 7L, 5L)
    is Err(Resource(@resources.SpentClaim)),
  )
  settle_client_model_read_checked(read, compiled, definition, plan, true).unwrap()
  let returned = @resources.ledger_usage(ledger)
  assert_eq((returned.attempts, returned.reserved_attempts), (0, 0))
  assert_true(
    prepare_client_model_read(scope, 7L, 5L)
    is Err(Resource(@resources.SpentClaim)),
  )
  assert_eq(@resources.ledger_usage(ledger), returned)
  assert_true(
    finish_client_model_read_scope(scope, compiled, definition, plan, true).unwrap(),
  )
}

///|
test "original Model scope remains retryable after an exact one-byte attempt refusal" {
  let (scope, compiled, definition, plan, ledger) = original_model_read_custody_fixture()
  let before = @resources.ledger_usage(ledger)
  let limits = @resources.ledger_limits(ledger)
  let retained = limits.retained_bytes -
    before.reserved_retention_bytes -
    before.held_bytes
  let execution = limits.execution_bytes - before.reserved_execution_bytes
  assert_true(retained > 0L && execution > 0L)
  assert_true(
    @resources.reserve_attempt(ledger, 0L, retained + 1L, execution)
    is Err(@resources.RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  let (read, _) = prepare_claimed_client_model_read(
    scope,
    compiled,
    definition,
    plan,
    retained,
    execution,
    _ => (),
  ).unwrap()
  let started = @resources.ledger_usage(ledger)
  assert_eq(started.reserved_retention_bytes, limits.retained_bytes)
  assert_eq(started.reserved_execution_bytes, limits.execution_bytes)
  settle_client_model_read_checked(read, compiled, definition, plan, true).unwrap()
  assert_true(
    finish_client_model_read_scope(scope, compiled, definition, plan, true).unwrap(),
  )
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}
