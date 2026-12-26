///|
#cfg(target="native")
fn response_test_dispatch(
  name : String,
) -> (
  @sqlite.Database,
  NativeClientRunJournal,
  @host.ClientRequestIdentity,
  @effect.LogicalItemLocator,
  NativeClientEffectDispatchClaim,
) raise {
  response_test_dispatch_in(epoch_test_database(name))
}

///|
#cfg(target="native")
fn response_test_dispatch_in(
  database : @sqlite.Database,
) -> (
  @sqlite.Database,
  NativeClientRunJournal,
  @host.ClientRequestIdentity,
  @effect.LogicalItemLocator,
  NativeClientEffectDispatchClaim,
) raise {
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      standalone_journal_access(journal.database),
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("original response dispatch missing")
  }
  (database, journal, request, locator, dispatch)
}

///|
fn response_test_value() -> @journal.NativeEffectSavedResponse {
  {
    credential_use_cid: "sha256:" + "7".repeat(64),
    status_code: 409,
    // Original wire bytes include non-JSON bytes, both Unicode spellings and
    // distinct CR/LF/CRLF. No response projection or configuration codec owns
    // these values. Expected bytes are authored independently of storage.
    body: b"\x00\xffe\xcc\x81\xc3\xa9\rX\nY\r\nZ",
  }
}

///|
#cfg(target="native")
test "approved HTTP response borrows the original read snapshot without a second transaction" {
  let (database, journal, request, _, dispatch) = response_test_dispatch(
    "client-effect-response-read-snapshot",
  )
  defer database.close_checked().unwrap()
  let expected = response_test_value()
  journal.record_effect_row_response(dispatch, expected, 4096).unwrap()
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("original Run missing")
  }
  let calls : Array[String] = []
  let reads = journal_test_read_access(database, calls)
  (reads.transaction)(JournalReadBegin).unwrap()
  defer (reads.transaction)(JournalRollback).unwrap()
  let original = match
    journal.read_effect_row_response(
      dispatch,
      () => true,
      4096,
      reads=Some(reads),
    ) {
    Ok(Some(value)) => value
    Err(JournalStepFailed(SqlStep(@sqlite.BeginImmediate, _), _)) =>
      fail("response opened a nested BeginImmediate")
    _ => fail("original response was not readable inside the snapshot")
  }
  assert_eq(original.body, expected.body)
  assert_eq(original.credential_use_cid, expected.credential_use_cid)
  assert_eq(original.status_code, expected.status_code)
  let mut disclosure_checks = 0
  assert_true(
    journal.read_effect_row_response(
      dispatch,
      () => {
        disclosure_checks += 1
        disclosure_checks == 1
      },
      4096,
      reads=Some(reads),
    )
    is Err(AuthorizationDenied),
  )
  assert_eq(disclosure_checks, 2)
  assert_true(
    calls.any(call => {
      call.has_prefix("read-bounded:client_effect_response_bytes:")
    }),
  )
  assert_false(
    calls.any(call => call.has_prefix("read:client_effect_response_bytes:")),
  )
  assert_eq(
    calls.filter(call => {
      call == "read begin" ||
      call == "begin" ||
      call == "commit" ||
      call == "rollback"
    }),
    ["read begin"],
  )
  assert_eq(
    journal.retained(request, reads=Some(reads)).unwrap().unwrap().revision,
    before.revision,
  )
}

///|
#cfg(target="native")
test "approved HTTP reply pays its original Journal before staging any response rows" {
  let (database, journal, request, _, dispatch) = response_test_dispatch(
    "client-effect-response-operation-funding",
  )
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("original Run missing")
  }
  let standalone = standalone_journal_access(database)
  let mut writes = 0
  let mut reservations = 0
  let mut funds_response = false
  let mut allow_construction = false
  let response = response_test_value()
  let operations = {
    ..standalone,
    construction: OriginalConstruction((bytes, nodes, depth) => {
      funds_response = bytes >= response.body.length() && nodes > 0 && depth > 0
      reservations += 1
      if allow_construction {
        Ok(())
      } else {
        Err(@host.ClientJournalEncodingIssue::CapacityExceeded)
      }
    }),
    insert: (table, key, body) => {
      writes += 1
      (standalone.insert)(table, key, body)
    },
    compare_exchange: (table, key, revision, body) => {
      writes += 1
      (standalone.compare_exchange)(table, key, revision, body)
    },
  }
  let denied = journal.record_effect_row_response_with_operations(
    dispatch, response, 4096, operations,
  )
  assert_eq(writes, 0)
  assert_eq(reservations, 1)
  assert_true(funds_response)
  assert_true(denied is Err(CapacityExceeded))
  assert_true(
    journal.effect_row_response(dispatch, () => true, 4096) is Ok(None),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("original Run missing after the response allowance was refused")
  }
  assert_eq(after.revision, before.revision)
  allow_construction = true
  journal
  .record_effect_row_response_with_operations(
    dispatch, response, 4096, operations,
  )
  .unwrap()
  assert_true(writes > 0)
  assert_true(
    journal.effect_row_response(dispatch, () => true, 4096) is Ok(Some(saved)) &&
    saved.body == response.body &&
    saved.status_code == response.status_code &&
    saved.credential_use_cid == response.credential_use_cid,
  )
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native HTTP response does not read the unchanged Ledger companions after replacing its witness" {
  let database = epoch_test_database("effect-response-same-write-companions")
  defer database.close_checked().unwrap()
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let dispatches = [0, 1].map(index => {
    let (locator, key, basis) = effect_row_test_binding(
      request,
      row="row-" + index.to_string(),
    )
    guard journal.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
        standalone_journal_access(database),
      )
      is Ok(DispatchRecorded(dispatch)) else {
      fail("original dispatch missing")
    }
    dispatch
  })
  let calls : Array[String] = []
  let original = journal_test_operation_access(database, calls)
  // Use the installed Journal's invalidation rule with this SQLite fixture.
  let operations = {
    ..original,
    matches_row: (table, row) => {
      if table == "client_effect_custody" {
        calls.push("match:" + table + ":" + row.key)
      }
      (original.matches_row)(table, row)
    },
    compare_exchange: (table, key, revision, body) => {
      if @host.client_journal_snapshot_invalidation(Some(table))
        is @host.RunRows {
        journal.invalidate_operation_run()
      }
      (original.compare_exchange)(table, key, revision, body)
    },
  }
  let response = response_test_value()
  journal
  .record_effect_row_response_with_operations(
    dispatches[1],
    response,
    4096,
    operations,
  )
  .unwrap()
  // Only admission and the independent successor observation use SQLite.
  // The plan and the CAS both use the same admitted before-image.
  let custody = "client_effect_custody:" +
    @host.client_request_scope_cid(request)
  assert_eq(calls.filter(call => call.has_suffix(custody)), [
    "read-bounded:" + custody,
    "compare_exchange:" + custody,
    "read-bounded:" + custody,
  ])
  // The global and target heads coincide. No older companion is read
  // before the response, and none is reacquired after replacing custody.
  let last = dispatches[1].dispatching
  let slot = @host.client_effect_ledger_entry_key(
    @host.client_request_scope_cid(request),
    dispatches[1].checkpoint_cid,
    last.prior_entry_cid.unwrap(),
  )
  assert_eq(effect_ledger_test_reads(calls), [
    "read:" + effect_ledger_entry_table + ":" + slot,
  ])
  assert_true(
    journal.effect_row_response(dispatches[0], () => true, 4096) is Ok(None),
  )
  assert_true(
    journal.effect_row_response(dispatches[1], () => true, 4096)
    is Ok(Some(saved)) &&
    saved.body == response.body,
  )
}

///|
#cfg(target="native")
test "Native original Effect response preserves exact bytes and original attempt across reopen" {
  let name = "client-effect-response-reopen"
  let (database, journal, request, locator, dispatch) = response_test_dispatch(
    name,
  )
  let response = response_test_value()
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  assert_true(
    journal.effect_row_response(dispatch, () => true, 4096) is Ok(None),
  )
  let key = @host.client_request_scope_cid(request)
  let prior_witness = database.read("client_effect_custody", key).unwrap()
  journal.record_effect_row_response(dispatch, response, 4096).unwrap()
  let body_key = key + "/" + @sha.hex(response.body)
  let saved_body = database
    .read("client_effect_response_bytes", body_key)
    .unwrap()
  assert_eq(saved_body.body, response.body)
  assert_eq(saved_body.revision, 0L)
  assert_true(
    database.read("client_effect_response_bytes", dispatch.dispatching.cid)
    is Err(@sqlite.NotFound),
  )
  let saved_witness = database.read("client_effect_custody", key).unwrap()
  assert_eq(saved_witness.revision, prior_witness.revision + 1L)
  assert_eq(
    @utf8.decode(saved_witness.body),
    @utf8.decode(prior_witness.body) +
    "\nsha256:" +
    @sha.text_hex(
      "actql-effect-ledger-evidence/0.1\nresponse\n" +
      dispatch.dispatching.cid +
      "\n33dbd5bffad21c7ae85a45adda2f59ac44b63faa1b91eaa7359994c2dc7dc82f",
    ).unwrap(),
  )
  guard journal.lookup(request, true) is Ok(Retained(saved)) else {
    fail("Run missing")
  }
  assert_eq(saved.revision, before.revision + 1L)
  assert_eq(
    saved.checkpoint.unwrap().effect_ledger.map(
      @effect.effect_ledger_entry_wire,
    ),
    before.checkpoint.unwrap().effect_ledger.map(
      @effect.effect_ledger_entry_wire,
    ),
  )
  journal.record_effect_row_response(dispatch, response, 4096).unwrap()
  guard journal.lookup(request, true) is Ok(Retained(repeated)) else {
    fail("Run missing")
  }
  assert_eq(repeated.revision, saved.revision)
  let stored = journal
    .effect_row_response(dispatch, () => true, 4096)
    .unwrap()
    .unwrap()
  assert_eq(stored.body, b"\x00\xffe\xcc\x81\xc3\xa9\rX\nY\r\nZ")
  assert_eq(stored.status_code, 409)
  database.close_checked().unwrap()
  let reopened = epoch_test_database(name)
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  let cold_witness = reopened.read("client_effect_custody", key).unwrap()
  assert_eq(cold_witness.revision, saved_witness.revision)
  assert_eq(cold_witness.body, saved_witness.body)
  assert_true(
    journal.effect_row_response(dispatch, () => true, 4096)
    is Err(Checkpoint(InvalidMaterial)),
  )
  let original = journal
    .restore_effect_row_observation(request, locator, () => true)
    .unwrap()
    .unwrap()
  let restored = journal
    .effect_row_response(original, () => true, 4096)
    .unwrap()
    .unwrap()
  assert_eq(restored.body, response.body)
  assert_eq(restored.credential_use_cid, response.credential_use_cid)
  assert_eq(original.dispatching.cid, dispatch.dispatching.cid)
  assert_eq(original.dispatching.attempt_sequence, 1L)
  assert_false(journal.claim_physical_start(request, true).unwrap())
  reopened.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native saved response does not settle unknown or bypass cancellation and current disclosure" {
  let (database, journal, request, locator, dispatch) = response_test_dispatch(
    "client-effect-response-unknown",
  )
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  journal.accept_fixture_cancellation(before)
  let unknown = journal
    .record_effect_row_unknown_with_operations(
      dispatch,
      standalone_journal_access(database),
    )
    .unwrap()
  journal
  .record_effect_row_response(dispatch, response_test_value(), 4096)
  .unwrap()
  guard journal.lookup(request, true) is Ok(Retained(after)) &&
    after.checkpoint is Some(checkpoint) &&
    effect_ledger_head(
      checkpoint.effect_ledger,
      @effect.logical_item_locator_cid(locator),
    )
    is Some(head) else {
    fail("unknown missing")
  }
  assert_eq(head.cid, unknown.cid)
  assert_eq(@effect.effect_ledger_entry_state_code(head), 5)
  assert_true(
    journal.effect_row_response(dispatch, () => false, 4096)
    is Err(AuthorizationDenied),
  )
  let reads = Ref(0)
  assert_true(
    journal.effect_row_response(
      dispatch,
      () => {
        reads.val += 1
        reads.val < 2
      },
      4096,
    )
    is Err(AuthorizationDenied),
  )
  assert_eq(reads.val, 2)
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("Run missing")
  }
  assert_true(after.cancellation_requested())
  assert_eq(after.checkpoint.unwrap().effect_ledger.length(), 3)
  assert_true(
    journal.effect_row_response(dispatch, () => true, 4096) is Ok(Some(_)),
  )
  guard journal.lookup(request, true) is Ok(Retained(after_read)) else {
    fail("Run missing")
  }
  assert_eq(after_read.revision, after.revision)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native response commit loss retains original dispatch and is resolved without resend" {
  for reply_lost in [false, true] {
    let name = "client-effect-response-commit-" + reply_lost.to_string()
    let (database, journal, request, locator, dispatch) = response_test_dispatch(
      name,
    )
    let response = response_test_value()
    if reply_lost {
      client_test_fail_commit_reply(database, 1)
    } else {
      client_test_fail_commit(database, 1)
    }
    assert_true(
      journal.record_effect_row_response(dispatch, response, 4096)
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    assert_true(
      journal.effect_row_response(dispatch, () => true, 4096) is Err(Fenced),
    )
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()
    let reopened = epoch_test_database(name)
    let journal = open_native_client_run_journal(reopened, 8).unwrap()
    let original = journal
      .restore_effect_row_observation(request, locator, () => true)
      .unwrap()
      .unwrap()
    let saved = journal.effect_row_response(original, () => true, 4096).unwrap()
    assert_eq(saved is Some(_), reply_lost)
    assert_eq(original.dispatching.cid, dispatch.dispatching.cid)
    journal.record_effect_row_response(original, response, 4096).unwrap()
    let claimant = effect_row_test_claim(
      journal,
      request,
      claimant="host-second",
      at=1100L,
    )
    let (_, key, basis) = effect_row_test_binding(request)
    assert_true(
      journal.record_effect_row_dispatch_with_operations(
        claimant,
        locator,
        key,
        basis,
        () => true,
        () => 1101L,
        standalone_journal_access(journal.database),
      )
      is Ok(OriginalRowRetained(_)),
    )
    reopened.close_checked().unwrap()
  }
}

///|
#cfg(target="native")
test "approved HTTP response confirms a lost Write reply on the original fenced Journal" {
  let top = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_root(top).unwrap()
  defer parent.close().unwrap()
  for committed in [false, true] {
    let name = "approved-reply-fenced-" + committed.to_string()
    parent.create_directory(name).unwrap() |> ignore
    let root = parent.open_child(name).unwrap()
    let result_root = root.create_directory("results").unwrap()
    let journal_name = @host.client_local_journal_database_filename()
    let generation = root
      .create_writer("journal-stage", 0L)
      .unwrap()
      .seal(journal_name)
      .unwrap()
    let database = @local_journal.open_host_journal(
      top + "/" + name + "/" + journal_name,
      true,
      65536L,
    ).unwrap()
    initialize_test_pinned_journal_catalog(database)
    let (_, journal, _, _, dispatch) = response_test_dispatch_in(database)
    let store = @publication_store.open_original_local_store_with_custody(
      @publication_store.CombinedJournal(
        (
          database,
          root,
          { device: generation.device, inode: generation.inode, },
          @host.ClientPublicationClockConfirmation::new(),
        ),
      ),
      None,
      top + "/" + name + "/results",
      "sha256:" + "5".repeat(64),
      4096L,
      8L,
      65536L,
      root_ownership=Some(result_root),
    ).unwrap()
    let standalone = standalone_journal_access(database)
    let operations = {
      ..standalone,
      reads: {
        ..standalone.reads,
        transaction: step => {
          if step is JournalCommit {
            if committed {
              step.observe(database).unwrap()
            } else {
              database.rollback().unwrap()
            }
            Err(ScopeStep(@sqlite.Commit, OriginalResourceScopePending, None))
          } else {
            step.observe(database)
          }
        },
      },
    }
    let mut staged = None
    let refused = journal
      .record_effect_row_response_with_operations(
        dispatch,
        response_test_value(),
        4096,
        operations,
        retain_staged=plan => staged = Some(plan),
      )
      .map_err(issue => HostAttestationJournal(issue))
    assert_true(
      refused
      is Err(
        HostAttestationJournal(
          JournalStepFailed(ScopeStep(@sqlite.Commit, _, _), None),
        ),
      ),
    )
    assert_true(staged is Some(_))
    let (_, before_lookup) = database.read_data_version().unwrap()
    let observed = confirm_native_effect_response_commit(
      store, database, refused, staged,
    )
    assert_eq(observed is Ok(_), committed)
    let (_, after_lookup) = database.read_data_version().unwrap()
    assert_eq(after_lookup, before_lookup)
    assert_true(database.original_transaction_fenced())
    assert_true(store.close(recover_private_results=false).unwrap())
    database.close_checked().unwrap()
    root.close().unwrap()
  }
}

///|
#cfg(target="native")
test "Native response refuses changed values foreign handles and bounded storage before committing" {
  let (database, journal, request, _, dispatch) = response_test_dispatch(
    "client-effect-response-refusals",
  )
  let response = response_test_value()
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  assert_true(
    journal.record_effect_row_response(dispatch, response, 1)
    is Err(Physical(@sqlite.BodyTooLarge)),
  )
  assert_true(
    journal.record_effect_row_response(
      dispatch,
      { ..response, status_code: 99, },
      4096,
    )
    is Err(Checkpoint(InvalidMaterial)),
  )
  assert_true(
    journal.record_effect_row_response(
      dispatch,
      { ..response, credential_use_cid: "invalid", },
      4096,
    )
    is Err(Checkpoint(InvalidMaterial)),
  )
  assert_true(
    journal.record_effect_row_response(
      dispatch,
      { ..response, body: Bytes::make(65537, 0), },
      1048576,
    )
    is Err(Physical(@sqlite.BodyTooLarge)),
  )
  assert_true(
    journal.effect_row_response(dispatch, () => true, 4096) is Ok(None),
  )
  guard journal.lookup(request, true) is Ok(Retained(after)) else {
    fail("Run missing")
  }
  assert_eq(after.revision, before.revision)
  journal.record_effect_row_response(dispatch, response, 4096).unwrap()
  for
    changed in [
      { ..response, body: b"changed", },
      { ..response, status_code: 200, },
      { ..response, credential_use_cid: "sha256:" + "8".repeat(64), },
    ] {
    assert_true(
      journal.record_effect_row_response(dispatch, changed, 4096)
      is Err(Checkpoint(InvalidMaterial)),
    )
  }
  let foreign = open_native_client_run_journal(database, 8).unwrap()
  assert_true(
    foreign.record_effect_row_response(dispatch, response, 4096)
    is Err(Checkpoint(InvalidMaterial)),
  )
  assert_true(
    journal.effect_row_response(dispatch, () => true, 1)
    is Err(Physical(@sqlite.BodyTooLarge)),
  )
  assert_eq(
    journal.effect_row_response(dispatch, () => true, 4096).unwrap().unwrap().body,
    response.body,
  )
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Native original response witness rejects missing pairs and tampered raw custody" {
  for loss in ["meta", "bytes", "both", "tamper"] {
    let name = "client-effect-response-loss-" + loss
    let (database, journal, request, _, dispatch) = response_test_dispatch(name)
    journal
    .record_effect_row_response(dispatch, response_test_value(), 4096)
    .unwrap()
    let cid = dispatch.dispatching.cid
    let body_key = @host.client_request_scope_cid(request) +
      "/" +
      @sha.hex(response_test_value().body)
    if loss == "tamper" {
      database
      .compare_exchange(
        "client_effect_response_bytes", body_key, 0L, b"altered",
      )
      .unwrap()
      |> ignore
    } else {
      for
        (table, row_key) in [
          ("client_effect_response_meta", cid),
          ("client_effect_response_bytes", body_key),
        ] {
        if loss != "both" && table != "client_effect_response_" + loss {
          continue
        }
        let ns = @utf8.encode(table)
        let key = @utf8.encode(row_key)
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
    }
    assert_true(
      journal.effect_row_response(dispatch, () => true, 4096)
      is Err(CustodyLost),
    )
    let corrupt_meta = database.read("client_effect_response_meta", cid)
    let corrupt_bytes = database.read("client_effect_response_bytes", body_key)
    database.close_checked().unwrap()
    let reopened = epoch_test_database(name)
    assert_true(open_native_client_run_journal(reopened, 8) is Ok(_))
    assert_true(run_journal_custody(reopened, 8) is Err(CustodyLost))
    for
      (table, row_key, before) in [
        ("client_effect_response_meta", cid, corrupt_meta),
        ("client_effect_response_bytes", body_key, corrupt_bytes),
      ] {
      match (before, reopened.read(table, row_key)) {
        (Ok(before), Ok(after)) => {
          assert_eq(after.body, before.body)
          assert_eq(after.revision, before.revision)
        }
        (Err(@sqlite.NotFound), Err(@sqlite.NotFound)) => ()
        _ => fail("integrity inspection changed the original response custody")
      }
    }
    reopened.close_checked().unwrap()
  }
}

///|
test "Native response custody rejects unattached rows and cannot bootstrap over them" {
  let database = epoch_test_database("client-effect-response-orphan")
  initialize_native_client_run_journal(database).unwrap()
  let body = response_test_value()
  let metadata = @journal.effect_response_record_metadata(body, 4096L).unwrap()
  let cid = "sha256:" + "9".repeat(64)
  database.insert("client_effect_response_meta", cid, metadata).unwrap()
  |> ignore
  database.insert("client_effect_response_bytes", cid, body.body).unwrap()
  |> ignore
  let journal = open_native_client_run_journal(database, 8).unwrap()
  assert_true(run_journal_custody(database, 8) is Err(CustodyLost))
  let saved_meta = database.read("client_effect_response_meta", cid).unwrap()
  let saved_bytes = database.read("client_effect_response_bytes", cid).unwrap()
  assert_eq(saved_meta.body, metadata)
  assert_eq(saved_meta.revision, 0L)
  assert_eq(saved_bytes.body, body.body)
  assert_eq(saved_bytes.revision, 0L)
  assert_true(
    journal.transaction(() => reject_nonempty_test_journal(database))
    is Err(CustodyLost),
  )
  let after_meta = database.read("client_effect_response_meta", cid).unwrap()
  let after_bytes = database.read("client_effect_response_bytes", cid).unwrap()
  assert_eq(after_meta.body, saved_meta.body)
  assert_eq(after_meta.revision, saved_meta.revision)
  assert_eq(after_bytes.body, saved_bytes.body)
  assert_eq(after_bytes.revision, saved_bytes.revision)
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
async test "approved Effect reuses its original HTTP observation across reopen without a second send" {
  for
    (
      name,
      receives_response,
      refuse_observation,
      oversized_reply,
      proven_unsent,
      expected_head,
    ) in [
      ("client-approved-effect-http-reply", true, false, false, false, 1),
      ("client-approved-effect-http-lost-reply", false, false, false, false, 5),
      (
        "client-approved-effect-http-observation-refused", false, true, false, false,
        1,
      ),
      (
        "client-approved-effect-http-oversized-reply", true, false, true, false,
        5,
      ),
      (
        "client-approved-effect-http-proven-unsent", false, false, false, true, 1,
      ),
    ] {
    let database = epoch_test_database(name)
    let (journal, request, _) = resume_test_approved(database)
    let claimant = effect_row_test_claim(journal, request)
    let (locator, key, basis) = effect_row_test_binding(request)
    let acquire = () => {
      journal.record_effect_row_dispatch_with_operations(
        claimant,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
        standalone_journal_access(database),
      )
    }
    let count = Ref(0)
    let observed_dispatch : Ref[String?] = Ref(None)
    let response = response_test_value()
    let mut observation_writes = 0
    let mut provider_sends = 0
    let retain_observation = (write : NativeEffectHttpObservationWrite) => {
      observation_writes += 1
      if refuse_observation {
        return Err(CapacityExceeded)
      }
      write(journal, standalone_journal_access(database), _ => ())
    }
    let send : @host.ClientEffectHttpSend[String] = dispatch => {
      count.val += 1
      // A fresh Journal transaction is possible while the physical request is
      // being executed. It must be able to observe the acknowledged dispatch.
      if journal.lookup(request, true) is Ok(Retained(original)) &&
        original.checkpoint is Some(checkpoint) &&
        effect_ledger_head(
          checkpoint.effect_ledger,
          @effect.logical_item_locator_cid(locator),
        )
        is Some(entry) &&
        entry.state is @effect.Dispatching &&
        dispatch.cid == entry.cid {
        observed_dispatch.val = Some(entry.cid)
      }
      if proven_unsent {
        return Err(@effect.DefinitelyNotSent("request refused before send"))
      }
      provider_sends += 1
      if receives_response {
        Ok({
          use_cid: response.credential_use_cid,
          response: {
            accepted: false,
            status: response.status_code,
            headers: [],
            body: response.body,
          },
        })
      } else {
        Err(@effect.PossiblySent("lost HTTP reply"))
      }
    }
    let first = run_native_effect_http_with_journal(
      acquire,
      send,
      if oversized_reply {
        response.body.length() - 1
      } else {
        4096
      },
      issue => issue,
      retain_observation=Some(retain_observation),
    )
    if refuse_observation {
      assert_true(first is Err(CapacityExceeded))
    } else if oversized_reply {
      assert_true(
        first
        is Ok(
          @effect.Acquired(EffectHttpUncertain(@connector_io.BodyByteLimit)),
        ),
      )
    } else if proven_unsent {
      assert_true(
        first
        is Ok(
          @effect.Acquired(
            EffectHttpProvenUnsent("request refused before send"),
          ),
        ),
      )
    } else if receives_response {
      guard first is Ok(@effect.Acquired(EffectHttpResponseSaved(dispatch))) else {
        fail("the saved response must return its original dispatch")
      }
      assert_true(physical_equal(dispatch.journal, journal))
      assert_eq(Some(dispatch.dispatching.cid), observed_dispatch.val)
      let original = journal.effect_row_response(dispatch, () => true, 4096)
      guard original is Ok(Some(saved)) else {
        fail(
          "the saved response must be readable through its original dispatch",
        )
      }
      assert_eq(saved.credential_use_cid, response.credential_use_cid)
      assert_eq(saved.status_code, response.status_code)
      assert_eq(saved.body, response.body)
    } else {
      assert_true(
        first
        is Ok(
          @effect.Acquired(
            EffectHttpUncertain(@connector_io.BodyTransport("lost HTTP reply")),
          ),
        ),
      )
    }
    let cid = observed_dispatch.val.unwrap()
    assert_eq(count.val, 1)
    assert_true(
      run_native_effect_http_with_journal(
        acquire,
        send,
        4096,
        issue => issue,
        retain_observation=Some(retain_observation),
      ).unwrap()
      is @effect.Retained(_),
    )
    assert_eq(count.val, 1)
    assert_eq(observation_writes, if proven_unsent { 0 } else { 1 })
    assert_eq(provider_sends, if proven_unsent { 0 } else { 1 })
    database.close_checked().unwrap()

    let reopened = epoch_test_database(name)
    let cold = open_native_client_run_journal(reopened, 8).unwrap()
    if proven_unsent {
      guard cold.lookup(request, true) is Ok(Retained(record)) else {
        fail("original Run missing after reopening")
      }
      assert_eq(
        native_client_run_checkpoint_state(record).unwrap().status,
        @publication.Resuming,
      )
      let checkpoint = record.checkpoint.unwrap()
      let stored = effect_ledger_head(
        checkpoint.effect_ledger,
        @effect.logical_item_locator_cid(locator),
      ).unwrap()
      assert_eq(stored.cid, cid)
      assert_true(
        @effect.effect_row_recovery_action_for_entry(
          locator,
          stored.intent_fingerprint_cid,
          key,
          stored.canonical_request_cid,
          Some(stored),
          false,
        )
        is @effect.ReconcilePossibleDispatch,
      )
    }
    let second = effect_row_test_claim(
      cold,
      request,
      claimant="host-second",
      at=1100L,
    )
    let acquire_again = () => {
      cold.record_effect_row_dispatch_with_operations(
        second,
        locator,
        key,
        basis,
        () => true,
        () => 1101L,
        standalone_journal_access(reopened),
      )
    }
    guard run_native_effect_http_with_journal(acquire_again, send, 4096, issue =>
        issue).unwrap()
      is @effect.Retained(Some(retained)) else {
      fail("Effect recovery did not retain the original attempt")
    }
    assert_eq(count.val, 1)
    assert_eq(provider_sends, if proven_unsent { 0 } else { 1 })
    assert_eq(retained.attempt_sequence, 1L)
    assert_eq(@effect.effect_ledger_entry_state_code(retained), expected_head)
    let original = cold
      .restore_effect_row_observation(request, locator, () => true)
      .unwrap()
      .unwrap()
    assert_eq(original.dispatching.cid, cid)
    let saved = cold.effect_row_response(original, () => true, 4096).unwrap()
    if receives_response && !oversized_reply {
      assert_true(
        saved is Some(value) &&
        value.body == response.body &&
        value.status_code == response.status_code &&
        value.credential_use_cid == response.credential_use_cid,
      )
    } else {
      assert_true(saved is None)
    }
    reopened.close_checked().unwrap()
  }
}

///|
#cfg(target="native")
async test "approved Effect does not send when returning the dispatch read fails" {
  let database = epoch_test_database("client-approved-effect-http-read-return")
  let (journal, request, _) = resume_test_approved(database)
  let claimant = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  let mut attempts = 0
  let mut sends = 0
  fn acquire() {
    attempts += 1
    journal.record_effect_row_dispatch_with_operations(
      claimant,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      standalone_journal_access(database),
    )
  }
  fn after_failed_return() -> Result[
    NativeClientEffectRowDispatchAction,
    NativeLocalInitialHostAttestationIssue,
  ] {
    acquire()
    .map_err(issue => HostAttestationJournal(issue))
    .bind(action => {
      guard action is DispatchRecorded(_) else {
        return Err(HostAttestationUnavailable)
      }
      Err(HostAttestationOriginal(OriginalResourceScopePending))
    })
  }
  let send : @host.ClientEffectHttpSend[Unit] = _ => {
    sends += 1
    Err(@effect.PossiblySent(()))
  }
  assert_true(
    run_native_effect_http_with_journal(after_failed_return, send, 4096, issue => {
      HostAttestationJournal(issue)
    })
    is Err(HostAttestationOriginal(OriginalResourceScopePending)),
  )
  assert_eq(attempts, 1)
  assert_eq(sends, 0)
  assert_true(
    run_native_effect_http_with_journal(acquire, send, 4096, issue => issue)
    is Ok(@effect.Retained(Some(entry))) &&
    entry.state is @effect.Dispatching,
  )
  assert_eq(attempts, 2)
  assert_eq(sends, 0)
  database.close_checked().unwrap()
}
