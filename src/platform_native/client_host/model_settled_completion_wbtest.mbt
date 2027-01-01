///|
test "a cold settled-only observer authenticates the original empty Model scope without a slot" {
  let name = "cold-empty-model-recovery-anchor"
  let scope_cid = "sha256:" + "a".repeat(64)
  let original = @host.client_model_captured_input_receipt(
    "original-run",
    "sha256:" + "b".repeat(64),
    b"original empty File input",
  )
  let marker = empty_model_scope_completion_key(original, scope_cid)
  let attempt_reads = Ref(0)
  let empty : NativeModelRecoveryInventory = {
    inventory: @model.model_call_recovery_inventory(0, None, _ => {
      attempt_reads.val += 1
      Err(ForeignOriginal)
    }).unwrap(),
    slots: [],
  }
  let database = epoch_test_database(name)
  initialize_native_client_run_journal(database).unwrap()
  let marker_body = @utf8.encode(original.cid)
  assert_eq(
    database.insert(marker.namespace_name, marker.key, marker_body).unwrap(),
    0L,
  )
  database.close_checked().unwrap()

  let reopened = epoch_test_database(name)
  let fund = (_, _, _) => true
  let observe = (receipt, scope, allow_empty) => {
    require_model_recovery_anchor(
      empty,
      receipt,
      scope,
      allow_empty,
      (bucket, key, limit) => reopened.read_with_body_limit(bucket, key, limit),
      fund,
    )
  }
  observe(original, scope_cid, true).unwrap()
  assert_true(observe(original, scope_cid, false) is Err(CustodyLost))
  assert_true(
    observe(original, "sha256:" + "c".repeat(64), true) is Err(CustodyLost),
  )
  assert_true(
    observe({ ..original, cid: "sha256:" + "d".repeat(64), }, scope_cid, true)
    is Err(CustodyLost),
  )
  assert_true(
    observe(
      { ..original, run_definition_cid: "sha256:" + "e".repeat(64), },
      scope_cid,
      true,
    )
    is Err(CustodyLost),
  )
  let after = reopened.read(marker.namespace_name, marker.key).unwrap()
  assert_eq(after.body, marker_body)
  assert_eq(after.revision, 0L)
  assert_true(
    reopened.read_capacity("client_model_call_originals", scope_cid)
    is Err(@sqlite.NotFound),
  )
  assert_eq(attempt_reads.val, 0)
  reopened.close_checked().unwrap()
}

///|
fn model_replay_test_inventory(
  slots : FixedArray[NativeRecoveredModelSlot],
  reservation : (Int64, Int64)?,
) -> Result[NativeModelRecoveryInventory, @model.ModelCallEntryJournalIssue] {
  @model.model_call_recovery_inventory(slots.length(), reservation, slot => {
    Ok(
      match slots[slot] {
        Untouched => (None, 0L)
        Pending(_) => (Some(false), 7L)
        Settled(_) => (Some(true), 12L)
      },
    )
  }).map(inventory => { inventory, slots, })
}

///|
test "a checkpointless Effect may offer settled recovery without reclaiming a Compute start" {
  let (database, journal, request) = journal_start_operation_fixture(
    "checkpointless-effect-model-recovery",
  )
  defer database.close_checked().unwrap()
  let saved = journal.retained(request).unwrap().unwrap()
  let effect = { ..saved, effect_material_originals: Some("retained-packet"), }
  assert_false(effect.initial_model_completion_claimed())
  let started = {
    ..effect,
    dispatch_reserved: true,
    physical_start_claimed: true,
  }
  assert_true(started.initial_model_completion_claimed())
  assert_false(started.initial_compute_claimed())
  assert_false(
    { ..started, physical_start_claimed: false, }.initial_model_completion_claimed(),
  )
  assert_false(
    { ..started, task_materials_cid: Some("other-owner"), }.initial_model_completion_claimed(),
  )
  assert_false(
    { ..started, effect_material_originals: None, }.initial_model_completion_claimed(),
  )
  let pure = {
    ..started,
    effect_material_originals: None,
    task_materials_cid: Some("original-task"),
  }
  assert_true(pure.initial_model_completion_claimed())
  assert_true(pure.initial_compute_claimed())
  let after = journal.retained(request).unwrap().unwrap()
  assert_eq(after.revision, saved.revision)
  assert_eq(run_record_body(after).unwrap(), run_record_body(saved).unwrap())
}

///|
test "initial Model continuation needs the captured first response and an untouched suffix" {
  let attempt : NativeRecoveredModelAttempt = {
    cid: "sha256:" + "a".repeat(64),
    has_ordinal: true,
  }
  let inspect = (slots : FixedArray[NativeRecoveredModelSlot], reservation) => {
    model_replay_test_inventory(slots, reservation).map(original => {
      (
        original.has_replayable_prefix(),
        original.is_complete(),
        original.can_resume_direct_group(),
      )
    })
  }
  assert_eq(
    inspect([Settled(attempt), Untouched], Some((12L, 2L))).unwrap(),
    (true, false, true),
  )
  assert_eq(
    inspect([Settled(attempt)], Some((12L, 2L))).unwrap(),
    (false, true, true),
  )
  assert_eq(inspect([Untouched], None).unwrap(), (false, false, false))
  assert_eq(
    inspect([Settled(attempt), Pending(attempt), Untouched], Some((19L, 3L))).unwrap(),
    (true, false, false),
  )
  assert_eq(
    inspect([Pending(attempt), Untouched], Some((7L, 1L))).unwrap(),
    (false, false, false),
  )
  assert_eq(
    inspect([Settled(attempt), Pending(attempt)], Some((19L, 3L))).unwrap(),
    (false, false, false),
  )
  assert_eq(
    inspect(
      [Settled({ ..attempt, has_ordinal: false, }), Untouched],
      Some((12L, 2L)),
    ).unwrap(),
    (false, false, false),
  )
  assert_true(
    inspect([Settled(attempt), Untouched], Some((12L, 3L)))
    is Err(ForeignOriginal),
  )
}

///|
test "only explicit File replay enters a successor after its predecessor is settled" {
  let attempt : NativeRecoveredModelAttempt = {
    cid: "sha256:" + "a".repeat(64),
    has_ordinal: true,
  }
  let replay = (last : NativeRecoveredModelSlot, observe : Bool) => {
    let slots : FixedArray[NativeRecoveredModelSlot] = [Settled(attempt), last]
    let reservation = match last {
      Settled(_) => (24L, 4L)
      Pending(_) => (19L, 3L)
      Untouched => (12L, 2L)
    }
    let original = model_replay_test_inventory(slots, Some(reservation)).unwrap()
    original.can_enter_file_successor(settled_only=observe)
  }
  assert_true(replay(Settled(attempt), false))
  assert_false(replay(Settled(attempt), true))
  assert_false(replay(Untouched, false))
  assert_false(replay(Pending(attempt), false))
  let empty = model_replay_test_inventory([], None).unwrap()
  assert_true(empty.is_complete())
  assert_false(empty.can_enter_file_successor(settled_only=false))
}

///|
test "a preflight locator never turns an unentered or unanswered slot into a settlement" {
  let attempt : NativeRecoveredModelAttempt = {
    cid: "sha256:" + "a".repeat(64),
    has_ordinal: true,
  }
  let unentered = model_replay_test_inventory([Untouched], None).unwrap()
  let unanswered = model_replay_test_inventory(
    [Pending(attempt)],
    Some((7L, 1L)),
  ).unwrap()
  for original in [unentered, unanswered] {
    assert_true(original.is_unsettled_preflight())
    assert_false(original.is_complete())
    assert_false(original.can_resume_direct_group())
    assert_false(
      original.can_check_observed_recovery_anchor(
        cancelling=true,
        unsettled_preflight=true,
      ),
    )
  }
  let settled = model_replay_test_inventory([Settled(attempt)], Some((12L, 2L))).unwrap()
  assert_false(settled.is_unsettled_preflight())
  assert_true(settled.can_resume_direct_group())
  let empty = model_replay_test_inventory([], None).unwrap()
  assert_false(empty.is_unsettled_preflight())
  let overrun_prefix = model_replay_test_inventory(
    [Settled(attempt), Untouched],
    Some((12L, 2L)),
  ).unwrap()
  assert_true(
    overrun_prefix.can_check_observed_recovery_anchor(
      cancelling=true,
      unsettled_preflight=false,
    ),
  )
  assert_false(
    overrun_prefix.can_check_observed_recovery_anchor(
      cancelling=false,
      unsettled_preflight=false,
    ),
  )
}

///|
test "restored uncertainty preserves each original attempt and admits only settled additions" {
  let alpha : NativeRecoveredModelAttempt = {
    cid: "sha256:" + "a".repeat(64),
    has_ordinal: true,
  }
  let bravo = { ..alpha, cid: "sha256:" + "b".repeat(64), }
  let charlie = { ..alpha, cid: "sha256:" + "c".repeat(64), }
  let census = (slots : FixedArray[NativeRecoveredModelSlot], rows : Int64) => {
    let inventory = @model.model_call_recovery_inventory(
      slots.length(),
      Some((rows, rows)),
      slot => {
        Ok(
          match slots[slot] {
            Untouched => (None, 0L)
            Pending(_) => (Some(false), 1L)
            Settled(_) => (Some(true), 2L)
          },
        )
      },
    ).unwrap()
    NativeModelRecoveryInventory::{ inventory, slots, }
  }
  let stopped = census([Settled(alpha), Settled(bravo), Untouched], 4L)
  assert_true(stopped.stopped_overrun_prefix(Some(1)))
  assert_false(stopped.stopped_overrun_prefix(Some(0)))
  assert_false(stopped.stopped_overrun_prefix(None))
  assert_true(
    census([Settled(alpha), Untouched], 2L).stopped_overrun_prefix(Some(0)),
  )
  assert_false(
    census([Settled(alpha), Pending(bravo)], 3L).stopped_overrun_prefix(Some(1)),
  )
  assert_false(
    census([Settled({ ..alpha, has_ordinal: false, })], 2L).stopped_overrun_prefix(
      Some(0),
    ),
  )
  assert_true(census([Pending(alpha), Untouched], 1L).is_uncaptured_successor())
  assert_false(census([Settled(alpha)], 2L).is_uncaptured_successor())
  assert_false(
    census([Pending({ ..alpha, has_ordinal: false, })], 1L).is_uncaptured_successor(),
  )
  let prefix = census([Settled(alpha), Pending(bravo), Untouched], 3L)
  assert_false(prefix.is_uncaptured_successor())
  let mixed = census(
    [Settled(alpha), Pending(bravo), Settled(charlie), Untouched],
    5L,
  )
  assert_true(mixed.has_replayable_prefix())
  assert_true(mixed.inventory.unresolved)
  assert_false(mixed.stopped_overrun_prefix(Some(2)))
  assert_false(mixed.can_resume_direct_group())
  assert_true(prefix.preserves_pending_entries(prefix))
  assert_true(
    prefix.preserves_pending_entries(
      census([Settled(alpha), Pending(bravo), Settled(charlie)], 5L),
    ),
  )
  assert_false(
    prefix.preserves_pending_entries(
      census([Settled(alpha), Pending(bravo), Pending(charlie)], 4L),
    ),
  )
  assert_false(
    prefix.preserves_pending_entries(
      census([Settled(alpha), Pending(charlie), Untouched], 3L),
    ),
  )
  assert_false(
    prefix.preserves_pending_entries(
      census([Settled(charlie), Pending(bravo), Untouched], 3L),
    ),
  )
  assert_false(
    prefix.preserves_pending_entries(
      census([Settled(alpha), Settled(bravo), Untouched], 4L),
    ),
  )
}

///|
test "an earlier unknown cannot absorb a new Journal or physical failure" {
  let unknown : NativeClientMockModelIssue = Model(
    @infer.Model(@model.UnknownCalls),
  )
  let driver : NativeClientValuesWorkIssue = Execution(
    Driver(Configuration(ComputeUnsupported)),
  )
  assert_true(restored_unknown_failure(driver, Some(unknown)))
  assert_false(restored_unknown_failure(driver, None))
  assert_false(restored_unknown_failure(driver, Some(CleanupPending)))
  assert_false(
    restored_unknown_failure(driver, Some(Original(Journal(CustodyLost)))),
  )
  assert_false(restored_unknown_failure(Journal(CustodyLost), Some(unknown)))
  assert_false(
    restored_unknown_failure(
      Execution(Driver(Execution(Stopped))),
      Some(unknown),
    ),
  )
  assert_false(restored_unknown_failure(Execution(Fenced), Some(unknown)))
  let pending = Some(NativeClientMockModelIssue::Capture(@model.UnknownCalls))
  assert_true(restored_unknown_failure(Execution(Fenced), pending))
  assert_false(restored_unknown_failure(driver, pending))
  assert_false(restored_unknown_failure(Journal(CustodyLost), pending))
  assert_false(
    restored_unknown_failure(
      Execution(Fenced),
      Some(Capture(@model.RequestIdentity)),
    ),
  )
}

///|
test "saved Model Allow requires the original Account entry and a live scope" {
  let task = "sha256:" + "a".repeat(64)
  let admit = (outcome : String) => {
    let wire =
      $|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"first","outcome":"\{outcome}","principal":{"any_of":["operator"]},"connection":{"any_of":["site"]},"resource":{"any_of":["\{task}"]},"operation":{"any_of":["infer"]},"exclusions":[]}]}
    @authorization.admit_account_configuration_json(wire).unwrap()
  }
  let account = admit("allow")
  let boundary : @publication.ModelInvocationBoundary = {
    unit_id: "fixture",
    task_index: 1L,
    strategy_revision: 0L,
    inference_barrier_cid: task,
    account_id: account.account_id(),
    configuration_cid: account.configuration_cid(),
    entry_id: "first",
    principal: "operator",
    connection: "site",
    resource: task,
    context_cid: task,
    installation_revision_cid: task,
    configuration_contract_cid: task,
    provider_configuration_cid: task,
  }
  let before = "2026-12-27T00:00:00.000Z"
  let until = "2026-12-28T00:00:00.000Z"
  assert_true(
    native_original_model_allow_current(boundary, until, account, before),
  )
  assert_false(
    native_original_model_allow_current(
      { ..boundary, entry_id: "different", },
      until,
      account,
      before,
    ),
  )
  assert_false(
    native_original_model_allow_current(boundary, until, account, until),
  )
  // Even the same live entry cannot substitute for a signed predecessor.
  let delegate = admit("delegate")
  assert_true(
    @authorization.evaluate_account(delegate, {
      principal: boundary.principal,
      connection: boundary.connection,
      resource: boundary.resource,
      operation: "infer",
    })
    is Delegate(original) &&
    original.entry_id == boundary.entry_id,
  )
  assert_false(
    native_original_model_allow_current(
      { ..boundary, configuration_cid: delegate.configuration_cid(), },
      until,
      delegate,
      before,
    ),
  )
  let revoked = admit("deny")
  assert_false(
    native_original_model_allow_current(boundary, until, revoked, before),
  )
  assert_false(
    native_original_model_allow_current(
      { ..boundary, configuration_cid: revoked.configuration_cid(), },
      until,
      revoked,
      before,
    ),
  )
}

///|
test "a retained original overrun cannot mask a distinct observation or driver failure" {
  let driver = NativeClientValuesWorkIssue::Execution(
    Driver(Configuration(ComputeUnsupported)),
  )
  let issue : @model.ModelExecutionIssue? = Some(Ledger(TokenLimit))
  assert_true(original_overrun_failure(driver, issue))
  assert_false(original_overrun_failure(driver, None))
  assert_false(original_overrun_failure(driver, Some(@model.UnknownCalls)))
  assert_false(original_overrun_failure(Execution(Fenced), issue))
  assert_false(original_overrun_failure(Journal(CustodyLost), issue))
}
