///|
fn effect_row_test_binding(
  request : @host.ClientRequestIdentity,
  row~ : String = "row-1",
  preview~ : String = "sha256:" + "3".repeat(64),
) -> (
  @effect.LogicalItemLocator,
  @effect.EffectDispatchKey,
  @effect.EffectLedgerBasis,
) {
  let scope = @host.client_request_logical_scope(request)
  let locator = @effect.prepare_logical_item_locator(
    scope,
    "original-program",
    "original-stage",
    "WriteOne",
    "\"" + row + "\"",
    64,
    128,
    16,
    4,
  ).unwrap()
  let key = @effect.prepare_effect_dispatch_key(
    scope,
    preview,
    "\"" + row + "\"",
    128,
    16,
    4,
  ).unwrap()
  let basis = @effect.prepare_effect_ledger_basis(
    scope,
    locator,
    key,
    "sha256:" + "c".repeat(64),
    "sha256:" + "d".repeat(64),
    "sha256:" + "e".repeat(64),
    "sha256:" + "f".repeat(64),
    "sha256:" + "0".repeat(64),
    "unavailable",
    "sha256:" + "1".repeat(64),
    "sha256:" + "2".repeat(64),
  ).unwrap()
  (locator, key, basis)
}

///|
#cfg(target="native")
fn effect_row_test_claim(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  claimant~ : String = "host-first",
  at~ : Int64 = 1000L,
) -> NativeClientEffectResumeClaim raise {
  guard resume_test_claim(
      journal,
      request,
      claimant,
      at,
      100L,
      resume_test_binding(),
      () => true,
      operations=standalone_journal_access(journal.database),
    )
    is Ok(Claimed(claim)) else {
    fail("original resume claim missing")
  }
  claim
}

///|
#cfg(target="native")
test "Native abandoned File response retains the reconciliation state atomically" {
  let database = epoch_test_database("client-row-abandoned-file-response")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  let access = standalone_journal_access(database)
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      access,
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("original dispatch missing")
  }
  let abandoned = (
    claim.intent_id,
    claim.claim,
    locator,
    "2026-10-10T00:03:01.000Z",
  )
  let unknown = journal
    .record_effect_row_unknown_with_operations(dispatch, access, abandoned~)
    .unwrap()
  guard journal.lookup(request, true) is Ok(Retained(saved)) else {
    fail("Run missing")
  }
  let checkpoint = saved.checkpoint.unwrap()
  assert_true(checkpoint.state.status == @publication.NeedsReconciliation)
  assert_eq(checkpoint.unknown_effects, ["WriteOne"])
  assert_eq(
    checkpoint.resume_intent.unwrap().state,
    @checkpoint.ResumeCompleted,
  )
  assert_eq(checkpoint.effect_ledger.last().unwrap().cid, unknown.cid)
  assert_true(unknown.state is @effect.Unknown)
  database.close_checked().unwrap()

  let reopened = epoch_test_database("client-row-abandoned-file-response")
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  guard cold.lookup(request, true) is Ok(Retained(again)) else {
    fail("cold Run missing")
  }
  assert_eq(again.revision, saved.revision)
  let checkpoint = again.checkpoint.unwrap()
  assert_true(checkpoint.state.status == @publication.NeedsReconciliation)
  assert_eq(checkpoint.unknown_effects, ["WriteOne"])
  assert_eq(checkpoint.effect_ledger.last().unwrap().cid, unknown.cid)
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native row dispatch custody is atomic and repeated claims never dispatch again" {
  let database = epoch_test_database("client-row-dispatch")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("original dispatch missing")
  }
  assert_eq(@effect.effect_ledger_entry_state_code(dispatch.dispatching), 1)
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  let history = before.checkpoint.unwrap().effect_ledger
  assert_eq(history.length(), 2)
  assert_eq(@effect.effect_ledger_entry_state_code(history[0]), 0)
  assert_true(@effect.effect_ledger_entry_follows(None, history[0]))
  assert_true(@effect.effect_ledger_entry_follows(Some(history[0]), history[1]))
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1002L,
      standalone_journal_access(journal.database),
    )
    is Ok(OriginalRowRetained(prior)) else {
    fail("duplicate was dispatched")
  }
  assert_eq(
    @effect.effect_ledger_entry_cid(prior),
    @effect.effect_ledger_entry_cid(dispatch.dispatching),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("Run missing")
  }
  assert_eq(after.revision, before.revision)
  assert_false(journal.claim_physical_start(request, true).unwrap())
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native lease takeover restores original possibly-sent row rather than issuing another attempt" {
  let database = epoch_test_database("client-row-takeover")
  let (journal, request, _) = resume_test_approved(database)
  let first = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch_with_operations(
      first,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("dispatch missing")
  }
  let original_cid = @effect.effect_ledger_entry_cid(dispatch.dispatching)
  database.close_checked().unwrap()
  let reopened = epoch_test_database("client-row-takeover")
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  let second = effect_row_test_claim(
    journal,
    request,
    claimant="host-second",
    at=1100L,
  )
  assert_eq(first.claim.generation, 1L)
  assert_eq(second.claim.generation, 2L)
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("original Run missing after takeover")
  }
  let (other_locator, other_key, other_basis) = effect_row_test_binding(
    request,
    row="row-2",
  )
  for
    (target, dispatch_key, row_basis) in [
      (locator, key, basis),
      (other_locator, other_key, other_basis),
    ] {
    assert_true(
      journal.record_effect_row_dispatch_with_operations(
        first,
        target,
        dispatch_key,
        row_basis,
        () => true,
        () => 1101L,
        standalone_journal_access(journal.database),
      )
      is Err(Checkpoint(StaleRevision)),
    )
  }
  assert_true(
    journal.lookup_effect_row(request, other_locator, () => true) is Ok(None),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("original Run missing after stale claim")
  }
  assert_eq(after.revision, before.revision)
  guard journal.record_effect_row_dispatch_with_operations(
      second,
      locator,
      key,
      basis,
      () => true,
      () => 1101L,
      standalone_journal_access(journal.database),
    )
    is Ok(OriginalRowRetained(original)) else {
    fail("takeover dispatched a possibly-sent row")
  }
  assert_eq(@effect.effect_ledger_entry_cid(original), original_cid)
  assert_eq(original.attempt_sequence, 1L)
  assert_eq(
    @effect.effect_row_recovery_action_from_entry(
      locator,
      basis.intent_fingerprint_cid,
      key,
      basis.canonical_request_cid,
      Some(original),
      false,
    ),
    3,
  )
  assert_true(
    journal.lookup_effect_row(request, locator, () => false)
    is Err(AuthorizationDenied),
  )
  assert_true(
    journal.lookup_effect_row(request, locator, () => true) is Ok(Some(_)),
  )
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native unknown observation remains durable and idempotent after cancellation and lease expiry" {
  let database = epoch_test_database("client-row-unknown")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("dispatch missing")
  }
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  journal.accept_fixture_cancellation(before)
  assert_true(
    journal.effect_resume_fence_with_operations(
      claim,
      () => true,
      () => 1100L,
      standalone_journal_access(journal.database),
    )
    is Ok(Stale),
  )
  let scope = @host.client_request_scope_cid(request)
  let witness = database.read("client_effect_custody", scope).unwrap()
  let run = database.read("client_runs", scope).unwrap()
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  let refused_run = {
    ..operations,
    compare_exchange: (table, key, revision, body) => {
      if table == "client_runs" {
        Err(@sqlite.Collision)
      } else {
        (operations.compare_exchange)(table, key, revision, body)
      }
    },
  }
  assert_true(
    journal.record_effect_row_unknown_with_operations(dispatch, refused_run)
    is Err(Physical(@sqlite.Collision)),
  )
  let retained_witness = database.read("client_effect_custody", scope).unwrap()
  let retained_run = database.read("client_runs", scope).unwrap()
  assert_eq(retained_witness.revision, witness.revision)
  assert_eq(retained_witness.body, witness.body)
  assert_eq(retained_run.revision, run.revision)
  assert_eq(retained_run.body, run.body)
  assert_true(calls.contains("rollback"))
  calls.clear()
  let unknown = journal
    .record_effect_row_unknown_with_operations(dispatch, operations)
    .unwrap()
  assert_eq(calls.filter(value => value.has_prefix("compare_exchange:")), [
    "compare_exchange:client_effect_custody:" + scope,
    "compare_exchange:client_runs:" + scope,
  ])
  assert_eq(calls.filter(value => value == "commit").length(), 1)
  assert_eq(@effect.effect_ledger_entry_state_code(unknown), 5)
  assert_eq(unknown.attempt_sequence, 1L)
  guard journal.lookup(request, true) is Ok(Retained(observed)) else {
    fail("Run missing")
  }
  journal.record_effect_row_unknown(dispatch).unwrap() |> ignore
  guard journal.lookup(request, true) is Ok(Retained(again)) else {
    fail("Run missing")
  }
  assert_eq(again.revision, observed.revision)
  assert_true(again.cancellation_requested())
  assert_eq(again.checkpoint.unwrap().effect_ledger.length(), 3)
  database.close_checked().unwrap()
  let reopened = epoch_test_database("client-row-unknown")
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  guard journal.lookup_effect_row(request, locator, () => true)
    is Ok(Some(restored)) else {
    fail("unknown missing")
  }
  assert_eq(
    @effect.effect_ledger_entry_cid(restored),
    @effect.effect_ledger_entry_cid(unknown),
  )
  assert_eq(
    @effect.effect_row_recovery_action_from_entry(
      locator,
      basis.intent_fingerprint_cid,
      key,
      basis.canonical_request_cid,
      Some(restored),
      false,
    ),
    4,
  )
  assert_true(
    journal.record_effect_row_unknown(dispatch)
    is Err(Checkpoint(InvalidMaterial)),
  )
  guard journal.restore_effect_row_observation(request, locator, () => true)
    is Ok(Some(observation)) else {
    fail("original observation custody missing")
  }
  assert_eq(
    @effect.effect_ledger_entry_cid(observation.dispatching),
    @effect.effect_ledger_entry_cid(dispatch.dispatching),
  )
  guard journal.lookup(request, true) is Ok(Retained(before_retry)) else {
    fail("Run missing")
  }
  let repeated = journal.record_effect_row_unknown(observation).unwrap()
  assert_eq(repeated.cid, restored.cid)
  guard journal.lookup(request, true) is Ok(Retained(after_retry)) else {
    fail("Run missing")
  }
  assert_eq(after_retry.revision, before_retry.revision)
  assert_true(after_retry.cancellation_requested())
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native reopened original dispatch restores observation without approval or a new send" {
  let database = epoch_test_database("client-row-observation-reopen")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  assert_true(
    journal.restore_effect_row_observation(request, locator, () => true)
    is Ok(None),
  )
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Ok(DispatchRecorded(sent)) else {
    fail("original dispatch missing")
  }
  let original_cid = sent.dispatching.cid
  database.close_checked().unwrap()
  let reopened = epoch_test_database("client-row-observation-reopen")
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  assert_true(
    journal.restore_effect_row_observation(request, locator, () => false)
    is Err(AuthorizationDenied),
  )
  let (other, _, _, _) = journal_test_run("other-request", "other-run")
  let (foreign, _, _) = effect_row_test_binding(other)
  assert_true(
    journal.restore_effect_row_observation(request, foreign, () => true)
    is Err(Checkpoint(InvalidMaterial)),
  )
  assert_true(
    journal.restore_effect_row_observation(other, foreign, () => true)
    is Err(CustodyLost),
  )
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  let calls : Array[String] = []
  let reads = journal_test_read_access(reopened, calls)
  assert_true((reads.transaction)(JournalReadBegin) is Ok(_))
  guard journal.restore_effect_row_observation_in_original_snapshot(
      request,
      locator,
      () => true,
      reads,
    )
    is Ok(Some(observation)) else {
    fail("original observation custody missing")
  }
  assert_eq(observation.dispatching.cid, original_cid)
  assert_eq(observation.dispatching.attempt_sequence, 1L)
  assert_true((reads.transaction)(JournalRollback) is Ok(_))
  assert_eq(
    calls.filter(value => {
      value == "read begin" ||
      value == "begin" ||
      value == "commit" ||
      value == "rollback"
    }),
    ["read begin", "rollback"],
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("Run missing")
  }
  assert_eq(after.revision, before.revision)
  assert_eq(after.checkpoint.unwrap().effect_ledger.length(), 2)
  assert_false(journal.claim_physical_start(request, true).unwrap())
  let unknown = journal.record_effect_row_unknown(observation).unwrap()
  assert_eq(@effect.effect_ledger_entry_state_code(unknown), 5)
  assert_eq(unknown.attempt_sequence, 1L)
  assert_eq(unknown.prior_entry_cid, Some(original_cid))
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native row claim checks current resume fence Preview and original logical request" {
  let database = epoch_test_database("client-row-refusals")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => false,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Err(AuthorizationDenied),
  )
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1100L,
      standalone_journal_access(journal.database),
    )
    is Err(Checkpoint(StaleRevision)),
  )
  let (other_locator, other_key, other_basis) = effect_row_test_binding(
    request,
    preview="sha256:" + "4".repeat(64),
  )
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      other_locator,
      other_key,
      other_basis,
      () => true,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Err(Checkpoint(InvalidMaterial)),
  )
  let (foreign, _, _, _) = journal_test_run("foreign-request", "foreign-run")
  let (foreign_locator, foreign_key, foreign_basis) = effect_row_test_binding(
    foreign,
  )
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      foreign_locator,
      foreign_key,
      foreign_basis,
      () => true,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Err(Checkpoint(InvalidMaterial)),
  )
  assert_true(
    journal.lookup_effect_row(request, foreign_locator, () => true)
    is Err(Checkpoint(InvalidMaterial)),
  )
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  assert_eq(before.checkpoint.unwrap().effect_ledger.length(), 0)
  let operations = standalone_journal_access(journal.database)
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      {
        ..operations,
        reads: {
          ..operations.reads,
          transaction: operation => {
            if operation is JournalBegin {
              journal.accept_fixture_cancellation(before)
            }
            operation.observe(database)
          },
        },
      },
    )
    is Ok(NoSend),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("Run missing")
  }
  assert_eq(after.revision, before.revision + 1L)
  assert_eq(after.checkpoint.unwrap().effect_ledger.length(), 0)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native row dispatch checks approval expiry after acquiring the Write" {
  let database = epoch_test_database("client-row-approval-expiry")
  let (journal, request, approved) = resume_test_approved(database)
  let artifact = approved.checkpoint.unwrap().artifact.checkpoint
  let claim = effect_row_test_claim(journal, request)
  // The signed Effect Set fixture carries no expiry. Use the parser's
  // run-scope evidence shape to exercise its expiring permission at the CAS.
  let resolution : Json = {
    "checkpoint_cid": Json::string(claim.checkpoint_cid),
    "resolution_cid": Json::string(claim.resolution_cid),
    "decision": "approved",
  }
  let envelope : Map[String, Json] = {
    "version": "actql-verified-checkpoint-resolution/0.1",
    "resolution": resolution,
    "verified_reviewer_id": Json::string(claim.approval.reviewer_id),
    "approval_evidence": {
      "kind": "run_scope",
      "compatibility_approval": {
        "prepared_invocation_cid": Json::string(artifact.required_artifact_cid),
        "claim": "invocation_scope_approved",
        "expires_at": "1970-01-01T00:00:01.002Z",
      },
    },
  }
  let body = @canonical.from_json(Json::object(envelope), 64, 8, 4096)
  envelope["verified_resolution_cid"] = Json::string(
    @canonical.cid_value(body, 4096, 64, 8),
  )
  guard @checkpoint.resumed_approval(
      Json::object(envelope).stringify(),
      native_checkpoint_limits(),
    )
    is Ok(approval) else {
    fail("the expiring run-scope permission was not admitted")
  }
  assert_eq(
    approval.prepared_invocation_cid,
    Some(artifact.required_artifact_cid),
  )
  let claim = { ..claim, approval, }
  let operations = standalone_journal_access(database)
  let (sent_locator, sent_key, sent_basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      sent_locator,
      sent_key,
      sent_basis,
      () => true,
      () => 1001L,
      operations,
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("permission one millisecond before expiry did not admit dispatch")
  }
  let response = response_test_value()
  journal.record_effect_row_response(dispatch, response, 4096).unwrap()
  let scope = @host.client_request_scope_cid(request)
  let before = database.read("client_runs", scope).unwrap()
  let witness = database.read("client_effect_custody", scope).unwrap()
  let at = Ref(1001L)
  let after_wait = {
    ..operations,
    reads: {
      ..operations.reads,
      transaction: operation => {
        let result = operation.observe(database)
        if operation is JournalBegin {
          at.val = 1002L
        }
        result
      },
    },
  }
  let (fresh_locator, fresh_key, fresh_basis) = effect_row_test_binding(
    request,
    row="fresh",
  )
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      fresh_locator,
      fresh_key,
      fresh_basis,
      () => true,
      () => at.val,
      after_wait,
    )
    is Ok(NoSend),
  )
  assert_true(
    journal.effect_resume_fence_with_operations(
      claim,
      () => true,
      () => at.val,
      operations,
    )
    is Ok(Current),
  )
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      sent_locator,
      sent_key,
      sent_basis,
      () => true,
      () => at.val,
      operations,
    )
    is Ok(OriginalRowRetained(_)),
  )
  assert_eq(
    journal.effect_row_response(dispatch, () => true, 4096).unwrap().unwrap().body,
    response.body,
  )
  assert_eq(
    database.read("client_runs", scope).unwrap().revision,
    before.revision,
  )
  assert_eq(database.read("client_runs", scope).unwrap().body, before.body)
  assert_eq(
    database.read("client_effect_custody", scope).unwrap().revision,
    witness.revision,
  )
  assert_eq(
    database.read("client_effect_custody", scope).unwrap().body,
    witness.body,
  )
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native row dispatch distinguishes precommit failure from lost committed reply" {
  for reply_lost in [false, true] {
    let name = "client-row-commit-loss-" + reply_lost.to_string()
    let database = epoch_test_database(name)
    let (journal, request, _) = resume_test_approved(database)
    let claim = effect_row_test_claim(journal, request)
    let (locator, key, basis) = effect_row_test_binding(request)
    guard journal.lookup(request, true) is Ok(Retained(before)) else {
      fail("Run missing")
    }
    assert_true(
      journal.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => {
          if reply_lost {
            client_test_fail_commit_reply(database, 1)
          } else {
            client_test_fail_commit(database, 1)
          }
          1001L
        },
        standalone_journal_access(journal.database),
      )
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()
    let reopened = epoch_test_database(name)
    let journal = open_native_client_run_journal(reopened, 8).unwrap()
    guard journal.lookup(request, true) is Ok(Retained(restored)) else {
      fail("original Run missing")
    }
    assert_eq(
      restored.revision,
      before.revision + (if reply_lost { 1L } else { 0L }),
    )
    assert_eq(
      restored.checkpoint.unwrap().effect_ledger.length(),
      if reply_lost {
        2
      } else {
        0
      },
    )
    assert_eq(restored.checkpoint_companion, reply_lost)
    let physical_run = reopened
      .read("client_runs", @host.client_request_scope_cid(request))
      .unwrap()
    if reply_lost {
      assert_true(
        @host.decode_client_run_journal_row_with_observation_originals(
          physical_run.body,
        )
        is Err(_),
      )
      let checkpoint = restored.checkpoint.unwrap()
      let mut previous = checkpoint.artifact.checkpoint_cid
      for entry in checkpoint.effect_ledger {
        let key = @host.client_effect_ledger_entry_key(
          @host.client_request_scope_cid(request),
          checkpoint.artifact.checkpoint_cid,
          previous,
        )
        previous = entry.cid
        let stored = reopened.read(effect_ledger_entry_table, key).unwrap()
        assert_eq(stored.revision, 0L)
        assert_eq(
          stored.body,
          @utf8.encode(@effect.effect_ledger_entry_wire(entry)),
        )
      }
    } else {
      assert_true(
        reopened.scan_after(effect_ledger_entry_table, "")
        is Err(@sqlite.NotFound),
      )
      assert_true(
        @host.decode_client_run_journal_row_with_observation_originals(
          physical_run.body,
        )
        is Ok(_),
      )
    }
    let next = effect_row_test_claim(
      journal,
      request,
      claimant="host-second",
      at=1100L,
    )
    let action = journal
      .record_effect_row_dispatch_with_operations(
        next,
        locator,
        key,
        basis,
        () => true,
        () => 1101L,
        standalone_journal_access(journal.database),
      )
      .unwrap()
    if reply_lost {
      assert_true(action is OriginalRowRetained(_))
    } else {
      assert_true(action is DispatchRecorded(_))
    }
    reopened.close_checked().unwrap()
  }
}

///|
#cfg(target="native")
test "Native ledger custody refuses missing chain duplicate entry and changed immutable basis" {
  let database = epoch_test_database("client-row-custody")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Ok(DispatchRecorded(_)) else {
    fail("dispatch missing")
  }
  guard journal.lookup(request, true) is Ok(Retained(record)) else {
    fail("Run missing")
  }
  let checkpoint = record.checkpoint.unwrap()
  let entries = checkpoint.effect_ledger
  for
    corrupt in [
      [entries[1]],
      [entries[0], entries[0]],
      [entries[1], entries[0]],
    ] {
    assert_true(
      read_checkpoint_record(
        checkpoint_record_body({ ..checkpoint, effect_ledger: corrupt, }).unwrap(),
        record.definition,
      )
      is Err(InvalidMaterial),
    )
  }
  let changed = @effect.prepare_effect_ledger_basis(
    @host.client_request_logical_scope(request),
    locator,
    key,
    basis.unit_definition_cid,
    basis.original_membership_cid,
    basis.intent_fingerprint_cid,
    "sha256:" + "9".repeat(64),
    basis.recovery_contract_cid,
    basis.capability,
    basis.reservation_evidence_cid,
    basis.retention_contract_cid,
  ).unwrap()
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      changed,
      () => true,
      () => 1002L,
      standalone_journal_access(journal.database),
    )
    is Err(Checkpoint(InvalidMaterial)),
  )
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native missing or rewritten row history is refused against independent original custody" {
  for mutation in ["erase-history", "rewrite-witness", "repeat-witness"] {
    let name = "client-row-anchor-" + mutation
    let database = epoch_test_database(name)
    let (journal, request, _) = resume_test_approved(database)
    let claim = effect_row_test_claim(journal, request)
    let (locator, key, basis) = effect_row_test_binding(request)
    guard journal.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
        standalone_journal_access(journal.database),
      )
      is Ok(DispatchRecorded(_)) else {
      fail("original dispatch missing")
    }
    guard journal.lookup(request, true) is Ok(Retained(record)) else {
      fail("Run missing")
    }
    let scope = @host.client_request_scope_cid(request)
    if mutation == "erase-history" {
      let corrupt = {
        ..record,
        checkpoint: Some({ ..record.checkpoint.unwrap(), effect_ledger: [], }),
      }
      assert_true(record.checkpoint_companion)
      assert_true(run_record_body(corrupt) is Err(Encoding))
      // The companion writer rejects empty history before touching SQLite.
      // Persist a readable legacy inline row so the independent witness must
      // detect the erased history.
      let body = run_record_body({ ..corrupt, checkpoint_companion: false, }).unwrap()
      let inline = read_run_record({ body, revision: record.revision, }).unwrap()
      assert_false(inline.checkpoint_companion)
      assert_true(inline.checkpoint.unwrap().effect_ledger.is_empty())
      database
      .compare_exchange("client_runs", scope, record.revision, body)
      .unwrap()
      |> ignore
    } else {
      let witness = database.read("client_effect_custody", scope).unwrap()
      database
      .compare_exchange(
        "client_effect_custody",
        scope,
        witness.revision,
        if mutation == "rewrite-witness" {
          b"not-the-original-chain"
        } else {
          witness.body
        },
      )
      .unwrap()
      |> ignore
    }
    assert_true(journal.lookup(request, true) is Err(CustodyLost))
    assert_true(
      journal.restore_effect_row_observation(request, locator, () => true)
      is Err(CustodyLost),
    )
    assert_true(
      journal.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1002L,
        standalone_journal_access(journal.database),
      )
      is Err(CustodyLost),
    )
    let corrupt_run = database.read("client_runs", scope).unwrap()
    let corrupt_witness = database.read("client_effect_custody", scope).unwrap()
    database.close_checked().unwrap()
    let reopened = epoch_test_database(name)
    assert_true(open_native_client_run_journal(reopened, 8) is Ok(_))
    assert_true(run_journal_custody(reopened, 8) is Err(CustodyLost))
    let after_run = reopened.read("client_runs", scope).unwrap()
    let after_witness = reopened.read("client_effect_custody", scope).unwrap()
    assert_eq(after_run.body, corrupt_run.body)
    assert_eq(after_run.revision, corrupt_run.revision)
    assert_eq(after_witness.body, corrupt_witness.body)
    assert_eq(after_witness.revision, corrupt_witness.revision)
    reopened.close_checked().unwrap()
  }
}

///|
#cfg(target="native")
test "Native retained Checkpoint without its original custody witness is not repaired" {
  let source = epoch_test_database("client-row-witness-source")
  let (_, _, approved) = resume_test_approved(source)
  let database = epoch_test_database("client-row-witness-missing")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "checkpoint-request", "checkpoint-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  journal
  .reserve_dispatch_with_operations(
    request,
    true,
    operations=standalone_journal_access(journal.database),
  )
  .unwrap()
  |> ignore
  journal.claim_physical_start(request, true).unwrap() |> ignore
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  // Copying an otherwise valid original record must not recreate its missing
  // physical custody. No test invokes the fresh initializer as repair.
  let copied = { ..before, checkpoint: approved.checkpoint, }
  database
  .compare_exchange(
    "client_runs",
    @host.client_request_scope_cid(request),
    before.revision,
    run_record_body(copied).unwrap(),
  )
  .unwrap()
  |> ignore
  assert_true(journal.lookup(request, true) is Err(CustodyLost))
  assert_true(run_journal_custody(database, 8) is Err(CustodyLost))
  let scope = @host.client_request_scope_cid(request)
  let before_initialization = database.read("client_runs", scope).unwrap()
  assert_true(
    journal.transaction(() => reject_nonempty_test_journal(database))
    is Err(CustodyLost),
  )
  let after_initialization = database.read("client_runs", scope).unwrap()
  assert_eq(after_initialization.body, before_initialization.body)
  assert_eq(after_initialization.revision, before_initialization.revision)
  assert_true(
    database.read("client_effect_custody", scope) is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
  source.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native row storage capacity refusal leaves both original history and custody unchanged" {
  let database = epoch_test_database("client-row-bounded-storage")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let operations = standalone_journal_access(database)
  let (first_locator, first_key, first_basis) = effect_row_test_binding(request)
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      first_locator,
      first_key,
      first_basis,
      () => true,
      () => 1001L,
      operations,
    )
    is Ok(DispatchRecorded(_)),
  )
  let scope = @host.client_request_scope_cid(request)
  // A replacement of an equal-width head must fit at the original bound.
  // The next decimal digit (eight entries to ten) costs exactly one byte.
  let initial = database.read("client_effect_custody", scope).unwrap()
  for row in ["row-3", "row-4", "row-5"] {
    let (locator, key, basis) = effect_row_test_binding(request, row~)
    assert_true(
      journal.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
        operations,
      )
      is Ok(DispatchRecorded(_)),
    )
  }
  let witness = database.read("client_effect_custody", scope).unwrap()
  assert_eq(witness.body.length(), initial.body.length())
  assert_true(witness.body != initial.body)
  let run = database.read("client_runs", scope).unwrap()
  let max_witness_bytes = witness.body.length()
  let refused_bytes = Ref(0)
  let bounded = {
    ..operations,
    compare_exchange: (table, key, revision, body) => {
      if table == "client_effect_custody" && body.length() > max_witness_bytes {
        refused_bytes.val = body.length()
        Err(@sqlite.BodyTooLarge)
      } else {
        (operations.compare_exchange)(table, key, revision, body)
      }
    },
  }
  let (locator, key, basis) = effect_row_test_binding(request, row="row-2")
  let staged = Ref(false)
  let grant_capacity = "test_resume_grant_capacity"
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      bounded,
      retain_resume_grant=(write, _) => {
        (write.reserve_capacity)(grant_capacity, scope, 64L, 1L, 64L, 1L)
        .map(value => staged.val = value)
        .map_err(issue => Physical(issue))
      },
    )
    is Err(Physical(@sqlite.BodyTooLarge)),
  )
  assert_true(staged.val)
  assert_eq(refused_bytes.val, max_witness_bytes + 1)
  assert_true(
    journal.lookup_effect_row(request, locator, () => true) is Ok(None),
  )
  let retained_run = database.read("client_runs", scope).unwrap()
  let retained_witness = database.read("client_effect_custody", scope).unwrap()
  assert_eq(retained_run.body, run.body)
  assert_eq(retained_run.revision, run.revision)
  assert_eq(retained_witness.body, witness.body)
  assert_eq(retained_witness.revision, witness.revision)
  let reservation = database.capacity_usage(grant_capacity).unwrap()
  assert_eq(reservation.reserved_bytes, 0L)
  assert_eq(reservation.reserved_objects, 0L)
  database.close_checked().unwrap()
  let reopened = epoch_test_database("client-row-bounded-storage")
  assert_true(open_native_client_run_journal(reopened, 8) is Ok(_))
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native registered Effect keeps the claim and does not resend a durably unknown row after reopen" {
  let name = "client-row-registered-unknown"
  let database = epoch_test_database(name)
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  let operations = standalone_journal_access(database)
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      operations,
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("original dispatch missing")
  }
  let unknown = journal
    .record_effect_row_unknown_with_operations(
      dispatch,
      operations,
      complete_only_if_cancelled=true,
      abandoned=(
        claim.intent_id,
        claim.claim,
        locator,
        "2026-10-10T00:03:01.000Z",
      ),
    )
    .unwrap()
  database.close_checked().unwrap()

  let reopened = epoch_test_database(name)
  defer reopened.close_checked().unwrap()
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  let checkpoint = cold.retained(request).unwrap().unwrap().checkpoint.unwrap()
  assert_eq(checkpoint.state.status, @publication.Resuming)
  assert_eq(checkpoint.resume_intent.unwrap().state, @checkpoint.ResumeClaimed)
  assert_eq(checkpoint.effect_ledger.last().unwrap().cid, unknown.cid)
  assert_true(unknown.state is @effect.Unknown)
  assert_true(checkpoint.unknown_effects.is_empty())
  let next = effect_row_test_claim(cold, request, claimant="reopened", at=1101L)
  let cold_operations = standalone_journal_access(reopened)
  guard cold.record_effect_row_dispatch_with_operations(
      next,
      locator,
      key,
      basis,
      () => true,
      () => 1102L,
      cold_operations,
    )
    is Ok(OriginalRowRetained(original)) else {
    fail("the unknown row must never receive another dispatch claim")
  }
  assert_eq(original.cid, unknown.cid)
  let (next_locator, next_key, next_basis) = effect_row_test_binding(
    request,
    row="row-2",
  )
  assert_true(
    cold.record_effect_row_dispatch_with_operations(
      next,
      next_locator,
      next_key,
      next_basis,
      () => true,
      () => 1102L,
      cold_operations,
    )
    is Ok(DispatchRecorded(_)),
  )
}

///|
#cfg(target="native")
test "Native registered Effect saves possible dispatch outcomes past the inline ledger bound" {
  let name = "client-row-registered-companion-over-inline"
  let database = epoch_test_database(name)
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let operations = standalone_journal_access(database)
  for index in 1..<=43 {
    let (locator, key, basis) = effect_row_test_binding(
      request,
      row="row-" + index.to_string(),
    )
    guard journal.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
        operations,
      )
      is Ok(DispatchRecorded(dispatch)) else {
      fail("missing dispatch for row " + index.to_string())
    }
    let entry = journal
      .record_effect_row_unknown_with_operations(
        dispatch,
        operations,
        complete_only_if_cancelled=true,
        abandoned=(
          claim.intent_id,
          claim.claim,
          locator,
          "2026-10-10T00:03:01.000Z",
        ),
      )
      .unwrap()
    assert_true(entry.state is @effect.Unknown)
  }
  database.close_checked().unwrap()

  let reopened = epoch_test_database(name)
  defer reopened.close_checked().unwrap()
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  let record = cold.retained(request).unwrap().unwrap()
  assert_true(record.checkpoint_companion)
  assert_eq(record.checkpoint.unwrap().effect_ledger.length(), 129)
  let (locator, _, _) = effect_row_test_binding(request, row="row-43")
  assert_true(
    cold.lookup_effect_row(request, locator, () => true).unwrap()
    is Some({ state: @effect.Unknown, .. }),
  )
}

///|
#cfg(target="native")
test "approved row appends recheck both heads and reject damaged middle history" {
  for external in [false, true] {
    let file = "client-row-prefix-" + external.to_string()
    let database = epoch_test_database(file)
    let (journal, request, _) = resume_test_approved(database)
    let claim = effect_row_test_claim(journal, request)
    let access = standalone_journal_access(database)
    let slots : Array[String] = []
    let reads = {
      ..access.reads,
      read: (table, key) => {
        if table == effect_ledger_entry_table {
          slots.push(key)
        }
        (access.reads.read)(table, key)
      },
      read_bounded: (table, key, bound) => {
        if table == effect_ledger_entry_table {
          slots.push(key)
        }
        (access.reads.read_bounded)(table, key, bound)
      },
    }
    fn issue(name : String) {
      let (locator, key, basis) = effect_row_test_binding(request, row=name)
      journal.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
        { ..access, reads, },
      )
    }
    for name in ["first", "second", "last"] {
      assert_true(issue(name) is Ok(DispatchRecorded(_)))
    }
    let scope = @host.client_request_scope_cid(request)
    let run = database.read("client_runs", scope).unwrap()
    let custody = database.read("client_effect_custody", scope).unwrap()
    guard journal.lookup(request, true) is Ok(Retained(record)) else {
      fail("Run missing")
    }
    let checkpoint = record.checkpoint.unwrap()
    let ledger = checkpoint.effect_ledger
    fn slot(previous : Int32) {
      @host.client_effect_ledger_entry_key(
        scope,
        claim.checkpoint_cid,
        ledger[previous].cid,
      )
    }
    slots.clear()
    assert_true(
      issue("first") is Ok(OriginalRowRetained(original)) &&
      original.cid == ledger[1].cid,
    )
    assert_eq(slots, [slot(4), slot(0)])
    slots.clear()
    assert_true(
      issue("last") is Ok(OriginalRowRetained(original)) &&
      original.cid == ledger[5].cid,
    )
    assert_eq(slots, [slot(4)])
    // A fresh reader verifies the entire chain once, starting at the
    // checkpoint slot. A denied lookup must not touch that chain.
    slots.clear()
    let cold = open_native_client_run_journal_with_reads(
      database,
      8,
      reads=Some(reads),
    ).unwrap()
    assert_true(
      cold.lookup_with_reads(request, false, reads=Some(reads))
      is Err(AuthorizationDenied),
    )
    assert_true(slots.is_empty())
    guard cold.lookup_with_reads(request, true, reads=Some(reads))
      is Ok(Retained(recovered)) else {
      fail("approved history missing on reopen")
    }
    assert_eq(
      recovered.checkpoint.unwrap().effect_ledger.map(entry => entry.cid),
      ledger.map(entry => entry.cid),
    )
    let first = @host.client_effect_ledger_entry_key(
      scope,
      claim.checkpoint_cid,
      claim.checkpoint_cid,
    )
    assert_eq(slots, [first, slot(0), slot(1), slot(2), slot(3), slot(4)])
    // A competing claimant still checks the global head under the Write.
    // A same-handle or external mutation between signature admission and
    // the Write must instead force full recovery of the original chain.
    let writer = if external { epoch_test_database(file) } else { database }
    let operations = { ..access, reads, }
    slots.clear()
    assert_true(
      resume_test_claim(
        cold,
        request,
        "contender",
        1002L,
        100L,
        resume_test_binding(),
        () => true,
        operations~,
      )
      is Ok(Busy),
    )
    assert_eq(slots, [
      first,
      slot(0),
      slot(1),
      slot(2),
      slot(3),
      slot(4),
      slot(4),
    ])
    assert_true(
      resume_test_claim(
        cold,
        request,
        "successor",
        1100L,
        100L,
        resume_test_binding(),
        () => true,
        operations~,
        before_commit=() => {
          writer.begin_immediate().unwrap()
          let middle = writer.read(effect_ledger_entry_table, slot(1)).unwrap()
          writer
          .remove_exact(
            effect_ledger_entry_table,
            slot(1),
            middle.revision,
            middle.body,
          )
          .unwrap()
          writer.commit().unwrap()
        },
      )
      is Err(CustodyLost),
    )
    if external {
      writer.close_checked().unwrap()
    }
    assert_true(issue("fresh") is Err(CustodyLost))
    let restored = open_native_client_run_journal(database, 8).unwrap()
    assert_true(restored.lookup(request, true) is Err(CustodyLost))
    assert_eq(database.read("client_runs", scope).unwrap().body, run.body)
    assert_eq(
      database.read("client_runs", scope).unwrap().revision,
      run.revision,
    )
    assert_eq(
      database.read("client_effect_custody", scope).unwrap().body,
      custody.body,
    )
    assert_eq(
      database.read("client_effect_custody", scope).unwrap().revision,
      custody.revision,
    )
    database.close_checked().unwrap()
  }
}

///|
#cfg(target="native")
test "Native late Unknown checks both heads and completes once without advancing custody twice" {
  let database = epoch_test_database("client-row-late-unknown-heads")
  defer database.close_checked().unwrap()
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let access = standalone_journal_access(database)
  let pairs = ["first", "second"].map(row => {
    let (locator, key, basis) = effect_row_test_binding(request, row~)
    guard journal.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
        access,
      )
      is Ok(DispatchRecorded(dispatch)) else {
      fail("original dispatch missing")
    }
    (locator, dispatch)
  })
  let scope = @host.client_request_scope_cid(request)
  let (locator, first) = pairs[0]
  let calls = []
  let operations = journal_test_operation_access(database, calls)
  let unknown = journal
    .record_effect_row_unknown_with_operations(first, operations)
    .unwrap()
  assert_true(unknown.state is @effect.Unknown)
  let expected = [pairs[1].1, first].map(original => {
    let slot = @host.client_effect_ledger_entry_key(
      scope,
      claim.checkpoint_cid,
      original.dispatching.prior_entry_cid.unwrap(),
    )
    "read:" + effect_ledger_entry_table + ":" + slot
  })
  assert_eq(effect_ledger_test_reads(calls), expected)
  let prior = database.read("client_effect_custody", scope).unwrap()
  let abandoned = (
    claim.intent_id,
    claim.claim,
    locator,
    "2026-10-10T00:03:01.000Z",
  )
  assert_eq(
    journal
    .record_effect_row_unknown_with_operations(first, operations, abandoned~)
    .unwrap().cid,
    unknown.cid,
  )
  let retained = database.read("client_effect_custody", scope).unwrap()
  assert_eq(retained.body, prior.body)
  assert_eq(retained.revision, prior.revision)
  let cold = open_native_client_run_journal(database, 8).unwrap()
  guard cold.lookup(request, true) is Ok(Retained(record)) &&
    record.checkpoint is Some(checkpoint) else {
    fail("original Run missing")
  }
  assert_true(checkpoint.state.status == @publication.NeedsReconciliation)
  assert_eq(checkpoint.effect_ledger.length(), 5)
  assert_eq(checkpoint.effect_ledger.last().unwrap().cid, unknown.cid)
  assert_eq(checkpoint.unknown_effects, ["WriteOne"])
}
