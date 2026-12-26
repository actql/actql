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
    _retained_physical_start_revision: None,
    observed_revision: original.revision,
    target_reads: Some({
      request,
      inventory,
      authority: reviewer.reviewer_id,
      permits: [(permit, current)],
      clock: () => @values.epoch_milliseconds_timestamp(now.val).unwrap(),
    }),
    target_claim: Some({
      lease: {
        journal,
        request,
        checkpoint_cid: target.artifact.checkpoint_cid,
        resolution_cid: entered.resolution_cid.unwrap(),
        intent_id: entered.resume_intent_id.unwrap(),
        claim,
        lease_ms: 30000L,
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
test "target Source failure and an expired entered generation settle only their original Run" {
  for expired in [false, true] {
    let name = "client-target-read-stop-" + expired.to_string()
    let (fixture, start, clock) = entered_target_read_test(name)
    let { journal, database, request, reference, .. } = fixture
    let operations = journal_test_operation_access(database, [])
    let reads = Some(operations.reads)
    guard start.effect_work_start() is ResumedTargetReadValuesStart(live) else {
      fail("target read was treated as an initial physical start")
    }
    let claim = start.target_claim.unwrap()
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
    let (code, message) = NativeLocalFileEffectTerminalFailure::SourceRefused(
      HttpStatus(503),
    ).diagnostic()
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
      assert_true(settled.wire().contains("ACTQL_E_SOURCE_HTTP_REJECTED"))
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
