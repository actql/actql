///|
fn memory_backend(ack~ : () -> Bool = () => true) -> @journal.Backend {
  @journal.Registry::new([registration(acknowledge_commit=ack)])
  .unwrap()
  .select({ control: "memory", run: "memory", })
  .unwrap()
}

///|
fn opened_memory() -> (
  @journal.Registration,
  @sqlite.NativeLocalJournalConnection,
) {
  let backend = registration()
  let (connection, _) = (backend.connect)("original", Fresh, None).unwrap()
  (connection.transaction_step)(BeginImmediate).result.unwrap()
  (connection.catalog_initialize)().unwrap()
  (connection.transaction_step)(Commit).result.unwrap()
  (backend, connection)
}

///|
test "memory adoption cannot initialize a missing or foreign original" {
  let backend = memory_backend()
  assert_true(backend.open("root", false, 65536L) is Err(NotFound))
  assert_true(backend.reopen_for_adoption("root", 65536L) is Err(NotFound))
  assert_true(
    backend.open("root", true, 65536L, max_database_bytes=17L)
    is Err(UnsupportedTarget),
  )
  let first = backend.open("root", true, 65536L).unwrap()
  assert_true(first.journal_durability() is Volatile)
  first.begin_immediate().unwrap()
  first.initialize_local_journal_catalog().unwrap()
  first.rollback().unwrap()
  first.close_checked().unwrap()
  assert_true(backend.open("root", true, 65536L) is Err(Collision))
  assert_true(backend.open("root", false, 65536L) is Err(NotFound))
  let (retry, fresh) = backend.reopen_for_adoption("root", 65536L).unwrap()
  assert_true(fresh)
  retry.begin_immediate().unwrap()
  retry.initialize_local_journal_catalog().unwrap()
  retry.commit_journal_write().unwrap()
  retry.close_checked().unwrap()
  let (existing, fresh) = backend.reopen_for_adoption("root", 65536L).unwrap()
  assert_false(fresh)
  assert_true(existing.journal_durability() is Volatile)
  existing.begin_deferred().unwrap()
  assert_eq(existing.read_local_journal_catalog().unwrap(), 0L)
  existing.commit().unwrap()
  existing.close_checked().unwrap()
  assert_true(existing.begin_deferred() is Err(DatabaseClosed))
  assert_true(memory_backend().open("root", false, 65536L) is Err(NotFound))
}

///|
test "one memory Write owns changed rows and its reader retains the prior snapshot" {
  let (backend, writer) = opened_memory()
  let (reader, _) = (backend.connect)("original", Existing, None).unwrap()
  let target : @host.ClientJournalPhysicalKey = {
    namespace_name: "rows",
    key: "shared",
  }
  (writer.transaction_step)(BeginImmediate).result.unwrap()
  assert_eq(
    (writer.mutate_record)(InsertRecord, target, b"old", 3L).unwrap(),
    0L,
  )
  assert_true(
    (reader.transaction_step)(BeginImmediate).result is Err({ cause: Busy, .. }),
  )
  (reader.transaction_step)(BeginDeferred).result.unwrap()
  let before = (reader.data_version)().unwrap()
  assert_true((reader.read_row)(ReadKey(target), 3L, false) is Ok(None))
  assert_true(
    (reader.mutate_record)(InsertRecord, target, b"bad", 3L) is Err(_),
  )
  (writer.transaction_step)(Commit).result.unwrap()
  assert_true((reader.read_row)(ReadKey(target), 3L, false) is Ok(None))
  assert_eq((reader.data_version)().unwrap(), before)
  (reader.transaction_step)(Commit).result.unwrap()
  (reader.transaction_step)(BeginDeferred).result.unwrap()
  assert_true((reader.data_version)().unwrap() != before)
  let row = (reader.read_row)(ReadKey(target), 3L, false).unwrap().unwrap()
  assert_eq((row.revision, row.body), (0L, b"old"))
  (reader.transaction_step)(Commit).result.unwrap()
  (writer.transaction_step)(BeginImmediate).result.unwrap()
  let original : @host.ClientJournalPhysicalExactRow = {
    namespace_name: "rows",
    row,
  }
  let change : @host.ClientJournalPhysicalExactReplacement = {
    original,
    body: b"new",
    revision: 9L,
  }
  assert_true(
    (writer.replace_exact_record)(
      { ..change, original: { ..original, row: { ..row, body: b"bad", }, }, },
      3L,
    )
    is Err(Collision),
  )
  (writer.replace_exact_record)(change, 3L).unwrap()
  assert_true(
    (writer.mutate_record)(ReplaceRecord(0L), target, b"bad", 3L)
    is Err(Collision),
  )
  assert_true(
    (writer.mutate_record)(RemoveRecord(9L), target, b"bad", 3L)
    is Err(Collision),
  )
  assert_true((writer.close)() is Err(Busy))
  (writer.transaction_step)(Rollback).result.unwrap()
  assert_true((writer.match_exact_rows)([original]).unwrap())
  (writer.close)().unwrap()
  assert_true(
    (writer.read_row)(ReadKey(target), 3L, false) is Err(DatabaseClosed),
  )
  (reader.close)().unwrap()
}

///|
test "lost memory COMMIT fences the original and exposes only its stored successor" {
  let commits = Ref(0)
  let backend = memory_backend(ack=() => {
    commits.val += 1
    commits.val != 2
  })
  let db = backend.open("original", true, 65536L).unwrap()
  let write = db.enter_store_operation(None).unwrap()
  db.begin_immediate().unwrap()
  db.initialize_local_journal_catalog().unwrap()
  write.insert("ledger", "run/a", b"old").unwrap() |> ignore
  db.commit_journal_write().unwrap()
  db.begin_immediate().unwrap()
  assert_eq(
    write.compare_exchange("ledger", "run/a", 0L, b"applied").unwrap(),
    1L,
  )
  assert_true(db.commit_journal_write() is Err({ outcome: CommitUnknown, .. }))
  assert_true(db.transaction_fenced())
  assert_true(db.begin_immediate() is Err(_))
  db.close_checked().unwrap()
  let reopened = backend.open("original", false, 65536L).unwrap()
  reopened.begin_deferred().unwrap()
  let saved = reopened.read_with_body_limit("ledger", "run/a", 7L).unwrap()
  assert_eq((saved.revision, saved.body), (1L, b"applied"))
  assert_true(
    reopened.read_with_body_limit("ledger", "run/b", 7L) is Err(NotFound),
  )
  reopened.commit().unwrap()
  reopened.close_checked().unwrap()
  assert_eq(commits.val, 2)
}

///|
test "memory refuses malformed request scopes and crossed Sample references before indexing" {
  let (_, db) = opened_memory()
  let scope = "sha256:" + "1".repeat(64)
  let reference = "sha256:" + "2".repeat(64)
  let definition = "sha256:" + "3".repeat(64)
  let body = @host.encode_client_relation_sample_adoption(
    {
      run_definition_cid: definition,
      sample_ref_cid: reference,
      output_port_id: definition,
      source_generation_cid: definition,
      original_capture_cid: definition,
      emission_provenance_cid: definition,
      expires_at: 1L,
      journal_receipt_ordinal: 1L,
      run_receipt_ordinal: 1L,
    },
    b"receipt",
    None,
  ).unwrap()
  (db.transaction_step)(BeginImmediate).result.unwrap()
  for
    key in [
      reference,
      "sha256:" + "g".repeat(64) + "/" + reference,
      scope + "/" + definition,
      scope + "//" + reference,
    ] {
    let target : @host.ClientJournalPhysicalKey = {
      namespace_name: @host.CLIENT_RELATION_SAMPLE_ADOPTIONS,
      key,
    }
    assert_true(
      (db.mutate_record)(InsertRecord, target, body, body.length().to_int64())
      is Err(Collision),
    )
    assert_true((db.observe_header)(ReadKey(target)).unwrap() is None)
  }
  assert_eq((db.sample_append_position)(scope, definition).unwrap(), (0L, 0L))
  (db.transaction_step)(Rollback).result.unwrap()
  (db.close)().unwrap()
}

///|
test "memory reservation ranges follow UTF-8 order and exclude the upper key" {
  for order in [["d", "b", "a"], ["a", "b", "d"]] {
    let (_, connection) = opened_memory()
    let contains = connection.has_reservation_in_range
    assert_false(contains("held", "", "z").unwrap())
    (connection.transaction_step)(BeginImmediate).result.unwrap()
    let value = capacity((2L, 1L))
    let maximum = capacity((20L, 10L))
    fn reserve(namespace_name : String, key : String) -> Unit raise {
      assert_true(
        (connection.reserve_capacity)({ namespace_name, key, }, value, maximum).unwrap(),
      )
    }
    for key in order {
      reserve("held", key)
    }
    reserve("held-other", "c")
    reserve("held", "\u{10000}")
    assert_true(contains("held", "b", "c").unwrap())
    assert_true(contains("held", "aa", "c").unwrap())
    assert_false(contains("held", "c", "d").unwrap())
    assert_true(contains("held-other", "c", "d").unwrap())
    assert_false(contains("held", "b", "b").unwrap())
    assert_false(contains("held", "d", "a").unwrap())
    assert_false(contains("held", "\u{e000}", "\u{10000}").unwrap())
    assert_true(contains("held", "\u{e000}", "\u{10001}").unwrap())
    (connection.transaction_step)(Commit).result.unwrap()
    (connection.close)().unwrap()
  }
}

///|
test "memory range keeps the original reservation across growth, rollback and release" {
  let (backend, writer) = opened_memory()
  let (reader, _) = (backend.connect)("original", Existing, None).unwrap()
  let key : @host.ClientJournalPhysicalKey = {
    namespace_name: "held",
    key: "b",
  }
  let initial = capacity((4L, 1L))
  let maximum = capacity((12L, 3L))
  (writer.transaction_step)(BeginImmediate).result.unwrap()
  assert_true((writer.reserve_capacity)(key, initial, maximum).unwrap())
  (writer.transaction_step)(Commit).result.unwrap()
  (reader.transaction_step)(BeginDeferred).result.unwrap()
  (writer.transaction_step)(BeginImmediate).result.unwrap()
  (writer.grow_capacity)(SharedNamespace, key, initial, initial, maximum).unwrap()
  assert_eq(amount((writer.read_capacity)(key).unwrap().unwrap()), (8L, 2L))
  assert_true((writer.release_capacity)(key, initial) is Err(Collision))
  assert_true((writer.has_reservation_in_range)("held", "b", "c").unwrap())
  (writer.transaction_step)(Rollback).result.unwrap()
  (writer.transaction_step)(BeginImmediate).result.unwrap()
  assert_false((writer.reserve_capacity)(key, initial, maximum).unwrap())
  assert_true((writer.release_capacity)(key, initial).unwrap())
  (writer.transaction_step)(Commit).result.unwrap()
  assert_false((writer.has_reservation_in_range)("held", "b", "c").unwrap())
  assert_true((reader.has_reservation_in_range)("held", "b", "c").unwrap())
  assert_eq(amount((reader.read_capacity)(key).unwrap().unwrap()), (4L, 1L))
  (reader.transaction_step)(Commit).result.unwrap()
  assert_false((reader.has_reservation_in_range)("held", "b", "c").unwrap())
  (reader.close)().unwrap()
  (writer.close)().unwrap()
}
