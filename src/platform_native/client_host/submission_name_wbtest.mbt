///|
fn named_test_setup(
  name : String,
  max_records~ : Int32 = 8,
  open_database~ : (String) -> @sqlite.Database = epoch_test_database,
) -> (
  @sqlite.Database,
  NativeClientRunJournal,
  NativeClientEpochAuthority,
  NativeClientSubmissionReference,
) {
  let setup = submitted_test_setup(name, max_records~, open_database~)
  setup.0.begin_immediate().unwrap()
  seed_test_journal_counters(setup.0, SubmittedName).unwrap()
  let name_schema_available = if setup.0.uses_pinned_local_journal() {
    guard setup.0.legacy_sqlite_original() is None else {
      abort("a fixed Journal exposed a legacy SQLite handle")
    }
    setup.0.submitted_name_schema() == 1
  } else {
    install_bootstrap_submission_name_schema(setup.0, None)
  }
  guard name_schema_available else {
    abort("cannot install the test submission-name schema")
  }
  setup.0.commit().unwrap()
  setup
}

///|
// Directly exercise the Journal writer that backs installed name binding. The
// installed Read and the Account it binds are exercised in the Host fixture.
fn NativeClientRunJournal::resolve_named_test_submission(
  self : Self,
  authority : NativeClientEpochAuthority,
  namespace_id : String,
  actor : String,
  name : String,
  intent : @host.ClientSubmittedIntent,
  candidate : NativeClientSubmissionReference?,
  scope : String,
  now : Double,
  current~ : () -> Bool = () => true,
) -> Result[NativeClientNamedSubmissionLookup, NativeClientRunJournalIssue] {
  native_client_submitted_name_index(namespace_id, actor, name, scope).bind(coordinates => {
    self.resolve_submitted_name(
      authority,
      coordinates.0,
      coordinates.1,
      intent,
      candidate,
      scope,
      now,
      current,
      standalone_journal_access(self.database),
    )
  })
}

///|
test "Native named original resolves before candidate and survives expired same-store reopen" {
  let label = "named-original-reopen"
  let (database, journal, authority, reference) = named_test_setup(label)
  let scope = "sha256:" + "a".repeat(64)
  let intent = submitted_test_intent("SELECT 1 AS n")
  guard journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      Some(reference),
      scope,
      1001.0,
    )
    is Ok(NamedSubmission(true, original)) else {
    fail("fresh name not committed")
  }
  assert_eq(original.reference.wire, reference.wire)
  assert_eq(
    database.scan_after("client_submission_names", "").unwrap().key,
    "5b9ce7e8e1535986637f6f707370308f5ad9603f97f05a212bbb3fd5c1c80b23",
  )
  // A candidate never selects the existing name's epoch or nonce.
  let unrelated = prepare_native_client_submission_reference(
    reference.epoch,
    "other",
  ).unwrap()
  guard journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      Some(unrelated),
      scope,
      1002.0,
    )
    is Ok(NamedSubmission(false, retained)) else {
    fail("original name not retained")
  }
  assert_eq(retained.reference.wire, reference.wire)
  assert_eq(journal.submitted_intent_custody().unwrap().0, 1)
  database.close_checked().unwrap()
  let database = epoch_test_database(label)
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let authority = open_native_client_epoch_authority(
    database,
    epoch_test_crypto(),
    100.0,
  ).unwrap()
  guard journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      None,
      scope,
      5000.0,
    )
    is Ok(NamedSubmission(false, original)) else {
    fail("expired original lookup unavailable")
  }
  assert_eq(original.reference.wire, reference.wire)
  assert_eq(journal.submitted_name_custody(authority).unwrap().0, 1)
  assert_eq(run_journal_custody(database, 8).unwrap().0, 0)
  database.close_checked().unwrap()
}

///|
test "Native accepted named Run only offers unstarted replay during its original epoch" {
  let (database, journal, authority, reference) = named_test_setup(
    "named-unstarted-epoch",
  )
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "named-unstarted",
  )
  let resolve = (candidate, now) => {
    journal
    .resolve_named_test_submission(
      authority, "workspace", "actor", "name", intent, candidate, scope, now,
    )
    .unwrap()
  }
  assert_true(resolve(Some(reference), 1001.0) is NamedSubmission(true, _))
  ignore(
    journal
    .accept_submitted_run(
      authority, reference, preparation, request, compiled, definition, scope, true,
      1002.0,
    )
    .unwrap(),
  )
  let replacement = prepare_native_client_submission_reference(
    reference.epoch,
    "other",
  ).unwrap()
  guard resolve(Some(replacement), 1003.0) is NamedSubmission(false, original) else {
    fail("the name did not resolve to the accepted Run")
  }
  assert_true(original.unstarted_run_replay)
  assert_eq(original.reference.wire, reference.wire)
  guard journal.lookup_submitted_intent(
      authority, reference, scope, true, 1003.0,
    )
    is Ok(Submitted(by_reference)) else {
    fail("the reference did not resolve to the accepted Run")
  }
  assert_true(by_reference.unstarted_run_replay)
  guard resolve(Some(replacement), 5000.0) is NamedSubmission(false, expired) else {
    fail("expiration lost the retained named Run")
  }
  assert_false(expired.unstarted_run_replay)
  guard journal.lookup_submitted_intent(
      authority, reference, scope, true, 5000.0,
    )
    is Ok(Submitted(expired_reference)) else {
    fail("expiration lost the retained Run by reference")
  }
  assert_false(expired_reference.unstarted_run_replay)
  assert_eq(expired_reference.reference.wire, expired.reference.wire)
  assert_eq(expired.reference.wire, original.reference.wire)
  assert_eq(
    expired.run_admission.unwrap().run_definition_cid,
    original.run_admission.unwrap().run_definition_cid,
  )
  assert_eq(journal.submitted_intent_custody().unwrap().0, 1)
  assert_eq(run_journal_custody(database, 8).unwrap().0, 1)
  database.close_checked().unwrap()
}

///|
test "Native named intent and authority scope conflict keep the same occupied index" {
  let (database, journal, authority, reference) = named_test_setup(
    "named-conflicts",
  )
  let scope = "sha256:" + "a".repeat(64)
  let intent = submitted_test_intent("SELECT 1 AS n")
  journal
  .resolve_named_test_submission(
    authority,
    "workspace",
    "actor",
    "name",
    intent,
    Some(reference),
    scope,
    1001.0,
  )
  .unwrap()
  |> ignore
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      submitted_test_intent("SELECT 2 AS n"),
      None,
      scope,
      1002.0,
    )
    is Err(ChangedIntent),
  )
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      None,
      "sha256:" + "b".repeat(64),
      1002.0,
    )
    is Err(ChangedIntent),
  )
  assert_eq(journal.submitted_name_custody(authority).unwrap().0, 1)
  database.close_checked().unwrap()
}

///|
test "Native missing name custody is unavailable without legacy reconstruction" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "named-old-missing",
  )
  let scope = "sha256:" + "a".repeat(64)
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      submitted_test_intent("SELECT 1 AS n"),
      Some(reference),
      scope,
      1001.0,
    )
    is Err(NamedSubmission(OriginalUnavailable)),
  )
  assert_true(
    database.read("client_submission_name_custody", "issued")
    is Err(@sqlite.NotFound),
  )
  assert_eq(journal.submitted_intent_custody().unwrap().0, 0)
  database.close_checked().unwrap()
}

///|
test "Native used reference and expired admission never acquire another name" {
  let (database, journal, authority, reference) = named_test_setup(
    "named-reference-used",
  )
  let scope = "sha256:" + "a".repeat(64)
  let intent = submitted_test_intent("SELECT 1 AS n")
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      Some(reference),
      scope,
      1002.0,
    )
    is Err(SubmissionReferenceUsed),
  )
  let fresh = prepare_native_client_submission_reference(
    reference.epoch,
    "unused",
  ).unwrap()
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "expired",
      intent,
      Some(fresh),
      scope,
      5000.0,
    )
    is Err(SubmissionEpochRejected(@scope.Expired)),
  )
  assert_eq(journal.submitted_name_custody(authority).unwrap().0, 0)
  database.close_checked().unwrap()
}

///|
#cfg(target="js")
test "registered named submissions use the selected record budget and retain original access when full" {
  let (path, cleanup) = prepare_test_pinned_journal_path("named-configured")
  defer cleanup()
  let registry = @local_backend.Registry::new([
    @local_journal.registration(),
    @journal_memory.registration(),
  ]).unwrap()
  for name in ["sqlite", "memory"] {
    let backend = registry.select({ control: name, run: name, }).unwrap()
    assert_named_record_budget(name, path, (file, fresh) => {
      let db = backend.open(file, fresh, 65536L).unwrap()
      if fresh {
        initialize_test_pinned_journal_catalog(db)
      }
      db
    })
  }
}

///|
#cfg(target="native")
test "Native named submissions retain 1025 originals across collisions, rollback and reopen" {
  assert_named_record_budget("native", "named-configured", (file, _) => {
    epoch_test_database(file)
  })
}

///|
fn assert_named_record_budget(
  name : String,
  path : String,
  open : (String, Bool) -> @sqlite.Database,
) -> Unit raise {
  let limit = 1025
  let scope = "sha256:" + "a".repeat(64)
  let intent = submitted_test_intent("SELECT 1 AS n")
  let (db, journal, authority, seed) = named_test_setup(
    path,
    max_records=limit,
    open_database=file => open(file, true),
  )
  for i in 1..<=limit {
    let key = "name-" + i.to_string()
    if i == limit {
      let used = prepare_native_client_submission_reference(
        seed.epoch,
        "name-1",
      ).unwrap()
      assert_true(
        journal.resolve_named_test_submission(
          authority,
          "workspace",
          "actor",
          key,
          intent,
          Some(used),
          scope,
          1001.0,
        )
        is Err(SubmissionReferenceUsed),
      )
      assert_eq(journal.submitted_name_control().unwrap().0, limit - 1)
    }
    let candidate = prepare_native_client_submission_reference(seed.epoch, key).unwrap()
    guard journal.resolve_named_test_submission(
        authority,
        "workspace",
        "actor",
        key,
        intent,
        Some(candidate),
        scope,
        1001.0,
      )
      is Ok(NamedSubmission(true, retained)) else {
      fail(name + " refused " + key)
    }
    assert_eq(retained.reference.wire, candidate.wire)
  }
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name-1025",
      submitted_test_intent("SELECT 2 AS n"),
      Some(seed),
      scope,
      1002.0,
    )
    is Err(ChangedIntent),
  )
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "over",
      intent,
      Some(seed),
      scope,
      1002.0,
    )
    is Err(CapacityExceeded),
  )
  assert_eq(journal.submitted_name_control().unwrap().0, limit)
  assert_eq(journal.submitted_intent_custody().unwrap().0, limit)
  // A deletion beyond the former boundary must still own its counter
  // change and roll back together with the authenticated original.
  let original = db.scan_after("client_submission_names", "").unwrap()
  db.begin_immediate().unwrap()
  db
  .remove_exact(
    "client_submission_names",
    original.key,
    original.revision,
    original.body,
  )
  .unwrap()
  assert_eq(
    db.read("client_submission_name_custody", "retained").unwrap().body,
    b"1024",
  )
  db.rollback().unwrap()
  db.close_checked().unwrap()
  let db = open(path, false)
  let journal = open_native_client_run_journal(db, limit).unwrap()
  let authority = open_native_client_epoch_authority(
    db,
    epoch_test_crypto(),
    100.0,
  ).unwrap()
  assert_eq(
    db.read("client_submission_names", original.key).unwrap().body,
    original.body,
  )
  assert_eq(journal.submitted_name_control().unwrap().0, limit)
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name-1",
      intent,
      None,
      scope,
      1002.0,
      current=() => false,
    )
    is Err(AuthorizationDenied),
  )
  for key in ["name-1", "name-1025"] {
    let expected = prepare_native_client_submission_reference(seed.epoch, key).unwrap()
    guard journal.resolve_named_test_submission(
        authority,
        "workspace",
        "actor",
        key,
        intent,
        None,
        scope,
        5000.0,
      )
      is Ok(NamedSubmission(false, retained)) else {
      fail(name + " lost " + key)
    }
    assert_eq(retained.reference.wire, expected.wire)
  }
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "over",
      intent,
      None,
      scope,
      5000.0,
    )
    is Ok(UnresolvedName),
  )
  db.close_checked().unwrap()
}

///|
test "Native named capacity is original finite issuance without eviction" {
  let (database, journal, authority, reference) = named_test_setup(
    "named-capacity",
    max_records=1,
  )
  let scope = "sha256:" + "a".repeat(64)
  let intent = submitted_test_intent("SELECT 1 AS n")
  journal
  .resolve_named_test_submission(
    authority,
    "workspace",
    "actor",
    "name",
    intent,
    Some(reference),
    scope,
    1001.0,
  )
  .unwrap()
  |> ignore
  let next = prepare_native_client_submission_reference(reference.epoch, "next").unwrap()
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "another",
      intent,
      Some(next),
      scope,
      1002.0,
    )
    is Err(CapacityExceeded),
  )
  guard journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      None,
      scope,
      1002.0,
    )
    is Ok(NamedSubmission(false, _)) else {
    fail("occupied name evicted")
  }
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native name deletion and authenticator substitution refuse original custody" {
  for tamper in [false, true] {
    let (database, journal, authority, reference) = named_test_setup(
      "named-tamper-" + tamper.to_string(),
    )
    let scope = "sha256:" + "a".repeat(64)
    let intent = submitted_test_intent("SELECT 1 AS n")
    journal
    .resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      Some(reference),
      scope,
      1001.0,
    )
    .unwrap()
    |> ignore
    let original = database.scan_after("client_submission_names", "").unwrap()
    if tamper {
      let row = @host.decode_client_submitted_name_row(original.body).unwrap()
      database
      .compare_exchange(
        "client_submission_names",
        original.key,
        original.revision,
        @host.client_submitted_name_row_body({
          binding: row.binding,
          authenticator: Bytes::make(32, 0),
        }).unwrap(),
      )
      .unwrap()
      |> ignore
    } else {
      let ns = b"client_submission_names"
      let key = @utf8.encode(original.key)
      assert_true(
        submitted_test_remove_record(
          database,
          ns,
          ns.length(),
          key,
          key.length(),
        ),
      )
    }
    assert_true(
      journal.resolve_named_test_submission(
        authority,
        "workspace",
        "actor",
        "name",
        intent,
        None,
        scope,
        1002.0,
      )
      is Err(CustodyLost),
    )
    database.close_checked().unwrap()
  }
}

///|
#cfg(target="native")
test "Native named lost commit reply retains unknown and same-name lookup after reopen" {
  for reply_lost in [false, true] {
    let label = "named-commit-" + reply_lost.to_string()
    let (database, journal, authority, reference) = named_test_setup(label)
    let scope = "sha256:" + "a".repeat(64)
    let intent = submitted_test_intent("SELECT 1 AS n")
    submitted_test_fail_commit_after(database, 1, reply_lost)
    assert_true(
      journal.resolve_named_test_submission(
        authority,
        "workspace",
        "actor",
        "name",
        intent,
        Some(reference),
        scope,
        1001.0,
      )
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    assert_true(database.transaction_fenced())
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()
    let database = epoch_test_database(label)
    let journal = open_native_client_run_journal(database, 8).unwrap()
    let authority = open_native_client_epoch_authority(
      database,
      epoch_test_crypto(),
      100.0,
    ).unwrap()
    let result = journal
      .resolve_named_test_submission(
        authority,
        "workspace",
        "actor",
        "name",
        intent,
        None,
        scope,
        1002.0,
      )
      .unwrap()
    if reply_lost {
      guard result is NamedSubmission(false, original) else {
        fail("the original named Submission was not recovered after COMMIT")
      }
      assert_eq(original.reference.wire, reference.wire)
      assert_true(original.run_admission is None)
      assert_eq(journal.submitted_intent_custody().unwrap().0, 1)
    } else {
      assert_true(result is UnresolvedName)
      assert_eq(journal.submitted_intent_custody().unwrap().0, 0)
    }
    assert_eq(
      journal.submitted_name_custody(authority).unwrap().0,
      if reply_lost {
        1
      } else {
        0
      },
    )
    database.close_checked().unwrap()
  }
}

///|
test "Native named long original coordinates fit the fixed physical index without narrowing" {
  let (database, journal, authority, reference) = named_test_setup(
    "named-long-index",
  )
  let scope = "sha256:" + "a".repeat(64)
  let intent = submitted_test_intent("SELECT 1 AS n")
  let namespace_id = "界".repeat(256)
  let actor = "界".repeat(256)
  let name = "é".repeat(128)
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      namespace_id,
      actor,
      name,
      intent,
      Some(reference),
      scope,
      1001.0,
    )
    is Ok(NamedSubmission(true, _)),
  )
  let row = database.scan_after("client_submission_names", "").unwrap()
  assert_eq(@utf8.encode(row.key).length(), 64)
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      namespace_id,
      actor,
      name,
      intent,
      None,
      scope,
      1002.0,
    )
    is Ok(NamedSubmission(false, _)),
  )
  database.close_checked().unwrap()
}

///|
test "Native named custody refuses a foreign physical authority without touching either Journal" {
  let (database, journal, authority, _) = named_test_setup("named-current")
  defer database.close_checked().unwrap()
  let (other, _, foreign, _) = named_test_setup("named-foreign")
  defer other.close_checked().unwrap()
  let before = database.read("client_submission_epoch", "authority").unwrap()
  let before_foreign = other
    .read("client_submission_epoch", "authority")
    .unwrap()
  assert_true(journal.submitted_name_custody(foreign) is Err(InvalidSubmission))
  let after = database.read("client_submission_epoch", "authority").unwrap()
  let after_foreign = other
    .read("client_submission_epoch", "authority")
    .unwrap()
  assert_true(after.revision == before.revision && after.body == before.body)
  assert_true(
    after_foreign.revision == before_foreign.revision &&
    after_foreign.body == before_foreign.body,
  )
  assert_eq(journal.submitted_intent_custody().unwrap().0, 0)
  assert_eq(journal.submitted_name_custody(authority).unwrap().0, 0)
}

///|
#cfg(target="native")
#borrow(database)
extern "C" fn legacy_named_test_scan_refusal(
  database : @legacy_handle.LegacyDatabase,
  refuse : Bool,
) -> Unit = "actql_native_client_test_submission_name_scan_refusal"

///|
#cfg(target="native")
fn named_test_scan_refusal(database : @sqlite.Database, refuse : Bool) -> Unit {
  legacy_named_test_scan_refusal(
    database.legacy_sqlite_original().unwrap(),
    refuse,
  )
}

///|
#cfg(target="native")
#borrow(database)
extern "C" fn legacy_named_test_drop_trigger(
  database : @legacy_handle.LegacyDatabase,
) -> Bool = "actql_native_client_test_submission_name_drop_trigger"

///|
#cfg(target="native")
fn named_test_drop_trigger(database : @sqlite.Database) -> Bool {
  legacy_named_test_drop_trigger(database.legacy_sqlite_original().unwrap())
}

///|
#cfg(target="native")
#borrow(database)
extern "C" fn legacy_named_test_replace_trigger(
  database : @legacy_handle.LegacyDatabase,
) -> Bool = "actql_native_client_test_submission_name_replace_trigger"

///|
#cfg(target="native")
fn named_test_replace_trigger(database : @sqlite.Database) -> Bool {
  legacy_named_test_replace_trigger(database.legacy_sqlite_original().unwrap())
}

///|
#cfg(target="native")
test "Native ordinary named lookup has no name-wide scan while startup retains the full audit" {
  let (database, journal, authority, reference) = named_test_setup(
    "named-exact-no-scan",
  )
  let scope = "sha256:" + "a".repeat(64)
  let intent = submitted_test_intent("SELECT 1 AS n")
  journal
  .resolve_named_test_submission(
    authority,
    "workspace",
    "actor",
    "name",
    intent,
    Some(reference),
    scope,
    1001.0,
  )
  .unwrap()
  |> ignore
  named_test_scan_refusal(database, true)
  // This exact physical port now refuses ANY scan_after of the names namespace.
  assert_true(database.scan_after("client_submission_names", "") is Err(_))
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      None,
      scope,
      1002.0,
    )
    is Ok(NamedSubmission(false, _)),
  )
  assert_true(
    journal.transaction(() => journal.audit_submitted_names(authority))
    is Err(Physical(_)),
  )
  named_test_scan_refusal(database, false)
  journal.transaction(() => journal.audit_submitted_names(authority)).unwrap()
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native named trigger or closed-control corruption refuses without repair" {
  for kind in 0..<4 {
    let (database, journal, authority, reference) = named_test_setup(
      "named-trigger-corrupt-" + kind.to_string(),
    )
    let scope = "sha256:" + "a".repeat(64)
    let intent = submitted_test_intent("SELECT 1 AS n")
    journal
    .resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      intent,
      Some(reference),
      scope,
      1001.0,
    )
    .unwrap()
    |> ignore
    if kind == 0 {
      assert_true(named_test_drop_trigger(database))
    } else if kind == 1 {
      assert_true(named_test_replace_trigger(database))
    } else if kind == 2 {
      let ns = b"client_submission_name_custody"
      let key = b"retained"
      assert_true(
        submitted_test_remove_record(
          database,
          ns,
          ns.length(),
          key,
          key.length(),
        ),
      )
    } else {
      database
      .insert("client_submission_name_custody", "unknown", b"1")
      .unwrap()
      |> ignore
    }
    assert_true(
      journal.resolve_named_test_submission(
        authority,
        "workspace",
        "actor",
        "name",
        intent,
        None,
        scope,
        1002.0,
      )
      is Err(CustodyLost),
    )
    assert_true(
      journal.transaction(() => journal.audit_submitted_names(authority))
      is Err(CustodyLost),
    )
    database.close_checked().unwrap()
  }
}

///|
test "Native named startup compares actual indexed census with retained and issued controls" {
  let (database, journal, authority, reference) = named_test_setup(
    "named-startup-census",
  )
  let scope = "sha256:" + "a".repeat(64)
  journal
  .resolve_named_test_submission(
    authority,
    "workspace",
    "actor",
    "name",
    submitted_test_intent("SELECT 1 AS n"),
    Some(reference),
    scope,
    1001.0,
  )
  .unwrap()
  |> ignore
  for key in ["issued", "retained"] {
    let original = database.read("client_submission_name_custody", key).unwrap()
    database
    .compare_exchange(
      "client_submission_name_custody",
      key,
      original.revision,
      b"0",
    )
    .unwrap()
    |> ignore
  }
  assert_eq(journal.submitted_name_control().unwrap().0, 0)
  assert_true(
    journal.transaction(() => journal.audit_submitted_names(authority))
    is Err(CustodyLost),
  )
  assert_true(database.scan_after("client_submission_names", "") is Ok(_))
  database.close_checked().unwrap()
}

///|
test "Native named retained trigger update rolls back with the exact original row" {
  let (database, journal, authority, reference) = named_test_setup(
    "named-trigger-rollback",
  )
  let scope = "sha256:" + "a".repeat(64)
  journal
  .resolve_named_test_submission(
    authority,
    "workspace",
    "actor",
    "name",
    submitted_test_intent("SELECT 1 AS n"),
    Some(reference),
    scope,
    1001.0,
  )
  .unwrap()
  |> ignore
  let original = database.scan_after("client_submission_names", "").unwrap()
  database.begin_immediate().unwrap()
  database
  .remove_exact(
    "client_submission_names",
    original.key,
    original.revision,
    original.body,
  )
  .unwrap()
  assert_eq(
    database.read("client_submission_name_custody", "retained").unwrap().body,
    b"0",
  )
  assert_eq(
    database.read("client_submission_name_custody", "issued").unwrap().body,
    b"1",
  )
  database.rollback().unwrap()
  assert_eq(
    database.read("client_submission_names", original.key).unwrap().body,
    original.body,
  )
  journal.transaction(() => journal.audit_submitted_names(authority)).unwrap()
  assert_eq(journal.submitted_name_control().unwrap().0, 1)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native legacy issued-only name extension cannot initialize or replace missing trigger originals" {
  let (database, journal, authority, reference) = submitted_test_setup(
    "named-issued-only",
  )
  database.insert("client_submission_name_custody", "issued", b"0").unwrap()
  |> ignore
  let scope = "sha256:" + "a".repeat(64)
  assert_true(
    journal.resolve_named_test_submission(
      authority,
      "workspace",
      "actor",
      "name",
      submitted_test_intent("SELECT 1 AS n"),
      Some(reference),
      scope,
      1001.0,
    )
    is Err(CustodyLost),
  )
  assert_true(
    journal.transaction(() => journal.inspect_submitted_name_startup(authority))
    is Err(CustodyLost),
  )
  database.begin_immediate().unwrap()
  assert_true(
    check_native_journal_bootstrap_empty(database, None, canonical_catalog=true)
    is Err(CustodyLost),
  )
  database.rollback().unwrap()
  assert_true(
    database.read("client_submission_name_custody", "retained")
    is Err(@sqlite.NotFound),
  )
  assert_eq(database.submitted_name_schema(), 0)
  database.close_checked().unwrap()
}

///|
// Optional historical absence is not permission to initialize this extension.
// The original reference-only journal can still restore without name support.
fn NativeClientRunJournal::inspect_submitted_name_startup(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match
    read_client_journal_value(
      self.database,
      "client_submission_name_custody",
      "issued",
      reads,
    ) {
    Ok(_) => self.audit_submitted_names(authority, reads~)
    Err(@sqlite.NotFound) => {
      for
        namespace_id in [
          "client_submission_name_custody", "client_submission_names",
        ] {
        match
          scan_client_journal_value(self.database, namespace_id, "", reads) {
          Err(@sqlite.NotFound) => ()
          Err(issue) => return Err(Physical(issue))
          _ => return Err(CustodyLost)
        }
      }
      if read_client_submission_name_schema(self.database, reads) != 0 {
        return Err(CustodyLost)
      }
      Ok(())
    }
    Err(issue) => Err(Physical(issue))
  }
}

///|
// Startup only, inside the original Journal transaction. Existing missing
// name custody stays unavailable; it cannot trigger initialization on restore.
fn NativeClientRunJournal::audit_submitted_names(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !physical_equal(self.database, authority.database) {
    return Err(InvalidSubmission)
  }
  let count = match self.submitted_name_control(reads~) {
    Ok((value, _)) => value
    Err(issue) => return Err(issue)
  }
  if read_client_submission_name_census(self.database, reads) !=
    count.to_int64() {
    return Err(CustodyLost)
  }
  // The namespace contains exactly the two original singleton coordinates.
  let mut control_cursor = ""
  for expected in ["issued", "retained"] {
    match
      scan_client_journal_value(
        self.database,
        "client_submission_name_custody",
        control_cursor,
        reads,
      ) {
      Ok(row) if row.key == expected => control_cursor = row.key
      Err(issue) => return Err(Physical(issue))
      _ => return Err(CustodyLost)
    }
  }
  match
    scan_client_journal_value(
      self.database,
      "client_submission_name_custody",
      control_cursor,
      reads,
    ) {
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Physical(issue))
    _ => return Err(CustodyLost)
  }
  let mut cursor = ""
  let mut observed = 0
  while true {
    let row = match
      scan_client_journal_value(
        self.database,
        "client_submission_names",
        cursor,
        reads,
      ) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Physical(issue))
    }
    observed = observed + 1
    if observed > count {
      return Err(CustodyLost)
    }
    match self.authenticated_name_row(authority, row.key, row.body, reads~) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    cursor = row.key
  }
  if observed != count {
    return Err(CustodyLost)
  }
  Ok(())
}
