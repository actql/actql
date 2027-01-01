///|
test "Model resume reads input only for the selected original persisted approval" {
  let (allowed, definition, effect) = checkpoint_binding_fixture()
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..effect,
      phase: @checkpoint.Preflight,
      kind: @checkpoint.ModelInvocation,
      requirements: [@checkpoint.InvocationScopeApproved],
    },
    limits,
  ).unwrap()
  let request = prepare_client_effect_request_identity(
    allowed.compilation.owner,
    "sha256:" + "a".repeat(64),
    "model-resume-request",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  fn state(status) {
    @checkpoint.admit_run_state_wire(
      @checkpoint.issue_lifecycle_run_state(
        "original-run",
        status,
        effect.created_at,
        [],
        limits,
      ).unwrap(),
      limits,
    ).unwrap()
  }
  let checkpoint : ClientCheckpointJournalRecord = {
    artifact,
    declared_results: [],
    unknown_effects: [],
    updated_at: effect.created_at,
    state: state(@publication.Resuming),
    resolution_cid: None,
    verified_wire: Some("fixture-persisted-answer"),
    resume_intent_id: None,
    resume_intent: None,
    source_read_entered_generation: None,
    settlement_only: false,
    effect_ledger: [],
    binding: {
      authorization_context_cid: "sha256:" + "4".repeat(64),
      environment_binding_cid: "sha256:" + "5".repeat(64),
    },
    effect_authorization: None,
  }
  let original : ClientClosedModelCheckpointOriginal = {
    request,
    checkpoint,
    approval: None,
    waiting_revision: 1L,
    current: None,
  }
  let run_cid = @publication.publication_contract_identity(definition)
  let reads = Ref(0)
  let selected_original = Ref(false)
  fn open(
    original : ClientClosedModelCheckpointOriginal,
    checkpoint_cid : String,
    definition_cid : String,
  ) -> Result[(@checkpoint.ModelInvocationGrant, Unit), String] {
    original.read_approved_input(
      checkpoint_cid,
      definition_cid,
      effect.created_at,
      (selected, selected_limits) => {
        selected_original.val = selected == artifact &&
          selected_limits == limits
        reads.val += 1
        Err("saved input unavailable")
      },
      "foreign original",
      _ => "invalid approval",
    )
  }
  assert_true(
    open(original, "sha256:" + "6".repeat(64), run_cid)
    is Err("foreign original"),
  )
  assert_true(
    open(original, artifact.checkpoint_cid, "sha256:" + "7".repeat(64))
    is Err("foreign original"),
  )
  for
    altered in [
      { ..checkpoint, state: state(@publication.Cancelled), },
      { ..checkpoint, verified_wire: None, },
    ] {
    assert_true(
      open(
        { ..original, checkpoint: altered, },
        artifact.checkpoint_cid,
        run_cid,
      )
      is Err("foreign original"),
    )
  }
  assert_eq(reads.val, 0)
  assert_true(
    open(original, artifact.checkpoint_cid, run_cid)
    is Err("saved input unavailable"),
  )
  assert_eq(reads.val, 1)
  assert_true(selected_original.val)
}

///|
test "a renewed Model claim crosses its original sixty-second lease without extending approval" {
  let (allowed, definition, effect) = checkpoint_binding_fixture()
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..effect,
      phase: @checkpoint.Preflight,
      kind: @checkpoint.ModelInvocation,
      requirements: [@checkpoint.InvocationScopeApproved],
    },
    limits,
  ).unwrap()
  let request = prepare_client_effect_request_identity(
    allowed.compilation.owner,
    "sha256:" + "a".repeat(64),
    "model-lease-request",
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let issued_at = effect.created_at
  let start = @values.timestamp_epoch_milliseconds(issued_at).unwrap()
  let approval_deadline = @values.epoch_milliseconds_timestamp(start + 75000L).unwrap()
  let (proof, approval) = preflight_resume_test_approval(
    artifact,
    "model_invocation",
    "sha256:" + "b".repeat(64),
    approval_deadline,
    limits,
  )
  let claim : @checkpoint.ResumeClaim = {
    claimant: "original-model-host",
    generation: 3L,
  }
  let binding : @checkpoint.ResumeBinding = {
    authorization_context_cid: "sha256:" + "4".repeat(64),
    environment_binding_cid: "sha256:" + "5".repeat(64),
  }
  let lease : ClientModelResumeLease = {
    claim,
    intent_id: "sha256:" + "6".repeat(64),
    lease_expires_ms: start + 60000L,
    binding,
    run_revision: 5L,
    checkpoint_cid: artifact.checkpoint_cid,
    scope_cid: artifact.checkpoint.required_artifact_cid,
    resolution_cid: approval.resolution_cid,
    verified_resolution_cid: approval.verified_resolution_cid,
    grant_expires_ms: start + 75000L,
  }
  let checkpoint : ClientCheckpointJournalRecord = {
    artifact,
    declared_results: [],
    unknown_effects: [],
    updated_at: issued_at,
    state: @checkpoint.admit_run_state_wire(
      @checkpoint.issue_lifecycle_run_state(
        "original-run",
        @publication.Resuming,
        issued_at,
        [],
        limits,
      ).unwrap(),
      limits,
    ).unwrap(),
    resolution_cid: Some(approval.resolution_cid),
    verified_wire: Some(proof),
    resume_intent_id: Some(lease.intent_id),
    resume_intent: Some({
      state: @checkpoint.ResumeClaimed,
      claimant: claim.claimant,
      generation: claim.generation,
      lease_expires_ms: lease.lease_expires_ms,
    }),
    source_read_entered_generation: None,
    settlement_only: false,
    effect_ledger: [],
    binding,
    effect_authorization: None,
  }
  let run : ClientRunJournalEncoding = {
    request,
    definition,
    dispatch_reserved: true,
    physical_start_claimed: true,
    cancellation_head: None,
    publication_binding: None,
    publication_policy_originals: None,
    effect_material_originals: None,
    task_materials_cid: None,
    source_progress: Some("[]"),
    checkpoint: None,
    debug_park: None,
  }
  let before = {
    key: client_request_scope_cid(request),
    revision: 5L,
    body: client_run_journal_row_body(run).unwrap(),
  }
  let original : ClientClosedModelCheckpointOriginal = {
    request,
    checkpoint,
    approval: Some(approval),
    waiting_revision: 2L,
    current: Some((before, (run, None, None))),
  }
  let fund = (_, _, _) => Ok(())
  assert_true(
    original.renew_resume(lease, start + 60000L, 60000L, fund)
    is Err(InvalidOriginal),
  )
  let renewed = original
    .renew_resume(lease, start + 20000L, 60000L, fund)
    .unwrap()
  assert_eq(lease.execution_attempt(), Some(6))
  let later_checkpoint = { ..lease, run_revision: 10L, }
  assert_eq(later_checkpoint.execution_attempt(), Some(11))
  let renew_guard = renewed.guards[0].row
  assert_eq(
    (renew_guard.key, renew_guard.revision, renew_guard.body),
    (before.key, before.revision, before.body),
  )
  assert_eq(renewed.mutations[0].target.namespace_name, "client_runs")
  let next = decode_client_run_journal_row(renewed.mutations[0].body).unwrap()
  guard @json.parse(next.checkpoint.unwrap()) is Object(fields) &&
    fields.get("checkpoint") is Some(String(checkpoint_wire)) &&
    fields.get("verified_wire") is Some(String(verified_wire)) &&
    fields.get("resume_intent") is Some(String(intent_wire)) else {
    fail("renewed Run must retain its original Checkpoint and approval")
  }
  let intent = decode_client_checkpoint_resume_row(
    intent_wire,
    checkpoint.binding,
  ).unwrap()
  let updated = { ..checkpoint, resume_intent: Some(intent), }
  let published = @publication.issue_succeeded_run_state(
    "original-run",
    issued_at,
    ["answer"],
    [{ name: "answer", state: Unknown, reason: VerificationPending, }],
    [issued_at],
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let completed = updated
    .published_model_checkpoint(published, issued_at)
    .unwrap()
  assert_true(completed.state.status is @publication.Succeeded)
  assert_true(
    completed.resume_intent is Some({ state: @checkpoint.ResumeCompleted, .. }),
  )
  assert_eq(completed.resume_intent.unwrap().generation, claim.generation)
  assert_eq(completed.resume_intent.unwrap().claimant, claim.claimant)
  assert_eq(completed.recoverable_model_resume(), None)
  assert_true(
    updated.published_model_checkpoint(client_saved_manifest_state, issued_at)
    is None,
  )
  assert_true(
    updated.published_model_checkpoint(updated.state.wire, issued_at) is None,
  )
  assert_eq(checkpoint_wire, artifact.wire)
  assert_eq(verified_wire, proof)
  assert_eq(updated.resume_intent.unwrap().lease_expires_ms, start + 80000L)
  assert_eq(
    updated.recoverable_model_resume(),
    Some(
      (@publication.publication_contract_identity(definition), start + 80000L),
    ),
  )
  assert_false(
    lease.matches_current_claim(
      checkpoint,
      approval,
      lease.scope_cid,
      start + 61000L,
    ),
  )
  assert_true(
    lease.matches_current_claim(
      updated,
      approval,
      lease.scope_cid,
      start + 61000L,
    ),
  )
  assert_false(
    lease.matches_current_claim(
      updated,
      approval,
      lease.scope_cid,
      start + 75000L,
    ),
  )
  assert_true(lease.matches_resume_fence(updated, approval, start + 75000L))
  assert_false(
    { ..lease, claim: { ..claim, generation: 2L, }, }.matches_resume_fence(
      updated,
      approval,
      start + 61000L,
    ),
  )

  let during_original_io = @values.epoch_milliseconds_timestamp(start + 61000L).unwrap()
  let selected : ClientModelProviderSelection = {
    task_index: 0L,
    provider_cid: Some("sha256:" + "1".repeat(64)),
  }
  let unavailable = { task_index: 1L, provider_cid: None, }
  guard lease.select_claim(true, [selected, unavailable])
    is Ok(ModelClaimedForStop(stop_only)) else {
    fail("a missing sibling must not suppress the stop-only claim")
  }
  assert_true(physical_equal(stop_only, lease))
  assert_true(
    lease.select_claim(false, [selected, unavailable]) is Err(InvalidOriginal),
  )
  assert_true(
    lease.select_claim(false, [selected]) is Ok(ModelClaimed(active)) &&
    physical_equal(active, lease),
  )
  let recovered = { ..original, checkpoint: updated, }
  let read : (String, String) -> Result[ClientJournalPhysicalRow?, Unit] = (
    _,
    _,
  ) => Ok(None)
  assert_true(
    recovered.prepare_resume_stop_observation(
      lease,
      during_original_io,
      false,
      read,
      (),
      fund,
      evidence=RecoveredWithoutStopAcknowledgement,
    )
    is Ok(None),
  )
  let (stopped, wire) = recovered
    .prepare_resume_stop_observation(
      lease,
      during_original_io,
      true,
      read,
      (),
      fund,
      evidence=RecoveredWithoutStopAcknowledgement,
    )
    .unwrap()
    .unwrap()
  let plan = prepare_client_cancellation_journal_append(
    request,
    @publication.run_definition_namespace(definition).unwrap(),
    "cancel-model",
    6,
    1024,
    None,
    () => cancellation_journal_inspect(empty_cancellation_journal_rows()),
    () => Ok(Some(next)),
    value => cancellation_operation_facts(value, 6L),
    _ => Ok(None),
    _ => Ok(false),
    () => true,
  ).unwrap()
  guard plan is AppendCancellation(append) else { fail("missing cancellation") }
  let cancelled_run = {
    ..next,
    cancellation_head: client_cancellation_append_accepted_head(append),
  }
  let row = {
    ..before,
    revision: 7L,
    body: client_run_journal_row_body(cancelled_run).unwrap(),
  }
  let cancelled = {
    ..recovered,
    current: Some((row, (cancelled_run, None, None))),
  }
  let (key, body, witness, _, _) = client_cancellation_append_rows(append).unwrap()
  let rows = [
    ("client_cancellations", { key, body, revision: 0L, }),
    ("client_cancel_originals", { key, body: witness, revision: 0L, }),
  ]
  let (closed, observed) = cancelled
    .prepare_resume_stop_observation(
      stop_only,
      during_original_io,
      true,
      (table, key) => inventory_read(rows, table, key),
      "custody",
      fund,
      evidence=RecoveredWithoutStopAcknowledgement,
    )
    .unwrap()
    .unwrap()
  assert_eq(observed, wire)
  assert_eq(closed.guards.length(), 3)
  assert_true(
    cancelled.prepare_resume_stop_observation(
      stop_only,
      during_original_io,
      true,
      read,
      (),
      fund,
      evidence=RecoveredWithoutStopAcknowledgement,
    )
    is Err(InvalidOriginal),
  )
  let stop_guard = stopped.guards[0].row
  assert_eq(
    (stop_guard.key, stop_guard.revision, stop_guard.body),
    (before.key, before.revision, before.body),
  )
  let stopped_run = decode_client_run_journal_row(stopped.mutations[0].body).unwrap()
  guard @json.parse(stopped_run.checkpoint.unwrap()) is Object(fields) &&
    fields.get("state") is Some(String(stored_wire)) &&
    fields.get("resume_intent") is Some(String(stopped_intent_wire)) else {
    fail("the stop outcome must come from the exact Run successor")
  }
  assert_eq(stored_wire, wire)
  let (stopped_intent, _) = decode_client_checkpoint_resume_row_for_state(
    stopped_intent_wire,
    checkpoint.binding,
    true,
  ).unwrap()
  assert_true(stopped_intent.state is @checkpoint.ResumeCompleted)
  assert_eq(stopped_intent.generation, claim.generation)
  let state = @checkpoint.admit_run_state_wire(wire, limits).unwrap()
  assert_eq(state.run_id, "original-run")
  assert_true(state.status is @publication.NeedsReconciliation)
  assert_true(
    { ..updated, state, resume_intent: Some(stopped_intent), }.recoverable_model_resume()
    is None,
  )
}

///|
test "completed Model Source retirement requires the saved publication and its exact stop" {
  let (definition, manifest) = client_saved_manifest_fixture()
  let run_id = @publication.run_definition_run_id(definition).unwrap()
  let (effect, _) = checkpoint_journal_test_original()
  let model = checkpoint_journal_test_model(effect)
  let limits = client_checkpoint_journal_limits()
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..model.artifact.checkpoint,
      subject: @checkpoint.RunUnit(
        run_id~,
        unit_id="original-unit",
        run_definition_cid=@publication.publication_contract_identity(
          definition,
        ),
      ),
    },
    limits,
  ).unwrap()
  let checkpoint : ClientCheckpointJournalRecord = {
    ..model,
    artifact,
    state: @checkpoint.admit_run_state_wire(client_saved_manifest_state, limits).unwrap(),
    resolution_cid: Some("sha256:" + "b".repeat(64)),
    verified_wire: Some("the original verified answer"),
    resume_intent: Some({
      state: @checkpoint.ResumeCompleted,
      claimant: "original-host",
      generation: 3L,
      lease_expires_ms: 0L,
    }),
  }
  let revision = 8L
  let stored = (control : @publication.RunControlFacts?) => {
    let observation = @publication.prepare_run_state_observation(
      client_saved_manifest_state,
      run_id,
      revision,
      65536,
      8192,
      64,
      control~,
    ).unwrap()
    let original = prepare_client_run_state_original(
      definition,
      manifest,
      observation.wire(revision).unwrap(),
    ).unwrap()
    admit_client_retained_run_state_original(
      definition,
      original.wire(),
      revision,
      observation.key(),
    ).unwrap()
  }
  let confirmed : @publication.RunControlFacts = {
    revision: revision.to_int(),
    cancellation_requested: false,
    pre_dispatch_failure_confirmed: false,
    physically_unstarted: false,
    physical_close_confirmed: true,
  }
  assert_true(
    checkpoint.completed_model_source_retirement(stored(None), revision) is None,
  )
  let unconfirmed = { ..confirmed, physical_close_confirmed: false, }
  assert_true(
    checkpoint.completed_model_source_retirement(
      stored(Some(unconfirmed)),
      revision,
    )
    is None,
  )
  let saved = stored(Some(confirmed))
  assert_true(
    checkpoint.completed_model_source_retirement(saved, revision + 1L) is None,
  )
  let claimed = {
    ..checkpoint.resume_intent.unwrap(),
    state: @checkpoint.ResumeClaimed,
  }
  assert_true(
    { ..checkpoint, resume_intent: Some(claimed), }.completed_model_source_retirement(
      saved, revision,
    )
    is None,
  )
  assert_true(
    { ..checkpoint, artifact: model.artifact, }.completed_model_source_retirement(
      saved, revision,
    )
    is None,
  )
  let original = checkpoint
    .completed_model_source_retirement(saved, revision)
    .unwrap()
  assert_eq(original.artifact.checkpoint_cid, artifact.checkpoint_cid)
  assert_eq(
    @publication.publication_contract_identity(
      saved.resolve().unwrap().original_manifest().unwrap(),
    ),
    @publication.publication_contract_identity(manifest),
  )
  let approved = {
    ..checkpoint,
    resume_intent_id: @checkpoint.resume_intent_id(
      artifact.checkpoint_cid,
      checkpoint.resolution_cid.unwrap(),
      limits,
    ),
    resume_intent: Some(claimed),
  }
  let store_terminal = (
    execution_unknown : Bool,
    facts : @publication.RunControlFacts,
  ) => {
    let wire = @publication.issue_effect_free_unpublished_run_state_wire(
      run_id,
      "2026-10-21T00:00:01.000Z",
      ["answer"],
      true,
      false,
      65536,
      8192,
      64,
      observed_terminal_outcome=if execution_unknown {
        None
      } else {
        Some(@publication.Failed)
      },
      execution_unknown~,
    ).unwrap()
    let observation = @publication.prepare_run_state_observation(
      wire,
      run_id,
      revision,
      65536,
      8192,
      64,
      control=Some(facts),
    ).unwrap()
    let terminal = prepare_client_unpublished_run_state_original(
      definition,
      observation.wire(revision).unwrap(),
    ).unwrap()
    admit_client_retained_run_state_original(
      definition,
      terminal.wire(),
      revision,
      observation.key(),
    ).unwrap()
  }
  let failure = store_terminal(false, confirmed)
  assert_true(
    approved.failed_model_source_retirement(failure, revision) is Some(_),
  )
  assert_true(
    approved.failed_model_source_retirement(failure, revision + 1L) is None,
  )
  assert_true(
    approved.failed_model_source_retirement(
      store_terminal(false, unconfirmed),
      revision,
    )
    is None,
  )
  assert_true(
    approved.failed_model_source_retirement(
      store_terminal(true, confirmed),
      revision,
    )
    is None,
  )
  assert_true(
    { ..approved, artifact: model.artifact, }.failed_model_source_retirement(
      failure, revision,
    )
    is None,
  )
}

///|
test "cancelled Model Source retirement requires the exact stopped waiting producer" {
  let (definition, _) = client_saved_manifest_fixture()
  let run_id = @publication.run_definition_run_id(definition).unwrap()
  let (effect, _) = checkpoint_journal_test_original()
  let model = checkpoint_journal_test_model(effect)
  let limits = client_checkpoint_journal_limits()
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..model.artifact.checkpoint,
      subject: @checkpoint.RunUnit(
        run_id~,
        unit_id="original-unit",
        run_definition_cid=@publication.publication_contract_identity(
          definition,
        ),
      ),
    },
    limits,
  ).unwrap()
  let persisted = @checkpoint.confirm_checkpoint_persisted(
    artifact,
    artifact.wire,
  ).unwrap()
  let waiting = @checkpoint.issue_waiting_run_state(
    persisted,
    model.updated_at,
    model.declared_results,
    limits,
  ).unwrap()
  let paused = {
    ..model,
    artifact,
    state: @checkpoint.admit_run_state_wire(waiting, limits).unwrap(),
  }
  let cancelled = client_cancel_paused_checkpoint_record(
      paused,
      () => abort("an unanswered Model has no resume intent"),
      () => "2026-10-10T00:01:00.000Z",
      () => true,
    )
    .unwrap()
    .unwrap()
  let revision = 8L
  let running = @checkpoint.issue_lifecycle_run_state(
    run_id,
    @publication.Running,
    model.updated_at,
    model.declared_results,
    limits,
  ).unwrap()
  let producer = (stopped : Bool) => {
    let control : @publication.RunControlFacts = {
      revision: revision.to_int(),
      cancellation_requested: false,
      pre_dispatch_failure_confirmed: false,
      physically_unstarted: false,
      physical_close_confirmed: stopped,
    }
    let observation = @publication.prepare_run_state_observation(
      running,
      run_id,
      revision,
      65536,
      8192,
      64,
      control=Some(control),
    ).unwrap()
    let original = prepare_client_unpublished_run_state_original(
      definition,
      observation.wire(revision).unwrap(),
    ).unwrap()
    admit_client_retained_run_state_original(
      definition,
      original.wire(),
      revision,
      observation.key(),
    ).unwrap()
  }
  let stopped = producer(true)
  assert_true(
    paused.cancelled_model_source_retirement(stopped, revision) is None,
  )
  assert_true(
    cancelled.cancelled_model_source_retirement(producer(false), revision)
    is None,
  )
  assert_true(
    cancelled.cancelled_model_source_retirement(stopped, revision + 1L) is None,
  )
  assert_true(
    { ..cancelled, artifact: model.artifact, }.cancelled_model_source_retirement(
      stopped, revision,
    )
    is None,
  )
  let source = cancelled
    .cancelled_model_source_retirement(stopped, revision)
    .unwrap()
  assert_eq(source.artifact.checkpoint_cid, artifact.checkpoint_cid)
}

///|
test "a missing route cannot borrow another occurrence's saved provider" {
  let original : ClientModelProviderSelection = {
    task_index: 1L,
    provider_cid: Some("sha256:" + "1".repeat(64)),
  }
  let missing = { ..original, provider_cid: None, }
  let sibling = { ..original, task_index: 2L, }
  let changed = { ..original, provider_cid: Some("sha256:" + "2".repeat(64)), }
  assert_true(
    model_provider_occurrence_replay(original, [missing, sibling])
    is Some(ProviderUnavailable),
  )
  assert_true(model_provider_occurrence_replay(original, [sibling]) is None)
  assert_true(
    model_provider_occurrence_replay(original, [missing, original]) is None,
  )
  assert_true(model_provider_occurrence_replay(missing, [original]) is None)
  assert_true(
    client_model_provider_replay(original, [missing, sibling])
    is ProviderUnavailable,
  )
  assert_true(
    client_model_provider_replay(original, [changed, sibling])
    is ProviderChanged,
  )
  assert_true(
    client_model_provider_replay(original, [original, sibling])
    is ProviderUnchanged,
  )
  assert_true(
    client_model_provider_replay(original, [original, original])
    is ProviderUnavailable,
  )
}

///|
test "only an unclaimed and unentered first refusal retains the Model producer stop" {
  let pending : @checkpoint.ResumeIntentView = {
    state: ResumePending,
    generation: 0L,
    claimant: "",
    lease_expires_ms: 0L,
  }
  let retains = initial_model_pre_dispatch_refusal
  assert_true(retains(pending, None, ProviderChanged, true, false))
  assert_true(retains(pending, None, ProviderUnchanged, false, false))
  assert_false(retains(pending, None, ProviderUnchanged, true, false))
  assert_true(retains(pending, None, ProviderUnavailable, true, false))
  assert_true(retains(pending, None, ProviderUnavailable, false, false))
  assert_false(retains(pending, None, ProviderUnavailable, false, true))
  assert_false(retains(pending, Some(1L), ProviderUnavailable, false, false))
  assert_false(retains(pending, None, ProviderUnavailable, true, true))
  assert_true(retains(pending, None, ProviderChanged, false, false))
  assert_false(retains(pending, None, ProviderChanged, false, true))
  assert_false(retains(pending, Some(1L), ProviderChanged, false, false))
  assert_false(retains(pending, Some(1L), ProviderChanged, true, false))
  assert_false(retains(pending, None, ProviderChanged, true, true))
  for
    intent in [
      { ..pending, generation: 1L, },
      { ..pending, claimant: "prior", },
      { ..pending, lease_expires_ms: 1L, },
      {
        state: ResumeClaimed,
        generation: 1L,
        claimant: "prior",
        lease_expires_ms: 1L,
      },
    ] {
    assert_false(retains(intent, None, ProviderChanged, true, false))
    assert_false(retains(intent, None, ProviderChanged, false, false))
    assert_false(retains(intent, None, ProviderUnavailable, true, false))
    assert_false(retains(intent, None, ProviderUnavailable, false, false))
  }
}
