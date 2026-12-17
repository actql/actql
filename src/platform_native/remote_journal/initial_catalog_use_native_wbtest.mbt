///|
fn initial_catalog_fixture(
  suffix : String,
) -> (@sqlite.Library, String, Journal) raise {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT") is Some(root) else {
    fail("actual SQLite fixture required")
  }
  let library = @sqlite.load_library(library_path).unwrap()
  let path = root +
    "/initial-catalog-" +
    suffix +
    "-" +
    @env.now().to_string() +
    ".sqlite3"
  (
    library,
    path,
    open_journal(library, path, 262144L, test_control(test_site())).unwrap(),
  )
}

///|
fn initial_catalog_test_ledger(
  retention~ : Int64 = 65536L,
) -> @resources.Ledger {
  @resources.create_ledger({
    planning_work: 0,
    attempts: 0,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: retention,
    execution_bytes: 65536L,
  }).unwrap()
}

///|
// Model envelope values exercise accounting, not a selected production cost
// coefficient or measured SQLite/allocator footprint.
fn initial_catalog_test_envelope() -> NativeInitialCatalogUseEnvelope {
  { record_bytes: 8192L, control_bytes: 8192L, workspace_bytes: 8192L, }
}

///|
test "initial Catalog acceptance funds and saves once while duplicates mint nothing" {
  let (_, _, journal) = initial_catalog_fixture("initial")
  let request = test_request("initial-catalog")
  let ledger = initial_catalog_test_ledger()
  let (_, _, custody) = journal
    .accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    .unwrap()
  let custody = custody.unwrap()
  assert_true(initial_catalog_use_custody_pending(custody))
  assert_eq(
    initial_catalog_use_custody_dispatch(custody),
    @remote.dispatch_request_identity(request),
  )
  let before = initial_catalog_use_custody_usage(custody)
  assert_eq(before.reserved_retention_bytes, 16384L)
  assert_eq(before.reserved_execution_bytes, 8192L)
  let (kind, _, duplicate) = journal
    .accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    .unwrap()
  assert_eq(kind, @remote.ExistingDispatch)
  assert_true(duplicate is None)
  assert_eq(@resources.ledger_usage(ledger), before)
  let original = journal.require_initial_catalog_use(request, 0L).unwrap()
  assert_eq(
    original.body,
    @utf8.encode(@remote.dispatch_request_json(request).unwrap()),
  )
  assert_true(journal.close())
}

///|
test "legacy Catalog absence is not backfilled by duplicate accept" {
  let (_, _, journal) = initial_catalog_fixture("legacy")
  let request = test_request("legacy-catalog")
  journal.accept(request).unwrap() |> ignore
  let ledger = initial_catalog_test_ledger()
  let before = @resources.ledger_usage(ledger)
  let (_, _, custody) = journal
    .accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    .unwrap()
  assert_true(custody is None)
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(
    journal.claim_initial_catalog_use(request)
    is Err(Physical(@sqlite.NotFound)),
  )
  assert_true(journal.close())
}

///|
test "Catalog funding refusal precedes both durable initial records" {
  let (_, _, journal) = initial_catalog_fixture("capacity")
  let request = test_request("unfunded-catalog")
  let ledger = initial_catalog_test_ledger(retention=1L)
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    is Err(failure) else {
    fail("unfunded initial acceptance succeeded")
  }
  assert_true(failure.issue is Capacity(@resources.RetentionLimit))
  assert_true(failure.custody is None)
  assert_true(journal.require(request) is Err(MissingDispatch))
  assert_true(
    journal.database.read(
      "site_initial_catalog_use",
      @remote.dispatch_request_identity(request),
    )
    is Err(@sqlite.NotFound),
  )
  assert_true(journal.close())
}

///|
test "Catalog initial save failure retains the funded responsibility" {
  let (_, _, journal) = initial_catalog_fixture("save-failure")
  let request = test_request("save-failure-catalog")
  let ledger = initial_catalog_test_ledger()
  test_fail_cancel_commit(journal.database, 1)
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    is Err(failure) else {
    fail("unconfirmed initial acceptance succeeded")
  }
  assert_true(initial_catalog_use_custody_pending(failure.custody.unwrap()))
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 16384L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 8192L)
  assert_true(journal.require(request) is Err(MissingDispatch))
  assert_true(
    journal.database.read(
      "site_initial_catalog_use",
      @remote.dispatch_request_identity(request),
    )
    is Err(@sqlite.NotFound),
  )
  assert_true(journal.close())
}

///|
test "lost Catalog claim commit reply never reissues an original claim after reopen" {
  let (library, path, journal) = initial_catalog_fixture("claim-reply")
  let request = test_request("claim-reply-catalog")
  let ledger = initial_catalog_test_ledger()
  journal
  .accept_with_initial_catalog_use(
    request,
    ledger,
    initial_catalog_test_envelope(),
  )
  .unwrap()
  |> ignore
  test_fail_cancel_commit_reply(journal.database, 1)
  assert_true(journal.claim_initial_catalog_use(request) is Err(_))
  assert_true(journal.close())
  let restored = open_journal(library, path, 262144L, test_control(test_site())).unwrap()
  assert_true(restored.require_initial_catalog_use(request, 1L) is Ok(_))
  assert_true(
    restored.claim_initial_catalog_use(request) is Err(StateCollision),
  )
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 16384L)
  assert_true(restored.close())
}

///|
test "an empty replacement credential DB does not reset the Site original claim" {
  let (library, path, journal) = initial_catalog_fixture("replacement")
  let request = test_request("replacement-catalog")
  let ledger = initial_catalog_test_ledger()
  journal
  .accept_with_initial_catalog_use(
    request,
    ledger,
    initial_catalog_test_envelope(),
  )
  .unwrap()
  |> ignore
  let claim = journal.claim_initial_catalog_use(request).unwrap()
  assert_true(initial_catalog_use_claim_matches_journal(claim, journal))
  assert_eq(
    initial_catalog_use_claim_dispatch(claim),
    @remote.dispatch_request_identity(request),
  )
  // This is a Journal non-reset counterexample, not physical Resource/GET
  // continuity acceptance; that calling integration remains separate.
  let replacement = library
    .open_database(path + ".replacement", 65536L)
    .unwrap()
  assert_true(
    replacement.scan_after("credential_use", "") is Err(@sqlite.NotFound),
  )
  assert_true(journal.claim_initial_catalog_use(request) is Err(StateCollision))
  assert_true(journal.require_initial_catalog_use(request, 1L) is Ok(_))
  replacement.close()
  assert_true(journal.close())
}

///|
test "cancellation-first acceptance cannot mint initial Catalog eligibility" {
  let (_, _, journal) = initial_catalog_fixture("cancel-first")
  let request = test_request("cancel-first-catalog")
  journal.request_cancellation(request).unwrap() |> ignore
  let ledger = initial_catalog_test_ledger()
  let before = @resources.ledger_usage(ledger)
  let (_, _, custody) = journal
    .accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    .unwrap()
  assert_true(custody is None)
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(journal.claim_initial_catalog_use(request) is Err(_))
  assert_true(
    journal.database.read(
      "site_initial_catalog_use",
      @remote.dispatch_request_identity(request),
    )
    is Err(@sqlite.NotFound),
  )
  assert_true(journal.close())
}

///|
test "Site generation change refuses the original unclaimed Catalog marker" {
  let (_, _, journal) = initial_catalog_fixture("current-site")
  let request = test_request("current-site-catalog")
  let ledger = initial_catalog_test_ledger()
  journal
  .accept_with_initial_catalog_use(
    request,
    ledger,
    initial_catalog_test_envelope(),
  )
  .unwrap()
  |> ignore
  let original = journal.database
    .read(
      "site_initial_catalog_use",
      @remote.dispatch_request_identity(request),
    )
    .unwrap()
  let next_site = @site.create_site(
    "native-site",
    5,
    test_cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
  journal.restart(next_site).unwrap() |> ignore
  assert_true(
    journal.claim_initial_catalog_use(request)
    is Err(Protocol(@remote.StaleSiteGeneration)),
  )
  let after = journal.database
    .read(
      "site_initial_catalog_use",
      @remote.dispatch_request_identity(request),
    )
    .unwrap()
  assert_eq(after.revision, original.revision)
  assert_eq(after.body, original.body)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 16384L)
  assert_true(journal.close())
}

///|
fn initial_catalog_test_release(
  journal : Journal,
  request : @remote.DispatchRequest,
) -> Unit raise {
  journal.request_cancellation(request).unwrap() |> ignore
  let begin = @remote.prepare_begin_remote_release(
    journal.require(request).unwrap(),
  ).unwrap()
  journal.commit_transition(begin).unwrap() |> ignore
  let finish = @remote.prepare_confirm_remote_release(
    journal.require(request).unwrap(),
  ).unwrap()
  journal.commit_transition(finish).unwrap() |> ignore
  assert_true(
    @remote.remote_runtime_record_released(journal.require(request).unwrap()),
  )
}

///|
test "initial acceptance retry reuses the original funded custody after rollback" {
  let (_, _, journal) = initial_catalog_fixture("accept-retry")
  let request = test_request("accept-retry")
  let ledger = initial_catalog_test_ledger()
  test_fail_cancel_commit(journal.database, 1)
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    is Err(failure) else {
    fail("save failure was not observed")
  }
  let original = failure.custody.unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(journal.require(request) is Err(MissingDispatch))
  let (_, _, retried) = journal
    .accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
      original_custody=Some(original),
    )
    .unwrap()
  assert_true(physical_equal(retried.unwrap(), original))
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(journal.require_initial_catalog_use(request, 0L) is Ok(_))
  initial_catalog_test_release(journal, request)
  journal.cleanup_initial_catalog_use(original).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  journal.cleanup_initial_catalog_use(original).unwrap()
  assert_true(journal.close())
}

///|
test "lost initial acceptance reply preserves the reservation and the original durable stamp" {
  let (library, path, journal) = initial_catalog_fixture("accept-reply")
  let request = test_request("accept-reply")
  let ledger = initial_catalog_test_ledger()
  test_fail_cancel_commit_reply(journal.database, 1)
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    is Err(failure) else {
    fail("lost save reply was not observed")
  }
  let original = failure.custody.unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    journal.claim_initial_catalog_use(request) is Err(TransactionFenced),
  )
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
      original_custody=Some(original),
    )
    is Err(retry) else {
    fail("fenced acceptance continued")
  }
  assert_true(retry.issue is Journal(TransactionFenced))
  assert_true(physical_equal(retry.custody.unwrap(), original))
  assert_true(
    journal.cleanup_initial_catalog_use(original)
    is Err(Journal(StateCollision)),
  )
  assert_true(initial_catalog_use_custody_pending(original))
  assert_true(journal.close())

  let reopened = open_journal(library, path, 262144L, test_control(test_site())).unwrap()
  let (kind, record) = reopened.accept(request).unwrap()
  assert_eq(kind, @remote.ExistingDispatch)
  assert_true(@remote.dispatch_record_matches_request(record, request))
  let stamp = reopened.require_initial_catalog_use(request, 0L).unwrap()
  assert_eq(stamp.revision, 0L)
  assert_eq(
    stamp.body,
    @utf8.encode(@remote.dispatch_request_json(request).unwrap()),
  )
  assert_true(
    reopened.cleanup_initial_catalog_use(original)
    is Err(Journal(StateCollision)),
  )
  assert_true(initial_catalog_use_custody_pending(original))
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(reopened.close())
}

///|
test "initial acceptance retry rejects foreign nominal Ledger Journal and request" {
  let (_, _, journal) = initial_catalog_fixture("accept-foreign")
  let (_, _, foreign_journal) = initial_catalog_fixture("accept-other")
  let request = test_request("accept-foreign")
  let ledger = initial_catalog_test_ledger()
  test_fail_cancel_commit(journal.database, 1)
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    is Err(failure) else {
    fail("save failure was not observed")
  }
  let original = failure.custody.unwrap()
  let before = @resources.ledger_usage(ledger)
  let other_ledger = initial_catalog_test_ledger()
  let other_before = @resources.ledger_usage(other_ledger)
  for
    (candidate_journal, candidate_request, candidate_ledger) in [
      (journal, request, other_ledger),
      (foreign_journal, request, ledger),
      (journal, test_request("different-accept"), ledger),
    ] {
    guard candidate_journal.accept_with_initial_catalog_use(
        candidate_request,
        candidate_ledger,
        initial_catalog_test_envelope(),
        original_custody=Some(original),
      )
      is Err(refusal) else {
      fail("foreign original custody was accepted")
    }
    assert_true(refusal.issue is Journal(StateCollision))
    assert_true(physical_equal(refusal.custody.unwrap(), original))
    assert_eq(@resources.ledger_usage(ledger), before)
    assert_eq(@resources.ledger_usage(other_ledger), other_before)
  }
  assert_true(journal.require(request) is Err(MissingDispatch))
  assert_true(foreign_journal.require(request) is Err(MissingDispatch))
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      { record_bytes: 8193L, control_bytes: 8192L, workspace_bytes: 8192L, },
      original_custody=Some(original),
    )
    is Err(changed_envelope) else {
    fail("changed footprint reused the original charge")
  }
  assert_true(changed_envelope.issue is Journal(StateCollision))
  assert_true(physical_equal(changed_envelope.custody.unwrap(), original))
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(journal.close())
  assert_true(foreign_journal.close())
}

///|
test "a legacy accept cannot replace a failed original initial stamp" {
  let (_, _, journal) = initial_catalog_fixture("accept-legacy")
  let request = test_request("accept-legacy")
  let ledger = initial_catalog_test_ledger()
  test_fail_cancel_commit(journal.database, 1)
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    is Err(failure) else {
    fail("save failure was not observed")
  }
  let original = failure.custody.unwrap()
  let before = @resources.ledger_usage(ledger)
  journal.accept(request).unwrap() |> ignore
  guard journal.accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
      original_custody=Some(original),
    )
    is Err(refusal) else {
    fail("legacy missing stamp gained original initial custody")
  }
  assert_true(refusal.issue is Journal(Physical(@sqlite.NotFound)))
  assert_true(physical_equal(refusal.custody.unwrap(), original))
  assert_false(original.accepted)
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(journal.claim_initial_catalog_use(request) is Err(_))
  assert_true(journal.close())
}

///|
test "initial stamp cleanup waits for exact consumer release and returns its original charge once" {
  let (_, _, journal) = initial_catalog_fixture("cleanup")
  let request = test_request("stamp-cleanup")
  let ledger = initial_catalog_test_ledger()
  let custody = journal
  .accept_with_initial_catalog_use(
    request,
    ledger,
    initial_catalog_test_envelope(),
  )
  .unwrap().2.unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    journal.cleanup_initial_catalog_use(custody) is Err(Journal(StateCollision)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  initial_catalog_test_release(journal, request)
  let released = journal.require(request).unwrap()
  let cancellation = journal.cancellation_requested(request).unwrap()
  journal.cleanup_initial_catalog_use(custody).unwrap()
  assert_false(initial_catalog_use_custody_pending(custody))
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  let after = @resources.ledger_usage(ledger)
  journal.cleanup_initial_catalog_use(custody).unwrap()
  assert_eq(@resources.ledger_usage(ledger), after)
  assert_eq(
    @remote.dispatch_record_revision(journal.require(request).unwrap()),
    @remote.dispatch_record_revision(released),
  )
  assert_eq(journal.cancellation_requested(request).unwrap(), cancellation)
  assert_true(journal.claim_initial_catalog_use(request) is Err(_))
  let (_, _, replay) = journal
    .accept_with_initial_catalog_use(
      request,
      ledger,
      initial_catalog_test_envelope(),
    )
    .unwrap()
  assert_true(replay is None)
  assert_true(journal.close())
}

///|
#borrow(database)
extern "C" fn legacy_initial_catalog_lookup_fault(
  database : @legacy_handle.LegacyDatabase,
  kind : Int32,
) -> Unit = "actql_native_sqlite_test_lookup_fault"

///|
fn initial_catalog_lookup_fault(
  database : @sqlite.Database,
  kind : Int32,
) -> Unit {
  legacy_initial_catalog_lookup_fault(
    database.legacy_sqlite_original().unwrap(),
    kind,
  )
}

///|
test "lost exact cleanup commit reply retains the same nominal operation and reservation" {
  let (_, _, journal) = initial_catalog_fixture("cleanup-reply")
  let request = test_request("cleanup-reply")
  let ledger = initial_catalog_test_ledger()
  let custody = journal
  .accept_with_initial_catalog_use(
    request,
    ledger,
    initial_catalog_test_envelope(),
  )
  .unwrap().2.unwrap()
  initial_catalog_test_release(journal, request)
  let before = @resources.ledger_usage(ledger)
  test_fail_cancel_commit_reply(journal.database, 1)
  assert_true(journal.cleanup_initial_catalog_use(custody) is Err(_))
  assert_true(custody.cleanup_started)
  assert_true(custody.removal is RemovalUnconfirmed)
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(
    journal.database.read("site_initial_catalog_use", custody.dispatch_cid)
    is Err(@sqlite.NotFound),
  )
  initial_catalog_lookup_fault(journal.database, 2)
  assert_true(journal.cleanup_initial_catalog_use(custody) is Err(_))
  assert_true(custody.removal is RemovalLookupPending(_))
  assert_true(initial_catalog_use_custody_pending(custody))
  assert_eq(@resources.ledger_usage(ledger), before)
  journal.cleanup_initial_catalog_use(custody).unwrap()
  assert_true(custody.removal is RemovalConfirmed)
  assert_false(initial_catalog_use_custody_pending(custody))
  assert_true(journal.require(request) is Err(TransactionFenced))
  assert_true(journal.close())
}

///|
test "missing initial stamp without its nominal cleanup cannot discharge the reservation" {
  let (_, _, journal) = initial_catalog_fixture("cleanup-missing")
  let request = test_request("cleanup-missing")
  let ledger = initial_catalog_test_ledger()
  let custody = journal
  .accept_with_initial_catalog_use(
    request,
    ledger,
    initial_catalog_test_envelope(),
  )
  .unwrap().2.unwrap()
  initial_catalog_test_release(journal, request)
  let before = @resources.ledger_usage(ledger)
  let saved = journal.require_initial_catalog_use(request, 0L).unwrap()
  // Inject control-row loss; this is not an Owner-issued cleanup proof.
  journal.database.begin_immediate().unwrap()
  journal.database
  .remove_exact(
    "site_initial_catalog_use",
    custody.dispatch_cid,
    0L,
    saved.body,
  )
  .unwrap()
  journal.database.commit().unwrap()
  assert_true(journal.cleanup_initial_catalog_use(custody) is Err(_))
  assert_false(custody.cleanup_started)
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(initial_catalog_use_custody_pending(custody))
  assert_true(journal.close())
}

///|
test "a reopened Journal cannot adopt another nominal initial stamp cleanup" {
  let (library, path, journal) = initial_catalog_fixture("cleanup-foreign")
  let request = test_request("cleanup-foreign")
  let ledger = initial_catalog_test_ledger()
  let custody = journal
  .accept_with_initial_catalog_use(
    request,
    ledger,
    initial_catalog_test_envelope(),
  )
  .unwrap().2.unwrap()
  initial_catalog_test_release(journal, request)
  let other = open_journal(library, path, 262144L, test_control(test_site())).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    other.cleanup_initial_catalog_use(custody) is Err(Journal(StateCollision)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(other.close())
  journal.cleanup_initial_catalog_use(custody).unwrap()
  assert_true(journal.close())
}

///|
test "fenced cleanup leaves the original reservation charged when its stamp survived" {
  let (_, _, journal) = initial_catalog_fixture("cleanup-retained")
  let request = test_request("cleanup-retained")
  let ledger = initial_catalog_test_ledger()
  let custody = journal
  .accept_with_initial_catalog_use(
    request,
    ledger,
    initial_catalog_test_envelope(),
  )
  .unwrap().2.unwrap()
  initial_catalog_test_release(journal, request)
  let before = @resources.ledger_usage(ledger)
  test_fail_cancel_commit(journal.database, 1)
  fail_original_site_rollback(journal.database, 1)
  assert_true(
    journal.cleanup_initial_catalog_use(custody)
    is Err(Journal(TransactionCommit(_))),
  )
  assert_true(custody.cleanup_started)
  journal.database.rollback().unwrap()
  assert_true(
    journal.cleanup_initial_catalog_use(custody) is Err(Journal(StateCollision)),
  )
  assert_true(custody.removal is RemovalUnconfirmed)
  assert_true(journal.require(request) is Err(TransactionFenced))
  assert_true(initial_catalog_use_custody_pending(custody))
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(journal.close())
}
