///|
#cfg(target="native")
test "acknowledged waiting Effect cancellation selects only its stopped terminal review" {
  for stopped in [false, true] {
    let (host, reference, preparation, request, allowed, definition, issued) = effect_material_original_host_fixture(
      "cancelled-terminal-effect-retirement-" + stopped.to_string(),
    )
    defer host.close().unwrap()
    host
    .accept_submitted_effect_material_original(
      epoch_test_crypto(),
      "operator",
      "cli",
      reference,
      preparation,
      request,
      allowed,
      definition,
      issued,
      1002.0,
    )
    .unwrap()
    |> ignore
    let journal = host.journal
    let operations = standalone_journal_access(host.database)
    let namespace_id = @publication.run_definition_namespace(definition).unwrap()
    let binding = installed_publication_binding(
      namespace_id,
      "sha256:" + "a".repeat(64),
      1UL,
      2UL,
    ).unwrap()
    journal.bind_publication(request, binding, () => true, operations).unwrap()
    let start = claim_native_client_retained_work_first_start(
      journal,
      request,
      () => true,
    ).unwrap()
    let started = journal.retained(request).unwrap().unwrap()
    let artifact = submitted_effect_checkpoint_artifact(
      host.database,
      allowed,
      definition,
    )
    let waiting = match
      journal.wait_effect_checkpoint_with_operations(
        request,
        allowed,
        artifact,
        started.revision,
        {
          authorization_context_cid: @host.client_request_authority_scope_cid(
            request,
          ),
          environment_binding_cid: @host.prepared_client_effect_computation_environment_cid(
            @host.client_effect_compilation_owner(allowed.compilation),
          ),
        },
        [],
        "2026-10-10T00:00:30.000Z",
        () => true,
        operations~,
        source_update=None,
      ) {
      Ok(value) => value
      Err(Checkpoint(EffectBinding(OriginalLifetime))) =>
        fail("waiting review outside the admitted lifetime")
      Err(Checkpoint(EffectBinding(ForeignSubject))) =>
        fail("waiting review has a foreign subject")
      Err(Checkpoint(InvalidMaterial)) =>
        fail("waiting review has invalid material")
      Err(issue) =>
        fail("waiting review: " + selected_policy_journal_issue(issue))
    }
    if stopped {
      let crypto = @crypto.load_library(
        @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
        diagnostic_ceiling=Some(4096),
      ).unwrap()
      let (private_key, public_key_pem) = crypto
        .generate_ed25519_key_pair()
        .unwrap()
      let issuer : @credential_resource.NativeSourceReadCredentialIssuer = {
        database: host.database,
        library: crypto,
        authority: {
          issuer_authority: "source-stop-authority",
          key_id: "source-stop-key",
          public_key_pem,
          admit_new_grants: true,
        },
        sign: bytes => crypto.sign_ed25519(private_key, bytes),
      }
      let dispatch = "sha256:" + "d".repeat(64)
      let grant = issuer
        .prepare(
          {
            principal: "operator",
            namespace_id,
            environment: "test",
            site_key: "source-site",
            site_generation: 1,
            runtime_bundle_cid: "sha256:" + "b".repeat(64),
            connector_registration: "source",
            connector_revision: "source/1",
            resource_origin: "https://example.invalid",
            operation: "records:read",
            run_invocation_cid: start.definition_cid,
            task_attempt: 1,
            dispatch_request_cid: dispatch,
          },
          1,
        )
        .unwrap()
      grant.retain_for_use("returned-before-send").unwrap()
      let grants = [grant.returned(@http.Get).unwrap()]
      let producer = waiting_effect_test_producer(start, waiting)
      assert_true(
        journal.retain_waiting_checkpoint_stop(
          reference,
          producer,
          () => false,
          operations,
          grants,
        )
        is Err(AuthorizationDenied),
      )
      assert_true(
        host.database.read("credential-source-read-grants-v1", dispatch)
        is Ok(_),
      )
      let returned = journal
        .retain_waiting_checkpoint_stop(
          reference,
          producer,
          () => true,
          operations,
          grants,
        )
        .unwrap()
      assert_true(returned is Some(WaitingRun(_)))
      assert_true(
        host.database.read("credential-source-read-grants-v1", dispatch)
        is Err(@sqlite.NotFound),
      )
    }
    let selected = Ref(None)
    let cancellation = journal
      .cancel_operation_with_operations(
        request,
        namespace_id,
        "cancel-waiting-review",
        waiting.revision.to_int(),
        () => true,
        {
          binding: Some(binding),
          reference: None,
          observe: (_, _) => Ok(false),
        },
        operations,
        return_refused_write=false,
        retirement=selected,
      )
      .unwrap()
    assert_true(cancellation.action is @host.AcceptCancellation)
    assert_eq(cancellation.observed_revision, waiting.revision + 1L)
    guard selected.val is Some(review) else {
      fail("missing committed review reference")
    }
    assert_eq(review.request, request)
    assert_eq(review.checkpoint_id, artifact.artifact.checkpoint.checkpoint_id)
    assert_eq(review.checkpoint_cid, artifact.artifact.checkpoint_cid)
    assert_eq(review.namespace_id, namespace_id)

    let locator_key = @host.client_checkpoint_locator_key(
      @host.client_request_authority_scope_cid(request),
      review.checkpoint_id,
    )
    let locator_row = host.database
      .read("client_checkpoint_id_index", locator_key)
      .unwrap()
    let locator = @host.decode_client_checkpoint_locator({
      key: locator_key,
      body: locator_row.body,
      revision: locator_row.revision,
    }).unwrap()
    let select = binding => {
      host.select_terminal_effect_retirement(
        binding,
        namespace_id,
        65536,
        locator,
        locator_row.body,
        operations,
      )
    }
    assert_true(select("foreign-store") is Ok(None))
    if !stopped {
      assert_true(select(binding) is Ok(None))
      continue
    }
    guard select(binding) is Ok(Some(RetireUnsentReview(retired))) else {
      fail("missing exact stopped review")
    }
    assert_true(
      retired.checkpoint.unwrap().state.status is @publication.Cancelled,
    )
    assert_eq(retired.revision, cancellation.observed_revision)
    assert_eq(
      retired.checkpoint.unwrap().artifact.checkpoint_cid,
      review.checkpoint_cid,
    )
  }
}

///|
#cfg(target="native")
test "registered revalidation retirement requires an exact stopped unsent approval" {
  let name = "registered-revalidation-retirement"
  let database = epoch_test_database(name)
  let (journal, request, _) = resume_test_approved(database)
  let operations = standalone_journal_access(database)
  let claim = effect_row_test_claim(journal, request)
  let claimed = journal.retained(request).unwrap().unwrap()
  let custody_key = @host.client_request_scope_cid(request)
  let custody = database.read("client_effect_custody", custody_key).unwrap()
  assert_eq(custody.revision, 0L)
  let next = saved_effect_unsent_refusal_successor(
    claimed.checkpoint.unwrap(),
    claim,
    1001L,
  ).unwrap()
  let terminal = journal
    .transaction(() => {
      guard journal.effect_resume_fence_locked(claim, 1001L) is Ok(Current) else {
        return Err(CustodyLost)
      }
      journal.save_observed_run(
        { ..claimed, checkpoint: Some(next), },
        claimed,
        operations,
      )
    })
    .unwrap()
  let stopped = journal
    .transaction(() => journal.save_observed_run(terminal, terminal, operations))
    .unwrap()
  database.close_checked().unwrap()

  let database = epoch_test_database(name)
  defer database.close_checked().unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let saved = journal.retained(request).unwrap().unwrap()
  let checkpoint = saved.checkpoint.unwrap()
  assert_eq(saved.revision, stopped.revision)
  assert_eq(saved.revision, terminal.revision + 1L)
  assert_eq(checkpoint.state.run_id, claimed.checkpoint.unwrap().state.run_id)
  let observation : NativeClientSavedRunState = {
    original: None,
    state_wire: checkpoint.state.wire,
    owner_observation: None,
    control_revision: saved.revision,
    checkpoint_terminal: true,
    cancellation_requested: false,
  }
  let eligible = (candidate, witnessed_stop) => {
    stopped_registered_unsent_refusal(
      saved, candidate, observation, witnessed_stop,
    )
  }
  assert_true(eligible(checkpoint, Some(saved.revision)))
  assert_false(eligible(checkpoint, None))
  assert_false(eligible(checkpoint, Some(terminal.revision)))
  assert_false(
    eligible({ ..checkpoint, verified_wire: None, }, Some(saved.revision)),
  )
  assert_false(
    eligible(
      {
        ..checkpoint,
        resume_intent: claimed.checkpoint.unwrap().resume_intent,
      },
      Some(saved.revision),
    ),
  )
  assert_false(
    eligible(
      { ..checkpoint, unknown_effects: ["WriteOne"], },
      Some(saved.revision),
    ),
  )
  let reads = standalone_journal_access(database).reads
  assert_true(
    @host.confirm_client_unsent_effect_ledger_witness(
      request,
      saved.definition,
      checkpoint,
      (table, key) => {
        client_journal_read(database, table, key, reads=Some(reads))
      },
      NativeClientRunJournalIssue::CustodyLost,
    )
    is Ok(_),
  )
  let retained = database.read("client_effect_custody", custody_key).unwrap()
  assert_eq(retained.body, custody.body)
  assert_eq(retained.revision, custody.revision)
  assert_true(
    database.scan_after("client_effect_ledger_entries", "")
    is Err(@sqlite.NotFound),
  )
  assert_true(database.scan_after("public_index", "") is Err(@sqlite.NotFound))
}

///|
#cfg(target="native")
test "capacity refusal retirement requires the approved returned claim and independently unsent journal" {
  let name = "approved-effect-capacity-retirement"
  let database = epoch_test_database(name)
  let (journal, request, _) = resume_test_approved(database)
  let abandoned = effect_row_test_claim(journal, request)
  let claimed = journal.retained(request).unwrap().unwrap()
  database.close_checked().unwrap()

  // The first process stopped after its claim COMMIT and before any dispatch.
  let database = epoch_test_database(name)
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let operations = standalone_journal_access(database)
  assert_eq(
    journal.retained(request).unwrap().unwrap().revision,
    claimed.revision,
  )
  assert_true(
    resume_test_claim(
      journal,
      request,
      "recovered",
      1099L,
      100L,
      resume_test_binding(),
      () => true,
      operations~,
    )
    is Ok(Busy),
  )
  let claim = effect_row_test_claim(
    journal,
    request,
    claimant="recovered",
    at=1100L,
  )
  let original = journal.retained(request).unwrap().unwrap()
  let checkpoint = original.checkpoint.unwrap()
  assert_true(claim.claim.generation > abandoned.claim.generation)
  assert_eq(
    checkpoint.resolution_cid,
    claimed.checkpoint.unwrap().resolution_cid,
  )
  assert_true(checkpoint.has_only_unsent_effect_rows())
  assert_true(
    @host.client_effect_unsent_capacity_successor(
      checkpoint,
      abandoned.intent_id,
      abandoned.claim,
      1101L,
    )
    is Err(ResumeFenceStale),
  )
  guard @host.client_effect_unsent_capacity_successor(
      original.checkpoint.unwrap(),
      claim.intent_id,
      claim.claim,
      1101L,
    )
    is Ok((ClosedUnsentEffect(_), Some(next))) else {
    fail("expected the exact original unsent capacity failure")
  }
  let stopped = journal
    .transaction(() => {
      journal.save_observed_run(
        { ..original, checkpoint: Some(next), },
        original,
        operations,
      )
    })
    .unwrap()
  assert_eq(stopped.revision, original.revision + 1L)
  database.close_checked().unwrap()

  let database = epoch_test_database(name)
  defer database.close_checked().unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let run = journal.retained(request).unwrap().unwrap()
  let checkpoint = run.checkpoint.unwrap()
  assert_eq(run.revision, stopped.revision)
  assert_eq(checkpoint.state.wire, next.state.wire)
  assert_eq(
    checkpoint.resolution_cid,
    original.checkpoint.unwrap().resolution_cid,
  )
  let returned = terminal_effect_retirement_test_observation(
    run,
    run.work_control(true).unwrap(),
    checkpoint.state,
  )
  assert_true(
    stopped_unsent_application_capacity(run, checkpoint, Some(returned)),
  )
  let unconfirmed = terminal_effect_retirement_test_observation(
    run,
    run.work_control(false).unwrap(),
    checkpoint.state,
  )
  assert_false(
    stopped_unsent_application_capacity(run, checkpoint, Some(unconfirmed)),
  )
  assert_false(stopped_unsent_application_capacity(run, checkpoint, None))
  assert_false(
    stopped_unsent_application_capacity(
      run,
      { ..checkpoint, unknown_effects: ["WriteOne"], },
      Some(returned),
    ),
  )
  assert_false(
    stopped_unsent_application_capacity(
      run,
      { ..checkpoint, verified_wire: None, },
      Some(returned),
    ),
  )
  let namespace_id = @publication.run_definition_namespace(run.definition).unwrap()
  let reads = standalone_journal_access(database).reads
  let provisional = () => {
    confirm_unsent_effect_without_save(
      database, run, checkpoint, namespace_id, 65536, reads,
    )
  }
  assert_true(provisional() is Ok(_))
  let key = @publication.publication_contract_identity(run.definition)
  database
  .insert(
    @publication_store.CANCELLABLE_SAVE_NAMESPACE,
    key,
    b"pending original save",
  )
  .unwrap()
  |> ignore
  assert_true(provisional() is Err(CustodyLost))
  assert_true(
    database.scan_after("client_effect_ledger_entries", "")
    is Err(@sqlite.NotFound),
  )
  assert_true(database.scan_after("public_index", "") is Err(@sqlite.NotFound))
}

///|
#cfg(target="native")
fn terminal_effect_retirement_test_observation(
  run : NativeClientRunRecord,
  control : @publication.RunControlFacts,
  state : @checkpoint.RunStateView,
) -> @host.ClientRetainedRunStateOriginal {
  let revision = run.revision + 1L
  let observation = @publication.prepare_run_state_observation(
    state.wire,
    state.run_id,
    revision,
    65536,
    8192,
    64,
    control=Some(control),
  ).unwrap()
  let original = @host.prepare_client_unpublished_run_state_original(
    run.definition,
    observation.wire(revision).unwrap(),
  ).unwrap()
  @host.admit_client_retained_run_state_original(
    run.definition,
    original.wire(),
    revision,
    observation.key(),
  ).unwrap()
}

///|
#cfg(target="native")
test "approved Effect ciphertext retirement requires the stopped cancellation and untouched ledger" {
  let name = "approved-effect-cancellation-retirement"
  let database = epoch_test_database(name)
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let claimed = journal.retained(request).unwrap().unwrap()
  let namespace_id = @publication.run_definition_namespace(claimed.definition).unwrap()
  let cancellation = journal
    .cancellation_test_operation(
      request,
      namespace_id,
      "retire-approved-cancellation",
      claimed.revision.to_int(),
      () => true,
      () => false,
    )
    .unwrap()
  assert_true(cancellation.action is @host.AcceptCancellation)
  let cancelled = journal.retained(request).unwrap().unwrap()
  guard @host.client_effect_unsent_checkpoint_successor(
      cancelled.checkpoint.unwrap(),
      claim.intent_id,
      claim.claim,
      1001L,
      true,
      false,
    )
    is Ok((ClosedUnsentEffect(_), Some(next))) else {
    fail("the accepted cancellation must close the original unsent claim")
  }
  database.close_checked().unwrap()

  let database = epoch_test_database(name)
  defer database.close_checked().unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let accepted = journal.retained(request).unwrap().unwrap()
  assert_eq(accepted.cancellation_head, cancelled.cancellation_head)
  // This fixture owns the real cancellation and untouched ledger. The
  // retirement selector also receives the completed checkpoint and stop
  // observation that the installed Submission writer would have retained.
  let run = {
    ..accepted,
    revision: accepted.revision + 1L,
    checkpoint: Some(next),
  }
  let checkpoint = next
  let retained = (control, state) => {
    terminal_effect_retirement_test_observation(run, control, state)
  }
  let returned = retained(run.work_control(true).unwrap(), checkpoint.state)
  assert_true(
    stopped_approved_effect_cancellation(run, checkpoint, Some(returned)),
  )
  assert_false(stopped_approved_effect_cancellation(run, checkpoint, None))
  let unconfirmed = retained(run.work_control(false).unwrap(), checkpoint.state)
  assert_false(
    stopped_approved_effect_cancellation(run, checkpoint, Some(unconfirmed)),
  )
  let unrelated_state = @checkpoint.issue_revalidation_failed_run_state(
      checkpoint.state.run_id,
      "2026-10-10T00:04:00.000Z",
      checkpoint.declared_results,
      [],
      native_checkpoint_limits(),
    )
    .bind(wire => {
      @checkpoint.admit_run_state_wire(wire, native_checkpoint_limits())
    })
    .unwrap()
  let unrelated = retained(run.work_control(true).unwrap(), unrelated_state)
  assert_false(
    stopped_approved_effect_cancellation(run, checkpoint, Some(unrelated)),
  )
  assert_false(
    stopped_approved_effect_cancellation(
      { ..run, cancellation_head: None, },
      checkpoint,
      Some(returned),
    ),
  )
  assert_false(
    stopped_approved_effect_cancellation(
      run,
      { ..checkpoint, unknown_effects: ["WriteOne"], },
      Some(returned),
    ),
  )
  assert_false(
    stopped_approved_effect_cancellation(
      run,
      {
        ..checkpoint,
        resume_intent: claimed.checkpoint.unwrap().resume_intent,
      },
      Some(returned),
    ),
  )
  let reads = standalone_journal_access(database).reads
  journal.confirmed_save_cancellation(run, namespace_id, reads).unwrap()
  confirm_unsent_effect_without_save(
    database, run, checkpoint, namespace_id, 65536, reads,
  ).unwrap()
  let key = @host.client_request_scope_cid(request)
  let witness = database.read("client_effect_custody", key).unwrap()
  assert_eq(
    database
    .compare_exchange(
      "client_effect_custody",
      key,
      witness.revision,
      witness.body,
    )
    .unwrap(),
    witness.revision + 1L,
  )
  assert_true(
    confirm_unsent_effect_without_save(
      database, run, checkpoint, namespace_id, 65536, reads,
    )
    is Err(CustodyLost),
  )
}

///|
#cfg(target="native")
test "registered target refusal cannot close an entered row as unsent" {
  let database = epoch_test_database("registered-revalidation-entered-row")
  defer database.close_checked().unwrap()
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
    fail("original row dispatch missing")
  }
  let entered = journal.retained(request).unwrap().unwrap()
  let checkpoint = entered.checkpoint.unwrap()
  assert_eq(
    checkpoint.effect_ledger.last().unwrap().cid,
    dispatch.dispatching.cid,
  )
  assert_true(
    saved_effect_unsent_refusal_successor(checkpoint, claim, 1002L)
    is Err(CustodyLost),
  )
  let reads = Some(operations.reads)
  assert_true(
    @host.confirm_client_unsent_effect_ledger_witness(
      request,
      entered.definition,
      checkpoint,
      (table, key) => client_journal_read(database, table, key, reads~),
      NativeClientRunJournalIssue::CustodyLost,
    )
    is Err(CustodyLost),
  )
  let unchanged = journal.retained(request).unwrap().unwrap()
  assert_eq(unchanged.revision, entered.revision)
  assert_true(
    unchanged.checkpoint.unwrap().state.status is @publication.Resuming,
  )
}
