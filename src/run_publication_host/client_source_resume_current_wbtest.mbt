///|
// This is the stored approval projection consumed by the common resume fence.
// Signature verification and the physical transaction are Native tests.
fn source_resume_projection() -> (
  ClientCheckpointJournalRecord,
  @checkpoint.ResumedApproval,
  Int64,
) {
  let (base, _) = checkpoint_journal_test_original()
  let limits = client_checkpoint_journal_limits()
  let start = @values.timestamp_epoch_milliseconds(base.updated_at).unwrap()
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..base.artifact.checkpoint,
      checkpoint_id: @checkpoint.effect_source_read_checkpoint_id(
        base.state.run_id,
        base.artifact.checkpoint.required_artifact_cid,
      ).unwrap(),
      phase: Preflight,
      kind: ReadAccess,
      requirements: [InvocationScopeApproved],
    },
    limits,
  ).unwrap()
  let expires = @values.epoch_milliseconds_timestamp(start + 75000L).unwrap()
  let decision = "sha256:" + "7".repeat(64)
  let proof =
    $|{"approval_evidence":{"compatibility_approval":{"claim":"invocation_scope_approved","expires_at":"\{expires}"},"kind":"read_access"},"resolution":{"checkpoint_cid":"\{artifact.checkpoint_cid}","decision":"approved","resolution_cid":"\{decision}"},"verified_reviewer_id":"reviewer","version":"actql-verified-checkpoint-resolution/0.1"}
  let proof_cid = "sha256:" + @sha.text_hex(proof).unwrap()
  let verified = proof.replace(
    old="\"verified_reviewer_id\"",
    new="\"verified_resolution_cid\":\"\{proof_cid}\",\"verified_reviewer_id\"",
  )
  let approval = @checkpoint.resumed_approval(verified, limits).unwrap()
  let state = @checkpoint.admit_run_state_wire(
    @checkpoint.issue_lifecycle_run_state(
      base.state.run_id,
      Resuming,
      base.updated_at,
      base.declared_results,
      limits,
    ).unwrap(),
    limits,
  ).unwrap()
  let checkpoint = {
    ..base,
    artifact,
    state,
    effect_authorization: Some({
      authorities: [{ key_id: "source-key", reviewer_id: "reviewer", }],
      decision_subject_cid: "sha256:" + "a".repeat(64),
      requested_claims: [InvocationScopeApproved],
      configuration_cid: None,
    }),
    resolution_cid: Some(decision),
    verified_wire: Some(verified),
    resume_intent_id: Some("sha256:" + "6".repeat(64)),
    resume_intent: Some({
      state: ResumeClaimed,
      claimant: "source-host",
      generation: 3L,
      lease_expires_ms: start + 60000L,
    }),
  }
  (checkpoint, approval, start)
}

///|
test "Source resume rechecks the retained decision and guards entry on the same uncancelled claim" {
  let (checkpoint, approval, start) = source_resume_projection()
  let intent_id = checkpoint.resume_intent_id.unwrap()
  let claim : @checkpoint.ResumeClaim = {
    claimant: "source-host",
    generation: 3L,
  }
  let binding = checkpoint.binding
  fn opened(
    record : ClientCheckpointJournalRecord,
    cancelled : Bool,
  ) -> ClientEffectClosedOriginal {
    let run = {
      ..journal_encoding_original(),
      dispatch_reserved: true,
      physical_start_claimed: true,
      cancellation_head: if cancelled {
        Some(cancellation_journal_head_fixture)
      } else {
        None
      },
      checkpoint: Some(client_checkpoint_journal_row_body(record).unwrap()),
    }
    let before = inventory_row(
      client_request_scope_cid(run.request),
      client_run_journal_row_body(run).unwrap(),
      revision=7L,
    )
    {
      request: run.request,
      current: Some((before, (run, None, None))),
      checkpoint: record,
      companion: false,
      approval: Some(approval),
    }
  }
  let original = opened(checkpoint, false)
  for now in [start, start + 1L, start + 59999L] {
    let admitted = original
      .admit_resume(intent_id, claim, binding, now)
      .unwrap()
    assert_true(physical_equal(admitted.approval, approval))
    assert_eq(admitted.checkpoint, checkpoint.artifact)
    assert_eq(admitted.claim, claim)
    assert_eq(
      admitted.admitted_at,
      @values.epoch_milliseconds_timestamp(now).unwrap(),
    )
  }
  let funded = []
  let fund = (bytes, _, _) => {
    funded.push(bytes)
    Ok(())
  }
  let entry = original
    .prepare_source_read_entry(intent_id, claim, binding, start + 59999L, fund)
    .unwrap()
  assert_eq(entry.guards.length(), 1)
  assert_eq(entry.guards[0].row.body, original.current.unwrap().0.body)
  assert_eq(entry.mutations.length(), 1)
  assert_eq(entry.mutations[0].expected_revision, Some(7L))
  let entered = opened(
    { ..checkpoint, source_read_entered_generation: Some(3L), },
    false,
  )
  assert_eq(entry.mutations[0].body, entered.current.unwrap().0.body)
  assert_eq(funded, [0, entry.mutations[0].body.length()])
  funded.clear()
  assert_true(
    entered.prepare_source_read_entry(
      intent_id,
      claim,
      binding,
      start + 59999L,
      fund,
    )
    is Err(ResumeFenceStale),
  )
  let foreign = {
    ..binding,
    environment_binding_cid: "sha256:" + "e".repeat(64),
  }
  for
    (current, who, scope, now) in [
      (opened(checkpoint, true), claim, binding, start),
      (original, { ..claim, claimant: "other-host", }, binding, start),
      (original, { ..claim, generation: 4L, }, binding, start),
      (original, claim, foreign, start),
      (original, claim, binding, start + 60000L),
    ] {
    assert_true(
      current.admit_resume(intent_id, who, scope, now) is Err(ResumeClaimStale),
    )
    assert_true(
      current.prepare_source_read_entry(intent_id, who, scope, now, fund)
      is Err(ResumeFenceStale),
    )
  }
  let extended = opened(
    {
      ..checkpoint,
      resume_intent: Some({
        ..checkpoint.resume_intent.unwrap(),
        lease_expires_ms: start + 90000L,
      }),
    },
    false,
  )
  assert_true(
    extended.admit_resume(intent_id, claim, binding, start + 74999L) is Ok(_),
  )
  assert_true(
    extended.admit_resume(intent_id, claim, binding, start + 75000L)
    is Err(ResumeApprovalExpired),
  )
  assert_true(
    extended.prepare_source_read_entry(
      intent_id,
      claim,
      binding,
      start + 75000L,
      fund,
    )
    is Err(ResumeFenceStale),
  )
  assert_eq(funded, [])
}
