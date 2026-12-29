///|
#cfg(target="native")
#borrow(database, namespace_bytes, key)
extern "C" fn legacy_submitted_test_remove_record(
  database : @legacy_handle.LegacyDatabase,
  namespace_bytes : Bytes,
  namespace_length : Int32,
  key : Bytes,
  key_length : Int32,
) -> Bool = "actql_native_sqlite_test_remove_journal_record"

///|
#cfg(target="native")
fn submitted_test_remove_record(
  database : @sqlite.Database,
  namespace_bytes : Bytes,
  namespace_length : Int32,
  key : Bytes,
  key_length : Int32,
) -> Bool {
  legacy_submitted_test_remove_record(
    database.legacy_sqlite_original().unwrap(),
    namespace_bytes,
    namespace_length,
    key,
    key_length,
  )
}

///|
fn submitted_test_setup(
  name : String,
  max_records~ : Int32 = 8,
  max_retained_intent_bytes~ : Int64 = 67108864L,
  open_database~ : (String) -> @sqlite.Database = epoch_test_database,
) -> (
  @sqlite.Database,
  NativeClientRunJournal,
  NativeClientEpochAuthority,
  NativeClientSubmissionReference,
) {
  let database = open_database(name)
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  initialize_native_client_run_journal(database).unwrap()
  seed_test_journal_counters(database, SubmittedIntent).unwrap()
  let journal = open_native_client_run_journal(
    database,
    max_records,
    max_retained_intent_bytes~,
  ).unwrap()
  let authority = open_native_client_epoch_authority(database, crypto, 100.0).unwrap()
  let epoch = authority
    .issue_epoch("sha256:" + "a".repeat(64), true, 1000.0)
    .unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "original-submit",
  ).unwrap()
  (database, journal, authority, reference)
}

///|
#cfg(target="native")
#borrow(database)
extern "C" fn legacy_submitted_test_fail_commit_after(
  database : @legacy_handle.LegacyDatabase,
  skip : Int32,
  reply_lost : Bool,
) -> Unit = "actql_native_sqlite_test_fail_commit_after"

///|
#cfg(target="native")
fn submitted_test_fail_commit_after(
  database : @sqlite.Database,
  skip : Int32,
  reply_lost : Bool,
) -> Unit {
  legacy_submitted_test_fail_commit_after(
    database.legacy_sqlite_original().unwrap(),
    skip,
    reply_lost,
  )
}

///|
#cfg(target="native")
test "Native original Submission commit and reply-loss remain distinct across reopen" {
  for reply_lost in [false, true] {
    let name = "client-submission-commit-" + reply_lost.to_string()
    let (database, journal, authority, reference) = submitted_test_setup(name)
    let scope = "sha256:" + "a".repeat(64)
    let intent = submitted_test_intent("SELECT 1 AS n")
    let wire = reference.wire
    let attempt_id = "actual-preparing-attempt-受付🔖"
    let attempt = @host.prepare_client_submission_preparing_attempt(
      "local",
      reference.original,
      @host.client_submitted_intent_cid(intent),
      attempt_id,
      (_, _, _) => Ok(()),
    ).unwrap()
    let counters = [
      ("client_submitted_intent_custody", "issued"),
      ("client_submitted_intent_usage", "retained"),
    ]
    let prior_counters = counters.map(point => {
      database.read(point.0, point.1).unwrap()
    })
    let operations = {
      ..standalone_journal_access(database),
      construction: OriginalConstruction((_, _, _) => Ok(())),
    }
    // The first COMMIT persists the epoch watermark, and must succeed. Inject
    // at the following original-intent/count transaction, not by elapsed time.
    submitted_test_fail_commit_after(database, 1, reply_lost)
    assert_true(
      journal.record_submitted_intent_with_operations(
        authority,
        reference,
        intent,
        scope,
        true,
        1001.0,
        operations~,
        preparing_attempt=Some(("local", attempt_id)),
      )
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    assert_true(database.transaction_fenced())
    assert_true(
      journal.lookup_submitted_intent(authority, reference, scope, true, 1002.0)
      is Err(Epoch(Fenced)),
    )
    assert_true(open_native_client_run_journal(database, 8) is Err(Fenced))
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()
    let database = epoch_test_database(name)
    let journal = open_native_client_run_journal(database, 8).unwrap()
    let authority = open_native_client_epoch_authority(
      database,
      epoch_test_crypto(),
      100.0,
    ).unwrap()
    let reference = admit_native_client_submission_reference(wire).unwrap()
    let found = journal
      .lookup_submitted_intent(authority, reference, scope, true, 1002.0)
      .unwrap()
    let retained_attempt = database.read(
      attempt.target.namespace_name,
      attempt.target.key,
    )
    for index, point in counters {
      let row = database.read(point.0, point.1).unwrap()
      let before = prior_counters[index]
      if reply_lost {
        assert_eq(row.revision, before.revision + 1L)
      } else {
        assert_eq((row.revision, row.body), (before.revision, before.body))
      }
    }
    if reply_lost {
      guard found is Submitted(record) else {
        fail("committed original intent was not recovered")
      }
      assert_eq(
        @host.client_submitted_intent_wire(record.intent),
        "{\"input\":{\"format\":\"sql\",\"text\":\"SELECT 1 AS n\"},\"kind\":\"aql\",\"parameters\":null}",
      )
      assert_eq(record.revision, 0L)
      assert_true(record.run_admission is None)
      let retained_attempt = retained_attempt.unwrap()
      assert_eq(
        (retained_attempt.revision, retained_attempt.body),
        (0L, attempt.body),
      )
      let expected_counters = counters.map(point => {
        database.read(point.0, point.1).unwrap()
      })
      assert_eq(expected_counters[0].body, b"1")
      let intent_bytes = @utf8.encode(
        @host.client_submitted_intent_wire(intent),
      ).length()
      assert_eq(
        expected_counters[1].body,
        @utf8.encode("1:" + intent_bytes.to_string()),
      )
      let repeated = journal
        .record_submitted_intent_with_operations(
          authority,
          reference,
          intent,
          scope,
          true,
          1003.0,
          operations=standalone_journal_access(database),
          preparing_attempt=Some(("local", "another-attempt")),
        )
        .unwrap()
      assert_eq(repeated.revision, record.revision)
      let after = database
        .read(attempt.target.namespace_name, attempt.target.key)
        .unwrap()
      assert_eq((after.revision, after.body), (0L, attempt.body))
      for index, point in counters {
        let row = database.read(point.0, point.1).unwrap()
        assert_eq(
          (row.revision, row.body),
          (expected_counters[index].revision, expected_counters[index].body),
        )
      }
      assert_eq(journal.submitted_intent_custody().unwrap().0, 1)
    } else {
      assert_true(found is UnresolvedSubmissionHistory)
      assert_true(retained_attempt is Err(@sqlite.NotFound))
      assert_eq(journal.submitted_intent_custody().unwrap().0, 0)
    }
    assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
    database.close_checked().unwrap()
  }
}

///|
fn submitted_test_intent(text : String) -> @host.ClientSubmittedIntent {
  @host.prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":\"" +
    text +
    "\"},\"parameters\":null}",
    65536,
    65536,
    64,
  ).unwrap()
}

///|
test "Native original Submission preparation custody survives reopen without a Run" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "client-submission-original",
  )
  let scope = "sha256:" + "a".repeat(64)
  let original_wire = "{\"kind\":\"aql\",\"input\":{\"text\":\"SELECT 'e\u{0301}\\r\\n'\",\"format\":\"sql\"},\"parameters\":{\"e\u{0301}\":\"line\\r\\n\",\"é\":\"line\\n\",\"nested\":{\"absent_neighbor\":null}}}"
  let expected_wire = "{\"input\":{\"format\":\"sql\",\"text\":\"SELECT 'e\u{0301}\\r\\n'\"},\"kind\":\"aql\",\"parameters\":{\"e\u{0301}\":\"line\\r\\n\",\"nested\":{\"absent_neighbor\":null},\"é\":\"line\\n\"}}"
  let original = @host.prepare_client_submitted_intent(
    original_wire, 65536, 65536, 64,
  ).unwrap()
  assert_eq(@host.client_submitted_intent_wire(original), expected_wire)
  assert_true(
    journal.lookup_submitted_intent(authority, reference, scope, true, 1001.0)
    is Ok(UnresolvedSubmissionHistory),
  )
  let record = journal
    .record_submitted_intent(
      authority, reference, original, scope, true, 1001.0,
    )
    .unwrap()
  assert_eq(@host.client_submitted_intent_wire(record.intent), expected_wire)
  let again = journal
    .record_submitted_intent(
      authority, reference, original, scope, true, 1002.0,
    )
    .unwrap()
  assert_eq(again.revision, record.revision)
  assert_eq(journal.submitted_intent_custody().unwrap().0, 1)
  assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
  let prepared_row = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  let wire = native_client_submission_reference_wire(reference)
  database.close_checked().unwrap()
  let database = epoch_test_database("client-submission-original")
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let authority = open_native_client_epoch_authority(
    database,
    epoch_test_crypto(),
    100.0,
  ).unwrap()
  let reference = admit_native_client_submission_reference(wire).unwrap()
  guard journal.lookup_submitted_intent(
      authority, reference, scope, true, 1100.0,
    )
    is Ok(Submitted(restored)) else {
    fail("original expired reference did not recover its preparing custody")
  }
  assert_eq(@host.client_submitted_intent_wire(restored.intent), expected_wire)
  assert_eq(restored.revision, record.revision)
  assert_true(restored.run_admission is None)
  let reopened_row = database
    .read("client_submitted_intents", reference.request_id)
    .unwrap()
  assert_eq(
    (reopened_row.revision, reopened_row.body),
    (prepared_row.revision, prepared_row.body),
  )
  // No new admission or provider is implied by authenticated lookup. Expired
  // replay may return the original intent; a different nonce cannot admit it.
  assert_true(
    journal.record_submitted_intent(
      authority, reference, original, scope, true, 1001.0,
    )
    is Ok(_),
  )
  let new_reference = prepare_native_client_submission_reference(
    reference.epoch,
    "new-submit",
  ).unwrap()
  assert_true(
    journal.record_submitted_intent(
      authority, new_reference, original, scope, true, 1001.0,
    )
    is Err(SubmissionEpochRejected(@scope.Expired)),
  )
  assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
  database.close_checked().unwrap()
}

///|
test "Native original Submission rejects changed intent scope token and foreign custody" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "client-submission-conflicts",
  )
  let scope = "sha256:" + "a".repeat(64)
  let original = submitted_test_intent("SELECT 1 AS n")
  journal
  .record_submitted_intent(authority, reference, original, scope, true, 1001.0)
  .unwrap()
  |> ignore
  assert_true(
    journal.record_submitted_intent(
      authority,
      reference,
      submitted_test_intent("SELECT 2 AS n"),
      scope,
      true,
      1002.0,
    )
    is Err(ChangedIntent),
  )
  assert_true(
    journal.lookup_submitted_intent(authority, reference, scope, false, 1002.0)
    is Err(AuthorizationDenied),
  )
  assert_true(
    journal.lookup_submitted_intent(
      authority,
      reference,
      "sha256:" + "b".repeat(64),
      true,
      1002.0,
    )
    is Err(Epoch(ScopeMismatch)),
  )
  let altered = admit_native_client_submission_reference(
    reference.wire.replace(old=scope, new="sha256:" + "b".repeat(64)),
  ).unwrap()
  assert_true(
    journal.lookup_submitted_intent(
      authority,
      altered,
      "sha256:" + "b".repeat(64),
      true,
      1002.0,
    )
    is Err(Epoch(Unverifiable)),
  )
  let (other, _, other_authority, _) = submitted_test_setup(
    "client-submission-other-host",
  )
  assert_true(
    journal.lookup_submitted_intent(
      other_authority, reference, scope, true, 1002.0,
    )
    is Err(InvalidSubmission),
  )
  assert_eq(journal.submitted_intent_custody().unwrap().0, 1)
  assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
  other.close_checked().unwrap()
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native original Submission has explicit finite custody and never repairs missing records" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "client-submission-capacity",
    max_records=1,
  )
  let scope = "sha256:" + "a".repeat(64)
  let original = submitted_test_intent("SELECT 1 AS n")
  journal
  .record_submitted_intent(authority, reference, original, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let another = prepare_native_client_submission_reference(
    reference.epoch,
    "another-submit",
  ).unwrap()
  assert_true(
    journal.record_submitted_intent(
      authority, another, original, scope, true, 1002.0,
    )
    is Err(CapacityExceeded),
  )
  let issuance = database
    .read("client_submitted_intent_custody", "issued")
    .unwrap()
  let usage = database
    .read("client_submitted_intent_usage", "retained")
    .unwrap()
  let namespace_bytes = @utf8.encode("client_submitted_intents")
  let key = @utf8.encode(reference.request_id)
  assert_true(
    submitted_test_remove_record(
      database,
      namespace_bytes,
      namespace_bytes.length(),
      key,
      key.length(),
    ),
  )
  assert_true(
    journal.lookup_submitted_intent(authority, reference, scope, true, 1003.0)
    is Ok(UnresolvedSubmissionHistory),
  )
  assert_true(
    journal.record_submitted_intent(
      authority, reference, original, scope, true, 1003.0,
    )
    is Err(CapacityExceeded),
  )
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap() +
    "/client-submission-capacity.sqlite3"
  assert_true(
    inspect_native_client_state(library, path, 65536L, 1048576L, 1)
    is Err(Custody(Submission(CustodyLost))),
  )
  assert_eq(
    database.read("client_submitted_intent_custody", "issued").unwrap().body,
    b"1",
  )
  let unchanged_issuance = database
    .read("client_submitted_intent_custody", "issued")
    .unwrap()
  let unchanged_usage = database
    .read("client_submitted_intent_usage", "retained")
    .unwrap()
  assert_eq(unchanged_issuance.body, issuance.body)
  assert_eq(unchanged_issuance.revision, issuance.revision)
  assert_eq(unchanged_usage.body, usage.body)
  assert_eq(unchanged_usage.revision, usage.revision)
  assert_true(
    database.read("client_submitted_intents", reference.request_id)
    is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
}

///|
test "Native original Submission rejects malformed references and preserves typed nonce identity" {
  let (database, _, _, reference) = submitted_test_setup(
    "client-submission-reference",
  )
  assert_true(
    prepare_native_client_submission_reference(reference.epoch, "")
    is Err(InvalidSubmission),
  )
  for
    wire in [
      "null",
      "{}",
      "{\"epoch\":null,\"nonce\":\"original-submit\"}",
      reference.wire.replace(old="\"nonce\":", new="\"extra\":false,\"nonce\":"),
    ] {
    assert_true(admit_native_client_submission_reference(wire) is Err(_))
  }
  // Operation nonce is an existing typed identity domain: non-canonical
  // identity text is rejected, never silently converted into another nonce.
  assert_true(
    prepare_native_client_submission_reference(reference.epoch, "e\u{0301}")
    is Err(InvalidSubmission),
  )
  let composed = prepare_native_client_submission_reference(
    reference.epoch,
    "é",
  ).unwrap()
  assert_eq(
    admit_native_client_submission_reference(composed.wire).unwrap().wire,
    composed.wire,
  )
  database.close_checked().unwrap()
}

///|
test "Native selected retained intent bytes preserve actual original history at zero admission" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "selected-intent-byte-policy",
    max_retained_intent_bytes=67108865L,
  )
  assert_eq(journal.max_retained_intent_bytes, 67108865L)
  let scope = "sha256:" + "a".repeat(64)
  let intent = submitted_test_intent("SELECT 1 AS n")
  let original = journal
    .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
    .unwrap()
  let zero = open_native_client_run_journal(
    database,
    8,
    max_retained_intent_bytes=0L,
  ).unwrap()
  assert_eq(zero.max_retained_intent_bytes, 0L)
  guard zero.lookup_submitted_intent(authority, reference, scope, true, 1002.0)
    is Ok(Submitted(found)) else {
    fail("history hidden by zero admission")
  }
  assert_eq(found.revision, original.revision)
  let same = zero
    .record_submitted_intent(authority, reference, intent, scope, true, 1003.0)
    .unwrap()
  assert_eq(same.revision, original.revision)
  let before = database
    .read("client_submitted_intent_usage", "retained")
    .unwrap()
  let fresh = prepare_native_client_submission_reference(
    reference.epoch,
    "fresh-byte-refusal",
  ).unwrap()
  assert_true(
    zero.record_submitted_intent(authority, fresh, intent, scope, true, 1004.0)
    is Err(CapacityExceeded),
  )
  let after = database
    .read("client_submitted_intent_usage", "retained")
    .unwrap()
  assert_eq(after.body, before.body)
  assert_eq(after.revision, before.revision)
  database.close_checked().unwrap()
}

///|
test "cumulative intent bytes refuse before insert and preserve the admitted Run across reopen" {
  let name = "client-submission-cumulative-bytes"
  let max_records = 8
  let (database, _, authority, reference) = submitted_test_setup(name)
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "retained-under-byte-limit",
  )
  let exact = submitted_test_intent("SELECT 2 AS n")
  let over = submitted_test_intent("SELECT 22 AS n")
  let wire_bytes = original => {
    @utf8.encode(@host.client_submitted_intent_wire(original))
    .length()
    .to_int64()
  }
  let budget = wire_bytes(intent) + wire_bytes(exact)
  assert_eq(wire_bytes(intent) + wire_bytes(over), budget + 1L)
  assert_true(wire_bytes(over) <= budget)
  let journal = open_native_client_run_journal(
    database,
    max_records,
    max_retained_intent_bytes=budget,
  ).unwrap()
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let accepted = journal
    .accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1002.0,
    )
    .unwrap()
  let issued = database
    .read("client_submitted_intent_custody", "issued")
    .unwrap()
  let usage = database
    .read("client_submitted_intent_usage", "retained")
    .unwrap()
  assert_eq(usage.body, @utf8.encode("1:" + wire_bytes(intent).to_string()))
  let fresh = prepare_native_client_submission_reference(
    reference.epoch,
    "fresh-over-byte-limit",
  ).unwrap()
  let calls = []
  let operations = journal_test_operation_access(database, calls)
  assert_true(
    journal.record_submitted_intent_with_operations(
      authority,
      fresh,
      over,
      scope,
      true,
      1003.0,
      operations~,
    )
    is Err(CapacityExceeded),
  )
  assert_false(calls.any(call => call.has_prefix("insert:")))
  assert_true(
    database.read("client_submitted_intents", fresh.request_id)
    is Err(@sqlite.NotFound),
  )
  assert_false(journal.transaction_active)
  assert_false(database.transaction_fenced())
  database.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()

  let database = epoch_test_database(name)
  defer database.close_checked().unwrap()
  let journal = open_native_client_run_journal(
    database,
    max_records,
    max_retained_intent_bytes=budget,
  ).unwrap()
  let authority = open_native_client_epoch_authority(
    database,
    epoch_test_crypto(),
    100.0,
  ).unwrap()
  defer authority.crypto.close_checked().unwrap()
  let original = admit_native_client_submission_reference(reference.wire).unwrap()
  let fresh = admit_native_client_submission_reference(fresh.wire).unwrap()
  let cold_issued = database
    .read("client_submitted_intent_custody", "issued")
    .unwrap()
  let cold_usage = database
    .read("client_submitted_intent_usage", "retained")
    .unwrap()
  assert_eq(
    (cold_issued.body, cold_issued.revision),
    (issued.body, issued.revision),
  )
  assert_eq(
    (cold_usage.body, cold_usage.revision),
    (usage.body, usage.revision),
  )
  assert_true(
    journal.lookup_submitted_intent(authority, fresh, scope, true, 1004.0)
    is Ok(UnresolvedSubmissionHistory),
  )
  let operations = journal_test_operation_access(database, calls)
  calls.clear()
  let admitted = journal
    .record_submitted_intent_with_operations(
      authority,
      fresh,
      exact,
      scope,
      true,
      1005.0,
      operations~,
    )
    .unwrap()
  assert_true(admitted.run_admission is None)
  assert_eq(
    calls.filter(call => call.has_prefix("insert:client_submitted_intents:")),
    ["insert:client_submitted_intents:" + fresh.request_id],
  )
  assert_eq(
    database.read("client_submitted_intent_usage", "retained").unwrap().body,
    @utf8.encode("2:" + budget.to_string()),
  )

  // At exact exhaustion, replay still selects the original admitted intent.
  calls.clear()
  let replay = journal
    .record_submitted_intent_with_operations(
      authority,
      original,
      intent,
      scope,
      true,
      1006.0,
      operations~,
    )
    .unwrap()
  assert_eq(replay.revision, accepted.revision)
  assert_eq(
    replay.run_admission.unwrap().run_definition_cid,
    accepted.run_admission.unwrap().run_definition_cid,
  )
  assert_false(calls.any(call => call.has_prefix("insert:")))
  assert_eq(journal.submitted_intent_custody().unwrap().0, 2)
  assert_eq(run_journal_custody(database, max_records).unwrap().0, 1)
  assert_false(journal.transaction_active)
  assert_false(database.transaction_fenced())
}
