///|
fn checkpoint_test_artifact(
  definition : @publication.PublicationContract,
) -> @checkpoint.SealedCheckpoint {
  @checkpoint.seal_checkpoint(
    {
      checkpoint_id: "client-original-checkpoint",
      continuation_state_cid: "sha256:" + "2".repeat(64),
      subject: RunUnit(
        run_id=@publication.run_definition_run_id(definition).unwrap(),
        unit_id="unit-1",
        run_definition_cid=@publication.publication_contract_identity(
          definition,
        ),
      ),
      phase: Commit,
      kind: EffectSet,
      required_artifact_cid: "sha256:" + "3".repeat(64),
      review_projection_cid: "sha256:" + "4".repeat(64),
      requirements: [EffectScopeApproved, PartialApplicationAccepted],
      reason_code: "effect_review_required",
      human_summary: "Review original Effect",
      created_at: "2026-10-10T00:00:00.000Z",
      expires_at: "2026-10-11T00:00:00.000Z",
    },
    native_checkpoint_limits(),
  ).unwrap()
}

///|
fn checkpoint_test_persist(
  database : @sqlite.Database,
  artifact : @checkpoint.SealedCheckpoint,
) -> @checkpoint.PersistedCheckpoint raise {
  // This Journal fixture confirms the saved artifact without Preview creation.
  database
  .insert(
    "test_checkpoint_artifacts",
    artifact.checkpoint_cid,
    @utf8.encode(artifact.wire),
  )
  .unwrap()
  |> ignore
  let physical = @utf8.decode(
    database.read("test_checkpoint_artifacts", artifact.checkpoint_cid).unwrap().body,
  )
  @checkpoint.confirm_checkpoint_persisted(artifact, physical).unwrap()
}

///|
// The signing fixture takes original references, never expected Run status
// or results, from this compilation. Independent Node keys sign the existing
// protocol; assertions below independently require waiting/resuming/refusal.
test "export original Native Client Checkpoint signing references" {
  let (_, _, _, definition) = journal_test_run(
    "checkpoint-request", "checkpoint-run",
  )
  println(
    "ACTQL_CLIENT_CHECKPOINT " + checkpoint_test_artifact(definition).wire,
  )
}

///|
fn checkpoint_test_waiting(
  database : @sqlite.Database,
  unknown_effects : Array[String],
) -> (
  NativeClientRunJournal,
  @host.ClientRequestIdentity,
  NativeClientRunRecord,
) raise {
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
  assert_true(journal.claim_physical_start(request, true).unwrap())
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("original Run missing")
  }
  let persisted = checkpoint_test_persist(
    database,
    checkpoint_test_artifact(definition),
  )
  let waiting = journal
    .wait_checkpoint(
      request,
      compiled,
      persisted,
      before.revision,
      {
        authorization_context_cid: "sha256:" + "a".repeat(64),
        environment_binding_cid: "sha256:" + "b".repeat(64),
      },
      unknown_effects,
      "2026-10-10T00:00:30.000Z",
      () => true,
    )
    .unwrap()
  assert_eq(
    native_client_run_checkpoint_state(waiting).unwrap().status,
    @publication.WaitingCheckpoint,
  )
  assert_eq(
    native_client_run_checkpoint_state(waiting).unwrap().run_id,
    "checkpoint-run",
  )
  assert_eq(waiting.checkpoint.unwrap().declared_results, ["answer"])
  (journal, request, waiting)
}

///|
fn waiting_effect_test_producer(
  start : NativeClientWorkFirstStart,
  waiting : NativeClientRunRecord,
) -> NativeWaitingCheckpointProducer {
  let checkpoint = waiting.checkpoint.unwrap()
  {
    request: start.request,
    definition_cid: start.definition_cid,
    store_binding: waiting.publication_binding.unwrap(),
    revision: waiting.revision,
    checkpoint_cid: checkpoint.artifact.checkpoint_cid,
    state_wire: checkpoint.state.wire,
    kind: @checkpoint.EffectSet,
    prior_waiting_revision: None,
  }
}

///|
test "Effect Checkpoint keeps its revision when physical stop is confirmed and reopened" {
  let name = "waiting-effect-physical-stop"
  let (database, journal, request, _, compiled, original, reference) = run_observation_reuse_fixture(
    name,
  )
  journal.operation_active = false
  journal.invalidate_operation_record()
  let operations = standalone_journal_access(database)
  journal
  .bind_publication(request, "waiting-effect-store", () => true, operations)
  .unwrap()
  let start = claim_native_client_retained_work_first_start(journal, request, () => {
    true
  }).unwrap()
  let persisted = checkpoint_test_persist(
    database,
    checkpoint_test_artifact(original.definition),
  )
  let started = journal.retained(request).unwrap().unwrap()
  let waiting = journal
    .wait_checkpoint(
      request,
      compiled,
      persisted,
      started.revision,
      {
        authorization_context_cid: "sha256:" + "a".repeat(64),
        environment_binding_cid: "sha256:" + "b".repeat(64),
      },
      [],
      "2026-10-10T00:00:30.000Z",
      () => true,
    )
    .unwrap()
  let producer = waiting_effect_test_producer(start, waiting)
  let retain = (returned, current) => {
    journal.retain_waiting_checkpoint_stop(
      reference,
      returned,
      current,
      operations,
      [],
    )
  }
  assert_true(retain(producer, () => false) is Err(AuthorizationDenied))
  for
    foreign in [
      { ..producer, store_binding: "foreign-effect-store", },
      { ..producer, checkpoint_cid: "sha256:" + "f".repeat(64), },
      { ..producer, revision: producer.revision + 1L, },
    ] {
    assert_true(retain(foreign, () => true) is Err(CustodyLost))
  }
  assert_true(
    journal.retained_submission(reference).unwrap().unwrap().run_state_original
    is None,
  )
  let first = retain(producer, () => true).unwrap()
  let saved = journal.retained_submission(reference).unwrap().unwrap()
  assert_true(
    saved.restored_state_original
    is Some({ control: Some((revision, true)), .. }) &&
    revision == waiting.revision,
  )
  let repeated = retain(producer, () => true).unwrap()
  assert_eq(
    journal.retained_submission(reference).unwrap().unwrap().revision,
    saved.revision,
  )
  database.close_checked().unwrap()

  let reopened = epoch_test_database(name)
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  let (submitted, run) = cold
    .retained_submission_with_run(reference)
    .unwrap()
    .unwrap()
  let run = run.unwrap()
  assert_eq(run.revision, waiting.revision)
  assert_eq(
    run.checkpoint.unwrap().state.wire,
    waiting.checkpoint.unwrap().state.wire,
  )
  let restored = restore_native_saved_run_state(
    submitted,
    run,
    standalone_journal_access(reopened).reads,
  ).unwrap().0.unwrap()
  for reply in [first, repeated] {
    assert_true(reply is Some(WaitingRun(wire)) && wire == restored.wire())
  }
  assert_eq(restored.control_revision(), waiting.revision)
  assert_true(restored.wire().contains("\"status\":\"waiting_checkpoint\""))
  assert_true(restored.wire().contains("\"physical_stop\":\"confirmed\""))
  reopened.close_checked().unwrap()
}

///|
test "waiting Model cancellation settles when its original producer returns after acceptance" {
  check_waiting_model_cancellation(
    "waiting-model-cancellation-before-producer-return",
    None,
  )
}

///|
test "lost cancellation COMMIT before Model producer return preserves the original operation" {
  for committed in [false, true] {
    check_waiting_model_cancellation(
      "model-waiting-commit-" + committed.to_string(),
      Some(committed),
    )
  }
}

///|
fn model_waiting_test_record(
  database : @sqlite.Database,
  definition : @publication.PublicationContract,
) -> NativeClientCheckpointRecord raise {
  let template = checkpoint_test_artifact(definition).checkpoint
  let model = @checkpoint.seal_checkpoint(
    {
      ..template,
      checkpoint_id: "waiting-model-checkpoint",
      phase: Preflight,
      kind: ModelInvocation,
      requirements: [InvocationScopeApproved],
      reason_code: "delegated_decision_deferred",
    },
    native_checkpoint_limits(),
  ).unwrap()
  let persisted = checkpoint_test_persist(database, model)
  let at = "2026-10-10T00:00:30.000Z"
  let results = ["answer"]
  let state = @checkpoint.issue_waiting_run_state(
    persisted,
    at,
    results,
    native_checkpoint_limits(),
  ).unwrap()
  {
    artifact: model,
    state: @checkpoint.admit_run_state_wire(state, native_checkpoint_limits()).unwrap(),
    declared_results: results,
    unknown_effects: [],
    updated_at: at,
    binding: {
      authorization_context_cid: "sha256:" + "a".repeat(64),
      environment_binding_cid: "sha256:" + "b".repeat(64),
    },
    resolution_cid: None,
    verified_wire: None,
    resume_intent_id: None,
    resume_intent: None,
    source_read_entered_generation: None,
    settlement_only: false,
    effect_ledger: [],
    effect_authorization: Some({
      authorities: [{ key_id: "model-key", reviewer_id: "model-reviewer", }],
      decision_subject_cid: "sha256:" + "c".repeat(64),
      requested_claims: [@checkpoint.InvocationScopeApproved],
      configuration_cid: Some("sha256:" + "d".repeat(64)),
    }),
  }
}

///|
fn check_waiting_model_cancellation(
  name : String,
  lost_commit : Bool?,
) -> Unit raise {
  let (database, journal, request, _, _, original, reference) = run_observation_reuse_fixture(
    name,
  )
  journal.operation_active = false
  journal.invalidate_operation_record()
  let operations = standalone_journal_access(database)
  journal
  .bind_publication(request, "waiting-model-store", () => true, operations)
  .unwrap()
  let start = claim_native_client_retained_work_first_start(journal, request, () => {
    true
  }).unwrap()
  let paused = model_waiting_test_record(database, original.definition)
  let started = journal.retained(request).unwrap().unwrap()
  let model = paused.artifact
  let at = paused.updated_at
  let (_, pending) = @host.client_waiting_checkpoint_indexes(
    request,
    original.definition,
    model,
    started.revision + 1L,
    at,
  ).unwrap()
  // The Model waiting writer stores the Run and both indexes without an
  // Effect custody row. Leave the physical producer open until cancellation.
  let waiting = journal
    .transaction_with_reads(
      () => {
        insert_client_journal_value(
          database,
          pending.target.namespace_name,
          pending.target.key,
          pending.body,
          operations,
        ).unwrap()
        |> ignore
        journal.save_observed_run(
          { ..started, checkpoint: Some(paused), },
          started,
          operations,
        )
      },
      reads=Some(operations.reads),
    )
    .unwrap()
  let returned = {
    ..waiting_effect_test_producer(start, waiting),
    kind: @checkpoint.ModelInvocation,
  }
  let namespace_id = @publication.run_definition_namespace(waiting.definition).unwrap()
  let id = "waiting-model-cancellation"
  let revision = waiting.revision.to_int()
  let publication : NativeClientCancellationPublication = {
    binding: waiting.publication_binding,
    reference: Some(reference),
    observe: (_, _) => Ok(false),
  }
  let lookup = (owner : NativeClientRunJournal) => {
    owner
    .lookup_cancellation(request, namespace_id, id, revision, () => true)
    .unwrap()
  }
  if lost_commit is Some(committed) {
    // Fence only the cancelling connection. The original producer still owns
    // its physical work on the first connection.
    let peer = epoch_test_database(name)
    let cancelling = open_native_client_run_journal(peer, 8).unwrap()
    let access = standalone_journal_access(peer)
    let fault = {
      ..access,
      reads: {
        ..access.reads,
        transaction: step => {
          if step is JournalCommit {
            if committed {
              step.observe(peer).unwrap()
            } else {
              peer.rollback().unwrap()
            }
            Err(ScopeStep(@sqlite.Commit, OriginalResourceScopePending, None))
          } else {
            step.observe(peer)
          }
        },
      },
    }
    assert_true(
      cancelling.cancel_operation_with_operations(
        request,
        namespace_id,
        id,
        revision,
        () => true,
        publication,
        fault,
        return_refused_write=false,
      )
      is Err(JournalStepFailed(ScopeStep(@sqlite.Commit, _, _), None)),
    )
    assert_true(cancelling.fenced)
    peer.close_checked().unwrap()
  } else {
    let cancellation = journal
      .cancel_operation(
        request,
        namespace_id,
        id,
        revision,
        () => true,
        publication,
      )
      .unwrap()
    assert_eq(cancellation.action, @host.AcceptCancellation)
    // A second cancellation has its own identity while the same producer
    // is still returning. Only the first operation owns the Run transition.
    let again = journal
      .cancel_operation(
        request,
        namespace_id,
        "waiting-model-again",
        cancellation.observed_revision.to_int(),
        () => true,
        publication,
      )
      .unwrap()
    assert_eq(again.action, @host.AlreadyRequested)
    assert_eq(again.observed_revision, cancellation.observed_revision)
  }
  let committed = lost_commit != Some(false)
  let receipt = (owner : NativeClientRunJournal) => {
    match lookup(owner) {
      OriginalCancellation(record) => {
        assert_eq(record.action, @host.AcceptCancellation)
        assert_eq(record.observed_revision, waiting.revision + 1L)
        Some(@host.client_cancellation_journal_row_body(record).unwrap())
      }
      UnresolvedCancellationHistory => None
    }
  }
  let before = receipt(journal)
  assert_eq(before is Some(_), committed)
  assert_eq(receipt(journal), before)
  let (submitted, accepted) = journal
    .retained_submission_with_run(reference)
    .unwrap()
    .unwrap()
  let accepted = accepted.unwrap()
  assert_eq(
    accepted.revision,
    if committed {
      waiting.revision + 1L
    } else {
      waiting.revision
    },
  )
  assert_eq(accepted.cancellation_head is Some(_), committed)
  let active = restore_native_saved_run_state(
    submitted,
    accepted,
    operations.reads,
  ).unwrap().0.unwrap()
  assert_eq(active.cancellation_requested, committed)
  assert_true(
    database.read(pending.target.namespace_name, pending.target.key) is Ok(_),
  )
  assert_true(active.wire().contains("\"status\":\"waiting_checkpoint\""))
  assert_true(active.wire().contains("\"physical_stop\":\"unknown\""))
  let foreign = journal.retain_waiting_checkpoint_stop(
    reference,
    { ..returned, checkpoint_cid: "sha256:" + "f".repeat(64), },
    () => true,
    operations,
    [],
  )
  if committed {
    assert_true(foreign.unwrap() is None)
  } else {
    assert_true(foreign is Err(CustodyLost))
  }
  assert_eq(
    journal.retained(request).unwrap().unwrap().revision,
    accepted.revision,
  )
  for attempt in 0..<2 {
    match
      journal.retain_waiting_checkpoint_stop(
        reference,
        returned,
        () => true,
        operations,
        [],
      ) {
      Ok(_) => ()
      Err(issue) =>
        fail(
          "producer stop attempt \{attempt}: " +
          selected_policy_journal_issue(issue),
        )
    }
  }
  database.close_checked().unwrap()
  let reopened = epoch_test_database(name)
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  let (submitted, run) = cold
    .retained_submission_with_run(reference)
    .unwrap()
    .unwrap()
  let run = run.unwrap()
  assert_eq(receipt(cold), before)
  if lost_commit is None {
    guard cold.lookup_cancellation(
        request,
        namespace_id,
        "waiting-model-again",
        revision + 1,
        () => true,
      )
      is Ok(OriginalCancellation(again)) else {
      fail("second cancellation missing after producer return")
    }
    assert_eq(again.action, @host.AlreadyRequested)
    assert_eq(again.observed_revision, accepted.revision)
    assert_eq(
      reopened.read("client_cancel_custody", "issued").unwrap().body,
      b"2",
    )
  }
  let stopped = restore_native_saved_run_state(
    submitted,
    run,
    standalone_journal_access(reopened).reads,
  ).unwrap().0.unwrap()
  assert_true(
    reopened.scan_after("client_model_call_originals", "")
    is Err(@sqlite.NotFound),
  )
  if !committed {
    assert_false(stopped.cancellation_requested)
    assert_true(stopped.wire().contains("\"status\":\"waiting_checkpoint\""))
    assert_true(stopped.wire().contains("\"physical_stop\":\"confirmed\""))
    assert_true(
      reopened.read(pending.target.namespace_name, pending.target.key) is Ok(_),
    )
    reopened.close_checked().unwrap()
    return
  }
  assert_true(
    reopened.read(pending.target.namespace_name, pending.target.key)
    is Err(@sqlite.NotFound),
  )
  assert_eq(run.revision, accepted.revision + 1L)
  assert_eq(stopped.control_revision(), run.revision)
  assert_true(stopped.cancellation_requested)
  assert_true(stopped.wire().contains("\"status\":\"cancelled\""))
  assert_true(stopped.wire().contains("\"physical_stop\":\"confirmed\""))
  assert_true(stopped.wire().contains("\"result_available\":false"))
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native unanswered Effect Checkpoint restores a cancelled state only with its original cancellation" {
  let database = epoch_test_database("unanswered-effect-cancellation")
  let (_, _, waiting) = checkpoint_test_waiting(database, [])
  let checkpoint = waiting.checkpoint.unwrap()
  let exited = @host.client_cancel_paused_checkpoint_record(
      checkpoint,
      () => abort("an unanswered Effect has no resume claim"),
      () => "2026-10-10T00:01:00.000Z",
      () => abort("an unanswered Effect has no Model to stop"),
    )
    .unwrap()
    .unwrap()
  let wire = checkpoint_record_body(exited).unwrap()
  assert_true(
    read_checkpoint_record(wire, waiting.definition) is Err(InvalidMaterial),
  )
  let restored = read_checkpoint_record(
    wire,
    waiting.definition,
    cancelled_review=Some(() => true),
  ).unwrap()
  assert_eq(restored.state.status, @publication.Cancelled)
  assert_eq(
    restored.artifact.checkpoint_cid,
    checkpoint.artifact.checkpoint_cid,
  )
  assert_true(restored.resume_intent is None)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
fn checkpoint_test_resolve(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  mode : String,
  current : () -> Bool,
  now : () -> String,
  retire_expired~ : ((
    NativeClientRunRecord,
    NativeClientCheckpointRecord,
    String,
  ) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue])? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let prefix = "ACTQL_TEST_CLIENT_" + mode + "_"
  let resolution_wire = @env.get_env_var(prefix + "RESOLUTION_WIRE").unwrap()
  let verified_wire = @env.get_env_var(prefix + "VERIFIED_WIRE").unwrap()
  journal.resolve_effect_checkpoint_with_operations(
    request,
    epoch_test_crypto(),
    verified_wire,
    {
      key_id: "reviewer-key",
      reviewer_id: "native-reviewer",
      expected_authority_scope_cid: "sha256:" + "5".repeat(64),
      authority_context_cid: "sha256:" + "6".repeat(64),
      policy_cid: "sha256:" + "7".repeat(64),
      proof_preimage: @checkpoint.resolution_proof_preimage(
        resolution_wire,
        native_checkpoint_limits(),
      ).unwrap(),
    },
    [{ key_id: "reviewer-key", reviewer_id: "native-reviewer", }],
    [
      {
        key_id: "host-key",
        public_key_pem: @env.get_env_var("ACTQL_TEST_CLIENT_HOST_PUBLIC_KEY").unwrap(),
      },
    ],
    current,
    now,
    standalone_journal_access(journal.database),
    retire_expired~,
  )
}

///|
#cfg(target="native")
test "Native expired signed answer commits retirement before returning Expired" {
  let name = "client-checkpoint-expiry-commit"
  let database = epoch_test_database(name)
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let checkpoint = waiting.checkpoint.unwrap()
  let artifact = checkpoint.artifact
  let (_, pending) = @host.client_waiting_checkpoint_indexes(
    waiting.request,
    waiting.definition,
    artifact,
    waiting.revision,
    checkpoint.updated_at,
  ).unwrap()
  let marker_namespace = @checkpoint.EXPIRED_CHECKPOINT_REVIEW_NAMESPACE
  let now = () => "2026-10-11T00:00:00.000Z"
  let operations = standalone_journal_access(database)
  let writes = Ref(0)
  for refuse in [true, false] {
    let attempted = checkpoint_test_resolve(
      journal,
      request,
      "APPROVE",
      () => true,
      now,
      retire_expired=Some((original, checkpoint, at) => {
        guard journal.transaction_active &&
          original.revision == waiting.revision &&
          checkpoint.artifact == artifact else {
          return Err(ForeignRun)
        }
        writes.val += 1
        ignore(
          (operations.insert)(
            marker_namespace,
            artifact.checkpoint_cid,
            @checkpoint.expired_checkpoint_review_marker(artifact),
          ).unwrap(),
        )
        if refuse {
          return Err(CustodyLost)
        }
        let limits = native_checkpoint_limits()
        let state = @checkpoint.issue_waiting_exit_run_state(
            checkpoint.state.run_id,
            at,
            checkpoint.declared_results,
            checkpoint.unknown_effects,
            limits,
          )
          .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
          .unwrap()
        journal.save_with_operations(
          {
            ..original,
            checkpoint: Some({ ..checkpoint, state, updated_at: at, }),
          },
          operations~,
        )
      }),
    )
    if refuse {
      assert_true(attempted is Err(CustodyLost))
      assert_eq(
        database
        .read(pending.target.namespace_name, pending.target.key)
        .unwrap().body,
        pending.body,
      )
      assert_true(
        database.read(marker_namespace, artifact.checkpoint_cid)
        is Err(@sqlite.NotFound),
      )
    } else {
      assert_true(attempted is Err(Checkpoint(Expired)))
    }
  }
  assert_eq(writes.val, 2)
  database.close_checked().unwrap()
  let reopened = epoch_test_database(name)
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  guard journal.lookup(request, true) is Ok(Retained(original)) else {
    fail("original Run missing after expiry")
  }
  assert_eq(original.revision, waiting.revision + 1L)
  assert_eq(original.checkpoint.unwrap().state.status, @publication.Cancelled)
  assert_eq(original.checkpoint.unwrap().resume_intent_id, None)
  assert_true(
    reopened.read(pending.target.namespace_name, pending.target.key)
    is Err(@sqlite.NotFound),
  )
  assert_eq(
    reopened.read(marker_namespace, artifact.checkpoint_cid).unwrap().body,
    @checkpoint.expired_checkpoint_review_marker(artifact),
  )
  reopened.begin_immediate().unwrap()
  reopened
  .remove_exact(
    marker_namespace,
    artifact.checkpoint_cid,
    0L,
    @checkpoint.expired_checkpoint_review_marker(artifact),
  )
  .unwrap()
  reopened.commit().unwrap()
  assert_true(journal.lookup(request, true) is Err(CustodyLost))
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native original Checkpoint approval is durable and never repeats physical start" {
  let database = epoch_test_database("client-checkpoint-approval")
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  assert_true(
    checkpoint_test_resolve(journal, request, "APPROVE", () => false, () => {
      "2026-10-10T00:02:00.000Z"
    })
    is Err(AuthorizationDenied),
  )
  let approved = checkpoint_test_resolve(
    journal,
    request,
    "APPROVE",
    () => true,
    () => "2026-10-10T00:02:00.000Z",
  ).unwrap()
  assert_eq(approved.revision, waiting.revision + 1L)
  assert_eq(approved.checkpoint.unwrap().state.status, @publication.Resuming)
  assert_true(approved.checkpoint.unwrap().resume_intent_id is Some(_))
  database.close_checked().unwrap()
  let reopened = epoch_test_database("client-checkpoint-approval")
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  guard journal.lookup(request, true) is Ok(Retained(restored)) else {
    fail("original approval missing")
  }
  assert_eq(restored.revision, approved.revision)
  assert_eq(
    restored.checkpoint.unwrap().state.wire,
    approved.checkpoint.unwrap().state.wire,
  )
  assert_eq(
    restored.checkpoint.unwrap().resume_intent_id,
    approved.checkpoint.unwrap().resume_intent_id,
  )
  assert_false(journal.claim_physical_start(request, true).unwrap())
  let duplicate = checkpoint_test_resolve(
    journal,
    request,
    "APPROVE",
    () => true,
    () => "2026-10-12T00:00:00.000Z",
  ).unwrap()
  assert_eq(duplicate.revision, approved.revision)
  assert_true(
    checkpoint_test_resolve(journal, request, "CONFLICT", () => true, () => {
      "2026-10-10T00:03:00.000Z"
    })
    is Err(Checkpoint(ConflictingResolution)),
  )
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native Checkpoint rejection preserves unresolved Effect responsibility" {
  for unknown in [false, true] {
    let database = epoch_test_database(
      "client-checkpoint-reject-" + unknown.to_string(),
    )
    let (journal, request, _) = checkpoint_test_waiting(
      database,
      if unknown {
        ["effect-original"]
      } else {
        []
      },
    )
    let rejected = checkpoint_test_resolve(
      journal,
      request,
      "REJECT",
      () => true,
      () => "2026-10-10T00:02:00.000Z",
    ).unwrap()
    assert_eq(
      rejected.checkpoint.unwrap().state.status,
      if unknown {
        @publication.NeedsReconciliation
      } else {
        @publication.Cancelled
      },
    )
    assert_eq(rejected.checkpoint.unwrap().resume_intent_id, None)
    database.close_checked().unwrap()
    let reopened = epoch_test_database(
      "client-checkpoint-reject-" + unknown.to_string(),
    )
    let journal = open_native_client_run_journal(reopened, 8).unwrap()
    guard journal.lookup(request, true) is Ok(Retained(restored)) else {
      fail("original refusal missing")
    }
    assert_eq(
      restored.checkpoint.unwrap().state.wire,
      rejected.checkpoint.unwrap().state.wire,
    )
    reopened.close_checked().unwrap()
  }
}

///|
#cfg(target="native")
test "Native Checkpoint current deadline and revision fence historical approval" {
  let database = epoch_test_database("client-checkpoint-fences")
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  assert_true(
    checkpoint_test_resolve(journal, request, "APPROVE", () => true, () => {
      "2026-10-11T00:00:00.000Z"
    })
    is Err(Checkpoint(Expired)),
  )
  let changed = Ref(false)
  assert_true(
    checkpoint_test_resolve(
      journal,
      request,
      "APPROVE",
      () => {
        if !changed.val {
          changed.val = true
          // Another observer commits cancellation while signature admission is
          // outside the transaction. Its revision must not be overwritten.
          journal.accept_fixture_cancellation(waiting)
        }
        true
      },
      () => "2026-10-10T00:02:00.000Z",
    )
    is Err(Checkpoint(NeedsOriginalContinuation)),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("original cancellation missing")
  }
  assert_true(after.cancellation_requested())
  assert_eq(
    after.checkpoint.unwrap().state.status,
    @publication.WaitingCheckpoint,
  )
  assert_eq(after.checkpoint.unwrap().verified_wire, None)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native Checkpoint signature admission cannot overwrite a concurrent revision" {
  let database = epoch_test_database("client-checkpoint-revision-race")
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let calls = Ref(0)
  assert_true(
    checkpoint_test_resolve(
      journal,
      request,
      "APPROVE",
      () => {
        calls.val += 1
        if calls.val == 3 {
          journal.accept_fixture_cancellation(waiting)
        }
        true
      },
      () => "2026-10-10T00:02:00.000Z",
    )
    is Err(Checkpoint(StaleRevision)),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("original Run missing")
  }
  assert_eq(after.revision, waiting.revision + 1L)
  assert_true(after.cancellation_requested())
  assert_eq(
    after.checkpoint.unwrap().state.status,
    @publication.WaitingCheckpoint,
  )
  assert_eq(after.checkpoint.unwrap().verified_wire, None)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native Checkpoint authority lost after physical verification leaves no approval" {
  let database = epoch_test_database("client-checkpoint-authority-race")
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let calls = Ref(0)
  assert_true(
    checkpoint_test_resolve(
      journal,
      request,
      "APPROVE",
      () => {
        calls.val += 1
        calls.val < 4
      },
      () => "2026-10-10T00:02:00.000Z",
    )
    is Err(AuthorizationDenied),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("original Run missing")
  }
  assert_eq(after.revision, waiting.revision)
  assert_eq(after.checkpoint.unwrap().verified_wire, None)
  assert_eq(after.checkpoint.unwrap().resume_intent_id, None)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native Checkpoint closure and resume intent survive commit reply loss together" {
  for reply_lost in [false, true] {
    let name = "client-checkpoint-commit-loss-" + reply_lost.to_string()
    let database = epoch_test_database(name)
    let (journal, request, _) = checkpoint_test_waiting(database, [])
    // The public resolver performs a read-only transaction first. Inject at
    // the final authorization callback, immediately before its write commit.
    let calls = Ref(0)
    assert_true(
      checkpoint_test_resolve(
        journal,
        request,
        "APPROVE",
        () => {
          calls.val += 1
          if calls.val == 4 {
            if reply_lost {
              client_test_fail_commit_reply(database, 1)
            } else {
              client_test_fail_commit(database, 1)
            }
          }
          true
        },
        () => "2026-10-10T00:02:00.000Z",
      )
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    assert_true(database.transaction_fenced())
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()
    let reopened = epoch_test_database(name)
    let journal = open_native_client_run_journal(reopened, 8).unwrap()
    guard journal.lookup(request, true) is Ok(Retained(restored)) else {
      fail("original checkpoint missing")
    }
    let checkpoint = restored.checkpoint.unwrap()
    assert_eq(
      checkpoint.state.status,
      if reply_lost {
        @publication.Resuming
      } else {
        @publication.WaitingCheckpoint
      },
    )
    assert_eq(checkpoint.resolution_cid is Some(_), reply_lost)
    assert_eq(checkpoint.verified_wire is Some(_), reply_lost)
    assert_eq(checkpoint.resume_intent_id is Some(_), reply_lost)
    assert_false(journal.claim_physical_start(request, true).unwrap())
    reopened.close_checked().unwrap()
  }
}

///|
#cfg(target="native")
fn checkpoint_test_resolve_with_operations(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  mode : String,
  current : () -> Bool,
  now : () -> String,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let prefix = "ACTQL_TEST_CLIENT_" + mode + "_"
  let resolution_wire = @env.get_env_var(prefix + "RESOLUTION_WIRE").unwrap()
  let verified_wire = @env.get_env_var(prefix + "VERIFIED_WIRE").unwrap()
  journal.resolve_effect_checkpoint_with_operations(
    request,
    epoch_test_crypto(),
    verified_wire,
    {
      key_id: "reviewer-key",
      reviewer_id: "native-reviewer",
      expected_authority_scope_cid: "sha256:" + "5".repeat(64),
      authority_context_cid: "sha256:" + "6".repeat(64),
      policy_cid: "sha256:" + "7".repeat(64),
      proof_preimage: @checkpoint.resolution_proof_preimage(
        resolution_wire,
        native_checkpoint_limits(),
      ).unwrap(),
    },
    [{ key_id: "reviewer-key", reviewer_id: "native-reviewer", }],
    [
      {
        key_id: "host-key",
        public_key_pem: @env.get_env_var("ACTQL_TEST_CLIENT_HOST_PUBLIC_KEY").unwrap(),
      },
    ],
    current,
    now,
    operations,
  )
}

///|
#cfg(target="native")
test "Checkpoint original operation access admits construction before the same durable CAS" {
  let database = epoch_test_database("checkpoint-routed-approval")
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let calls : Array[String] = []
  let access = {
    ..journal_test_operation_access(database, calls),
    construction: OriginalConstruction((bytes, nodes, depth) => {
      if bytes <= 0 || nodes != 32 || depth != 4 {
        return Err(@host.ClientJournalEncodingIssue::Encoding)
      }
      calls.push("construct")
      Ok(())
    }),
    compare_exchange: (table, key, revision, body) => {
      if table == "client_runs" {
        if !calls.contains("construct") {
          return Err(@sqlite.CapacityExceeded)
        }
        calls.push("run-cas")
      }
      database.compare_exchange(table, key, revision, body)
    },
  }
  let approved = checkpoint_test_resolve_with_operations(
    journal,
    request,
    "APPROVE",
    () => true,
    () => "2026-10-10T00:02:00.000Z",
    access,
  )
  let approved = match approved {
    Ok(value) => value
    Err(issue) =>
      fail("checkpoint routed commit: " + selected_policy_journal_issue(issue))
  }
  assert_eq(approved.revision, waiting.revision + 1L)
  assert_eq(approved.checkpoint.unwrap().state.status, @publication.Resuming)
  assert_true(calls.contains("construct"))
  assert_true(calls.contains("run-cas"))
  assert_eq(calls[calls.length() - 1], "commit")
  assert_false(database.transaction_fenced())
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Checkpoint constructor refusal rolls back original waiting and foreign access is rejected" {
  let database = epoch_test_database("checkpoint-routed-refusal")
  let foreign = epoch_test_database("checkpoint-routed-foreign")
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let calls : Array[String] = []
  let access = {
    ..journal_test_operation_access(database, calls),
    construction: OriginalConstruction((_, _, _) => {
      calls.push("construct-refused")
      Err(@host.ClientJournalEncodingIssue::CapacityExceeded)
    }),
  }
  assert_true(
    checkpoint_test_resolve_with_operations(
      journal,
      request,
      "APPROVE",
      () => true,
      () => "2026-10-10T00:02:00.000Z",
      access,
    )
    is Err(CapacityExceeded),
  )
  assert_true(calls.contains("construct-refused"))
  assert_eq(calls[calls.length() - 1], "rollback")
  assert_false(
    calls.any(value => value.has_prefix("compare_exchange:client_runs:")),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("original waiting Run missing")
  }
  assert_eq(after.revision, waiting.revision)
  assert_eq(
    after.checkpoint.unwrap().state.wire,
    waiting.checkpoint.unwrap().state.wire,
  )
  assert_true(after.checkpoint.unwrap().resolution_cid is None)
  assert_false(database.transaction_fenced())
  let foreign_calls : Array[String] = []
  assert_true(
    checkpoint_test_resolve_with_operations(
      journal,
      request,
      "APPROVE",
      () => true,
      () => "2026-10-10T00:02:00.000Z",
      journal_test_operation_access(foreign, foreign_calls),
    )
    is Err(CustodyLost),
  )
  assert_eq(foreign_calls.length(), 0)
  assert_true(
    checkpoint_test_resolve_with_operations(
      journal,
      request,
      "APPROVE",
      () => false,
      () => "2026-10-10T00:02:00.000Z",
      access,
    )
    is Err(AuthorizationDenied),
  )
  database.close_checked().unwrap()
  foreign.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Checkpoint original operation lost COMMIT remains Unknown and fences further resolution" {
  let database = epoch_test_database("checkpoint-routed-lost-commit")
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let calls : Array[String] = []
  let ordinary = journal_test_read_access(database, calls)
  let reads = {
    ..ordinary,
    transaction: operation => {
      if operation is JournalCommit && calls.contains("resolution-cas") {
        calls.push("commit-reply-lost")
        client_test_fail_commit_reply(database, 1)
        operation.observe(database)
      } else {
        (ordinary.transaction)(operation)
      }
    },
  }
  let access = {
    ..journal_test_operation_access(database, calls),
    reads,
    construction: OriginalConstruction((_, _, _) => Ok(())),
    compare_exchange: (table, key, revision, body) => {
      if table == "client_runs" {
        calls.push("resolution-cas")
      }
      database.compare_exchange(table, key, revision, body)
    },
  }
  assert_true(
    checkpoint_test_resolve_with_operations(
      journal,
      request,
      "APPROVE",
      () => true,
      () => "2026-10-10T00:02:00.000Z",
      access,
    )
    is Err(JournalStepFailed(step, None)) &&
    journal_test_original_commit_failure(step, true),
  )
  assert_true(calls.contains("commit-reply-lost"))
  assert_true(journal.fenced)
  assert_true(database.transaction_fenced())
  assert_true(journal.admitted_record is None)
  let row = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  let retained = read_run_record(row).unwrap()
  assert_eq(retained.revision, waiting.revision + 1L)
  assert_eq(retained.checkpoint.unwrap().state.status, @publication.Resuming)
  let before = calls.length()
  assert_true(
    checkpoint_test_resolve_with_operations(
      journal,
      request,
      "APPROVE",
      () => true,
      () => "2026-10-10T00:02:00.000Z",
      access,
    )
    is Err(Fenced),
  )
  assert_eq(calls.length(), before)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "terminal Effect retirement requires the exact stopped waiting successor" {
  let database = epoch_test_database("terminal-effect-retirement-successor")
  let (_, _, waiting) = checkpoint_test_waiting(database, [])
  let original = waiting.checkpoint.unwrap()
  let exited = @host.client_cancel_paused_checkpoint_record(
      original,
      () => abort("no resume intent"),
      () => "2026-10-10T00:01:00.000Z",
      () => abort("no Model"),
    )
    .unwrap()
    .unwrap()
  let revision = waiting.revision
  assert_true(
    unsent_terminal_effect_successor(
      revision + 1L,
      revision,
      Some(revision),
      exited,
    ),
  )
  assert_false(
    unsent_terminal_effect_successor(revision, revision, Some(revision), exited),
  )
  assert_false(
    unsent_terminal_effect_successor(revision + 1L, revision, None, exited),
  )
  assert_false(
    unsent_terminal_effect_successor(
      revision + 2L,
      revision,
      Some(revision),
      exited,
    ),
  )
  assert_false(
    unsent_terminal_effect_successor(
      revision + 1L,
      revision,
      Some(revision - 1L),
      exited,
    ),
  )
  assert_false(
    unsent_terminal_effect_successor(
      revision + 1L,
      revision,
      Some(revision),
      original,
    ),
  )
  assert_false(
    unsent_terminal_effect_successor(revision + 1L, revision, Some(revision), {
      ..exited,
      unknown_effects: ["original-unknown"],
    }),
  )
  database.close_checked().unwrap()
}
