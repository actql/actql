///|
test "original Run evidence commits with first Submission and reopens without recapture" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "observation-first-accept",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "observation-first",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let access = standalone_journal_access(database)
  let fund = {
    ..access.reads,
    before_metadata_construction: Some((_, _, _) => Ok(())),
    try_metadata_construction: Some((_, _, _) => Ok(true)),
  }
  fn accept(
    operations : NativeClientJournalOperationAccess,
  ) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
    journal.accept_submitted_run_with_operations(
      authority,
      reference,
      preparation,
      request,
      compiled,
      definition,
      scope,
      true,
      1001.0,
      operations~,
    )
  }
  let point = @host.client_local_run_explanation_facts_point(
    @host.client_request_scope_cid(request),
  )
  assert_true(
    accept({
      ..access,
      reads: fund,
      insert: (table, key, body) => {
        if table == point.namespace_name {
          Err(@sqlite.Busy)
        } else {
          (access.insert)(table, key, body)
        }
      },
    })
    is Err(Physical(@sqlite.Busy)),
  )
  assert_true(journal.retained(request).unwrap() is None)
  assert_true(
    database.read(point.namespace_name, point.key) is Err(@sqlite.NotFound),
  )
  let accepted = accept({ ..access, reads: fund, }).unwrap()
  let ready = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(ready.revision, accepted.revision)
  assert_eq(accepted.run_state_observation, Some((0L, None)))
  let facts = database.read(point.namespace_name, point.key).unwrap()
  assert_eq(facts.revision, 0L)
  let saved = journal.retained(request).unwrap().unwrap()
  let wire = saved.run_observation_originals.unwrap()
  let original = saved.observation_original.unwrap().observation
  assert_eq(
    @publication.run_evidence_value_json(original.prepared()),
    @publication.run_evidence_value_json(
      @host.client_compiled_run_prepared(compiled),
    ),
  )
  assert_eq(
    @publication.run_evidence_value_json(original.authorization()),
    @publication.run_evidence_value_json(
      @host.client_compiled_run_authorization(compiled),
    ),
  )
  assert_false(saved.physical_start_claimed)
  assert_false(saved.dispatch_reserved)
  let repeated = journal
    .accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1001.0,
    )
    .unwrap()
  assert_eq(repeated.revision, accepted.revision)
  assert_eq(
    journal.retained(request).unwrap().unwrap().revision,
    saved.revision,
  )
  database.close_checked().unwrap()
  let reopened = epoch_test_database("observation-first-accept")
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  let restored = journal.retained(request).unwrap().unwrap()
  assert_eq(restored.run_observation_originals, Some(wire))
  assert_false(restored.physical_start_claimed)
  let operations = standalone_journal_access(reopened)
  assert_eq(
    journal
    .reserve_dispatch_with_operations(request, true, operations~)
    .unwrap(),
    @host.ReserveDispatch,
  )
  let run_key = @host.client_request_scope_cid(request)
  let reserved = reopened.read("client_runs", run_key).unwrap()
  assert_eq(reserved.revision, restored.revision + 1L)
  assert_eq(
    journal
    .reserve_dispatch_with_operations(request, true, operations~)
    .unwrap(),
    @host.ReconcileReservedDispatch,
  )
  let retained = reopened.read("client_runs", run_key).unwrap()
  assert_eq(
    (retained.revision, retained.body),
    (reserved.revision, reserved.body),
  )
  let start = claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => Ok(()),
    NoPendingSourceInventory,
    operations~,
  ).unwrap()
  assert_eq(start.first_physical_start_revision(), Some(reserved.revision + 1L))
  let claimed = start
    .observe_original_claim(
      journal,
      request,
      () => Ok(()),
      reads=Some(operations.reads),
    )
    .unwrap()
  assert_true(claimed.physical_start_claimed)
  assert_eq(
    claimed.run_observation_originals,
    restored.run_observation_originals,
  )
  assert_eq(
    claimed.local_run_policy_originals,
    restored.local_run_policy_originals,
  )
  assert_eq(claimed.publication_binding, restored.publication_binding)
  let retained_ready = reopened
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(
    (retained_ready.revision, retained_ready.body),
    (ready.revision, ready.body),
  )
  let restored_facts = reopened.read(point.namespace_name, point.key).unwrap()
  assert_eq(restored_facts.revision, facts.revision)
  assert_eq(restored_facts.body, facts.body)
  reopened.close_checked().unwrap()
}

///|
test "accepted legacy missing evidence remains missing after same operation acceptance" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "observation-legacy-missing",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "observation-legacy",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let accepted = journal
    .accept_original_submitted_run(
      authority,
      reference,
      @host.client_submitted_intent_cid(intent),
      request,
      definition,
      scope,
      true,
      operations=standalone_journal_access(journal.database),
    )
    .unwrap()
  let before = journal.retained(request).unwrap().unwrap()
  assert_eq(before.run_observation_originals, None)
  let repeated = journal
    .accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1001.0,
    )
    .unwrap()
  let after = journal.retained(request).unwrap().unwrap()
  assert_eq(after.run_observation_originals, None)
  assert_eq(after.revision, before.revision)
  assert_eq(repeated.revision, accepted.revision)
  database.close_checked().unwrap()
}

///|
test "original Run evidence admission refuses current denial and orphan backfill" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "observation-current-orphan",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "observation-denied",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, false,
      1001.0,
    )
    is Err(AuthorizationDenied),
  )
  assert_true(journal.retained(request).unwrap() is None)
  guard preparation.preparation is Computation(prepared) else {
    fail("expected original computation fixture")
  }
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  assert_true(
    journal.accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1001.0,
    )
    is Err(CustodyLost),
  )
  assert_eq(
    journal.retained(request).unwrap().unwrap().run_observation_originals,
    None,
  )
  database.close_checked().unwrap()
}

///|
test "original Run acceptance refuses a different admitted Policy in the same Run revision" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "observation-foreign-policy",
  )
  defer database.close_checked().unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let (intent, _, request, _, definition) = submitted_run_test_input(
    reference, "observation-policy",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let packet = selected_policy_fixture_packet
  let other_cid = "sha256:c85fc550a861f767d757f1a578443e4ca62ffbcce149f8803f0fedd5da64d6bc"
  let other = packet
    .replace(
      old="\\\"unknown_provenance\\\":true",
      new="\\\"unknown_provenance\\\":false",
    )
    .replace_all(old=selected_policy_fixture_cid, new=other_cid)
  let bodies = read_run_policy_originals(packet).unwrap()
  let other_bodies = read_run_policy_originals(other).unwrap()
  assert_eq(
    @publication.captured_effect_dependency_body_cid(bodies[0]),
    selected_policy_fixture_cid,
  )
  assert_eq(
    @publication.captured_effect_dependency_body_cid(other_bodies[0]),
    other_cid,
  )
  let access = standalone_journal_access(database)
  fn accept(operations : NativeClientJournalOperationAccess) {
    journal.accept_original_submitted_run(
      authority,
      reference,
      @host.client_submitted_intent_cid(intent),
      request,
      definition,
      scope,
      true,
      publication_policy_originals=Some(packet),
      current_fence=Some(() => true),
      operations~,
    )
  }
  let accepted = accept(access).unwrap()
  let key = @host.client_request_scope_cid(request)
  let saved = database.read("client_runs", key).unwrap()
  let issuance = database.read("client_run_custody", "issued").unwrap()
  let submission = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  let record = journal.retained(request).unwrap().unwrap()
  assert_eq(record.publication_policy_originals, Some(packet))
  assert_eq(record.revision, saved.revision)
  assert_eq(accept(access).unwrap().revision, accepted.revision)
  let other_body = run_record_body({
    ..record,
    publication_policy_originals: Some(other),
  }).unwrap()
  assert_not_eq(other_body, saved.body)
  let observed : Ref[Int32] = Ref(0)
  let writes : Ref[Int32] = Ref(0)
  let foreign_read = {
    ..access.reads,
    read: (table, row_key) => {
      (access.reads.read)(table, row_key).map(row => {
        if table == "client_runs" && row_key == key {
          observed.val += 1
          { ..row, body: other_body, }
        } else {
          row
        }
      })
    },
  }
  let foreign_record = journal
    .retained(request, reads=Some(foreign_read))
    .unwrap()
    .unwrap()
  assert_eq(foreign_record.revision, saved.revision)
  assert_eq(foreign_record.publication_policy_originals, Some(other))
  let before_attempt = observed.val
  assert_true(
    accept({
      ..access,
      reads: foreign_read,
      insert: (table, row_key, body) => {
        writes.val += 1
        (access.insert)(table, row_key, body)
      },
      compare_exchange: (table, row_key, revision, body) => {
        writes.val += 1
        (access.compare_exchange)(table, row_key, revision, body)
      },
    })
    is Err(CustodyLost),
  )
  assert_true(observed.val > before_attempt)
  assert_eq(writes.val, 0)
  let after = database.read("client_runs", key).unwrap()
  assert_eq(after.revision, saved.revision)
  assert_eq(after.body, saved.body)
  let after_issuance = database.read("client_run_custody", "issued").unwrap()
  assert_eq(after_issuance.revision, issuance.revision)
  assert_eq(after_issuance.body, issuance.body)
  let after_submission = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(after_submission.revision, submission.revision)
  assert_eq(after_submission.body, submission.body)
  assert_eq(accept(access).unwrap().revision, accepted.revision)
  let after_record = journal.retained(request).unwrap().unwrap()
  assert_false(after_record.physical_start_claimed)
  assert_false(after_record.dispatch_reserved)
}
