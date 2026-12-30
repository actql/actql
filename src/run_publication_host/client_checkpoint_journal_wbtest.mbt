///|
fn checkpoint_journal_test_binding() -> @checkpoint.ResumeBinding {
  {
    authorization_context_cid: "sha256:" + "2".repeat(64),
    environment_binding_cid: "sha256:" + "b".repeat(64),
  }
}

///|
test "portable original resume row preserves exact decimal bytes and retained binding" {
  let binding = checkpoint_journal_test_binding()
  let pending : @checkpoint.ResumeIntentView = {
    state: ResumePending,
    generation: 0L,
    claimant: "",
    lease_expires_ms: 0L,
  }
  let pending_wire = "{\"claimant\":\"\",\"generation\":\"0\",\"lease_expires_ms\":\"0\",\"state\":\"pending\"}"
  assert_eq(client_checkpoint_resume_row_body(pending), pending_wire)
  assert_eq(
    decode_client_checkpoint_resume_row(pending_wire, binding),
    Some(pending),
  )
  let claimed : @checkpoint.ResumeIntentView = {
    state: ResumeClaimed,
    generation: 9223372036854775806L,
    claimant: "original-host",
    lease_expires_ms: 9007199254740991L,
  }
  let claimed_wire = "{\"claimant\":\"original-host\",\"generation\":\"9223372036854775806\",\"lease_expires_ms\":\"9007199254740991\",\"state\":\"claimed\"}"
  assert_eq(client_checkpoint_resume_row_body(claimed), claimed_wire)
  assert_eq(
    decode_client_checkpoint_resume_row(claimed_wire, binding),
    Some(claimed),
  )
}

///|
test "portable resume row refuses noncanonical overflow and incomplete completion originals" {
  let binding = checkpoint_journal_test_binding()
  let original = "{\"claimant\":\"original-host\",\"generation\":\"1\",\"lease_expires_ms\":\"100\",\"state\":\"claimed\"}"
  for
    wire in [
      original + " ",
      original.replace_all(old="\"1\"", new="\"01\""),
      original.replace_all(old="\"1\"", new="\"9223372036854775807\""),
      original.replace_all(old="\"100\"", new="\"9007199254740992\""),
      original.replace_all(old="\"original-host\"", new="\"\""),
      original.replace_all(old="\"claimed\"", new="\"completed\""),
    ] {
    assert_eq(decode_client_checkpoint_resume_row(wire, binding), None)
  }
  assert_eq(
    decode_client_checkpoint_resume_row(original, {
      ..binding,
      authorization_context_cid: "not-an-original-cid",
    }),
    None,
  )
}

///|
test "Source read entry preserves the old bytes until the current generation enters" {
  let binding = checkpoint_journal_test_binding()
  let claim : @checkpoint.ResumeIntentView = {
    state: ResumeClaimed,
    generation: 2L,
    claimant: "original-host",
    lease_expires_ms: 100L,
  }
  let old = "{\"claimant\":\"original-host\",\"generation\":\"2\",\"lease_expires_ms\":\"100\",\"state\":\"claimed\"}"
  let entered = "{\"claimant\":\"original-host\",\"generation\":\"2\",\"lease_expires_ms\":\"100\",\"source_read_entered_generation\":\"2\",\"state\":\"claimed\"}"
  assert_eq(encode_client_checkpoint_resume_row(claim, None), old)
  assert_eq(encode_client_checkpoint_resume_row(claim, Some(2L)), entered)
  assert_eq(
    decode_client_checkpoint_resume_row_for_state(old, binding, false),
    Some((claim, None)),
  )
  assert_eq(
    decode_client_checkpoint_resume_row_for_state(entered, binding, false),
    Some((claim, Some(2L))),
  )
  assert_eq(decode_client_checkpoint_resume_row(entered, binding), None)
  for
    wire in [
      entered.replace_all(
        old="entered_generation\":\"2",
        new="entered_generation\":\"1",
      ),
      entered.replace_all(
        old="entered_generation\":\"2",
        new="entered_generation\":\"02",
      ),
      entered.replace_all(
        old="\"state\":\"claimed\"",
        new="\"state\":\"pending\"",
      ),
    ] {
    assert_eq(
      decode_client_checkpoint_resume_row_for_state(wire, binding, false),
      None,
    )
  }
}

///|
/// These lease tests start with a persisted decision. Assemble its canonical
/// preimage independently of the signing code and verify the restored subject.
fn preflight_resume_test_approval(
  artifact : @checkpoint.SealedCheckpoint,
  kind : String,
  prepared_invocation_cid : String,
  expires : String,
  limits : @checkpoint.WireLimits,
) -> (String, @checkpoint.ResumedApproval) raise {
  let decision = "sha256:" + "7".repeat(64)
  let body =
    $|{"approval_evidence":{"compatibility_approval":{"claim":"invocation_scope_approved","expires_at":"\{expires}","prepared_invocation_cid":"\{prepared_invocation_cid}"},"kind":"\{kind}"},"resolution":{"checkpoint_cid":"\{artifact.checkpoint_cid}","decision":"approved","resolution_cid":"\{decision}"},"verified_reviewer_id":"reviewer","version":"actql-verified-checkpoint-resolution/0.1"}
  let cid = "sha256:" + @sha.text_hex(body).unwrap()
  let wire = body.replace(
    old="\"verified_reviewer_id\"",
    new="\"verified_resolution_cid\":\"\{cid}\",\"verified_reviewer_id\"",
  )
  guard @checkpoint.resumed_approval(wire, limits) is Ok(approval) else {
    fail("could not restore the persisted \{kind} approval")
  }
  assert_eq(approval.prepared_invocation_cid, Some(prepared_invocation_cid))
  assert_eq(approval.verified_resolution_cid, cid)
  assert_eq(approval.resolution_cid, decision)
  (wire, approval)
}

///|
fn checkpoint_journal_test_original() -> (
  ClientCheckpointJournalRecord,
  @publication.PublicationContract,
) {
  let definition = journal_encoding_original().definition
  let limits = client_checkpoint_journal_limits()
  let artifact = @checkpoint.seal_checkpoint(
    {
      checkpoint_id: "original-checkpoint",
      continuation_state_cid: "sha256:" + "3".repeat(64),
      subject: RunUnit(
        run_id="run",
        unit_id="original-unit",
        run_definition_cid=@publication.publication_contract_identity(
          definition,
        ),
      ),
      phase: Commit,
      kind: EffectSet,
      required_artifact_cid: "sha256:" + "4".repeat(64),
      review_projection_cid: "sha256:" + "5".repeat(64),
      requirements: [EffectScopeApproved],
      reason_code: "review_required",
      human_summary: "Original review",
      created_at: "2026-09-18T00:00:01.000Z",
      expires_at: "2026-09-19T00:00:00.000Z",
    },
    limits,
  ).unwrap()
  let updated_at = "2026-09-18T00:00:02.000Z"
  let persisted = @checkpoint.confirm_checkpoint_persisted(
    artifact,
    artifact.wire,
  ).unwrap()
  let state = @checkpoint.admit_run_state_wire(
    @checkpoint.issue_waiting_run_state(
      persisted,
      updated_at,
      ["answer"],
      limits,
    ).unwrap(),
    limits,
  ).unwrap()
  (
    {
      artifact,
      declared_results: ["answer"],
      unknown_effects: [],
      updated_at,
      state,
      resolution_cid: None,
      verified_wire: None,
      resume_intent_id: None,
      resume_intent: None,
      source_read_entered_generation: None,
      settlement_only: false,
      effect_ledger: [],
      binding: checkpoint_journal_test_binding(),
      effect_authorization: None,
    },
    definition,
  )
}

///|
test "cancelling a stopped Effect keeps physical stop without resolving unknown outcomes" {
  let (waiting, definition) = checkpoint_journal_test_original()
  let limits = client_checkpoint_journal_limits()
  let run_id = waiting.state.run_id
  let running = @checkpoint.issue_lifecycle_run_state(
    run_id,
    Running,
    waiting.updated_at,
    waiting.declared_results,
    limits,
  ).unwrap()
  let stop : @publication.RunControlFacts = {
    revision: 9,
    cancellation_requested: false,
    physically_unstarted: false,
    pre_dispatch_failure_confirmed: false,
    physical_close_confirmed: true,
  }
  let observation = @publication.prepare_run_state_observation(
    running,
    run_id,
    9L,
    65536,
    8192,
    64,
    control=Some(stop),
  ).unwrap()
  let original = prepare_client_unpublished_run_state_original(
    definition,
    observation.wire(9L).unwrap(),
  ).unwrap()
  let retained = admit_client_retained_run_state_original(
    definition,
    original.wire(),
    9L,
    observation.key(),
  ).unwrap()
  let unknown = ["original-effect"]
  let state = @checkpoint.issue_revalidation_failed_run_state(
      run_id,
      waiting.updated_at,
      waiting.declared_results,
      unknown,
      limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
    .unwrap()
  let claim : @checkpoint.ResumeIntentView = {
    state: ResumeCompleted,
    generation: 1L,
    claimant: "original-host",
    lease_expires_ms: 0L,
  }
  let completed = {
    ..waiting,
    state,
    unknown_effects: unknown,
    resume_intent: Some(claim),
  }
  fn verify(current, revision, cancelled, expected_stopped) raise {
    let control = {
      ..stop,
      revision,
      cancellation_requested: cancelled,
      physical_close_confirmed: false,
    }
    let restored : Result[
      ClientSavedRunState?,
      ClientSavedRunStateRestoreIssue[Unit],
    ] = restore_client_saved_run_state(
      definition,
      revision.to_int64(),
      Some(current),
      Some(original.wire()),
      Some((9L, Some(observation.key()))),
      Some(retained),
      checkpoint_control=Some(control),
    )
    let saved = restored.unwrap().unwrap()
    assert_eq(
      saved.state_wire,
      checkpoint_journal_status_wire(
        current.state,
        revision.to_int64(),
        control=Some({ ..control, physical_close_confirmed: expected_stopped, }),
      ).unwrap(),
    )
  }
  verify(completed, 9, false, true)
  verify(completed, 10, true, true)
  verify(completed, 10, false, false)
  verify(completed, 11, true, false)
  verify(
    { ..completed, resume_intent: Some({ ..claim, state: ResumeClaimed, }), },
    10,
    true,
    false,
  )
  verify(waiting, 10, true, false)
}

///|
fn checkpoint_journal_dispatch_claim(
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord,
  index : Int32,
  request_fingerprint : String,
) -> ClientEffectDispatchClaim {
  let scope = client_request_logical_scope(request)
  let preview = checkpoint.artifact.checkpoint.required_artifact_cid
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  let correlation = "\"" + index.to_string() + "\""
  let locator = @effect.prepare_logical_item_locator(
    scope, "original-program", "original-node", "WriteOne", correlation, 64, 128,
    16, 4,
  ).unwrap()
  let key = @effect.prepare_effect_dispatch_key(
    scope, preview, correlation, 128, 16, 4,
  ).unwrap()
  let basis = @effect.prepare_effect_ledger_basis(
    scope,
    locator,
    key,
    cid("c"),
    cid("d"),
    cid("e"),
    cid(request_fingerprint),
    cid("0"),
    "unavailable",
    cid("1"),
    cid("2"),
  ).unwrap()
  { locator, key, basis, }
}

///|
test "unsent revalidation closes only the current claim without entered or unknown Effects" {
  let (waiting, _) = checkpoint_journal_test_original()
  let now = 1791514800000L
  let limits = client_checkpoint_journal_limits()
  let state = @checkpoint.issue_lifecycle_run_state(
      waiting.state.run_id,
      Resuming,
      "2026-10-09T03:00:00.000Z",
      waiting.declared_results,
      limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
    .unwrap()
  let intent : @checkpoint.ResumeIntentView = {
    state: ResumeClaimed,
    claimant: "original-owner",
    generation: 2L,
    lease_expires_ms: now + 1L,
  }
  let original = {
    ..waiting,
    state,
    resume_intent_id: Some("original-intent"),
    resume_intent: Some(intent),
  }
  let claim : @checkpoint.ResumeClaim = {
    claimant: intent.claimant,
    generation: intent.generation,
  }
  let request = journal_encoding_original().request
  let basis = checkpoint_journal_dispatch_claim(request, original, 0, "f").basis
  let ledger = client_effect_ledger_wire_limits()
  let prepared = @effect.issue_prepared_effect_ledger_entry(
    basis,
    ledger.max_wire_bytes,
    ledger.max_nodes,
    ledger.max_depth,
  ).unwrap()
  let dispatching = @effect.issue_next_effect_ledger_entry(
    prepared,
    "dispatching",
    None,
    ledger.max_wire_bytes,
    ledger.max_nodes,
    ledger.max_depth,
  ).unwrap()
  let unknown = @effect.issue_next_effect_ledger_entry(
    dispatching,
    "unknown",
    None,
    ledger.max_wire_bytes,
    ledger.max_nodes,
    ledger.max_depth,
  ).unwrap()
  let applied = @effect.issue_next_effect_ledger_entry(
    dispatching,
    "applied",
    Some("sha256:" + "e".repeat(64)),
    ledger.max_wire_bytes,
    ledger.max_nodes,
    ledger.max_depth,
  ).unwrap()
  let unsent = { ..original, effect_ledger: [prepared], }
  assert_true(unsent.has_only_unsent_effect_rows())
  guard client_effect_unsent_checkpoint_successor(
      unsent, "original-intent", claim, now, false, true,
    )
    is Ok((ClosedUnsentEffect(_), Some(saved))) else {
    fail("the exact unsent claim must record its revalidation failure")
  }
  assert_true(saved.state.status is Failed)
  assert_true(saved.state.wire.contains("ACTQL_E_RESUME_REVALIDATION_FAILED"))
  assert_true(saved.resume_intent is Some({ state: ResumeCompleted, .. }))
  assert_eq(saved.effect_ledger.map(entry => entry.cid), [prepared.cid])
  guard client_effect_unsent_checkpoint_successor(
      unsent, "original-intent", claim, now, true, false,
    )
    is Ok((ClosedUnsentEffect(_), Some(cancelled))) else {
    fail("the returned unsent claim must retain its terminal cancellation")
  }
  assert_true(cancelled.state.status is Cancelled)
  assert_true(cancelled.resume_intent is Some({ state: ResumeCompleted, .. }))
  assert_eq(cancelled.effect_ledger.map(entry => entry.cid), [prepared.cid])
  // The stopped approval uses the completed claim above. An unclaimed
  // review uses the original cancelled checkpoint and its untouched ledger.
  let cancelled_review = {
    ..cancelled,
    resume_intent_id: None,
    resume_intent: None,
  }
  assert_true(cancelled_review.is_unsent_cancelled_effect())
  assert_false(waiting.is_unsent_cancelled_effect())
  assert_false(cancelled.is_unsent_cancelled_effect())
  assert_false(
    {
      ..cancelled_review,
      resume_intent_id: Some("original-intent"),
      resume_intent: Some(intent),
    }.is_unsent_cancelled_effect(),
  )
  assert_false(
    { ..cancelled_review, unknown_effects: ["unknown"], }.is_unsent_cancelled_effect(),
  )
  assert_false(
    { ..cancelled_review, settlement_only: true, }.is_unsent_cancelled_effect(),
  )
  let preflight = @checkpoint.seal_checkpoint(
    {
      ..cancelled_review.artifact.checkpoint,
      subject: PrepareAttempt(prepare_attempt_id="prepared"),
      phase: Preflight,
      kind: ReadAccess,
      requirements: [InvocationScopeApproved],
    },
    limits,
  ).unwrap()
  assert_false(
    { ..cancelled_review, artifact: preflight, effect_ledger: [], }.is_unsent_cancelled_effect(),
  )
  guard client_effect_unsent_capacity_successor(
      unsent, "original-intent", claim, now,
    )
    is Ok((ClosedUnsentEffect(_), Some(capacity_failed))) else {
    fail("the returned unsent claim must retain its capacity failure")
  }
  assert_true(capacity_failed.state.status is Failed)
  assert_true(capacity_failed.state.wire.contains("ACTQL_E_EXECUTION_LIMIT"))
  assert_true(
    capacity_failed.resume_intent is Some({ state: ResumeCompleted, .. }),
  )
  assert_eq(capacity_failed.effect_ledger.map(entry => entry.cid), [
    prepared.cid,
  ])
  assert_true(
    client_effect_unsent_capacity_successor(unsent, "other-intent", claim, now)
    is Err(ResumeFenceStale),
  )
  for
    retained in [
      { ..original, effect_ledger: [prepared, dispatching], },
      { ..original, effect_ledger: [prepared, dispatching, applied], },
      { ..original, effect_ledger: [prepared, dispatching, unknown], },
      { ..unsent, unknown_effects: ["original-effect"], },
    ] {
    assert_false(retained.has_only_unsent_effect_rows())
    assert_true(
      client_effect_unsent_checkpoint_successor(
        retained, "original-intent", claim, now, false, true,
      )
      is Ok((EffectAlreadyEntered, None)),
    )
    assert_true(
      client_effect_unsent_checkpoint_successor(
        retained, "original-intent", claim, now, true, false,
      )
      is Ok((EffectAlreadyEntered, None)),
    )
    assert_true(
      client_effect_unsent_capacity_successor(
        retained, "original-intent", claim, now,
      )
      is Ok((EffectAlreadyEntered, None)),
    )
  }
  assert_true(
    client_effect_unsent_checkpoint_successor(
      unsent,
      "original-intent",
      claim,
      now + 1L,
      false,
      true,
    )
    is Err(ResumeFenceStale),
  )
}

///|
async test "Effect send requires the exact prepared request and an acknowledged dispatch claim" {
  let (checkpoint, _) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  let original = checkpoint_journal_dispatch_claim(request, checkpoint, 0, "f")
  let changed = checkpoint_journal_dispatch_claim(request, checkpoint, 0, "a")
  let limits = client_effect_ledger_wire_limits()
  let prepared = @effect.issue_prepared_effect_ledger_entry(
    original.basis,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let trace : Array[String] = []
  let mut saved = { ..checkpoint, effect_ledger: [prepared], }
  async fn claim_and_send(
    claim : ClientEffectDispatchClaim,
    acknowledge : Bool,
  ) -> Result[@effect.EffectSendClaim[Unit, Unit], String] {
    @effect.send_effect_once(
      () => {
        match plan_prepared_effect_dispatch_batch(request, saved, [claim]) {
          Ok(AppendEffectDispatchBatch(entries, [dispatching], _)) => {
            trace.push("claim committed")
            let ledger = saved.effect_ledger
              .iter()
              .concat(entries.iter())
              .collect()
            saved = { ..saved, effect_ledger: ledger, }
            if !acknowledge {
              return Err("COMMIT response lost")
            }
            trace.push("claim acknowledged")
            Ok(@effect.Acquired(dispatching))
          }
          Ok(RetainEffectDispatchBatch(_)) => Ok(@effect.Retained(()))
          Err(InvalidEffectDispatch) => Err("request mismatch")
          Err(EffectDispatchNeedsReconciliation) => Err("possibly already sent")
          _ => Err("unexpected dispatch decision")
        }
      },
      entry => {
        trace.push("send:" + entry.canonical_request_cid)
        Ok(204)
      },
      (dispatching, status) => {
        trace.push("record:" + status.to_string())
        let applied = @effect.issue_next_effect_ledger_entry(
          dispatching,
          "applied",
          Some("sha256:" + "7".repeat(64)),
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ).unwrap()
        saved.effect_ledger.push(applied)
        Ok(())
      },
      (_, _ : String) => Err("unexpected unsent"),
      (_, _) => Err("unexpected unknown"),
    )
  }
  assert_true(claim_and_send(changed, true) is Err("request mismatch"))
  assert_eq(trace, [])
  assert_true(claim_and_send(original, false) is Err("COMMIT response lost"))
  assert_true(claim_and_send(original, true) is Err("possibly already sent"))
  assert_eq(trace, ["claim committed"])
  saved = { ..checkpoint, effect_ledger: [prepared], }
  trace.clear()
  assert_true(claim_and_send(original, true) is Ok(@effect.Acquired(_)))
  assert_eq(trace, [
    "claim committed",
    "claim acknowledged",
    "send:" + original.basis.canonical_request_cid,
    "record:204",
  ])
  assert_true(claim_and_send(changed, true) is Err("request mismatch"))
  assert_true(claim_and_send(original, true) is Ok(@effect.Retained(_)))
  assert_eq(trace.length(), 4)
}

///|
test "single Effect dispatch checks approval for absent and Prepared rows only" {
  let (checkpoint, _) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  let { locator, key, basis, } = checkpoint_journal_dispatch_claim(
    request, checkpoint, 0, "f",
  )
  let empty = { ..checkpoint, effect_ledger: [], }
  let mut approval_checks = 0
  let refuse = () => {
    approval_checks += 1
    false
  }
  assert_true(
    client_plan_effect_row_dispatch(request, empty, locator, key, basis, refuse)
    is Ok(NoEffectDispatch),
  )
  guard client_plan_effect_row_dispatch(request, empty, locator, key, basis, () => {
      true
    })
    is Ok(AppendEffectDispatch([prepared, dispatching], _)) else {
    fail("an approved new row must stage Prepared and Dispatching")
  }
  let retained_prepared = { ..checkpoint, effect_ledger: [prepared], }
  assert_true(
    client_plan_effect_row_dispatch(
      request, retained_prepared, locator, key, basis, refuse,
    )
    is Ok(NoEffectDispatch),
  )
  assert_eq(approval_checks, 2)
  let retained_dispatch = {
    ..checkpoint,
    effect_ledger: [prepared, dispatching],
  }
  guard client_plan_effect_row_dispatch(
      request, retained_dispatch, locator, key, basis, refuse,
    )
    is Ok(RetainEffectDispatch(original)) else {
    fail("the original dispatch must remain available for reconciliation")
  }
  assert_eq(original.cid, dispatching.cid)
  assert_eq(approval_checks, 2)
}

///|
async test "Effect reservation plans 201 rows and preserves the original after a refused dispatch" {
  let (checkpoint, definition) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  fn claim(index : Int32) {
    checkpoint_journal_dispatch_claim(request, checkpoint, index, "f")
  }
  let claims = FixedArray::makei(201, claim)
  let limits = client_effect_ledger_wire_limits()
  let prepared_entries = claims
    .iter()
    .map(item => {
      @effect.issue_prepared_effect_ledger_entry(
        item.basis,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ).unwrap()
    })
    .collect()
  let prepared = { ..checkpoint, effect_ledger: prepared_entries, }
  let prepared_body = client_checkpoint_journal_companion_row_body(prepared).unwrap()
  let mut reads = 0
  let reloaded = decode_client_checkpoint_journal_companion_row(
    prepared_body,
    definition,
    ClientCheckpointJournalIssue::InvalidMaterial,
    (owner, previous) => {
      let expected = if reads == 0 {
        checkpoint.artifact.checkpoint_cid
      } else {
        prepared_entries[reads - 1].cid
      }
      if owner != checkpoint.artifact.checkpoint_cid ||
        reads >= 201 ||
        previous != expected {
        return Err(InvalidMaterial)
      }
      reads += 1
      Ok(prepared_entries[reads - 1])
    },
  ).unwrap()
  assert_eq(reads, 201)
  guard plan_prepared_effect_dispatch_batch(request, reloaded, claims)
    is Ok(AppendEffectDispatchBatch(entries, dispatching, actions)) else {
    fail("all 201 existing Prepared rows must be admitted")
  }
  assert_eq(entries.length(), 201)
  for index in 0..<claims.length() {
    let dispatch = dispatching[index]
    assert_true(actions[index] is @effect.ClaimPrepared)
    assert_eq(dispatch.cid, entries[index].cid)
    assert_eq(dispatch.logical_item_locator_cid, claims[index].locator.cid)
  }
  assert_true(
    plan_prepared_effect_dispatch_batch(request, prepared, [
      claims[0],
      claims[0],
    ])
    is Err(InvalidEffectDispatch),
  )
  assert_true(
    plan_prepared_effect_dispatch_batch(
      request,
      prepared,
      FixedArray::makei(202, claim),
    )
    is Err(InvalidEffectDispatch),
  )
  // Once the first row's dispatch is committed, neither a second start of
  // that row nor a start of a different Prepared row gains a send permit.
  let committed_entries = prepared_entries.copy()
  committed_entries.push(dispatching[0])
  let committed = { ..checkpoint, effect_ledger: committed_entries, }
  let mut sends = 0
  let send : async (Unit) -> Result[Unit, @effect.EffectSendFailure[Unit]] noraise = _ => {
    sends += 1
    Ok(())
  }
  fn record(_ : Unit, _ : Unit) -> Result[Unit, ClientEffectRowDispatchIssue] {
    Ok(())
  }
  let second = @effect.send_effect_once(
    () => {
      plan_prepared_effect_dispatch_batch(request, committed, [claims[0]]).map(plan => {
        match plan {
          AppendEffectDispatchBatch(_, _, _) => @effect.Acquired(())
          RetainEffectDispatchBatch(actions) => @effect.Retained(actions)
        }
      })
    },
    send,
    record,
    record,
    record,
  )
  assert_true(second is Err(EffectDispatchNeedsReconciliation))
  assert_eq(sends, 0)
  assert_true(
    plan_prepared_effect_dispatch_batch(request, committed, [claims[1]])
    is Err(EffectDispatchNeedsReconciliation),
  )
  assert_true(
    plan_prepared_effect_dispatch_batch(request, checkpoint, [claims[0]])
    is Err(InvalidEffectDispatch),
  )
  let completed = []
  for index in 0..<claims.length() {
    let prepared = prepared_entries[index]
    let dispatch = dispatching[index]
    let unknown = @effect.issue_next_effect_ledger_entry(
      dispatch,
      "unknown",
      None,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
    let outcome = @effect.issue_next_effect_ledger_entry(
      unknown,
      "applied",
      Some(cid("7")),
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
    completed.push(prepared)
    completed.push(dispatch)
    completed.push(unknown)
    completed.push(outcome)
  }
  assert_eq(completed.length(), 804)
  let last = claims[200]
  let room_for_last = {
    ..checkpoint,
    effect_ledger: completed[:800].to_owned(),
  }
  assert_true(
    client_plan_effect_row_dispatch(
      request,
      room_for_last,
      last.locator,
      last.key,
      last.basis,
      () => true,
    )
    is Ok(AppendEffectDispatch(entries, _)) &&
    entries.length() == 802,
  )
  let last_prepared = {
    ..checkpoint,
    effect_ledger: completed[:801].to_owned(),
  }
  let extra = claim(201)
  assert_true(
    client_plan_effect_row_dispatch(
      request,
      last_prepared,
      extra.locator,
      extra.key,
      extra.basis,
      () => true,
    )
    is Ok(AppendEffectDispatch(entries, _)) &&
    entries.length() == 803,
  )
  assert_true(
    client_plan_effect_row_dispatch(
      request,
      last_prepared,
      last.locator,
      last.key,
      last.basis,
      () => true,
    )
    is Ok(AppendEffectDispatch(entries, _)) &&
    entries.length() == 802,
  )
  let retained = { ..checkpoint, effect_ledger: completed, }
  assert_true(
    plan_prepared_effect_dispatch_batch(request, retained, [claims[0]])
    is Ok(RetainEffectDispatchBatch([@effect.ReturnApplied])),
  )
  let body = client_checkpoint_journal_companion_row_body(retained).unwrap()
  let body_bytes = @utf8.encode(body).length()
  assert_true(body_bytes < CLIENT_RUN_JOURNAL_BODY_BYTES)
  assert_true(client_checkpoint_cursor(body, companion=true) is Some(_))
  completed.push(completed[0])
  assert_true(
    client_checkpoint_journal_companion_row_body(retained)
    is Err(InvalidMaterial),
  )
}

///|
test "one Checkpoint locator codec admits current and archived references at their exact revisions" {
  let (record, _) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  let artifact = record.artifact
  let key = client_checkpoint_locator_key(
    client_request_authority_scope_cid(request),
    artifact.checkpoint.checkpoint_id,
  )
  let active : ClientJournalPhysicalRow = {
    key,
    revision: 0L,
    body: client_checkpoint_locator_body(request, artifact, 3L).unwrap(),
  }
  assert_true(
    decode_client_checkpoint_locator(active)
    is Ok(
      {
        checkpoint_cid,
        waiting_revision: 3L,
        state: ActiveCheckpointLocator,
        ..
      },
    ) &&
    checkpoint_cid == artifact.checkpoint_cid,
  )
  let archive_cid = artifact.checkpoint_cid
  let closed : ClientJournalPhysicalRow = {
    key,
    revision: 1L,
    body: encode_client_checkpoint_locator(
      request,
      artifact,
      3L,
      CheckpointArchiveReference(archive_cid),
    ).unwrap(),
  }
  assert_true(
    decode_client_checkpoint_locator(closed)
    is Ok({ state: CheckpointArchiveReference(retained), .. }) &&
    retained == archive_cid,
  )
  let legacy_body = @utf8.decode(active.body)
    .replace_all(old=",\"state\":\"current\"", new="")
    .replace_all(old=",\"waiting_revision\":\"3\"", new="")
  for
    refused in [
      { ..active, revision: 1L, },
      { ..closed, revision: 0L, },
      { ..closed, revision: 2L, },
      { ..closed, key: key + "foreign", },
      { ..active, body: @utf8.encode(legacy_body), },
    ] {
    assert_true(
      decode_client_checkpoint_locator(refused) is Err(InvalidMaterial),
    )
  }
}

///|
test "Checkpoint replacement binds the Run archive to its Control locator" {
  let request = journal_encoding_original().request
  let artifact = checkpoint_journal_test_original().0.artifact
  let key = client_checkpoint_locator_key(
    client_request_authority_scope_cid(request),
    artifact.checkpoint.checkpoint_id,
  )
  let original : ClientJournalPhysicalRow = {
    key,
    revision: 0L,
    body: client_checkpoint_locator_body(request, artifact, 3L).unwrap(),
  }
  let wire = "{\"original\":\"承認\"}"
  let original_funding : Array[Int32] = []
  let (locator, archive) = prepare_client_checkpoint_archive(
    original,
    request,
    artifact,
    3L,
    wire,
    (bytes, _, _) => {
      original_funding.push(bytes)
      true
    },
  ).unwrap()
  assert_eq(locator.target.namespace_name, "client_checkpoint_id_index")
  assert_eq(locator.target.key, key)
  assert_eq(locator.expected_revision, Some(0L))
  assert_eq(archive.target.namespace_name, "client_run_checkpoint_archives")
  assert_eq(archive.target.key, client_request_scope_cid(request) + ":" + key)
  assert_eq(archive.expected_revision, None)
  assert_eq(archive.body, @utf8.encode(wire))
  assert_false(@utf8.decode(locator.body).contains("承認"))
  let incremental_funding : Array[Int32] = []
  let (funded_locator, funded_archive) = prepare_client_checkpoint_archive(
    original,
    request,
    artifact,
    3L,
    wire,
    (bytes, _, _) => {
      incremental_funding.push(bytes)
      true
    },
    archive_retained=true,
  ).unwrap()
  assert_eq(funded_locator.body, locator.body)
  assert_eq(funded_archive.body, archive.body)
  assert_eq(incremental_funding[0], archive.body.length())
  assert_eq(incremental_funding[1], original_funding[1] - archive.body.length())
  let closed = { ..original, revision: 1L, body: locator.body, }
  let reference = decode_client_checkpoint_locator(closed).unwrap()
  assert_true(reference.is_archived())
  let row : ClientJournalPhysicalRow = {
    key: archive.target.key,
    revision: 0L,
    body: archive.body,
  }
  let load = (expected : ClientJournalPhysicalRow?) => {
    read_client_checkpoint_archive(
      reference,
      (table, key) => {
        if table != archive.target.namespace_name || key != archive.target.key {
          return Err("wrong archive locator")
        }
        Ok(expected)
      },
      (_, _, _) => Ok(()),
      "custody_lost",
    )
  }
  assert_eq(load(Some(row)), Ok(wire))
  assert_eq(load(None), Err("custody_lost"))
  assert_eq(
    load(Some({ ..row, key: row.key + "-foreign", })),
    Err("custody_lost"),
  )
  assert_eq(load(Some({ ..row, revision: 1L, })), Err("custody_lost"))
  assert_eq(
    load(Some({ ..row, body: @utf8.encode("another original"), })),
    Err("custody_lost"),
  )
  assert_true(
    prepare_client_checkpoint_archive(original, request, artifact, 3L, wire, (
      _,
      _,
      _,
    ) => false)
    is Err(CheckpointLocatorCapacityExceeded),
  )
}

///|
fn checkpoint_journal_test_model(
  effect : ClientCheckpointJournalRecord,
) -> ClientCheckpointJournalRecord {
  let limits = client_checkpoint_journal_limits()
  let model_artifact = @checkpoint.seal_checkpoint(
    {
      ..effect.artifact.checkpoint,
      checkpoint_id: "original-model-checkpoint",
      phase: Preflight,
      kind: ModelInvocation,
      requirements: [InvocationScopeApproved],
      reason_code: "delegated_decision_deferred",
    },
    limits,
  ).unwrap()
  let model_persisted = @checkpoint.confirm_checkpoint_persisted(
    model_artifact,
    model_artifact.wire,
  ).unwrap()
  let wire = @checkpoint.issue_waiting_run_state(
    model_persisted,
    effect.updated_at,
    effect.declared_results,
    limits,
  ).unwrap()
  {
    ..effect,
    artifact: model_artifact,
    state: @checkpoint.admit_run_state_wire(wire, limits).unwrap(),
  }
}

///|
fn verify_stopped_waiting_exits(
  waiting : ClientCheckpointJournalRecord,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  signed : @checkpoint.VerifiedResolution,
  after_resume : ClientCheckpointJournalRecord?,
) -> Unit raise {
  let limits = client_checkpoint_journal_limits()
  let run_id = waiting.state.run_id
  let at = waiting.updated_at
  let producer = @checkpoint.issue_lifecycle_run_state(
    run_id,
    Running,
    at,
    waiting.declared_results,
    limits,
  ).unwrap()
  let stop : @publication.RunControlFacts = {
    revision: 5,
    cancellation_requested: false,
    physically_unstarted: false,
    pre_dispatch_failure_confirmed: false,
    physical_close_confirmed: true,
  }
  let locator = decode_client_checkpoint_locator({
    key: client_checkpoint_locator_key(
      client_request_authority_scope_cid(request),
      waiting.artifact.checkpoint.checkpoint_id,
    ),
    revision: 0L,
    body: client_checkpoint_locator_body(request, waiting.artifact, 5L).unwrap(),
  }).unwrap()
  fn admit(candidate, cancelled_review, expired_review_marker) {
    decode_client_checkpoint_journal_row(
      client_checkpoint_journal_row_body(candidate).unwrap(),
      definition,
      limits,
      cancelled_review~,
      expired_review_marker~,
    ).unwrap()
  }
  fn verify(
    current,
    revision,
    location,
    confirmed,
    producer_stopped,
    cancelled,
  ) raise {
    let observation = @publication.prepare_run_state_observation(
      producer,
      run_id,
      5L,
      65536,
      8192,
      64,
      control=Some({ ..stop, physical_close_confirmed: producer_stopped, }),
    ).unwrap()
    let original = prepare_client_unpublished_run_state_original(
      definition,
      observation.wire(5L).unwrap(),
    ).unwrap()
    let retained = admit_client_retained_run_state_original(
      definition,
      original.wire(),
      5L,
      observation.key(),
    ).unwrap()
    let control = {
      ..stop,
      revision,
      cancellation_requested: cancelled,
      physical_close_confirmed: false,
    }
    let restored : Result[
      ClientSavedRunState?,
      ClientSavedRunStateRestoreIssue[Unit],
    ] = restore_client_saved_run_state(
      definition,
      revision.to_int64(),
      Some(current),
      Some(original.wire()),
      Some((5L, Some(observation.key()))),
      Some(retained),
      checkpoint_control=Some(control),
      checkpoint_locator=location,
    )
    let state = restored.unwrap().unwrap()
    assert_eq(state.control_revision, revision.to_int64())
    assert_eq(state.owner_observation.physical_stop_confirmed, confirmed)
    if producer_stopped {
      assert_eq(state.owner_observation.status, current.state.status)
      assert_eq(
        state.state_wire,
        checkpoint_journal_status_wire(
          current.state,
          revision.to_int64(),
          control=Some({ ..control, physical_close_confirmed: confirmed, }),
        ).unwrap(),
      )
    }
  }
  guard waiting.prepare_verified_answer(
      signed,
      at,
      limits,
      check_commit_deadline=true,
      cancellation_requested=false,
    )
    is Ok(WriteCheckpointAnswer(rejected)) else {
    fail("missing committed rejection")
  }
  let rejected = admit(rejected, None, None)
  assert_eq(rejected.resolution_cid, Some(signed.resolution_cid))
  let foreign_proof = client_checkpoint_journal_row_body({
    ..rejected,
    resolution_cid: Some("sha256:" + "d".repeat(64)),
  }).unwrap()
  assert_true(
    decode_client_checkpoint_journal_row(foreign_proof, definition, limits)
    is Err(_),
  )
  let expired_at = waiting.artifact.checkpoint.expires_at
  let expired_state = @checkpoint.issue_waiting_exit_run_state(
      run_id,
      expired_at,
      waiting.declared_results,
      [],
      limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
    .unwrap()
  let expired = admit(
    { ..waiting, state: expired_state, updated_at: expired_at, },
    None,
    Some(artifact => artifact.checkpoint_cid == waiting.artifact.checkpoint_cid),
  )
  let cancelled = client_cancel_paused_checkpoint_record(
      waiting,
      () => "sha256:" + "e".repeat(64),
      () => at,
      () => true,
    )
    .unwrap()
    .unwrap()
  let cancelled = admit(cancelled, Some(() => true), None)
  for
    (exit, cancel_requested) in [
      (rejected, false),
      (expired, false),
      (cancelled, true),
    ] {
    assert_eq(exit.state.status, @publication.Cancelled)
    assert_true(exit.resume_intent is None)
    verify(exit, 6, Some(locator), true, true, cancel_requested)
    verify(exit, 6, Some(locator), false, false, cancel_requested)
    verify(exit, 6, None, false, true, cancel_requested)
    verify(
      exit,
      6,
      Some({ ..locator, waiting_revision: 4L, }),
      false,
      true,
      cancel_requested,
    )
    verify(
      exit,
      6,
      Some({ ..locator, checkpoint_cid: "sha256:" + "f".repeat(64), }),
      false,
      true,
      cancel_requested,
    )
    verify(exit, 7, Some(locator), false, true, cancel_requested)
  }
  if after_resume is Some(row) {
    let row = admit(row, None, None)
    assert_eq(row.state.status, @publication.Cancelled)
    assert_true(row.resume_intent is Some(_))
    verify(row, 6, Some(locator), false, true, true)
  }
}

///|
test "Model waiting exits retain only the same stopped producer at the next revision" {
  let (effect, definition) = checkpoint_journal_test_original()
  let model = checkpoint_journal_test_model(effect)
  let authorization : ClientEffectCheckpointAuthorization = {
    authorities: [
      { key_id: "fixture-reviewer-key", reviewer_id: "fixture-reviewer", },
    ],
    decision_subject_cid: model.artifact.checkpoint.required_artifact_cid,
    requested_claims: [@checkpoint.InvocationScopeApproved],
    configuration_cid: Some("sha256:" + "c".repeat(64)),
  }
  let request = journal_encoding_original().request
  let signed = reject_checkpoint_fixture(
    model.artifact,
    client_request_authority_scope_cid(request),
    model.updated_at,
    client_checkpoint_journal_limits(),
  )
  verify_stopped_waiting_exits(
    { ..model, effect_authorization: Some(authorization), },
    definition,
    request,
    signed,
    None,
  )
}

///|
test "EffectSet waiting exits retain only the same stopped producer at the next revision" {
  let (waiting, definition) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  let signed = reject_checkpoint_fixture(
    waiting.artifact,
    client_request_authority_scope_cid(request),
    waiting.updated_at,
    client_checkpoint_journal_limits(),
  )
  verify_stopped_waiting_exits(waiting, definition, request, signed, None)
}

///|
test "ReadAccess waiting exits inherit the producer stop only before a resume intent" {
  let (inventory, account, reviewer, dates) = target_read_fixture([
    "metadata", "row",
  ])
  let review = inventory.review(0, account).unwrap()
  let (waiting, signed) = target_read_answer(
    inventory, review, account, reviewer, dates, false,
  )
  let (_, approval) = target_read_answer(
    inventory, review, account, reviewer, dates, true,
  )
  let limits = client_checkpoint_journal_limits()
  guard waiting.prepare_verified_answer(
      approval,
      waiting.updated_at,
      limits,
      check_commit_deadline=true,
      cancellation_requested=false,
    )
    is Ok(WriteCheckpointAnswer(approved)) else {
    fail("missing admitted resume intent")
  }
  let now = @values.timestamp_epoch_milliseconds(waiting.updated_at).unwrap()
  let claim : @checkpoint.ResumeClaim = {
    claimant: "original-reader",
    generation: 1L,
  }
  let claimed = effect_resume_claimed_checkpoint(
    approved,
    claim,
    now + 1000L,
    false,
  )
  guard client_effect_unsent_checkpoint_successor(
      claimed,
      approved.resume_intent_id.unwrap(),
      claim,
      now,
      true,
      false,
    )
    is Ok((ClosedUnsentEffect(_), Some(cancelled_after_claim))) else {
    fail("missing terminal successor for the original resume claim")
  }
  verify_stopped_waiting_exits(
    waiting,
    inventory.owner.definition,
    inventory.owner.request,
    signed,
    Some(cancelled_after_claim),
  )
}

///|
test "Model waiting requires an acknowledged Write or the observed original successor" {
  let (effect, _) = checkpoint_journal_test_original()
  let model = checkpoint_journal_test_model(effect)
  let waiting = client_checkpoint_waiting_projection(model)
  let failed : Result[ClientCheckpointWaitingProjection, String] = Err("write")
  let no_attempt : (String, String)? = None
  assert_true(
    finish_client_model_waiting_reply(failed, None, no_attempt) is Err("write"),
  )
  let unknown = finish_client_model_waiting_reply(
    failed,
    None,
    Some((model.artifact.checkpoint_cid, "unknown")),
  ).unwrap()
  assert_true(
    unknown.confirm_after_return(_ => {
      (Ok(None) : Result[ClientCheckpointWaitingProjection?, String])
    })
    is Err("unknown"),
  )
  assert_true(unknown.confirm_after_return(_ => Err("read")) is Err("unknown"))
  let confirmed = unknown
    .confirm_after_return(attempt => {
      if attempt == model.artifact.checkpoint_cid {
        Ok(Some(waiting))
      } else {
        Err("wrong attempt")
      }
    })
    .unwrap()
  assert_eq(confirmed.0.2.wire, model.state.wire)
  assert_eq(confirmed.1, None)
  let pending = finish_client_model_waiting_reply(
    Err("return"),
    Some(waiting),
    no_attempt,
  ).unwrap()
  let committed = finish_client_model_waiting_reply(
    Ok(waiting),
    Some(waiting),
    no_attempt,
  ).unwrap()
  let reads = Ref(0)
  for (reply, returned) in [(committed, None), (pending, Some("return"))] {
    let confirmed = reply
      .confirm_after_return(_ => {
        reads.val += 1
        Err("unexpected")
      })
      .unwrap()
    assert_eq(confirmed.0.2.wire, model.state.wire)
    assert_eq(confirmed.1, returned)
  }
  assert_eq(reads.val, 0)
}

///|
test "Model and Effect waiting retain the admitted Checkpoint and exact Run wire" {
  let (effect, _) = checkpoint_journal_test_original()
  let model = checkpoint_journal_test_model(effect)
  assert_true(model.artifact.checkpoint_cid != effect.artifact.checkpoint_cid)
  for record in [model, effect] {
    let (cid, id, waiting) = client_checkpoint_waiting_projection(record)
    assert_eq(cid, record.artifact.checkpoint_cid)
    assert_eq(id, record.artifact.checkpoint.checkpoint_id)
    assert_eq(waiting.run_id, "run")
    assert_eq(waiting.status, @publication.WaitingCheckpoint)
    assert_eq(waiting.checkpoint_cid, Some(cid))
    assert_eq(waiting.wire, record.state.wire)
  }
}

///|
test "portable checkpoint row retains complete original envelope and canonical framing" {
  let (original, definition) = checkpoint_journal_test_original()
  let wire = client_checkpoint_journal_row_body(original).unwrap()
  // The expected outer framing is independent of the row encoder. The sealed
  // artifact/state are the exact admitted input wires, not reissued row facts.
  let quoted = (value : String) => {
    let output = @encode.writer(262144, 4, 2)
    @encode.string_value(output, value)
    @encode.finish(output)
  }
  let expected = "{\"authorization_context_cid\":\"sha256:" +
    "2".repeat(64) +
    "\",\"checkpoint\":" +
    quoted(original.artifact.wire) +
    ",\"declared_results\":[\"answer\"],\"environment_binding_cid\":\"sha256:" +
    "b".repeat(64) +
    "\",\"effect_ledger\":[],\"resolution_cid\":null,\"resume_intent_id\":null,\"verified_wire\":null,\"state\":" +
    quoted(original.state.wire) +
    ",\"resume_intent\":null,\"settlement_only\":false,\"unknown_effects\":[],\"updated_at\":\"2026-09-18T00:00:02.000Z\",\"version\":\"actql-native-client-checkpoint-row/0.1\"}"
  assert_eq(wire, expected)
  let decoded = decode_client_checkpoint_journal_row(wire, definition, {
    max_wire_bytes: 65536,
    max_nodes: 128,
    max_depth: 16,
  }).unwrap()
  assert_eq(decoded.artifact.wire, original.artifact.wire)
  assert_eq(decoded.state.wire, original.state.wire)
  assert_eq(decoded.binding, original.binding)
  assert_eq(client_checkpoint_journal_row_body(decoded), Ok(wire))
}

///|
test "inline approved Effect restores the exact capacity failure and completed claim" {
  let (waiting, definition) = checkpoint_journal_test_original()
  let limits = client_checkpoint_journal_limits()
  let checkpoint_cid = waiting.artifact.checkpoint_cid
  let resolution =
    $|{"checkpoint_cid":"\{checkpoint_cid}","decision":"approved"}
  let resolution_cid = "sha256:" + @sha.text_hex(resolution).unwrap()
  let resolution = resolution.replace(
    old="\"approved\"}",
    new="\"approved\",\"resolution_cid\":\"\{resolution_cid}\"}",
  )
  let capacity = @checkpoint.issue_unsent_effect_capacity_run_state(
    waiting.state.run_id,
    waiting.updated_at,
    waiting.declared_results,
    limits,
  ).unwrap()
  fn terminal(claim : String) -> ClientCheckpointJournalRecord {
    let verified =
      $|{"approval_evidence":{"compatibility_approval":{"claims":["\{claim}"]},"kind":"effect_set"},"host_attestation":{},"resolution":\{resolution},"verified_reviewer_id":"reviewer","version":"actql-verified-checkpoint-resolution/0.1"}
    let verified_cid = "sha256:" + @sha.text_hex(verified).unwrap()
    {
      ..waiting,
      resolution_cid: Some(resolution_cid),
      verified_wire: Some(
        verified.replace(
          old="\"verified_reviewer_id\"",
          new="\"verified_resolution_cid\":\"\{verified_cid}\",\"verified_reviewer_id\"",
        ),
      ),
      resume_intent_id: @checkpoint.resume_intent_id(
        checkpoint_cid, resolution_cid, limits,
      ),
      resume_intent: Some({
        state: ResumeCompleted,
        generation: 1L,
        claimant: "original-owner",
        lease_expires_ms: 1L,
      }),
      state: @checkpoint.admit_run_state_wire(capacity, limits).unwrap(),
    }
  }
  let original = terminal("effect_scope_approved")
  let wire = client_checkpoint_journal_row_body(original).unwrap()
  let selected = decode_client_checkpoint_journal_row(wire, definition, limits).unwrap()
  assert_eq(selected.state.wire, capacity)
  assert_eq(selected.resolution_cid, original.resolution_cid)
  assert_eq(selected.verified_wire, original.verified_wire)
  assert_true(
    selected.resume_intent
    is Some({ state: ResumeCompleted, generation: 1L, .. }),
  )
  assert_true(
    decode_client_checkpoint_journal_row(
      client_checkpoint_journal_row_body(terminal("invocation_scope_approved")).unwrap(),
      definition,
      limits,
    )
    is Err(InvalidMaterial),
  )
}

///|
test "a Run target read admits its own authorization without granting an Effect commit" {
  let (original, definition) = checkpoint_journal_test_original()
  let limits = client_checkpoint_journal_limits()
  let review = "{\"scope\":{\"operation\":\"read\"}}"
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..original.artifact.checkpoint,
      checkpoint_id: "run-target-0",
      phase: @checkpoint.Preflight,
      kind: @checkpoint.ReadAccess,
      review_projection_cid: "sha256:" + @sha.text_hex(review).unwrap(),
      requirements: [@checkpoint.InvocationScopeApproved],
    },
    limits,
  ).unwrap()
  let authorization : ClientEffectCheckpointAuthorization = {
    authorities: [{ key_id: "target-key", reviewer_id: "target-reviewer", }],
    decision_subject_cid: "sha256:" + "a".repeat(64),
    requested_claims: [@checkpoint.InvocationScopeApproved],
    configuration_cid: None,
  }
  let (record, body) = stage_client_waiting_checkpoint_record(
    definition,
    artifact,
    original.declared_results,
    [],
    original.binding,
    original.updated_at,
    limits,
    effect_authorization=Some(authorization),
  ).unwrap()
  let restored = decode_client_checkpoint_journal_row(body, definition, limits).unwrap()
  assert_eq(restored.artifact, artifact)
  assert_eq(restored.effect_authorization, Some(authorization))
  assert_eq(
    @checkpoint.checkpoint_artifact_type(restored.artifact.checkpoint.kind),
    "read_scope",
  )
  assert_eq(client_checkpoint_journal_row_body(restored), Ok(body))

  let expected = @utf8.encode("run-target-0\n" + review)
  let funded = []
  fn fund(bytes : Int32) -> Bool {
    funded.push(bytes)
    true
  }
  for limit in [-2147483648, -1, 0, expected.length() - 1] {
    assert_true(
      client_effect_read_checkpoint_review_body(artifact, review, limit, fund)
      is Err(InvalidMaterial),
    )
  }
  assert_eq(funded.length(), 0)
  assert_eq(
    client_effect_read_checkpoint_review_body(
      artifact,
      review,
      expected.length(),
      fund,
    ),
    Ok(expected),
  )
  assert_eq(funded, [expected.length()])
  assert_true(
    client_effect_read_checkpoint_review_body(artifact, review + " ", 65536, _ => {
      true
    })
    is Err(InvalidMaterial),
  )
  assert_true(
    client_effect_read_checkpoint_review_body(artifact, review, 65536, _ => {
      false
    })
    is Err(InvalidMaterial),
  )
  let foreign = {
    ..authorization,
    requested_claims: [@checkpoint.EffectScopeApproved],
  }
  let changed = client_checkpoint_journal_row_body({
    ..record,
    effect_authorization: Some(foreign),
  }).unwrap()
  assert_true(
    decode_client_checkpoint_journal_row(changed, definition, limits)
    is Err(InvalidMaterial),
  )
  let mixed = client_checkpoint_journal_row_body({
    ..record,
    unknown_effects: ["sha256:" + "e".repeat(64)],
  }).unwrap()
  assert_true(
    decode_client_checkpoint_journal_row(mixed, definition, limits)
    is Err(InvalidMaterial),
  )

  let cursor = client_checkpoint_cursor(body).unwrap()
  let object = @decode.open_object(cursor).unwrap()
  let approval = @decode.lookup(object, "effect_authorization").unwrap()
  assert_true(
    decode_client_checkpoint_authorization(approval, original.artifact) is None,
  )
  let preparation = @checkpoint.seal_checkpoint(
    {
      ..artifact.checkpoint,
      subject: @checkpoint.PrepareAttempt(prepare_attempt_id="target-prepare"),
    },
    limits,
  ).unwrap()
  assert_true(
    decode_client_checkpoint_authorization(approval, preparation) is None,
  )
}

///|
test "portable checkpoint row refuses changed original authority state and absent resume material" {
  let (original, definition) = checkpoint_journal_test_original()
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 65536,
    max_nodes: 128,
    max_depth: 16,
  }
  let wire = client_checkpoint_journal_row_body(original).unwrap()
  for
    invalid in [
      wire + " ",
      client_checkpoint_journal_row_body({ ..original, settlement_only: true, }).unwrap(),
      client_checkpoint_journal_row_body({
        ..original,
        resolution_cid: Some("sha256:" + "6".repeat(64)),
      }).unwrap(),
      client_checkpoint_journal_row_body({
        ..original,
        binding: {
          ..original.binding,
          authorization_context_cid: "sha256:" + "9".repeat(64),
        },
      }).unwrap(),
      client_checkpoint_journal_row_body({
        ..original,
        declared_results: ["replacement"],
      }).unwrap(),
    ] {
    assert_true(
      decode_client_checkpoint_journal_row(invalid, definition, limits)
      is Err(InvalidMaterial),
    )
  }
}

///|
test "one saved Effect batch response binds each original dispatch without a second write" {
  let (checkpoint, _) = checkpoint_journal_test_original()
  let run = journal_encoding_original()
  let key = client_request_scope_cid(run.request)
  let claims = FixedArray::makei(3, index => {
    checkpoint_journal_dispatch_claim(run.request, checkpoint, index, "f")
  })
  let limits = client_effect_ledger_wire_limits()
  let prepared = claims
    .iter()
    .map(claim => {
      @effect.issue_prepared_effect_ledger_entry(
        claim.basis,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ).unwrap()
    })
    .collect()
  let checkpoint = { ..checkpoint, effect_ledger: prepared, }
  guard plan_prepared_effect_dispatch_batch(run.request, checkpoint, claims)
    is Ok(AppendEffectDispatchBatch(entries, dispatches, _)) else {
    fail("the three original dispatches must be prepared")
  }
  let checkpoint = {
    ..checkpoint,
    effect_ledger: prepared.iter().concat(entries.iter()).collect(),
  }
  let run_row = inventory_row(key, b"original run", revision=7L)
  let original : ClientEffectClosedOriginal = {
    request: run.request,
    current: Some((run_row, (run, None, None))),
    checkpoint,
    companion: true,
    approval: None,
  }
  let witness_key = { namespace_name: "client_effect_custody", key, }
  let witness = client_effect_ledger_base_witness(
    run.request,
    run.definition,
    checkpoint,
  ).unwrap()
  let records : Map[ClientJournalPhysicalKey, ClientJournalPhysicalRow] = Map([])
  records[{ namespace_name: "client_runs", key, }] = run_row
  records[witness_key] = inventory_row(key, witness, revision=3L)
  let body_reads : Array[String] = []
  fn read(namespace_name, key, _) {
    if namespace_name == "client_effect_response_bytes" {
      body_reads.push(key)
    }
    Ok(records.get({ namespace_name, key, }))
  }
  fn save(
    selected,
    body,
    fund : Bool,
  ) -> Result[_, ClientEffectDispatchWriteIssue[String]] {
    original.prepare_dispatch_batch_response(
      selected,
      "sha256:" + "b".repeat(64),
      200,
      body,
      read,
      (_, _, _) => if fund { Ok(()) } else { Err(CapacityExceeded) },
    )
  }
  let accepted_body = b"{\"id\":\"pending-operation\"}"
  let accepted = original
    .prepare_dispatch_batch_response(
      [dispatches[0]],
      "sha256:" + "b".repeat(64),
      202,
      accepted_body,
      read,
      (_, _, _) => Ok(()),
    )
    .unwrap()
    .unwrap()
  assert_eq(accepted.mutations.map(write => write.target.namespace_name), [
    "client_runs", "client_effect_response_bytes", "client_effect_response_meta",
  ])
  let accepted_rows : Map[ClientJournalPhysicalKey, ClientJournalPhysicalRow] = Map([],
  )
  for mutation in accepted.mutations {
    accepted_rows[mutation.target] = inventory_row(
      mutation.target.key,
      mutation.body,
      revision=mutation.successor_revision(),
    )
  }
  let receipt_limits = client_effect_receipt_wire_limits()
  let accepted_response = read_client_effect_saved_response(
      run.request,
      dispatches[0].cid,
      CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
      receipt_limits,
      (namespace_name, key, _) => {
        Ok(accepted_rows.get({ namespace_name, key, }))
      },
      "invalid saved response",
    )
    .unwrap()
    .unwrap()
  assert_true(accepted_response.protocol is HttpOriginal(_, 202))
  assert_eq(accepted_response.body, accepted_body)
  let first_batch : FixedArray[@effect.EffectLedgerEntry] = [
    dispatches[0],
    dispatches[1],
  ]
  let body = b"[{},{}]"
  assert_true(
    save(first_batch, body, false)
    is Err(DispatchPlanRefused(EffectDispatchCapacity)),
  )
  assert_eq(records.length(), 2)
  let plan = save(first_batch, body, true).unwrap().unwrap()
  assert_eq(plan.mutations.length(), 4)
  assert_eq(plan.mutations[0].expected_revision, Some(run_row.revision))
  assert_eq(
    plan.mutations[1].target.namespace_name,
    "client_effect_response_bytes",
  )
  assert_eq(plan.mutations[1].body, body)
  for index in 0..<2 {
    let metadata = plan.mutations[index + 2]
    assert_eq(metadata.target.namespace_name, "client_effect_response_meta")
    assert_eq(metadata.target.key, dispatches[index].cid)
    assert_eq(metadata.expected_revision, None)
  }
  for mutation in plan.mutations {
    records[mutation.target] = inventory_row(
      mutation.target.key,
      mutation.body,
      revision=mutation.successor_revision(),
    )
  }
  let successor = plan.exact_replacement.unwrap()
  assert_eq(successor.original.row.revision, 3L)
  assert_eq(successor.revision, 5L)
  records[witness_key] = inventory_row(
    key,
    successor.body,
    revision=successor.revision,
  )
  assert_true(save(first_batch, body, true) is Ok(None))
  assert_true(
    save(first_batch, b"[[],[]]", true) is Err(DispatchOriginalChanged),
  )
  assert_true(
    save([dispatches[0]], b"[[]]", true) is Err(DispatchOriginalChanged),
  )
  assert_true(
    plan_prepared_effect_dispatch_batch(run.request, checkpoint, [claims[0]])
    is Err(EffectDispatchNeedsReconciliation),
  )
  assert_true(
    save([dispatches[0], dispatches[2]], body, true)
    is Err(DispatchOriginalChanged),
  )
  let authorized : FixedArray[ClientEffectSavedResponseRead] = original
    .select_saved_response_reads([claims], read)
    .unwrap()
  body_reads.clear()
  let restored : Result[_, ClientEffectDispatchWriteIssue[String]] = original.read_unsettled_dispatches(
    [claims],
    read,
    authorized~,
  )
  let rows = restored.unwrap()
  assert_eq(rows.length(), 3)
  assert_eq(body_reads, [plan.mutations[1].target.key, dispatches[2].cid])
  for index in 0..<2 {
    assert_eq(rows[index].dispatch.cid, dispatches[index].cid)
    assert_eq(rows[index].row_index, index)
    assert_eq(rows[index].response.unwrap().body, body)
  }
  assert_true(rows[2].response is None)
  let second_metadata = plan.mutations[3].target
  let saved_second_metadata = records[second_metadata]
  records[second_metadata] = {
    ..records[second_metadata],
    key: dispatches[2].cid,
  }
  let mismatched : Result[_, ClientEffectDispatchWriteIssue[String]] = original.read_unsettled_dispatches(
    [claims],
    read,
    authorized~,
  )
  assert_true(mismatched is Err(DispatchOriginalChanged))
  records[second_metadata] = saved_second_metadata
  // The third row receives identical bytes from a separate physical send.
  // Its own use and reply metadata advance the witness, while the existing
  // immutable response body remains at its original key and revision.
  let run_key = { namespace_name: "client_runs", key, }
  let current = {
    ..original,
    current: Some((records[run_key], (run, None, None))),
  }
  let next_use = "sha256:" + "c".repeat(64)
  let next = current
    .prepare_dispatch_batch_response(
      [dispatches[2]],
      next_use,
      200,
      body,
      read,
      (_, _, _) => Ok(()),
    )
    .unwrap()
    .unwrap()
  let payload = plan.mutations[1].target
  let raw = records[payload]
  fn matches_row(
    table : String,
    key : String,
    revision : Int64,
    bytes : Bytes,
  ) {
    records.get({ namespace_name: table, key, }) is Some(current) &&
    current.revision == revision &&
    current.body == bytes
  }
  stage_client_journal_mutations(
    next.mutations,
    change => {
      if records.get(change.target).map(original => original.revision) !=
        change.expected_revision {
        return Ok(false)
      }
      records[change.target] = inventory_row(
        change.target.key,
        change.body,
        revision=change.successor_revision(),
      )
      Ok(true)
    },
    guard_row => {
      Ok(
        matches_row(
          guard_row.namespace_name,
          guard_row.row.key,
          guard_row.row.revision,
          guard_row.row.body,
        ),
      )
    },
    "original changed",
  ).unwrap()
  assert_true(matches_row(payload.namespace_name, payload.key, 0L, body))
  let witness = next.exact_replacement.unwrap()
  assert_eq(witness.original.row.revision, 5L)
  assert_eq(witness.revision, 6L)
  records[witness_key] = inventory_row(key, witness.body, revision=6L)
  assert_true(next.matches_successor(matches_row))
  records[payload] = { ..raw, body: b"changed", }
  assert_false(next.matches_successor(matches_row))
  records[payload] = raw
  let reopened = {
    ..current,
    current: Some((records[run_key], (run, None, None))),
  }
  let authorized = reopened.select_saved_response_reads([claims], read).unwrap()
  body_reads.clear()
  let observed = reopened
    .read_unsettled_dispatches([claims], read, authorized~)
    .unwrap()
  let third = observed[2].response.unwrap()
  assert_true(
    third.protocol is HttpOriginal(use_cid, 200) && use_cid == next_use,
  )
  assert_eq(third.body, body)
  assert_eq(body_reads, [raw.key])
}

///|
/// Only a transaction's already prepared rows can get a fresh send permit.
fn plan_prepared_effect_dispatch_batch(
  request : ClientRequestIdentity,
  checkpoint : ClientCheckpointJournalRecord,
  claims : FixedArray[ClientEffectDispatchClaim],
) -> Result[
  ClientEffectDispatchBatch[Array[@effect.EffectLedgerEntry]],
  ClientEffectRowDispatchIssue,
] {
  plan_prepared_effect_ledger_batch(
    client_request_scope_cid(request),
    checkpoint.artifact.checkpoint.required_artifact_cid,
    checkpoint.effect_ledger,
    claims,
  )
}
