///|
fn target_read_fixture(
  resources : Array[String],
) -> (
  ClientEffectReadInventory,
  @authorization.AdmittedAccountConfiguration,
  @checkpoint.ReviewerAuthority,
  @checkpoint.CheckpointRequest,
) {
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"review","outcome":"delegate","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["metadata","row"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let (allowed, definition, dates) = checkpoint_binding_fixture()
  let request = prepare_client_original_effect_request_identity(
    allowed.compilation.owner,
    "sha256:" + "a".repeat(64),
    "submitted",
  ).unwrap()
  let inventory = prepare_client_effect_read_inventory(
    request,
    "sha256:" + "c".repeat(64),
    "owner",
    allowed,
    definition,
    [
      {
        connection: "site",
        binding_cid: "sha256:" + "b".repeat(64),
        resources,
      },
    ],
  ).unwrap()
  (
    inventory,
    @authorization.admit_account_configuration_json(account).unwrap(),
    { reviewer_id: "reviewer", key_id: "review-key", },
    dates,
  )
}

///|
test "preflight inventories one read per tuple and binds the exact original submission" {
  let (inventory, account, reviewer, dates) = target_read_fixture([
    "metadata", "row", "metadata",
  ])
  assert_eq(inventory.length(), 2)
  let first = inventory.review(0, account).unwrap()
  let second = inventory.review(1, account).unwrap()
  assert_eq(first.tuple.resource, "metadata")
  assert_eq(second.tuple.resource, "row")
  assert_eq(first.checkpoint_id, "original-run-target-0")
  assert_eq(second.checkpoint_id, "original-run-target-1")
  let { artifact, gate, .. } = first
    .seal(account, reviewer, dates.created_at, dates.expires_at)
    .unwrap()
  assert_eq(artifact.checkpoint.kind, @checkpoint.ReadAccess)
  assert_eq(artifact.checkpoint.subject, dates.subject)
  assert_true(first.matches_checkpoint(artifact, gate, reviewer))
  assert_false(second.matches_checkpoint(artifact, gate, reviewer))
  assert_false(
    first.matches_checkpoint(artifact, gate, { ..reviewer, key_id: "changed", }),
  )
  assert_eq(
    client_effect_read_checkpoint_review_body(artifact, first.wire, 65536, _ => {
      true
    }),
    Ok(@utf8.encode(first.checkpoint_id + "\n" + first.wire)),
  )
  let binding = "sha256:" + "b".repeat(64)
  let submission = "sha256:" + "c".repeat(64)
  let other = "sha256:" + "d".repeat(64)
  for
    (intent, selected, connection) in [
      (other, binding, "site"),
      (submission, other, "site"),
      (submission, binding, "another"),
    ] {
    let current = prepare_client_effect_read_inventory(
      inventory.owner.request,
      intent,
      "owner",
      inventory.owner.allowed,
      inventory.owner.definition,
      [
        {
          connection,
          binding_cid: selected,
          resources: ["metadata", "row", "metadata"],
        },
      ],
    ).unwrap()
    assert_false(
      current.review(0, account).unwrap().continuation() == first.continuation(),
    )
    assert_false(
      current
      .review(0, account)
      .unwrap()
      .matches_checkpoint(artifact, gate, reviewer),
    )
  }
  assert_true(
    first.seal(account, reviewer, dates.created_at, "2026-10-11T00:00:00.000Z")
    is Err(Expired),
  )
  assert_true(
    prepare_client_effect_read_inventory(
      inventory.owner.request,
      submission,
      "owner",
      inventory.owner.allowed,
      inventory.owner.definition,
      [],
    )
    is Err(InvalidMaterial),
  )
}

///|
test "target acquisition permits cannot authorize another tuple or an Effect commit" {
  let (inventory, account, reviewer, dates) = target_read_fixture([
    "metadata", "row",
  ])
  let first = inventory.review(0, account).unwrap()
  let second = inventory.review(1, account).unwrap()
  let actor = reviewer.reviewer_id
  let request = first.decision(account, actor).unwrap()
  let binding : @authorization.AnswerBinding = {
    subject: request.subject(),
    authority: actor,
  }
  let answer = @authorization.admit_host_answer(
    request,
    Permit(binding, ["invocation_scope_approved"]),
  ).unwrap()
  let permit = first.authorize(account, actor, answer).unwrap()
  assert_true(permit.current(inventory, account, first.tuple, dates.created_at))
  assert_false(
    permit.current(inventory, account, second.tuple, dates.created_at),
  )
  assert_false(
    permit.current(
      inventory,
      account,
      { ..first.tuple, operation: "effect", },
      dates.created_at,
    ),
  )
  assert_true(
    second.authorize(account, actor, answer) is Err(AuthorizationDenied),
  )
  assert_true(
    first.authorize(account, "another", answer) is Err(AuthorizationDenied),
  )
  for
    refused in [
      @authorization.Defer(request.subject()),
      @authorization.Reject(binding),
    ] {
    let action = @authorization.admit_host_answer(request, refused).unwrap()
    assert_true(
      first.authorize(account, actor, action) is Err(AuthorizationDenied),
    )
  }
}

///|
/// Exercise the common proof codec and journal transitions. The fixed bytes
/// stand in only for the physical verifier in this pure protocol test.
fn target_read_answer(
  inventory : ClientEffectReadInventory,
  review : ClientEffectReadReview,
  account : @authorization.AdmittedAccountConfiguration,
  reviewer : @checkpoint.ReviewerAuthority,
  dates : @checkpoint.CheckpointRequest,
  approved : Bool,
  approval_scope? : String,
) -> (ClientCheckpointJournalRecord, @checkpoint.VerifiedResolution) raise {
  let limits = client_checkpoint_journal_limits()
  let { artifact, gate, .. } = review
    .seal(account, reviewer, dates.created_at, dates.expires_at)
    .unwrap()
  let (record, _) = stage_client_waiting_checkpoint_record(
    inventory.owner.definition,
    artifact,
    ["published"],
    [],
    review.resume_binding(),
    dates.created_at,
    limits,
    effect_authorization=Some(gate),
  ).unwrap()
  let signed_scope = approval_scope.unwrap_or(review.scope_cid)
  let (verified, wire, evidence, signature) = checked_preflight_answer(
    artifact,
    inventory.owner.prepared_invocation_cid,
    review.context_cid,
    account.configuration_cid(),
    reviewer,
    approved,
    signed_scope,
  )
  if approved && signed_scope == review.scope_cid {
    guard record.prepare_verified_answer(
        verified,
        dates.created_at,
        limits,
        check_commit_deadline=true,
        cancellation_requested=false,
      )
      is Ok(WriteCheckpointAnswer(committed)) else {
      fail("answer could not enter the journal")
    }
    // The archive's closed record is the only input to a duplicate. The
    // challenge verifies both received proofs without a new signing offer.
    let repeated = prepare_client_configured_checkpoint_resolution(
      artifact.checkpoint_cid,
      wire,
      evidence,
      dates.created_at,
      () => true,
      limits,
      (_, _, _) => true,
      key => {
        if key == reviewer.key_id {
          Some({
            registration: reviewer,
            policy_cid: account.configuration_cid(),
          })
        } else {
          None
        }
      },
      id => {
        if id == review.checkpoint_id {
          Ok(ClosedEffectResolutionRecord(inventory.owner.request, committed))
        } else {
          Err(ClientEffectResolutionOriginalIssue::InvalidOriginal)
        }
      },
      issue => issue,
    ).unwrap()
    let checked : Array[String] = []
    let repeated = repeated
      .verified(() => true, (key, cid, proof) => {
        checked.push(cid)
        key == reviewer.key_id && proof == signature
      })
      .unwrap()
    assert_eq(checked.length(), 2)
    assert_true(
      repeated.closed_answer() is Some(RepeatAnswer(Approved, cid, answer)) &&
      cid == artifact.checkpoint_cid &&
      Some(answer) == committed.resolution_cid,
    )
    assert_true(repeated.pending_read_resume() is None)
  }
  (record, verified)
}

///|
test "stored target decision is single-subject, current and bound to the earlier invocation" {
  let (inventory, account, reviewer, dates) = target_read_fixture([
    "metadata", "row",
  ])
  let first = inventory.review(0, account).unwrap()
  let second = inventory.review(1, account).unwrap()
  let limits = client_checkpoint_journal_limits()
  for
    (approved, approval_scope) in [
      (true, first.scope_cid),
      (false, first.scope_cid),
      (true, inventory.owner.prepared_invocation_cid),
      (true, second.scope_cid),
      (true, "sha256:" + "9".repeat(64)),
    ] {
    let (record, answer) = target_read_answer(
      inventory,
      first,
      account,
      reviewer,
      dates,
      approved,
      approval_scope~,
    )
    assert_true(
      record.target_review_matches(inventory.owner.request, first.wire, limits),
    )
    let admission = client_standard_effect_computation_limits().effects
    assert_true(
      record.target_review_matches(inventory.owner.request, first.wire, {
        ..limits,
        max_nodes: admission.max_admission_nodes,
      }),
    )
    assert_false(
      record.target_review_matches(inventory.owner.request, second.wire, limits),
    )
    assert_false(
      record.target_review_matches(
        inventory.owner.request,
        first.wire + " ",
        limits,
      ),
    )
    assert_false(
      ({ ..record, effect_authorization: None, } : ClientCheckpointJournalRecord).target_review_matches(
        inventory.owner.request,
        first.wire,
        limits,
      ),
    )
    let continuation = first.continuation()
    let subject = first
      .signing_subject(record, reviewer, continuation, first.wire)
      .unwrap()
    assert_eq(
      subject,
      @credential.ReadAccessSigningSubject(
        prepared_invocation_cid=inventory.owner.prepared_invocation_cid,
        unit_definition_cid=inventory.owner.unit_definition_cid,
        read_scope_cid=first.scope_cid,
      ),
    )
    for
      (signer, original, wire) in [
        ({ ..reviewer, key_id: "changed", }, continuation, first.wire),
        (reviewer, continuation + " ", first.wire),
        (reviewer, continuation, second.wire),
      ] {
      assert_true(
        first.signing_subject(record, signer, original, wire)
        is Err(InvalidMaterial),
      )
    }
    let decide = (candidate : ClientCheckpointJournalRecord, cancelled) => {
      candidate.prepare_verified_answer(
        answer,
        dates.created_at,
        limits,
        check_commit_deadline=true,
        cancellation_requested=cancelled,
      )
    }
    if approved {
      assert_true(decide(record, true) is Err(CancelledCheckpointApproval))
    }
    guard decide(record, false) is Ok(WriteCheckpointAnswer(saved)) else {
      fail("original answer did not commit")
    }
    let restored = decode_client_checkpoint_journal_row(
      client_checkpoint_journal_row_body(saved).unwrap(),
      inventory.owner.definition,
      limits,
    ).unwrap()
    assert_true(decide(restored, false) is Ok(RetainCheckpointAnswer))
    let permit = first.restore_permit(
      account,
      reviewer,
      restored,
      dates.created_at,
    )
    if approved && approval_scope == first.scope_cid {
      let permit = permit.unwrap()
      assert_true(
        permit.current(inventory, account, first.tuple, dates.created_at),
      )
      assert_false(
        permit.current(inventory, account, first.tuple, dates.expires_at),
      )
      assert_true(
        first.restore_permit(account, reviewer, restored, dates.expires_at)
        is Err(Expired),
      )
      assert_true(
        first.restore_permit(
          account,
          { ..reviewer, key_id: "another", },
          restored,
          dates.created_at,
        )
        is Err(AuthorizationDenied),
      )
    } else {
      assert_true(permit is Err(AuthorizationDenied))
    }
    assert_true(
      second.restore_permit(account, reviewer, restored, dates.created_at)
      is Err(AuthorizationDenied),
    )
  }
}

///|
test "claimed read atomically archives the signed original before another target or commit" {
  let (inventory, account, reviewer, dates) = target_read_fixture([
    "metadata", "row",
  ])
  let first = inventory.review(0, account).unwrap()
  let second = inventory.review(1, account).unwrap()
  let limits = client_checkpoint_journal_limits()
  let (record, answer) = target_read_answer(
    inventory, first, account, reviewer, dates, true,
  )
  let at = dates.created_at
  let clock = @values.timestamp_epoch_milliseconds(at).unwrap()
  guard record.prepare_verified_answer(
      answer,
      at,
      limits,
      check_commit_deadline=true,
      cancellation_requested=false,
    )
    is Ok(WriteCheckpointAnswer(saved)) else {
    fail("missing pending target")
  }
  let claim : @checkpoint.ResumeClaim = { generation: 1L, claimant: "reader", }
  let claimed = {
    ..saved,
    resume_intent: Some({
      state: @checkpoint.ResumeClaimed,
      generation: claim.generation,
      claimant: claim.claimant,
      lease_expires_ms: clock + 1000L,
    }),
  }
  let prior = client_checkpoint_journal_row_body(claimed).unwrap()
  let binding = "original-store"
  let request = inventory.owner.request
  let run : ClientRunJournalEncoding = {
    request,
    definition: inventory.owner.definition,
    dispatch_reserved: true,
    physical_start_claimed: true,
    cancellation_head: None,
    publication_binding: Some(binding),
    publication_policy_originals: None,
    effect_material_originals: Some("accepted"),
    task_materials_cid: None,
    source_progress: Some("[]"),
    checkpoint: Some(prior),
    debug_park: None,
  }
  let before : ClientJournalPhysicalRow = {
    key: client_request_scope_cid(request),
    body: client_run_journal_row_body(run).unwrap(),
    revision: 4L,
  }
  let (locator, _) = client_waiting_checkpoint_indexes(
    request,
    run.definition,
    record.artifact,
    2L,
    at,
  ).unwrap()
  let permit = first.restore_permit(account, reviewer, claimed, at).unwrap()
  let original : ClientEffectClosedOriginal = {
    request,
    current: Some((before, (run, None, None))),
    checkpoint: claimed,
    companion: false,
    approval: permit.approval,
  }
  let intent = claimed.resume_intent_id.unwrap()
  let acquire = (owner, lease, store, now) => {
    original.admit_target_resume(request, permit, owner, lease, store, now)
  }
  assert_true(
    acquire("unrelated", claim, binding, clock)
    is Err(ResumeOriginalUnavailable),
  )
  assert_true(
    acquire(intent, claim, "other", clock) is Err(ResumeOriginalUnavailable),
  )
  assert_true(
    acquire(intent, { ..claim, generation: 2L, }, binding, clock)
    is Err(ResumeClaimStale),
  )
  assert_true(
    acquire(intent, claim, binding, clock + 1000L) is Err(ResumeClaimStale),
  )
  let entered = {
    ..claimed,
    source_read_entered_generation: Some(claim.generation),
  }
  let reopened = decode_client_checkpoint_journal_row(
    client_checkpoint_journal_row_body(entered).unwrap(),
    inventory.owner.definition,
    limits,
  ).unwrap()
  assert_eq(reopened.source_read_entered_generation, Some(claim.generation))
  let consumed : ClientEffectClosedOriginal = {
    ..original,
    checkpoint: reopened,
  }
  assert_eq(consumed.pending_approved_read_run(), None)
  assert_true(
    consumed.prepare_resume(
      "next-reader",
      clock + 1001L,
      1000L,
      first.resume_binding(),
      (_, _, _) => Ok(()),
    )
    is Ok(EffectResumeBusy),
  )
  assert_true(
    client_checkpoint_journal_row_body({
      ..claimed,
      source_read_entered_generation: Some(claim.generation + 1L),
    })
    is Err(_),
  )
  let active = acquire(intent, claim, binding, clock).unwrap()
  let target = second.seal(account, reviewer, at, dates.expires_at).unwrap()
  let preview = @checkpoint.seal_checkpoint(dates, limits).unwrap()
  let replace = (gate, next, original, fund) => {
    active.prepare_waiting(
      original,
      next,
      first.resume_binding(),
      gate,
      at,
      (_, _, _) => fund,
      _ => Ok(()),
      source_update=None,
    )
  }
  assert_true(
    replace(None, target.artifact, locator, true)
    is Err(ReplacementOriginalChanged),
  )
  assert_true(
    replace(Some(target), record.artifact, locator, true)
    is Err(ReplacementOriginalChanged),
  )
  assert_true(
    replace(Some(target), target.artifact, locator, false)
    is Err(ReplacementCapacityExceeded),
  )
  let expires = permit.approval.unwrap().expires_at.unwrap()
  assert_true(
    active.prepare_waiting(
      locator,
      target.artifact,
      first.resume_binding(),
      Some(target),
      expires,
      (_, _, _) => true,
      _ => Ok(()),
      source_update=None,
    )
    is Err(ReplacementLeaseEnded),
  )
  for (gate, next) in [(Some(target), target.artifact), (None, preview)] {
    let replacement = replace(gate, next, locator, true).unwrap()
    assert_true(replacement.write_plan(clock + 999L) is Ok(_))
    assert_true(
      replacement.write_plan(clock + 1000L) is Err(ReplacementLeaseEnded),
    )
    let plan = replacement.write_plan(clock).unwrap()
    assert_eq(replacement.prior_waiting_revision, 2L)
    assert_eq(replacement.next.artifact, next)
    assert_eq(replacement.next.state.status, @publication.WaitingCheckpoint)
    assert_true(replacement.next.verified_wire is None)
    assert_true(replacement.next.resume_intent is None)
    for
      (row, expected) in [
        (plan.guards[0].row, before),
        (plan.guards[1].row, locator),
      ] {
      assert_eq(row.key, expected.key)
      assert_eq(row.revision, expected.revision)
      assert_eq(row.body, expected.body)
    }
    let locator_mutation = plan.mutations
      .iter()
      .find_first(row => {
        row.target.namespace_name == "client_checkpoint_id_index" &&
        row.target.key == locator.key
      })
      .unwrap()
    assert_eq(locator_mutation.expected_revision, Some(locator.revision))
    let location = decode_client_checkpoint_locator({
      key: locator.key,
      revision: 1L,
      body: locator_mutation.body,
    }).unwrap()
    assert_eq(location.waiting_revision, replacement.prior_waiting_revision)
    let stored = read_client_checkpoint_archive(
      location,
      (table, key) => {
        Ok(
          plan.mutations
          .iter()
          .find_first(row => {
            row.target.namespace_name == table && row.target.key == key
          })
          .map(row => {
            key,
            revision: row.successor_revision(),
            body: row.body,
          }),
        )
      },
      (_, _, _) => Ok(()),
      "missing archive",
    )
    assert_eq(stored, Ok(prior))
    let run_mutation = plan.mutations
      .iter()
      .find_first(row => {
        row.target.namespace_name == "client_runs" &&
        row.target.key == before.key
      })
      .unwrap()
    assert_eq(run_mutation.expected_revision, Some(before.revision))
    assert_eq(
      plan.mutations
      .iter()
      .any(row => row.target.namespace_name == "client_effect_custody"),
      gate is None,
    )
  }
}

///|
test "cancelled target and unclaimed approval never reopen or consume a ledger" {
  let (inventory, account, reviewer, dates) = target_read_fixture(["metadata"])
  let review = inventory.review(0, account).unwrap()
  let limits = client_checkpoint_journal_limits()
  let (waiting, verified) = target_read_answer(
    inventory, review, account, reviewer, dates, true,
  )
  let at = dates.created_at
  guard waiting.prepare_verified_answer(
      verified,
      at,
      limits,
      check_commit_deadline=true,
      cancellation_requested=false,
    )
    is Ok(WriteCheckpointAnswer(approved)) else {
    fail("missing pending target")
  }
  for before in [waiting, approved] {
    guard client_cancel_paused_checkpoint_record(
        before,
        () => "sha256:" + "e".repeat(64),
        () => at,
        () => false,
      )
      is Ok(Some(exited)) else {
      fail("missing cancellation exit")
    }
    let closed = decode_client_checkpoint_journal_row(
      client_checkpoint_journal_row_body(exited).unwrap(),
      inventory.owner.definition,
      limits,
    ).unwrap()
    assert_eq(closed.state.status, @publication.Cancelled)
    assert_true(
      review.restore_permit(account, reviewer, closed, at)
      is Err(AuthorizationDenied),
    )
    assert_true(closed.effect_ledger.is_empty())
    assert_eq(
      closed.is_unsent_cancelled_effect(),
      before.resolution_cid is None,
    )
    if before.resolution_cid is None {
      for present in [true, false] {
        let checked = confirm_client_unsent_effect_ledger_witness(
          inventory.owner.request,
          inventory.owner.definition,
          closed,
          (table, key) => {
            if table != "client_effect_custody" {
              return Err("wrong owner")
            }
            if present {
              Ok(Some({ key, revision: 0L, body: b"unexpected", }))
            } else {
              Ok(None)
            }
          },
          "custody lost",
        )
        assert_eq(checked, if present { Err("custody lost") } else { Ok(()) })
      }
    }
  }
}

///|
test "a signed target rejection projects only its own stopped waiting producer" {
  let (inventory, account, reviewer, dates) = target_read_fixture([
    "metadata", "row",
  ])
  let review = inventory.review(0, account).unwrap()
  let limits = client_checkpoint_journal_limits()
  let (waiting, signed) = target_read_answer(
    inventory, review, account, reviewer, dates, false,
  )
  let at = dates.created_at
  guard waiting.prepare_verified_answer(
      signed,
      at,
      limits,
      check_commit_deadline=true,
      cancellation_requested=false,
    )
    is Ok(WriteCheckpointAnswer(rejected)) else {
    fail("missing committed target rejection")
  }
  let checkpoint = decode_client_checkpoint_journal_row(
    client_checkpoint_journal_row_body(rejected).unwrap(),
    inventory.owner.definition,
    limits,
  ).unwrap()
  let waiting_revision = 7L
  let request = inventory.owner.request
  let scope = client_request_authority_scope_cid(request)
  fn locator(artifact : @checkpoint.SealedCheckpoint, revision : Int64) {
    decode_client_checkpoint_locator({
      key: client_checkpoint_locator_key(
        scope,
        artifact.checkpoint.checkpoint_id,
      ),
      body: client_checkpoint_locator_body(request, artifact, revision).unwrap(),
      revision: 0L,
    }).unwrap()
  }
  let original_locator = locator(waiting.artifact, waiting_revision)
  let other = inventory
    .review(1, account)
    .unwrap()
    .seal(account, reviewer, at, dates.expires_at)
    .unwrap()
  let foreign_locator = locator(other.artifact, waiting_revision)
  let run_id = waiting.state.run_id
  let running = @checkpoint.issue_lifecycle_run_state(
    run_id,
    @publication.Running,
    at,
    waiting.declared_results,
    limits,
  ).unwrap()
  fn verify(physical_close_confirmed, suspended, located, expected) raise {
    let control : @publication.RunControlFacts = {
      revision: waiting_revision.to_int(),
      cancellation_requested: false,
      physically_unstarted: false,
      pre_dispatch_failure_confirmed: false,
      physical_close_confirmed,
    }
    let observation = @publication.prepare_run_state_observation(
      running,
      run_id,
      8L,
      65536,
      8192,
      64,
      control=Some(control),
    ).unwrap()
    let original = prepare_client_unpublished_run_state_original(
      inventory.owner.definition,
      observation.wire(8L).unwrap(),
    ).unwrap()
    let retained = admit_client_retained_run_state_original(
      inventory.owner.definition,
      original.wire(),
      8L,
      observation.key(),
    ).unwrap()
    let restored : Result[
      ClientSavedRunState?,
      ClientSavedRunStateRestoreIssue[Unit],
    ] = restore_client_saved_run_state(
      inventory.owner.definition,
      8L,
      Some(suspended),
      Some(original.wire()),
      Some((8L, Some(observation.key()))),
      Some(retained),
      checkpoint_control=Some({
        ..control,
        revision: 8,
        physical_close_confirmed: false,
      }),
      checkpoint_locator=located,
    )
    let state = restored.unwrap().unwrap()
    assert_eq(state.control_revision, 8L)
    assert_eq(state.owner_observation.physical_stop_confirmed, expected)
    if physical_close_confirmed {
      assert_eq(state.owner_observation.status, @publication.Cancelled)
      assert_true(state.original is None)
    }
  }
  verify(true, checkpoint, Some(original_locator), true)
  verify(false, checkpoint, Some(original_locator), false)
  verify(true, checkpoint, None, false)
  verify(true, checkpoint, Some(foreign_locator), false)
  verify(true, checkpoint, Some(locator(waiting.artifact, 6L)), false)
  verify(
    true,
    { ..checkpoint, source_read_entered_generation: Some(1L), },
    Some(original_locator),
    false,
  )
}
