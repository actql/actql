///|
/// Use the admitted signed envelope and a real Run journal. The proof bytes
/// exercise framing only. The public adoption fixture authenticates the keys.
fn entered_target_read_test(
  name : String,
) -> (TargetReadTestOriginal, NativeClientWorkFirstStart, Ref[Int64]) raise {
  let fixture = target_read_test_original(name)
  let {
    journal,
    database,
    request,
    allowed,
    persisted,
    before,
    target,
    reference,
    reviewer,
    account,
    created,
    deadline,
    inventory,
    ..
  } = fixture
  let operations = journal_test_operation_access(database, [])
  let at = "2026-10-10T00:01:00.000Z"
  let review = target.review
  let waiting = journal
    .wait_effect_checkpoint_with_operations(
      request,
      allowed,
      persisted,
      before.revision,
      review.resume_binding(),
      [],
      at,
      () => true,
      operations~,
      target=Some(target),
      stage_review=Some(() => Ok(())),
    )
    .unwrap()
  let checkpoint = waiting.checkpoint.unwrap()
  let reads = Some(operations.reads)
  assert_true(
    journal.retained_submission(reference).unwrap().unwrap().run_state_observation ==
    Some((0L, None)),
  )
  assert_true(waiting.effect_material_originals is Some(_))
  journal
  .transaction_with_reads(
    () => {
      journal
      .saved_run_state_locked(reference, request, reads~)
      .bind(row => {
        journal.retain_checkpoint_producer_stop_locked(
          row.0,
          row.1,
          checkpoint,
          at,
          () => true,
          operations,
        )
      })
    },
    reads~,
  )
  .unwrap()
  let (_, evidence, signature, proof) = target_read_test_proofs(
    target.artifact,
    review.scope_cid,
    reviewer,
    created,
    deadline,
  )
  let wire = @checkpoint.seal_prepared_resolution_proof(
    proof,
    reviewer.key_id,
    signature,
  ).unwrap()
  let limits = native_checkpoint_limits()
  let admitted = @checkpoint.admit_checkpoint_resolution(
    target.artifact,
    wire,
    Some(evidence),
    {
      key_id: reviewer.key_id,
      reviewer_id: reviewer.reviewer_id,
      expected_authority_scope_cid: review.context_cid,
      authority_context_cid: review.context_cid,
      policy_cid: account.configuration_cid(),
      proof_preimage: proof.preimage(),
    },
    [reviewer],
    at,
    limits,
  ).unwrap()
  let answer = @checkpoint.seal_verified_resolution(
    admitted, "host-key", signature, limits,
  ).unwrap()
  guard checkpoint.prepare_verified_answer(
      answer,
      at,
      limits,
      check_commit_deadline=true,
      cancellation_requested=false,
    )
    is Ok(WriteCheckpointAnswer(approved)) else {
    fail("missing signed target approval")
  }
  let now = Ref(@values.timestamp_epoch_milliseconds(at).unwrap())
  let claim : @checkpoint.ResumeClaim = { generation: 1L, claimant: "reader", }
  let entered = {
    ..approved,
    source_read_entered_generation: Some(claim.generation),
    resume_intent: Some({
      state: @checkpoint.ResumeClaimed,
      generation: claim.generation,
      claimant: claim.claimant,
      lease_expires_ms: now.val + 30000L,
    }),
  }
  let original = journal
    .transaction_with_reads(
      () => {
        journal.save_observed_run(
          { ..waiting, checkpoint: Some(entered), },
          waiting,
          operations,
        )
      },
      reads~,
    )
    .unwrap()
  let permit = review.restore_permit(account, reviewer, entered, at).unwrap()
  let current = () => true
  let start : NativeClientWorkFirstStart = {
    journal,
    request,
    definition_cid: @publication.publication_contract_identity(
      original.definition,
    ),
    observed_revision: original.revision,
    target_reads: Some({
      request,
      inventory,
      authority: reviewer.reviewer_id,
      permits: [(permit, current)],
      clock: () => @values.epoch_milliseconds_timestamp(now.val).unwrap(),
    }),
    origin: TargetReadContinuation({
      lease: {
        journal,
        request,
        checkpoint_cid: target.artifact.checkpoint_cid,
        resolution_cid: entered.resolution_cid.unwrap(),
        intent_id: entered.resume_intent_id.unwrap(),
        claim,
        lease_ms: 30000L,
        ledger_tip: Ref(None),
        acknowledged_expiry_ms: now.val + 30000L,
        approval: @checkpoint.resumed_approval(answer.wire, limits).unwrap(),
      },
      review,
      permit,
      current,
      clock: () => now.val,
      entered: true,
      ledger_revision: None,
      replaced_wait: None,
    }),
  }
  (fixture, start, now)
}

///|
test "the original Target Read records Source failure, review capacity or expired entry" {
  for
    (name, expired, review_capacity) in [
      ("client-target-read-stop-source", false, false),
      ("client-target-read-stop-expired", true, false),
      ("client-target-read-stop-review", false, true),
    ] {
    let (fixture, start, clock) = entered_target_read_test(name)
    let { journal, database, request, reference, .. } = fixture
    let operations = journal_test_operation_access(database, [])
    let reads = Some(operations.reads)
    guard start.effect_work_start() is Some(ResumedTargetReadValuesStart(live)) else {
      fail("target read was treated as an initial physical start")
    }
    let claim = start.target_claim().unwrap()
    let cid = claim.lease.checkpoint_cid
    let original = journal.retained(request, reads~).unwrap().unwrap()
    let checkpoint = original.checkpoint.unwrap()
    let sample = () => @values.epoch_milliseconds_timestamp(clock.val).unwrap()
    assert_true(original.expired_entered_target(cid, sample()) is None)
    if expired {
      clock.val += 30000L
    }
    let at = sample()
    let owner = if expired {
      assert_true(
        live.stopped_checkpoint(journal, original, at, false) is Err(_),
      )
      let intent = original.expired_entered_target(cid, at).unwrap()
      let cold = { ..live, owner: ExpiredTargetRead(cid, intent), }
      assert_true(
        cold.stopped_checkpoint(journal, original, at, false) is Err(_),
      )
      for
        changed in [
          { ..checkpoint, source_read_entered_generation: None, },
          { ..checkpoint, source_read_entered_generation: Some(2L), },
          {
            ..checkpoint,
            resume_intent: Some({ ..intent, lease_expires_ms: clock.val + 1L, }),
          },
          { ..checkpoint, settlement_only: true, },
        ] {
        let changed = { ..original, checkpoint: Some(changed), }
        assert_true(
          cold.stopped_checkpoint(journal, changed, at, true) is Err(_),
        )
      }
      cold
    } else {
      live
    }
    let failure = if review_capacity {
      let { allowed, definition, .. } = fixture
      let issued = @host.issue_prepared_client_effect_normalization_materials(
        allowed,
        definition,
        @host.issue_prepared_client_effect_normalization(
          @host.client_effect_compilation_owner(allowed.compilation),
        ).unwrap(),
        request=Some(request),
        before_body=(_, _, _, _) => true,
      ).unwrap()
      let effect = terminal_test_effect(request, allowed, definition, issued)
      let submission = journal.retained_submission(reference).unwrap().unwrap()
      original
      .confirm_terminal_effect_materials(
        journal,
        operations.reads,
        submission,
        Some(effect),
      )
      .unwrap()
      let foreign = { ..effect, materials_wire: "foreign", }
      assert_true(
        original.confirm_terminal_effect_materials(
          journal,
          operations.reads,
          submission,
          Some(foreign),
        )
        is Err(CustodyLost),
      )
      assert_true(
        original.confirm_model_terminal_materials(
          journal,
          operations.reads,
          submission,
          Some(effect),
          initial=false,
        )
        is Err(CustodyLost),
      )
      NativeLocalFileEffectTerminalFailure::ReviewStoreCapacityExceeded
    } else {
      NativeLocalFileEffectTerminalFailure::SourceRefused(HttpStatus(503))
    }
    let (code, message) = failure.diagnostic()
    if review_capacity {
      assert_eq(
        (code, message),
        (
          "ACTQL_E_UNPUBLISHED_RUN", "Saving the Effect review exceeded the Store capacity.",
        ),
      )
    } else {
      assert_eq(code, "ACTQL_E_SOURCE_HTTP_REJECTED")
    }
    let wire = @publication.issue_effect_free_unpublished_run_state_wire(
      checkpoint.state.run_id,
      at,
      checkpoint.declared_results,
      true,
      false,
      65536,
      8192,
      64,
      observed_terminal_outcome=if expired { None } else { Some(Failed) },
      execution_unknown=expired,
      failure_code=if expired { None } else { Some(code) },
      failure_message=if expired { None } else { Some(message) },
    ).unwrap()
    let stop = (candidate, current) => {
      journal.transaction_with_reads(
        () => {
          journal
          .saved_run_state_locked(reference, request, reads~)
          .bind(row => {
            journal.retain_run_state_locked(
              row.0,
              row.1,
              wire,
              None,
              current,
              operations~,
              control=row.1.work_control(!expired),
              stopped_target=Some((candidate, at)),
              returned_source_credentials=[],
            )
          })
        },
        reads~,
      )
    }
    assert_true(
      stop({ ..owner, revision: original.revision + 1L, }, () => true) is Err(_),
    )
    owner.stopped_checkpoint(journal, original, at, expired).unwrap() |> ignore
    journal
    .retained_submission(reference)
    .unwrap()
    .unwrap()
    .require_waiting_producer_stop(original, operations.reads)
    .unwrap()
    assert_true(stop(owner, () => false) is Err(AuthorizationDenied))
    let settled = stop(owner, () => true).unwrap()
    assert_eq(
      settled.original.unwrap().needs_physical_reconciliation(),
      expired,
    )
    if !expired {
      assert_true(settled.wire().contains(code))
      assert_true(settled.wire().contains(message))
    }
    assert_true(stop(owner, () => true) is Err(_))
    database.close_checked().unwrap()
    let db = epoch_test_database(name)
    let reopened = open_native_client_run_journal(db, 8).unwrap()
    guard reopened.lookup(request, true) is Ok(Retained(run)) else {
      fail("lost Run")
    }
    let terminal = run.checkpoint.unwrap()
    assert_eq(run.revision, original.revision + 1L)
    assert_eq(terminal.artifact, checkpoint.artifact)
    assert_eq(terminal.verified_wire, checkpoint.verified_wire)
    assert_eq(
      terminal.resume_intent.unwrap().state,
      @checkpoint.ResumeCompleted,
    )
    assert_eq(
      terminal.state.status,
      if expired {
        @publication.NeedsReconciliation
      } else {
        @publication.Failed
      },
    )
    assert_true(run.expired_entered_target(cid, at) is None)
    assert_true(terminal.effect_ledger.is_empty())
    assert_false(reopened.claim_physical_start(request, true).unwrap())
    let saved = reopened.retained_submission(reference).unwrap().unwrap()
    assert_eq(
      saved.restored_state_original.unwrap().resolve().unwrap().state_wire(),
      settled.wire(),
    )
    db.close_checked().unwrap()
  }
}

///|
test "signed Target rejection observes the stopped producer in a Journal read snapshot" {
  let {
    database,
    journal,
    request,
    reference,
    reviewer,
    account,
    target,
    before,
    allowed,
    persisted,
    ..
  } = target_read_test_original("target-read-rejected-snapshot")
  let operations = standalone_journal_access(database)
  let at = "2026-10-10T00:01:00.000Z"
  let waiting = journal
    .wait_effect_checkpoint_with_operations(
      request,
      allowed,
      persisted,
      before.revision,
      target.review.resume_binding(),
      [],
      at,
      () => true,
      operations~,
      target=Some(target),
      stage_review=Some(() => Ok(())),
    )
    .unwrap()
  let checkpoint = waiting.checkpoint.unwrap()
  journal
  .transaction_with_reads(() => {
    journal
    .saved_run_state_locked(reference, request)
    .bind(row => {
      journal.retain_checkpoint_producer_stop_locked(
        row.0,
        row.1,
        checkpoint,
        at,
        () => true,
        operations,
      )
    })
  })
  .unwrap()
  let limits = native_checkpoint_limits()
  let writer = @encode.writer(
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  emit_saved_effect_resolution(
    writer,
    target.artifact,
    reviewer.reviewer_id,
    "rejected",
    at,
  )
  let proof = @checkpoint.prepare_resolution_proof(
    target.artifact,
    @encode.finish(writer),
    limits,
  ).unwrap()
  let signature = "A".repeat(86) + "=="
  let wire = @checkpoint.seal_prepared_resolution_proof(
    proof,
    reviewer.key_id,
    signature,
  ).unwrap()
  let admitted = @checkpoint.admit_checkpoint_resolution(
    target.artifact,
    wire,
    None,
    {
      key_id: reviewer.key_id,
      reviewer_id: reviewer.reviewer_id,
      expected_authority_scope_cid: target.review.context_cid,
      authority_context_cid: target.review.context_cid,
      policy_cid: account.configuration_cid(),
      proof_preimage: proof.preimage(),
    },
    [reviewer],
    at,
    limits,
  ).unwrap()
  let answer = @checkpoint.seal_verified_resolution(
    admitted, "host-key", signature, limits,
  ).unwrap()
  guard checkpoint.prepare_verified_answer(
      answer,
      at,
      limits,
      check_commit_deadline=true,
      cancellation_requested=false,
    )
    is Ok(WriteCheckpointAnswer(rejected)) else {
    fail("missing signed Target rejection")
  }
  journal
  .transaction_with_reads(() => {
    journal.save_observed_run(
      { ..waiting, checkpoint: Some(rejected), },
      waiting,
      operations,
    )
  })
  .unwrap()
  |> ignore

  let calls = []
  let reads = journal_test_read_access(database, calls)
  client_journal_transaction_operation(database, JournalReadBegin, Some(reads)).unwrap()
  assert_false(journal.transaction_active)
  let (submitted, run) = journal
    .saved_run_state_locked(reference, request, reads=Some(reads))
    .unwrap()
  calls.clear()
  assert_true(
    journal.checkpoint_locator_by_id_locked(
      @host.client_request_authority_scope_cid(request),
      target.artifact.checkpoint.checkpoint_id,
      reads=Some(reads),
    )
    is Err(CustodyLost),
  )
  assert_true(calls.is_empty())
  let location = submitted.stopped_waiting_exit_locator(run, reads).unwrap()
  assert_true(
    location is Some(locator) && locator.waiting_revision == waiting.revision,
  )
  assert_eq(calls.length(), 1)
  let (restored, needs_model) = restore_native_saved_run_state(
    submitted,
    run,
    checkpoint_locator=location,
  ).unwrap()
  assert_false(needs_model)
  let restored = restored.unwrap()
  assert_eq(restored.control_revision(), waiting.revision + 1L)
  assert_true(restored.is_unpublished_terminal())
  let observed = restored.owner_observation().unwrap()
  assert_eq(observed.status, @publication.Cancelled)
  assert_true(observed.physical_stop_confirmed)
  // The stopped checkpoint projection does not carry a returned Resume state.
  assert_true(restored.original is None)
  assert_true(native_model_resume_observation(None, None) is None)
  client_journal_transaction_operation(database, JournalRollback, Some(reads)).unwrap()
  database.close_checked().unwrap()
}

///|
async test "a pending Model keeps the same entered target claim beyond thirty seconds" {
  let (fixture, start, clock) = entered_target_read_test("target-model-renew")
  let { journal, database, request, .. } = fixture
  let operations = journal_test_operation_access(database, [])
  let owner = start.target_claim().unwrap()
  let lease = owner.lease
  let initial = clock.val
  let revision = start.observed_revision
  let renew = current => {
    journal.renew_effect_resume_with_operations(
      lease,
      current,
      owner.clock,
      operations,
      target_owner=Some(start),
    )
  }
  clock.val += 9999L
  renew(() => start.target_model_current()).unwrap()
  assert_eq(start.observed_revision, revision)
  clock.val += 1L
  assert_true(renew(() => false) is Err(AuthorizationDenied))
  assert_eq(lease.acknowledged_expiry_ms, initial + 30000L)
  assert_true(
    journal.renew_effect_resume_with_operations(
      lease,
      () => true,
      owner.clock,
      operations,
    )
    is Err(CustodyLost),
  )
  let mut sends = 0
  let mut stops = 0
  let mut renewals = 0
  let result = owner.wait_for_target_model(
    async fn() noraise {
      sends += 1
      for _ in 0..<10 {
        if renewals == 3 || stops != 0 {
          break
        }
        @async.sleep(0)
      }
      {
        start: HttpEntered,
        receipt: None,
        transport_eof: true,
        stop_pending: None,
      }
    },
    pending => {
      guard pending() && renew(() => start.target_model_current()) is Ok(_) else {
        return false
      }
      renewals += 1
      clock.val += if renewals == 3 { 5000L } else { 10000L }
      true
    },
    () => stops += 1,
  )
  assert_true(result is Some({ start: HttpEntered, transport_eof: true, .. }))
  assert_eq((sends, stops, renewals), (1, 0, 3))
  assert_eq(clock.val - initial, 35000L)
  assert_eq(lease.acknowledged_expiry_ms, initial + 60000L)
  assert_eq(start.observed_revision, revision + 3L)
  let run = journal.retained(request).unwrap().unwrap()
  assert_true(start.owns_target_model_run(run))
  let checkpoint = run.checkpoint.unwrap()
  let intent = checkpoint.resume_intent.unwrap()
  assert_eq(checkpoint.source_read_entered_generation, Some(1L))
  assert_eq(intent.generation, 1L)
  assert_eq(intent.claimant, "reader")
  assert_eq(intent.lease_expires_ms, lease.acknowledged_expiry_ms)
  assert_true(checkpoint.effect_ledger.is_empty())
  clock.val = intent.lease_expires_ms
  assert_true(renew(() => true) is Err(Checkpoint(StaleRevision)))
  assert_eq(start.observed_revision, run.revision)
  assert_false(start.owns_target_model_run(run))
  database.close_checked().unwrap()
}

///|
test "an unacknowledged target renewal cannot advance the live owner" {
  let (fixture, start, clock) = entered_target_read_test("target-model-ack")
  let { database, journal, request, .. } = fixture
  let access = journal_test_operation_access(database, [])
  let operations = {
    ..access,
    reads: {
      ..access.reads,
      transaction: step => {
        let observed = (access.reads.transaction)(step)
        if step is JournalCommit && observed is Ok(_) {
          Err(ScopeStep(@sqlite.Commit, OriginalResourceScopePending, None))
        } else {
          observed
        }
      },
    },
  }
  let claim = start.target_claim().unwrap()
  let previous = claim.lease.acknowledged_expiry_ms
  let before = start.observed_revision
  clock.val += 10000L
  assert_true(
    journal.renew_effect_resume_with_operations(
      claim.lease,
      () => start.target_model_current(),
      claim.clock,
      operations,
      target_owner=Some(start),
    )
    is Err(_),
  )
  assert_eq(claim.lease.acknowledged_expiry_ms, previous)
  assert_eq(start.observed_revision, before)
  let row = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  let original = read_run_record(row).unwrap()
  assert_eq(original.revision, before + 1L)
  assert_false(start.owns_target_model_run(original))
  database.close_checked().unwrap()
}

///|
async test "Host return addresses only a borrowed flight and cancellation addresses the original Run once" {
  let key : NativeLocalSourceControlKey = {
    namespace_id: "targets",
    scope: "scope",
    definition_cid: "run",
  }
  let events : Array[String] = []
  let control : NativeLocalSourceControl = {
    key,
    publication_store: None,
    cancel: Some(() => events.push("run")),
    return_physical: None,
    reading: false,
    stop_requested: false,
  }
  control.request_physical_return()
  assert_true(events.is_empty())
  control.with_physical_stop(() => events.push("first"), () => {
    control.request_physical_return()
  })
  control.request_physical_return()
  assert_eq(events, ["first"])
  assert_false(control.stop_requested)
  control.request_cancellation({ ..key, definition_cid: "other", })
  assert_false(control.stop_requested)
  control.with_physical_stop(() => events.push("next"), () => {
    control.request_cancellation(key)
    control.request_cancellation(key)
  })
  assert_eq(events, ["first", "next", "run"])
  assert_true(control.stop_requested)
  control.with_physical_stop(() => events.push("late"), () => ())
  assert_eq(events, ["first", "next", "run", "late"])
}
