///|
fn original_preparation_test_start(
  calls : Ref[Int32],
  limits~ : Limits = standard_limits(),
  provider~ : @model.ModelProvider = original_funded_start_provider(calls),
) -> Execution {
  let prepared = fixture_prepared(
    source=infer_fixture_program.replace(
      old="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"}]",
      new="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"},{\"id\":\"b\",\"text\":\"hello\"}]",
    ),
  )
  let (occurrence, prefix) = original_composed_test_input(prepared)
  let plan = fixture_checked_model_plan(occurrence, attempts=2)
  let compiled = @publication_host.with_client_infer_result_policy(
    original_input_capacity_compiled(prepared, plan),
    invocation_fixture_policy_cid(),
    invocation_fixture_policy_wire,
    16384,
    1024,
    20,
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "infer-scope", "infer-run", "2026-10-02T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let active = start_composed(
    occurrence,
    plan,
    prefix,
    fixture_checked_model_input(prepared, occurrence, limits),
    provider,
    limits,
  ).unwrap()
  // Build the checked Run before issuing its original Read.
  bind_run(active, compiled, definition).unwrap()
  active
}

///|
// Independent synthetic grants test the original caller and custody, not a
// physical byte census, adopted normal profile or durable Store authentication.
fn original_preparation_test_read(
  active : Execution,
  ledger_limits~ : @resources.LedgerLimits = active.limits.model.ledger,
  reservation_slots~ : Int32 = 5,
  spent_planning~ : Bool = false,
  quantities~ : @resources.QuantityAmounts? = None,
  holding_slots~ : Int32 = 2,
) -> (@resources.Ledger, @publication_host.ClientModelReadPreparation) {
  let { compiled, definition, } = active.run_binding.unwrap()
  let ledger = @resources.create_ledger(ledger_limits).unwrap()
  if quantities is Some(amounts) {
    @resources.configure_quantities(ledger, amounts).unwrap()
  }
  let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
  let scope = @publication_host.begin_client_model_read_scope(
    compiled,
    definition,
    active.plan.unwrap(),
    ledger,
    bootstrap,
    reservation_slots,
    holding_slots,
    0,
  ).unwrap()
  // Admit the original cumulative spend in its descriptor, not by mutating
  // the authenticated read snapshot after it has already been issued.
  if spent_planning {
    @resources.charge_planning(ledger, ledger_limits.planning_work).unwrap()
  }
  (ledger, @publication_host.prepare_client_model_read(scope, 7L, 5L).unwrap())
}

///|
fn enter_original_preparation_fixture(
  active : Execution,
  read : @publication_host.ClientModelReadPreparation,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Result[@publication_host.ClientModelReadConsumer, Issue] {
  let { compiled, definition, } = active.run_binding.unwrap()
  let plan = active.plan.unwrap()
  let consumer = match
    @publication_host.claim_client_model_read_preparation(
      read, compiled, definition, plan, 7L, 5L,
    ) {
    Ok(value) => value
    Err(issue) => return Err(OriginalCapacity(@publication_host.Read(issue)))
  }
  enter_original_model_preparation(
    active.occurrence,
    compiled,
    definition,
    plan,
    consumer,
    7L,
    5L,
    retained_bytes,
    execution_bytes,
  ).map(_ => {
    retain_original_model_preparation(
      active, compiled, definition, consumer, retained_bytes, execution_bytes,
    )
    consumer
  })
}

///|
fn original_preparation_test_release(
  ledger : @resources.Ledger,
  read : @publication_host.ClientModelReadPreparation,
) -> Unit raise {
  @publication_host.settle_client_model_read(read, true).unwrap()
  assert_true(
    @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
  )
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
}

///|
test "original preparation actual Identity keeps same Ledger and Model owns used seal cleanup" {
  let calls = Ref(0)
  let active = original_preparation_test_start(calls)
  let (ledger, read) = original_preparation_test_read(
    active,
    spent_planning=true,
  )
  let quantities = @resources.quantity_usage(ledger)
  enter_original_preparation_fixture(active, read, 100L, 5L).unwrap() |> ignore
  while active.model is None {
    guard advance(active, 1).unwrap() is Continue(..) else {
      abort("normal prefix and Identity must reach original Model startup")
    }
  }
  assert_eq(calls.val, 0)
  assert_true(active.call_scope is Some(_))
  assert_true(active.original_preparation.unwrap().startup is Some(_))
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 110L)
  assert_eq(@resources.quantity_usage(ledger), quantities)
  let model = active.model.unwrap()
  assert_eq(
    @model.model_execution_resource_usage(model),
    @resources.ledger_usage(ledger),
  )
  let terminal = fixture_finish(active, initial_work=active.work)
  if terminal is Failed(Model(issue), ..) {
    assert_eq(Some(issue), None)
  }
  assert_true(terminal is Complete(_, ..))
  assert_eq(calls.val, 2)
  assert_eq(
    @resources.ledger_usage(ledger).planning_work,
    active.limits.model.ledger.planning_work,
  )
  let output_use = acquire_output(active).unwrap()
  assert_false(cleanup(active).unwrap())
  // The original read and attempts keep their previous exact charge. The
  // same census now also holds one proof reservation through the output use.
  let retained = @resources.ledger_usage(ledger)
  let task = @environment.model_execution_task(
    @publication_host.client_infer_plan_graph_execution_contract(
      active.plan.unwrap(),
    ),
  )
  let (proof_upper, _) = @model.durable_model_attempt_proof_bounds(task, 2).unwrap()
  assert_true(retained.reserved_retention_bytes > 133182L)
  assert_true(retained.reserved_retention_bytes <= 133182L + proof_upper)
  assert_eq(retained.live_reservations, 6)
  assert_true(release_output(output_use))
  assert_true(cleanup(active).unwrap())
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 10L)
  let after = @resources.ledger_usage(ledger)
  assert_true(cleanup(active).unwrap())
  assert_eq(@resources.ledger_usage(ledger), after)
  assert_eq(calls.val, 2)
  original_preparation_test_release(ledger, read)
}

///|
test "original preparation refused start retains unused seal until exact input cleanup" {
  let calls = Ref(0)
  // Issue the seal, then refuse the async provider without physical admission.
  let provider = @model.install_async_model_provider("models/fixture").unwrap()
  let active = original_preparation_test_start(calls, provider~)
  let (ledger, read) = original_preparation_test_read(active)
  enter_original_preparation_fixture(active, read, 100L, 5L).unwrap() |> ignore
  while active.rows is None {
    guard advance(active, 1).unwrap() is Continue(..) else {
      abort("the actual prefix must prepare original rows")
    }
  }
  let rows = active.rows.unwrap()
  let input_use = @relation.acquire_prepared_infer_rows(rows).unwrap()
  assert_true(
    fixture_finish(active, initial_work=active.work)
    is Failed(Model(@model.InvalidProvider), ..),
  )
  assert_eq(calls.val, 0)
  assert_true(active.model is None)
  let preparation = active.original_preparation.unwrap()
  let seal = preparation.startup.unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 110L)
  assert_false(@model.cleanup_original_model_startup(seal).unwrap())
  assert_false(cleanup(active).unwrap())
  assert_true(physical_equal(active.original_preparation.unwrap(), preparation))
  assert_true(physical_equal(preparation.startup.unwrap(), seal))
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 110L)
  assert_true(@relation.release_prepared_infer_rows_use(input_use))
  assert_true(cleanup(active).unwrap())
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 10L)
  assert_true(@model.cleanup_original_model_startup(seal).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 10L)
  assert_eq(calls.val, 0)
  original_preparation_test_release(ledger, read)
}

///|
test "original preparation grant refusal preserves original read without an escaped seal" {
  let calls = Ref(0)
  let active = original_preparation_test_start(calls)
  let (ledger, read) = original_preparation_test_read(active)
  let before = @resources.ledger_usage(ledger)
  // The component admits this purpose, but the original Read cannot fund it.
  let ceiling = active.limits.model.ledger.retained_bytes
  let consumer = enter_original_preparation_fixture(
    active,
    read,
    ceiling - 9L,
    5L,
  ).unwrap()
  assert_true(
    fixture_finish(active)
    is Failed(
      OriginalCapacity(
        @publication_host.Read(
          @publication_host.Resource(
            @resources.Resource(@resources.RetentionLimit),
          ),
        ),
      ),
      ..
    ),
  )
  assert_true(active.original_preparation.unwrap().startup is None)
  assert_eq(@resources.ledger_usage(ledger), before)
  let bound = active.run_binding.unwrap()
  assert_true(
    @publication_host.client_model_read_consumer_available(
      consumer,
      bound.compiled,
      bound.definition,
      active.plan.unwrap(),
      7L,
      5L,
    ),
  )
  assert_eq(calls.val, 0)
  assert_true(cleanup(active).unwrap())
  original_preparation_test_release(ledger, read)
}

///|
test "original preparation rejects foreign and repeated binding before any handoff" {
  let calls = Ref(0)
  let active = original_preparation_test_start(calls)
  let other = original_preparation_test_start(calls)
  let (ledger, read) = original_preparation_test_read(other)
  let before = @resources.ledger_usage(ledger)
  assert_true(
    enter_original_preparation_fixture(active, read, 100L, 5L)
    is Err(OriginalCapacity(_)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  let consumer = enter_original_preparation_fixture(other, read, 100L, 5L).unwrap()
  assert_true(
    enter_original_preparation_fixture(other, read, 100L, 5L)
    is Err(
      OriginalCapacity(
        @publication_host.Read(
          @publication_host.Resource(@resources.SpentClaim),
        ),
      ),
    ),
  )
  assert_true(
    physical_equal(other.original_preparation.unwrap().consumer, consumer),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(cancel(other))
  assert_true(fixture_finish(other) is Stopped(..))
  assert_true(cleanup(other).unwrap())
  assert_true(cancel(active))
  assert_true(fixture_finish(active) is Stopped(..))
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 0)
  original_preparation_test_release(ledger, read)
}

///|
test "original preparation exhausted token inventory refuses before send and retains cleanup" {
  let calls = Ref(0)
  let active = original_preparation_test_start(calls)
  // Two records hold read and seal, leaving no record for a physical attempt.
  // Keep this independent refusal: spare bytes do not create inventory slots.
  let (ledger, read) = original_preparation_test_read(
    active,
    reservation_slots=2,
  )
  enter_original_preparation_fixture(active, read, 100L, 5L).unwrap() |> ignore
  assert_true(
    fixture_finish(active)
    is Failed(Model(@model.Ledger(@resources.RetentionLimit)), ..),
  )
  assert_eq(calls.val, 0)
  assert_true(active.model is Some(_))
  let seal = active.original_preparation.unwrap().startup.unwrap()
  assert_false(@model.cleanup_original_model_startup(seal).unwrap())
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 110L)
  assert_true(cleanup(active).unwrap())
  assert_true(@model.cleanup_original_model_startup(seal).unwrap())
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 10L)
  original_preparation_test_release(ledger, read)
}

///|
test "original proof retention one byte short refuses before any Entry or send" {
  let base = standard_limits()
  let calls = Ref(0)
  let prepare = retained => {
    let limits = {
      ..base,
      model: {
        ..base.model,
        ledger: { ..base.model.ledger, retained_bytes: retained, },
      },
    }
    let active = original_preparation_test_start(calls, limits~)
    let (ledger, read) = original_preparation_test_read(active)
    require_model_call_entry(active).unwrap()
    enter_original_preparation_fixture(active, read, 100L, 5L).unwrap()
    |> ignore
    (active, ledger, read)
  }
  let (original, ledger, read) = prepare(base.model.ledger.retained_bytes)
  assert_true(fixture_finish(original) is Waiting(..))
  let usage = @resources.ledger_usage(ledger)
  let needed = usage.held_bytes + usage.reserved_retention_bytes
  assert_true(cancel(original))
  assert_true(
    fixture_finish(original, initial_work=original.work) is Stopped(..),
  )
  assert_true(cleanup(original).unwrap())
  original_preparation_test_release(ledger, read)
  for missing in [0L, 1L] {
    let (active, ledger, read) = prepare(needed - missing)
    let outcome = fixture_finish(active)
    if missing == 0L {
      assert_true(outcome is Waiting(..))
      assert_true(cancel(active))
      assert_true(
        fixture_finish(active, initial_work=active.work) is Stopped(..),
      )
    } else {
      assert_true(
        outcome is Failed(Model(@model.Ledger(@resources.RetentionLimit)), ..),
      )
    }
    assert_eq(
      @model.stopped_model_attempt_count(active.model.unwrap()),
      Some(0),
    )
    assert_eq(calls.val, 0)
    assert_eq(@resources.ledger_usage(ledger).attempts, 0)
    assert_true(cleanup(active).unwrap())
    original_preparation_test_release(ledger, read)
  }
}

///|
test "original preparation keeps all prepared rows for full and partial false masks" {
  for mask in [[false, false], [true, false]] {
    let calls = Ref(0)
    let active = original_preparation_test_start(calls)
    let (ledger, read) = original_preparation_test_read(active)
    active.durable_calls = true
    active.model_send_mask = Some(mask)
    enter_original_preparation_fixture(active, read, 100L, 5L).unwrap()
    |> ignore
    while active.model is None {
      guard advance(active, 1).unwrap() is Continue(..) else {
        abort("all admitted rows must reach original startup before a send")
      }
    }
    assert_eq(@relation.prepared_infer_rows_count(active.rows.unwrap()), 2)
    assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 110L)
    assert_true(cancel(active))
    assert_true(fixture_finish(active, initial_work=active.work) is Stopped(..))
    assert_eq(calls.val, 0)
    assert_true(cleanup(active).unwrap())
    assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 10L)
    original_preparation_test_release(ledger, read)
  }
}
