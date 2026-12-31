///|
// Actual Common Mock/Task/Run/consumer owners with explicit synthetic physical
// and Account fixtures. No installed recipe, public Allow or real Provider is
// supplied. The same larger Ledger also retains an independent live sibling.
fn shared_mock_test_parent() -> @resources.LedgerLimits {
  let base = standard_limits().model.ledger
  {
    planning_work: 10100,
    attempts: 5,
    holdings: 101,
    transfer_bytes: 134072L,
    retained_bytes: base.retained_bytes + 1000L,
    execution_bytes: base.execution_bytes + 1000L,
  }
}

///|
fn shared_mock_test_finish(
  active : Execution,
  installation : @model.ModelMockInstallation,
  profile : @environment.ModelMockProfile,
  read : @publication_host.ClientModelReadPreparation,
  ledger : @resources.Ledger,
  sibling : @resources.CapacityReservation,
) -> Unit raise {
  assert_true(cleanup(active).unwrap())
  assert_eq(@model.retire_original_model_mock(installation), Ok(true))
  assert_true(@environment.retire_model_mock_profile(profile))
  @publication_host.settle_client_model_read(read, true).unwrap()
  assert_true(@resources.capacity_reservation_open(sibling))
  assert_true(
    @resources.finish_original_ledger_inventory(ledger, true) is Ok(false),
  )
  @resources.settle_capacity(ledger, sibling).unwrap()
  assert_true(
    @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
  )
  let returned = @resources.ledger_usage(ledger)
  assert_eq(returned.live_reservations, 0)
  assert_eq(returned.held_bytes, 0L)
  assert_eq(returned.reserved_retention_bytes, 0L)
  assert_eq(returned.reserved_execution_bytes, 0L)
}

///|
test "shared original Mock keeps the same larger Run Ledger and typed result without retiring a sibling" {
  let calls = Ref(0)
  let sibling : Ref[@resources.CapacityReservation?] = Ref(None)
  let (active, installation, profile, read, ledger, _, _) = original_mock_fixture(
    calls,
    shared_parent=Some(shared_mock_test_parent()),
    shared_sibling=Some(sibling),
  )
  assert_eq(@resources.ledger_usage(ledger).planning_work, 17)
  let work = match fixture_finish(active, initial_work=active.work) {
    Settling(_, work~) => work
    _ => abort("the original Mock must retain its one original settlement")
  }
  assert_eq(calls.val, 1)
  assert_true(
    @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
  )
  assert_true(fixture_finish(active, initial_work=work) is Complete(_, ..))
  let saved = capture(active).unwrap()
  assert_eq(saved.captures.length(), 1)
  assert_eq(saved.captures[0].provider_id, "mock")
  assert_true(
    saved.captures[0].value.value is @admitted.Object(fields) &&
    @admitted.element_at(fields, 1) is Some(("risk", @admitted.Text("low"))),
  )
  assert_true(@resources.capacity_reservation_open(sibling.val.unwrap()))
  shared_mock_test_finish(
    active,
    installation,
    profile,
    read,
    ledger,
    sibling.val.unwrap(),
  )
}

///|
test "shared original Mock retains its wire ceiling without physical transfer uncertainty" {
  let calls = Ref(0)
  let sibling : Ref[@resources.CapacityReservation?] = Ref(None)
  // Canonical {"text":"…"} has a fixed 11-byte envelope. Each x is one byte.
  let input_at_ceiling = infer_fixture_program.replace(
    old="\"text\":\"hello\"",
    new="\"text\":\"" + "x".repeat(989) + "\"",
  )
  // The transfer ledger is one byte below the previous request + response
  // reservation. The installed Mock has no physical transport to reserve.
  let purpose = {
    ..standard_limits().model.ledger,
    attempts: 4,
    transfer_bytes: 66535L,
  }
  let (active, installation, profile, read, ledger, _, _) = original_mock_fixture(
    calls,
    document=input_at_ceiling,
    shared_parent=Some(shared_mock_test_parent()),
    shared_sibling=Some(sibling),
    purpose_ledger=Some(purpose),
  )
  assert_eq(active.limits.model.max_request_bytes, 1000L)
  assert_eq(active.limits.model.max_response_bytes, 65536L)
  assert_eq(
    @model.model_execution_prepared_request_bytes(active.model.unwrap(), 0),
    Some(1000L),
  )
  let work = match fixture_finish(active, initial_work=active.work) {
    Settling(_, work~) => work
    _ => abort("the original Mock must retain its original settlement")
  }
  assert_eq(calls.val, 1)
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).uncertain_transfer_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_transfer_bytes, 0L)
  assert_true(
    @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
  )
  assert_true(fixture_finish(active, initial_work=work) is Complete(_, ..))
  shared_mock_test_finish(
    active,
    installation,
    profile,
    read,
    ledger,
    sibling.val.unwrap(),
  )
  assert_eq(@resources.ledger_usage(ledger).uncertain_transfer_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_transfer_bytes, 0L)

  let input_above_ceiling = infer_fixture_program.replace(
    old="\"text\":\"hello\"",
    new="\"text\":\"" + "x".repeat(990) + "\"",
  )
  let short_calls = Ref(0)
  let (short, short_installation, short_profile, short_read, short_ledger, _, _) = original_mock_fixture(
    short_calls,
    document=input_above_ceiling,
    shared_parent=Some(shared_mock_test_parent()),
    shared_sibling=Some(sibling),
    purpose_ledger=Some(purpose),
    expected_prefix_issue=Some(issue => issue is @model.RequestLimit),
  )
  assert_eq(short_calls.val, 0)
  assert_eq(@resources.ledger_usage(short_ledger).attempts, 0)
  assert_eq(@resources.ledger_usage(short_ledger).reserved_transfer_bytes, 0L)
  assert_true(short.phase is Terminal)
  assert_true(capture(short) is None)
  shared_mock_test_finish(
    short,
    short_installation,
    short_profile,
    short_read,
    short_ledger,
    sibling.val.unwrap(),
  )
}

///|
test "shared original Mock preserves Unknown entry without inventing physical transfer" {
  let calls = Ref(0)
  let sibling : Ref[@resources.CapacityReservation?] = Ref(None)
  let (active, installation, profile, read, ledger, _, _) = original_mock_fixture(
    calls,
    entry_unknown=true,
    shared_parent=Some(shared_mock_test_parent()),
    shared_sibling=Some(sibling),
  )
  assert_true(
    fixture_finish(active, initial_work=active.work)
    is Failed(Model(@model.UnknownCalls), ..),
  )
  assert_true(@model.model_execution_unknown_calls(active.model.unwrap()))
  assert_true(capture(active) is None)
  assert_eq(calls.val, 0)
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).uncertain_transfer_bytes, 0L)
  assert_true(advance(active, 1) is Err(InvalidAdvance))
  shared_mock_test_finish(
    active,
    installation,
    profile,
    read,
    ledger,
    sibling.val.unwrap(),
  )
  assert_eq(calls.val, 0)
  assert_eq(@resources.ledger_usage(ledger).uncertain_transfer_bytes, 0L)
}

///|
test "shared original Mock preserves Model attempts and retention caps despite larger Run capacity" {
  let base = standard_limits().model.ledger
  for
    (purpose, issue) in [
      (
        { ..base, attempts: 0, transfer_bytes: 133072L, },
        @resources.AttemptLimit,
      ),
      (
        { ..base, attempts: 4, transfer_bytes: 133072L, retained_bytes: 100L, },
        @resources.RetentionLimit,
      ),
    ] {
    let calls = Ref(0)
    let sibling : Ref[@resources.CapacityReservation?] = Ref(None)
    let (active, installation, profile, read, ledger, _, _) = original_mock_fixture(
      calls,
      shared_parent=Some(shared_mock_test_parent()),
      shared_sibling=Some(sibling),
      purpose_ledger=Some(purpose),
      expected_prefix_issue=Some(failure => {
        failure is @model.Ledger(ledger_issue) && ledger_issue == issue
      }),
    )
    assert_eq(calls.val, 0)
    assert_eq(@resources.ledger_usage(ledger).attempts, 0)
    assert_true(active.phase is Terminal)
    assert_eq(@resources.ledger_usage(ledger).planning_work, 17)
    shared_mock_test_finish(
      active,
      installation,
      profile,
      read,
      ledger,
      sibling.val.unwrap(),
    )
  }
}

///|
test "shared original Mock publication keeps parent live bytes and its own planning cap on the same Run" {
  let parent = shared_mock_test_parent()
  let base = standard_limits().model.ledger
  let old_purpose = {
    ..base,
    planning_work: 1,
    attempts: 4,
    transfer_bytes: 133072L,
    retained_bytes: 300000L,
    execution_bytes: 6L,
  }
  let calls = Ref(0)
  let sibling : Ref[@resources.CapacityReservation?] = Ref(None)
  let (short, short_installation, short_profile, short_read, short_ledger, _, _) = original_mock_fixture(
    calls,
    shared_parent=Some(parent),
    shared_sibling=Some(sibling),
    purpose_ledger=Some(old_purpose),
    expected_prefix_issue=Some(issue => {
      issue is @model.Ledger(@resources.ExecutionLimit)
    }),
  )
  // Mandatory proof construction exceeds the old 6 B component ceiling
  // before any Entry or invocation, even with spare capacity on the Run.
  assert_true(short.phase is Terminal)
  assert_true(prepared_call_set(short) is None)
  assert_true(call_settlement(short) is None)
  assert_eq(@model.stopped_model_attempt_count(short.model.unwrap()), Some(0))
  assert_eq(@resources.ledger_usage(short_ledger).attempts, 0)
  assert_eq(calls.val, 0)
  let task = @environment.model_execution_task(
    @publication_host.client_infer_plan_graph_execution_contract(
      short.plan.unwrap(),
    ),
  )
  let (proof_retained, proof_execution) = @model.durable_model_attempt_proof_bounds(
    task, 1,
  ).unwrap()
  shared_mock_test_finish(
    short,
    short_installation,
    short_profile,
    short_read,
    short_ledger,
    sibling.val.unwrap(),
  )

  // The same one-call Task keeps the original Model startup and adds only
  // the common proof quote to its synthetic execution ceiling.
  let purpose = { ..old_purpose, execution_bytes: 5L + proof_execution, }
  let (active, installation, profile, read, ledger, _, _) = original_mock_fixture(
    calls,
    shared_parent=Some(parent),
    shared_sibling=Some(sibling),
    purpose_ledger=Some(purpose),
  )
  let funded_task = @environment.model_execution_task(
    @publication_host.client_infer_plan_graph_execution_contract(
      active.plan.unwrap(),
    ),
  )
  assert_eq(
    @environment.model_task_identity(funded_task),
    @environment.model_task_identity(task),
  )
  let work = match fixture_finish(active, initial_work=active.work) {
    Settling(_, work~) => work
    _ => abort("the original Mock must await its original settlement")
  }
  assert_true(
    @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
  )
  assert_true(fixture_finish(active, initial_work=work) is Complete(_, ..))
  assert_eq(calls.val, 1)
  let model = active.model.unwrap()
  let scope = active.call_scope.unwrap()
  // The original 148586 R / 22 E comprise the Model attempt, startup, Read,
  // bootstrap and sibling. The added live capacity belongs to one proof.
  let model_usage = @resources.ledger_usage(ledger)
  let live_proof_retained = model_usage.reserved_retention_bytes - 148586L
  let live_proof_execution = model_usage.reserved_execution_bytes - 22L
  assert_true(live_proof_retained > 0L && live_proof_retained <= proof_retained)
  assert_true(
    live_proof_execution > 0L && live_proof_execution <= proof_execution,
  )
  assert_eq(model_usage.held_bytes, 0L)
  // Fill exactly the independent parent's remaining capacity, including the
  // publication carrier, and keep the Model component's planning cap of 1.
  let carrier = @model.original_model_publication_payload_extent(0L).unwrap()
  let retained = parent.retained_bytes -
    model_usage.reserved_retention_bytes -
    carrier
  let workspace = parent.execution_bytes -
    model_usage.reserved_execution_bytes -
    carrier
  assert_true(retained > purpose.retained_bytes)
  assert_true(workspace > purpose.execution_bytes)
  let grant = @model.reserve_original_model_publication_capacity(
    model, scope, retained, workspace,
  ).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_eq(before.reserved_retention_bytes, parent.retained_bytes)
  assert_eq(before.reserved_execution_bytes, parent.execution_bytes)
  assert_true(
    @model.reserve_original_model_publication_capacity(model, scope, 1L, 0L)
    is Err(@model.Ledger(@resources.RetentionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  @model.charge_original_model_observation_step(grant).unwrap()
  assert_true(
    @model.charge_original_model_observation_step(grant)
    is Err(@model.Ledger(@resources.PlanningLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger).planning_work, 18)
  assert_true(@resources.capacity_reservation_open(sibling.val.unwrap()))
  assert_true(
    @model.release_original_model_publication_capacity(grant).unwrap(),
  )
  assert_false(
    @model.original_model_publication_capacity_current(grant, model, scope),
  )
  let before = @resources.ledger_usage(ledger)
  assert_eq(
    before.reserved_retention_bytes,
    model_usage.reserved_retention_bytes,
  )
  assert_eq(
    before.reserved_execution_bytes,
    model_usage.reserved_execution_bytes,
  )
  assert_eq(before.live_reservations, model_usage.live_reservations)
  assert_true(
    @model.reserve_original_model_publication_capacity(
      model,
      scope,
      1L,
      workspace + 1L,
    )
    is Err(@model.Ledger(@resources.ExecutionLimit)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  let next = @model.reserve_original_model_publication_capacity(
    model, scope, 1L, workspace,
  ).unwrap()
  assert_true(@model.release_original_model_publication_capacity(next).unwrap())
  assert_eq(@resources.ledger_usage(ledger), before)
  shared_mock_test_finish(
    active,
    installation,
    profile,
    read,
    ledger,
    sibling.val.unwrap(),
  )
}

///|
test "original Mock never erases another entered attempt's uncertain wire history" {
  let calls = Ref(0)
  let sibling : Ref[@resources.CapacityReservation?] = Ref(None)
  let (active, installation, profile, read, ledger, _, _) = original_mock_fixture(
    calls,
    shared_parent=Some(shared_mock_test_parent()),
    shared_sibling=Some(sibling),
  )
  // A distinct original reservation models prior Host responsibility on this
  // shared Run. Settling its capacity must not refund uncertain sent history.
  let prior = @resources.reserve_attempt(ledger, 1L, 0L, 0L).unwrap()
  @resources.mark_transfer_uncertain(ledger, prior, 1L).unwrap()
  @resources.settle_reservation(ledger, prior).unwrap()
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  assert_eq(@resources.ledger_usage(ledger).uncertain_transfer_bytes, 1L)
  let work = match fixture_finish(active, initial_work=active.work) {
    Settling(_, work~) => work
    _ => abort("the original Mock must retain its settlement")
  }
  assert_eq(calls.val, 1)
  assert_eq(@resources.ledger_usage(ledger).attempts, 2)
  assert_eq(@resources.ledger_usage(ledger).uncertain_transfer_bytes, 1L)
  assert_true(
    @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
  )
  assert_true(fixture_finish(active, initial_work=work) is Complete(_, ..))
  assert_eq(@resources.ledger_usage(ledger).attempts, 2)
  assert_eq(calls.val, 1)
  shared_mock_test_finish(
    active,
    installation,
    profile,
    read,
    ledger,
    sibling.val.unwrap(),
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 2)
  assert_eq(@resources.ledger_usage(ledger).uncertain_transfer_bytes, 1L)
}
