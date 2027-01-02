///|
test "Run ID locator admits arbitrary original IDs and reads only its selected target" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "run-id-target",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "arbitrary-original-run-id",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  database
  .insert("client_submitted_intents", "unrelated", b"invalid unrelated history")
  .unwrap()
  |> ignore
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  let selected = journal
    .transaction_with_reads(
      () => {
        journal.select_saved_state_run_id_locked(
          authority,
          scope,
          "arbitrary-original-run-id",
          reads=Some(reads),
        )
      },
      reads=Some(reads),
    )
    .unwrap()
    .unwrap()
  assert_eq(selected.0.wire, reference.wire)
  assert_eq(
    @host.client_request_scope_cid(selected.1),
    @host.client_request_scope_cid(request),
  )
  let selected_by_reference = journal
    .transaction_with_reads(
      () => {
        journal.run_reference_original_locked(
          authority,
          reference,
          scope,
          reads=Some(reads),
        )
      },
      reads=Some(reads),
    )
    .unwrap()
    .unwrap()
  assert_eq(selected_by_reference.0.wire, reference.wire)
  assert_true(
    @host.client_request_identity_relation(selected_by_reference.1, request)
    is @host.SameRequest,
  )
  assert_eq(
    @publication.publication_contract_identity(selected_by_reference.2),
    @publication.publication_contract_identity(definition),
  )
  assert_true(
    journal.transaction_with_reads(
      () => {
        journal.run_reference_original_locked(
          authority,
          reference,
          "sha256:" + "b".repeat(64),
          reads=Some(reads),
        )
      },
      reads=Some(reads),
    )
    is Err(Epoch(ScopeMismatch)),
  )
  assert_false(
    calls.any(value => {
      value.has_prefix("scan:client_runs:") ||
      value.has_prefix("scan:client_submitted_intents:") ||
      value.has_prefix("scan:client_effect_")
    }),
  )
  assert_false(
    calls.any(value => value == "read:client_submitted_intents:unrelated"),
  )
  database.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()
}

///|
test "Run ID locator collision rolls back the original new admission" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "run-id-rollback",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "collision-original-run",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let before = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  database
  .insert(
    "client_run_id_index",
    @host.client_saved_run_id_locator_point(scope, "collision-original-run").key.key,
    b"not an original reference",
  )
  .unwrap()
  |> ignore
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1002.0,
    )
    is Err(CustodyLost),
  )
  let after = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(after.revision, before.revision)
  assert_eq(after.body, before.body)
  assert_true(journal.retained(request).unwrap() is None)
  assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
  database.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "a missing Run ID locator cannot read or alter the admitted original" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "run-id-selected-missing",
  )
  let scope = "sha256:" + "a".repeat(64)
  let id = "current-arbitrary-run"
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, id,
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  let admitted = journal
    .transaction(() => {
      journal.select_saved_state_run_id_locked(authority, scope, id)
    })
    .unwrap()
    .unwrap()
  assert_eq(admitted.0.wire, reference.wire)
  let before = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  let table = @utf8.encode("client_run_id_index")
  let key = @utf8.encode(
    @host.client_saved_run_id_locator_point(scope, id).key.key,
  )
  assert_true(
    submitted_test_remove_record(
      database,
      table,
      table.length(),
      key,
      key.length(),
    ),
  )
  assert_true(
    journal.transaction(() => {
      journal.select_saved_state_run_id_locked(authority, scope, id)
    })
    is Ok(None),
  )
  let after = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  assert_eq(after.body, before.body)
  assert_eq(after.revision, before.revision)
  assert_true(
    database.read(
      "client_run_id_index",
      @host.client_saved_run_id_locator_point(scope, id).key.key,
    )
    is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()
}

///|
test "unpublished observation is restored from the same submission without changing run control" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "run-saved-unpublished",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "journal-original-unpublished",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  let before = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  let run_key = @host.client_request_scope_cid(request)
  let original_run = database.read("client_runs", run_key).unwrap()
  let candidate = @publication.issue_effect_free_unpublished_run_state_wire(
    "journal-original-unpublished",
    "2026-11-23T00:00:00.000Z",
    ["answer"],
    true,
    false,
    65536,
    8192,
    64,
    execution_unknown=true,
  ).unwrap()
  let save = current => {
    journal.transaction_with_reads(() => {
      match journal.saved_run_state_locked(reference, request) {
        Err(issue) => Err(issue)
        Ok((original, run)) =>
          journal.retain_run_state_locked(
            original,
            run,
            candidate,
            None,
            current,
            operations=standalone_journal_access(journal.database),
            returned_source_credentials=[],
          )
      }
    })
  }
  assert_true(save(() => false) is Err(AuthorizationDenied))
  assert_eq(
    database.read("client_submitted_intents", reference.request_id).unwrap().body,
    before.body,
  )
  let saved = save(() => true).unwrap()
  let after = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(after.revision, before.revision + 1)
  let restored = journal
    .transaction_with_reads(() => {
      match journal.saved_run_state_locked(reference, request) {
        Err(issue) => Err(issue)
        Ok((original, run)) =>
          test_restore_native_saved_run_state(
            original,
            run,
            standalone_journal_access(database).reads,
          )
      }
    })
    .unwrap()
    .unwrap()
  assert_eq(restored.wire(), saved.wire())
  assert_eq(restored.control_revision(), saved.control_revision())
  assert_true(
    @publication.validate_original_unpublished_run_state(
      definition,
      restored.wire(),
      65536,
      8192,
      64,
    )
    is Ok(@publication.NeedsReconciliation),
  )
  assert_eq(save(() => true).unwrap().wire(), saved.wire())
  assert_eq(
    database.read("client_submitted_intents", reference.request_id).unwrap().revision,
    after.revision,
  )
  let retained_run = database.read("client_runs", run_key).unwrap()
  assert_eq(retained_run.revision, original_run.revision)
  assert_eq(retained_run.body, original_run.body)
  database.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()
}

///|
test "reconciliation reports an unobserved physical start without changing the Run" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "run-unobserved-physical-start",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "unobserved-physical-start",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  let operations = standalone_journal_access(database)
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let binding = installed_publication_binding(namespace_id, "fixture", 1UL, 2UL).unwrap()
  journal.bind_publication(request, binding, () => true, operations).unwrap()
  let start = claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => Ok(()),
    NoPendingSourceInventory,
    operations~,
  ).unwrap()
  let run_key = @host.client_request_scope_cid(request)
  let before = database.read("client_runs", run_key).unwrap()
  let before_submission = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  let original = Ref(None)
  let observe_with = (
    start : NativeSavedRunStartObservation,
    select : (NativeClientRunRecord) -> NativeClientRunRecord,
  ) => {
    journal
    .transaction_with_reads(
      () => {
        journal
        .saved_run_state_locked(
          reference,
          request,
          reads=Some(operations.reads),
        )
        .bind(pair => {
          let (submitted, run) = pair
          original.val = Some((submitted, run))
          journal.observe_unpublished_accepted_run(
            submitted,
            select(run),
            operations.reads,
            start,
          )
        })
      },
      reads=Some(operations.reads),
    )
    .unwrap()
    .unwrap()
  }
  let observe = start => observe_with(start, run => run)
  let status = observe(ObserveSavedStart)
  assert_true(status.wire().contains("\"status\":\"running\""))
  let (submission, run) = original.val.unwrap()
  assert_true(run.unobserved_compute_start(submission))
  assert_false(
    { ..run, physical_start_claimed: false, }.unobserved_compute_start(
      submission,
    ),
  )
  assert_false(
    { ..run, publication_binding: None, }.unobserved_compute_start(submission),
  )
  assert_false(
    run.unobserved_compute_start({
      ..submission,
      run_state_original: Some(status.wire()),
    }),
  )
  let reconciled = observe(ConfirmUnownedStart)
  assert_true(reconciled.wire().contains("\"status\":\"needs_reconciliation\""))
  assert_true(reconciled.wire().contains("\"kind\":\"reconcile_run\""))
  assert_true(reconciled.wire().contains("\"physical_stop\":\"unknown\""))
  assert_true(reconciled.wire().contains("\"reason\":\"execution_unknown\""))
  assert_true(reconciled.wire().contains("\"result_available\":false"))
  assert_eq(reconciled.control_revision(), start.observed_revision)
  for
    retained in [
      { ..run, task_materials_cid: Some("retained"), },
      { ..run, effect_material_originals: Some("retained"), },
    ] {
    assert_true(retained.unobserved_compute_start(submission))
    assert_eq(
      observe_with(ObserveSavedStart, _ => retained).wire(),
      status.wire(),
    )
    assert_eq(
      observe_with(ConfirmUnownedStart, _ => retained).wire(),
      reconciled.wire(),
    )
  }
  assert_eq(observe(ObserveSavedStart).wire(), status.wire())
  let after = database.read("client_runs", run_key).unwrap()
  assert_eq(after.revision, before.revision)
  assert_eq(after.body, before.body)
  let after_submission = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(after_submission.revision, before_submission.revision)
  assert_eq(after_submission.body, before_submission.body)
  // A durable cancellation asks the original worker to stop. It cannot
  // resolve an interrupted writer or establish that the worker is live.
  let cancelled = journal
    .cancel_operation(
      request,
      namespace_id,
      "cancel-after-lost-write",
      run.revision.to_int(),
      () => true,
      {
        binding: run.publication_binding,
        reference: None,
        observe: (_, _) => Ok(false),
      },
    )
    .unwrap()
  assert_eq(cancelled.action, @host.AcceptCancellation)
  let requested = observe(ObserveSavedStart)
  let (submission, run) = original.val.unwrap()
  assert_true(run.cancellation_requested())
  assert_false(run.initial_compute_started())
  let head = run.cancellation_head.unwrap()
  assert_true(run.admits_initial_settlement_read(Some(head), true, true))
  assert_false(run.admits_initial_settlement_read(None, true, true))
  assert_false(run.admits_initial_settlement_read(Some(head), false, true))
  assert_false(run.admits_initial_settlement_read(Some(head), true, false))
  let absent = { ..run, cancellation_head: None, }
  assert_false(absent.admits_initial_settlement_read(Some(head), true, true))
  let later = { ..run, revision: run.revision + 1L, }
  assert_false(later.admits_initial_settlement_read(Some(head), true, true))
  assert_true(run.unobserved_compute_start(submission))
  assert_true(requested.wire().contains("\"status\":\"running\""))
  let interrupted = observe(ConfirmUnownedStart)
  let wire = interrupted.wire()
  assert_true(wire.contains("\"status\":\"needs_reconciliation\""))
  assert_true(wire.contains("\"reason\":\"execution_unknown\""))
  assert_true(wire.contains("\"physical_stop\":\"unknown\""))
  assert_true(wire.contains("\"cancellation_requested\":true"))
  assert_true(wire.contains("\"result_available\":false"))
  assert_eq(interrupted.control_revision(), run.revision)
  assert_eq(
    database.read("client_runs", run_key).unwrap().revision,
    run.revision,
  )
  assert_eq(observe(ConfirmUnownedStart).wire(), wire)
  database.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()
}
