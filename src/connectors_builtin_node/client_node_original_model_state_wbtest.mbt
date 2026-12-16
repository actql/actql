///|
fn bind_test_original_model_state_files(
  journal : @node_journal.Journal,
  root : String,
  max_wire_bytes : Int64,
  max_entries : Int64,
) -> Result[ClientNodeModelEvidenceFiles, @node_journal.HostError] {
  client_bind_node_original_model_state_files(
    client_prepare_node_original_model_recovery_files(journal, root),
    max_wire_bytes,
    max_entries,
  )
}

///|
#external
priv type OriginalModelStateTestDatabase

///|
extern "js" fn open_original_model_state_test_database(
  root : String,
  run : String,
  body : Bytes,
) -> OriginalModelStateTestDatabase =
  #|(root, run, body) => {
  #|  const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|  const db = new DatabaseSync(process.getBuiltinModule('node:path').join(root, 'client.sqlite3'));
  #|  db.exec(`CREATE TABLE actql_records (namespace TEXT, record_key TEXT, revision INTEGER, body BLOB, PRIMARY KEY (namespace, record_key)) STRICT;
  #|    CREATE TABLE actql_capacity (namespace TEXT, reservation_key TEXT, bytes INTEGER, objects INTEGER, PRIMARY KEY(namespace, reservation_key)) STRICT;
  #|    CREATE TABLE usage (namespace TEXT PRIMARY KEY, bytes INTEGER, objects INTEGER, reservations INTEGER CHECK (reservations > 0)) STRICT;
  #|    CREATE INDEX actql_captured_content_pending ON actql_records(record_key) WHERE namespace = 'captured_content' AND revision = 0;
  #|    CREATE INDEX actql_effect_source_holding_pending ON actql_records(record_key) WHERE namespace = 'effect_source_custody' AND revision = 0 AND length(CAST(record_key AS BLOB)) = 71;
  #|    CREATE TABLE totals (reservations INTEGER) STRICT;
  #|    INSERT INTO totals VALUES (0);`);
  #|  db.prepare("INSERT INTO actql_records VALUES ('client_runs', ?, 0, ?)").run(run, body);
  #|  return db;
  #|}

///|
extern "js" fn reopen_original_model_state_test_database(
  root : String,
) -> OriginalModelStateTestDatabase =
  #|root => new (process.getBuiltinModule('node:sqlite').DatabaseSync)(
  #|  process.getBuiltinModule('node:path').join(root, 'client.sqlite3'))

///|
extern "js" fn original_model_state_sqlite_database(
  database : OriginalModelStateTestDatabase,
) -> @node_sqlite.SqliteDatabase = "db => db"

///|
extern "js" fn close_original_model_state_test_database(
  database : OriginalModelStateTestDatabase,
) -> Unit = "db => db.close()"

///|
fn bind_original_model_state_test_points(
  database : OriginalModelStateTestDatabase,
) -> @node_sqlite.SqlitePointBindings {
  @node_sqlite.client_bind_node_sqlite_record_points(
    original_model_state_sqlite_database(database),
  )
}

///|
extern "js" fn add_original_model_state_test_row(
  database : OriginalModelStateTestDatabase,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> Unit =
  #|(db, namespace, key, body) => { db.prepare('INSERT INTO actql_records VALUES (?, ?, 0, ?)').run(namespace, key, body); }

///|
extern "js" fn replace_original_model_state_test_row(
  database : OriginalModelStateTestDatabase,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Unit =
  #|(db, namespace, key, revision, body) => { db.prepare('UPDATE actql_records SET revision=?, body=? WHERE namespace=? AND record_key=?').run(revision, body, namespace, key); }

///|
extern "js" fn advance_original_model_state_test_revision(
  database : OriginalModelStateTestDatabase,
  namespace_name : String,
  key : String,
) -> Unit =
  #|(db, namespace, key) => { db.prepare('UPDATE actql_records SET revision=revision+1 WHERE namespace=? AND record_key=?').run(namespace, key); }

///|
extern "js" fn observe_original_model_state_test_reads(
  database : OriginalModelStateTestDatabase,
  key : String,
) -> () -> Int32 =
  #|(db, key) => {
  #|  const prepare = db.prepare.bind(db);
  #|  let observed = 0;
  #|  db.prepare = sql => {
  #|    const statement = prepare(sql);
  #|    if (sql.includes('FROM actql_records') || sql.includes('FROM main.actql_records')) {
  #|      const get = statement.get.bind(statement);
  #|      statement.get = (...args) => { if (args[1] === key) observed++; return get(...args); };
  #|    }
  #|    return statement;
  #|  };
  #|  return () => observed;
  #|}

///|
test "Model cut Write checks that an unentered slot or unsettled Entry is still absent" {
  let ordinal : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_model_call_ordinals",
    key: "unentered slot",
  }
  let settlement : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_model_call_settlements",
    key: "unsettled Entry",
  }
  for point in [ordinal, settlement] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(root, "run", b"run")
    defer close_original_model_state_test_database(database)
    let points = bind_original_model_state_test_points(database)
    let journal = original_model_state_test_journal(database, points, "")
    let absent : FixedArray[@publication_host.ClientJournalPhysicalKey] = [
      ordinal, settlement,
    ]
    assert_true(
      journal
      .read((rows, _) => {
        node_model_cut_absences_current(rows.record_reader(), absent)
      })
      .unwrap(),
    )
    add_original_model_state_test_row(
      database,
      point.namespace_name,
      point.key,
      b"new original",
    )
    let files = bind_test_original_model_state_files(journal, root, 4096L, 21L).unwrap()
    let body = b"parked Model state"
    let key = Bytes::make(32, b'\x31')
    let checks = Ref(0)
    let outcome = retain_node_original_model_state_at(
      files,
      { key: "run", revision: 0L, body: b"run", },
      {
        namespace_name: @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
        key: "sha256:" +
        "a".repeat(64) +
        ":sha256:" +
        "b".repeat(64) +
        ":sha256:" +
        "c".repeat(64),
      },
      "sha256:" + @sha.hex(body),
      key,
      body,
      4096L,
      _ => true,
      () => (),
      originals_current=rows => {
        checks.val += 1
        node_model_cut_absences_current(rows.record_reader(), absent)
      },
    )
    assert_eq(checks.val, 1)
    assert_true(outcome is DefinitelyNotCommitted(_))
    assert_eq(original_model_state_test_footprint(database), [12, 0, 0, 0])
  }
}

///|
fn original_model_state_test_journal(
  database : OriginalModelStateTestDatabase,
  points : @node_sqlite.SqlitePointBindings,
  fault : String,
  before_commit~ : (@node_journal.ReadRows) -> Unit = _ => (),
) -> @node_journal.Journal {
  bind_original_model_state_test_journal(database, points, fault, before_commit)
}

///|
extern "js" fn bind_original_model_state_test_journal(
  database : OriginalModelStateTestDatabase,
  points : @node_sqlite.SqlitePointBindings,
  fault : String,
  before_commit : (@node_journal.ReadRows) -> Unit,
) -> @node_journal.Journal =
  #|(db, points, fault, beforeCommit) => {
  #|  const insert = db.prepare('INSERT INTO actql_records VALUES (?, ?, 0, ?) ON CONFLICT DO NOTHING');
  #|  const replace = db.prepare('UPDATE actql_records SET revision=revision+1, body=?4 WHERE namespace=?1 AND record_key=?2 AND revision=?3');
  #|  const remove = db.prepare('DELETE FROM actql_records WHERE namespace=? AND record_key=? AND revision=? AND body=?');
  #|  const point = db.prepare('SELECT 1 FROM actql_records WHERE namespace=? AND record_key=? AND revision=? AND body=?');
  #|  const total = db.prepare('SELECT reservations FROM totals');
  #|  const usage = db.prepare('SELECT bytes, objects, reservations FROM usage WHERE namespace=?');
  #|  const reservation = db.prepare('SELECT bytes, objects FROM actql_capacity WHERE namespace=? AND reservation_key=?');
  #|  for (const statement of [total, usage, reservation]) statement.setReadBigInts(true);
  #|  const assertCurrent = () => { if (!db.isTransaction) throw new Error('outside Write/Read'); };
  #|  const exact = result => { if (result.changes !== 1) throw new Error('foreign capacity'); };
  #|  const rows = {
  #|    insert: ({namespace, key}, body) => exact(insert.run(namespace, key, body)),
  #|    matchExact: checks => checks.every(({key, revision, body}) => point.get(key.namespace, key.key, revision, body) !== undefined),
  #|    recordLoan: () => points.bind(assertCurrent),
  #|    recordWriteLoan: () => points.bindWrite(assertCurrent, insert, replace, insert, remove),
  #|    namespaceUsage: namespace => usage.get(namespace),
  #|    reservation: ({namespace, key}) => reservation.get(namespace, key),
  #|    storeUsage: () => ({...total.get(), records: null, payloadBytes: null}),
  #|    insertReservation: ({namespace, key}, {bytes, objects}) => db.prepare('INSERT INTO actql_capacity VALUES (?, ?, ?, ?)').run(namespace, key, bytes, objects),
  #|    insertNamespaceUsage: (namespace, {bytes, objects, reservations}) => db.prepare('INSERT INTO usage VALUES (?, ?, ?, ?)').run(namespace, bytes, objects, reservations),
  #|    replaceReservation: ({namespace, key}, before, after) => exact(db.prepare('UPDATE actql_capacity SET bytes=?, objects=? WHERE namespace=? AND reservation_key=? AND bytes=? AND objects=?').run(after.bytes, after.objects, namespace, key, before.bytes, before.objects)),
  #|    removeReservation: ({namespace, key}, before) => exact(db.prepare('DELETE FROM actql_capacity WHERE namespace=? AND reservation_key=? AND bytes=? AND objects=?').run(namespace, key, before.bytes, before.objects)),
  #|    replaceNamespaceUsage: (namespace, before, after) => exact(db.prepare('UPDATE usage SET bytes=?, objects=?, reservations=? WHERE namespace=? AND bytes=? AND objects=? AND reservations=?').run(after.bytes, after.objects, after.reservations, namespace, before.bytes, before.objects, before.reservations)),
  #|    removeNamespaceUsage: (namespace, before) => exact(db.prepare('DELETE FROM usage WHERE namespace=? AND bytes=? AND objects=? AND reservations=?').run(namespace, before.bytes, before.objects, before.reservations)),
  #|    replaceStoreUsage: (_, before, after) => {
  #|      if (db.prepare('UPDATE totals SET reservations=? WHERE reservations=?').run(after.reservations, before.reservations).changes !== 1) throw new Error('foreign usage');
  #|    },
  #|  };
  #|  const read = consume => { db.exec('BEGIN'); try { return consume(rows, {}); } finally { db.exec('ROLLBACK'); } };
  #|  const lost = new Error('reply lost');
  #|  return {
  #|    read,
  #|    readSnapshot: consume => read((rows) => consume(rows)),
  #|    write(consume, rollback) {
  #|      db.exec('BEGIN IMMEDIATE');
  #|      try {
  #|        consume(rows, {});
  #|        beforeCommit(rows);
  #|        if (fault === 'rollback') throw new Error('rollback before COMMIT');
  #|        db.exec('COMMIT');
  #|      } catch (error) { db.exec('ROLLBACK'); rollback(); throw error; }
  #|      if (fault === 'lost' || fault === 'unknown') throw lost;
  #|      return {stamp: {}};
  #|    },
  #|    recoverConfirmedWrite(cause, consume) { return cause === lost && fault === 'lost' && read(consume); },
  #|  };
  #|}

///|
extern "js" fn original_model_state_test_footprint(
  database : OriginalModelStateTestDatabase,
) -> FixedArray[Int32] =
  #|db => [
  #|  db.prepare("SELECT coalesce(sum(length(body)), 0) AS n FROM actql_records WHERE namespace NOT IN ('client_runs', 'client_submitted_intents')").get().n,
  #|  db.prepare('SELECT coalesce(sum(objects), 0) AS n FROM actql_capacity').get().n,
  #|  db.prepare('SELECT reservations FROM totals').get().reservations,
  #|  db.prepare('SELECT coalesce(sum(bytes), 0) AS n FROM actql_capacity').get().n,
  #|]

///|
test "original Model state commits and recovers one file reference and one reservation" {
  let selected : @publication_host.ClientJournalPhysicalRow = {
    key: "sha256:" + "a".repeat(64),
    revision: 0L,
    body: b"current Run",
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
    key: selected.key +
    ":sha256:" +
    "b".repeat(64) +
    ":sha256:" +
    "c".repeat(64),
  }
  let body = @utf8.encode(
    (
      #|{"text":"é\r\n","value":null}
    ),
  )
  let cid = "sha256:3ada88f800a49f9e0dacfc25b806ef89a46b4ce30f22c8d00ab64c0a6970a74d"
  assert_eq("sha256:" + @sha.hex(body), cid)
  let aad = @publication.original_model_state_evidence_aad(cid).unwrap()
  let key = Bytes::make(32, b'\x31')
  let quoted = @publication.private_evidence_record_bytes(
    body.length(),
    extent=@publication.OriginalModelState,
  ).unwrap()
  let exact_funding = 3L * quoted.to_int64() +
    4L * body.length().to_int64() +
    512L
  for
    fault in [
      "absent-run", "changed-run-revision", "changed-run-body", "reservation-limit",
      "unfunded", "rollback", "lost", "unknown",
    ] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(
      root,
      if fault == "absent-run" {
        "unrelated Run"
      } else {
        selected.key
      },
      selected.body,
    )
    defer close_original_model_state_test_database(database)
    if fault == "changed-run-revision" {
      advance_original_model_state_test_revision(
        database,
        "client_runs",
        selected.key,
      )
    }
    if fault == "changed-run-body" {
      replace_original_model_state_test_row(
        database,
        "client_runs",
        selected.key,
        selected.revision,
        b"other Run",
      )
    }
    let run_changed = ["absent-run", "changed-run-revision", "changed-run-body"].contains(
      fault,
    )
    let points = bind_original_model_state_test_points(database)
    let journal = original_model_state_test_journal(database, points, fault)
    let files = bind_test_original_model_state_files(journal, root, 4096L, 21L).unwrap()
    let funding_requests : Array[Int64] = []
    let outcome = retain_node_original_model_state_at(
      files,
      selected,
      target,
      cid,
      key,
      body,
      if fault == "reservation-limit" {
        0L
      } else {
        4096L
      },
      requested => {
        funding_requests.push(requested)
        let available = if fault == "unfunded" {
          exact_funding - 1L
        } else {
          exact_funding
        }
        requested <= available
      },
      () => (),
    )
    assert_eq(
      funding_requests,
      if run_changed || fault == "reservation-limit" {
        []
      } else {
        [exact_funding]
      },
    )
    let footprint = original_model_state_test_footprint(database)
    if run_changed ||
      ["rollback", "reservation-limit", "unfunded"].contains(fault) {
      guard outcome is DefinitelyNotCommitted(cause) else {
        abort("the original Model state must not be committed")
      }
      if run_changed {
        assert_eq(
          node_content_file_error_code(cause),
          Some("OriginalModelStateBindingMismatch"),
        )
      }
      assert_eq(footprint, [0, 0, 0, 0])
      let name = files.layout.file_name(target.key).unwrap()
      for
        path in [
          node_content_path(files.root, name),
          node_content_path(files.pending(), name),
        ] {
        assert_true(
          @node_journal.attempt(() => node_content_mark_at(path)) is Err(cause) &&
          node_content_missing(cause),
        )
      }
      continue
    }
    if fault == "lost" {
      assert_true(outcome is Committed(None))
    } else {
      assert_true(outcome is OutcomeUnknown(_, _))
    }
    assert_eq(footprint, [68, 1, 1, quoted])
    let name = files.layout.file_name(target.key).unwrap()
    let published_path = node_content_path(files.root, name)
    let pending_path = node_content_path(files.pending(), name)
    let published = node_content_mark_at(published_path)
    if fault == "unknown" {
      let pending = node_content_mark_at(pending_path)
      assert_eq(pending.inode(), published.inode())
      assert_eq(pending.device(), published.device())
      let exact_wire_bytes = @utf8.encode(original_model_store_contract_wire())
        .length()
        .to_int64() +
        name.length().to_int64()
      for
        (max_wire, max_entries, code) in [
          (exact_wire_bytes, 0L, "PublicationStoreBootstrapEntriesLimit"),
          (exact_wire_bytes - 1L, 1L, "PublicationStoreBootstrapWireLimit"),
        ] {
        guard bind_test_original_model_state_files(
            journal, root, max_wire, max_entries,
          )
          is Err(cause) else {
          abort("one-short opening must refuse")
        }
        assert_eq(node_content_file_error_code(cause), Some(code))
        assert_eq(node_content_mark_at(pending_path).inode(), pending.inode())
        assert_eq(
          node_content_mark_at(published_path).inode(),
          published.inode(),
        )
        assert_eq(original_model_state_test_footprint(database), footprint)
      }
      ignore(
        bind_test_original_model_state_files(
          journal, root, exact_wire_bytes, 1L,
        ).unwrap(),
      )
    }
    let reopened = bind_test_original_model_state_files(
      journal, root, 4096L, 21L,
    ).unwrap()
    assert_true(
      @node_journal.attempt(() => node_content_mark_at(pending_path))
      is Err(cause) &&
      node_content_missing(cause),
    )
    assert_eq(node_content_mark_at(published_path).inode(), published.inode())
    let other_key = journal.read((rows, _) => {
      read_node_original_model_state(
        reopened,
        rows,
        target,
        Bytes::make(32, b'\x32'),
        aad,
        cid,
        _ => true,
      )
    })
    assert_true(other_key is Err(_))
    let read_record_bytes = 68L
    let read_work_bytes = 7L * quoted.to_int64() + 512L
    let read_with_limit = (limit : Int64) => {
      let requested : Array[Int64] = []
      let remaining = Ref(limit)
      let original = journal
        .read((rows, _) => {
          let found = read_node_original_model_state(
            reopened,
            rows,
            target,
            key,
            aad,
            cid,
            extent => {
              requested.push(extent)
              if extent > remaining.val {
                false
              } else {
                remaining.val -= extent
                true
              }
            },
          )
          (found, remaining.val)
        })
        .unwrap()
      (original, requested)
    }
    for
      (limit, charges) in [
        (read_record_bytes - 1L, [read_record_bytes]),
        (
          read_record_bytes + read_work_bytes - 1L,
          [read_record_bytes, read_work_bytes],
        ),
      ] {
      let ((missing, _), requested) = read_with_limit(limit)
      assert_true(missing is None)
      assert_eq(requested, charges)
      assert_eq(original_model_state_test_footprint(database), footprint)
      let intact = node_content_mark_at(published_path)
      assert_eq(intact.inode(), published.inode())
      assert_eq(intact.device(), published.device())
    }
    let ((funded, remaining), charges) = read_with_limit(
      read_record_bytes + read_work_bytes,
    )
    let saved = funded.unwrap()
    assert_eq(charges, [read_record_bytes, read_work_bytes])
    assert_eq(remaining, 0L)
    assert_eq(saved.body, body)
    assert_eq(saved.reference.namespace_name, target.namespace_name)
    assert_eq(saved.reference.row.key, target.key)
    assert_eq(saved.reference.row.body.length(), 68)
    let retry_database = reopen_original_model_state_test_database(root)
    defer close_original_model_state_test_database(retry_database)
    let retry_journal = original_model_state_test_journal(
      retry_database,
      bind_original_model_state_test_points(retry_database),
      "",
    )
    let retry = bind_test_original_model_state_files(
      retry_journal, root, 4096L, 21L,
    ).unwrap()
    assert_true(
      retain_node_original_model_state_at(
        retry,
        selected,
        target,
        cid,
        key,
        body,
        4096L,
        _ => true,
        () => (),
      )
      is Committed(Some(_)),
    )
    assert_eq(node_content_mark_at(published_path).inode(), published.inode())
    assert_eq(original_model_state_test_footprint(database), footprint)
    advance_original_model_state_test_revision(
      database,
      target.namespace_name,
      target.key,
    )
    let link_target : @publication_host.ClientJournalPhysicalKey = {
      ..target,
      key: selected.key + ":sha256:" + "b".repeat(64),
    }
    let refused = journal.commit_run_write(
      _ => {
        Some({
          guards: [saved.reference],
          mutations: [
            { target: link_target, expected_revision: None, body: b"link", },
          ],
          exact_replacement: None,
        })
      },
      () => (),
    )
    assert_true(refused is Conflict(_))
    assert_eq(original_model_state_test_footprint(database), footprint)
  }
}

///|
test "original Model state refuses substituted evidence and recovers its exact encrypted bytes" {
  let run : @publication_host.ClientJournalPhysicalRow = {
    key: "sha256:" + "a".repeat(64),
    revision: 0L,
    body: b"current Run",
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
    key: run.key + ":sha256:" + "b".repeat(64) + ":sha256:" + "c".repeat(64),
  }
  let sibling = { ..run, key: "sha256:" + "d".repeat(64), }
  let sibling_target = {
    ..target,
    key: sibling.key + ":sha256:" + "b".repeat(64) + ":sha256:" + "c".repeat(64),
  }
  let unrelated_key = "sha256:" +
    "e".repeat(64) +
    ":sha256:" +
    "b".repeat(64) +
    ":sha256:" +
    "c".repeat(64)
  let malformed = b"not a reference"
  let wire =
    #|["actql-original-ledger-state/0.1",["17","2","3","11","7003","3002"],["17","0","0","0","0","0","0","7003","3002","7003"],["0","0","0"],null,[["0","0","0"],["0","0","0"],["0","0","0"]],"-3",["1","0","0",true,true,false,"reading",true],["-1","0","3","2",true,false,null,null,[false,false,false],null],[["-2","0","7000","3000",true,false,null,null,[false,false,false],null]],[],[]]
  let body = @utf8.encode(wire)
  let cid = "sha256:e6c6b87dc82a5b9e10b90e5546e57cf6d805587584df7cd796f8a61608350967"
  assert_eq("sha256:" + @sha.hex(body), cid)
  let aad = @publication.original_model_state_evidence_aad(cid).unwrap()
  let foreign_aad = @publication.private_evidence_aad("captured_input", cid).unwrap()
  let foreign_cid = "sha256:" + @sha.hex(body + b" ")
  let key = Bytes::make(32, b'\x31')
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  {
    let database = open_original_model_state_test_database(
      root,
      run.key,
      run.body,
    )
    defer close_original_model_state_test_database(database)
    add_original_model_state_test_row(
      database,
      "client_runs",
      sibling.key,
      sibling.body,
    )
    add_original_model_state_test_row(
      database,
      target.namespace_name,
      unrelated_key,
      malformed,
    )
    let unrelated_reads = observe_original_model_state_test_reads(
      database, unrelated_key,
    )
    let journal = original_model_state_test_journal(
      database,
      bind_original_model_state_test_points(database),
      "",
    )
    let files = bind_test_original_model_state_files(journal, root, 4096L, 21L).unwrap()
    assert_true(
      retain_node_original_model_state_at(
        files,
        { ..run, body: b"foreign Run", },
        target,
        cid,
        key,
        body,
        4096L,
        _ => abort("foreign Run must not fund custody"),
        () => (),
      )
      is DefinitelyNotCommitted(_),
    )
    assert_eq(original_model_state_test_footprint(database), [
      malformed.length(),
      0,
      0,
      0,
    ])
    for (owner, selection) in [(run, target), (sibling, sibling_target)] {
      assert_true(
        retain_node_original_model_state_at(
          files,
          owner,
          selection,
          cid,
          key,
          body,
          4096L,
          _ => true,
          () => (),
        )
        is Committed(_),
      )
    }
    assert_eq(unrelated_reads(), 0)
  }
  let database = reopen_original_model_state_test_database(root)
  defer close_original_model_state_test_database(database)
  let unrelated_reads = observe_original_model_state_test_reads(
    database, unrelated_key,
  )
  let journal = original_model_state_test_journal(
    database,
    bind_original_model_state_test_points(database),
    "",
  )
  let reopened = bind_test_original_model_state_files(journal, root, 4096L, 21L).unwrap()
  fn original_path(key : String) -> String {
    node_content_path(reopened.root, reopened.layout.file_name(key).unwrap())
  }
  fn envelope(path : String) -> Bytes {
    let fd = node_open_model_evidence_file(path)
    defer node_content_close(fd)
    read_model_evidence_file_exact(
      fd,
      node_content_file_mark(fd).size().to_int(),
      node_model_evidence_file_failure(),
    )
  }
  let path = original_path(target.key)
  let sibling_path = original_path(sibling_target.key)
  let encrypted = envelope(path)
  let sibling_envelope = envelope(sibling_path)
  assert_eq(encrypted.length(), sibling_envelope.length())
  assert_false(encrypted == sibling_envelope)
  assert_false(@utf8.decode(encrypted).contains(wire))
  let footprint = original_model_state_test_footprint(database)
  assert_eq(footprint, [136 + malformed.length(), 2, 1, 2 * encrypted.length()])
  fn read(aad : Bytes, cid : String, fund : (Int64) -> Bool) {
    journal.read((rows, _) => {
      read_node_original_model_state(
        reopened, rows, target, key, aad, cid, fund,
      )
    })
  }
  assert_true(read(aad, foreign_cid, _ => true) is Ok(None))
  assert_true(read(foreign_aad, cid, _ => true) is Err(_))
  let maximum = 7L * encrypted.length().to_int64() + 512L
  assert_true(read(aad, cid, quote => quote < maximum) is Ok(None))
  fn replace_prefix(prefix : Bytes) -> Unit raise {
    let fd = node_content_open(path, "r+", 0o600)
    defer node_content_close(fd)
    assert_eq(
      node_write_content_block(fd, prefix, 0, prefix.length()),
      prefix.length(),
    )
  }
  replace_prefix(b"0")
  assert_true(read(aad, cid, _ => true) is Ok(None))
  replace_prefix(sibling_envelope)
  assert_true(read(aad, cid, _ => true) is Ok(None))
  replace_prefix(encrypted)
  let recovered = read(aad, cid, quote => quote <= maximum).unwrap().unwrap()
  assert_eq(recovered.body, body)
  assert_eq(recovered.reference.row.key, target.key)
  assert_eq(envelope(sibling_path), sibling_envelope)
  assert_eq(unrelated_reads(), 0)
  assert_eq(original_model_state_test_footprint(database), footprint)
}

///|
test "the combined original Model Store observes the same legacy evidence" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"current Run",
  )
  defer close_original_model_state_test_database(database)
  let journal = original_model_state_test_journal(
    database,
    bind_original_model_state_test_points(database),
    "",
  )
  let files = bind_test_original_model_state_files(journal, root, 4096L, 21L).unwrap()
  let key = Bytes::make(32, b'\x1f')
  let original_path = node_content_path(files.root, "store.json")
  let denied = client_bind_node_original_model_storage(files, key, 4096L, () => {
    @node_journal.abort_write(
      node_publication_coded_error("OriginalTestOwnerStopped"),
    )
  })
  guard denied is Err(cause) else {
    abort("a stopped owner must not initialize the original Store")
  }
  assert_eq(
    node_content_file_error_code(cause),
    Some("OriginalTestOwnerStopped"),
  )
  assert_true(
    @node_journal.attempt(() => node_content_mark_at(original_path))
    is Err(missing) &&
    node_content_missing(missing),
  )
  let footprint_before = original_model_state_test_footprint(database)
  let binding = client_bind_node_original_model_storage(files, key, 4096L, () => {
    ()
  }).unwrap()
  let original_contract = node_content_mark_at(original_path)
  let expected_wire = b"{\"version\":\"actql-local-publication-store/0.1\",\"isolation\":\"execution-namespace\",\"store_authority_cid\":\"sha256:369ef16c95b40092851c0fe4080ee31f69a05b3e8751db10aea76e551ed3c3bb\"}"
  let reobservation_current = Ref(0)
  let short = client_bind_node_original_model_storage(
    files,
    key,
    expected_wire.length().to_int64() - 1L,
    () => reobservation_current.val += 1,
  )
  guard short is Err(cause) else {
    abort("one byte too short must refuse the original Store contract")
  }
  assert_eq(
    node_content_file_error_code(cause),
    Some("PublicationStoreBootstrapWireLimit"),
  )
  assert_eq(reobservation_current.val, 0)
  let exact = client_bind_node_original_model_storage(
    files,
    key,
    expected_wire.length().to_int64(),
    () => reobservation_current.val += 1,
  ).unwrap()
  assert_eq(reobservation_current.val, 1)
  assert_eq(
    @publication.run_evidence_value_json(exact.evidence),
    @publication.run_evidence_value_json(binding.evidence),
  )
  let evidence = client_read_node_original_model_storage(binding, files, key, () => {
    ()
  }).unwrap()
  assert_eq(
    @publication.run_evidence_value_identity(evidence),
    "sha256:def0626111185344268591e12444d24a149fa754fa925382ae3228637fa317cd",
  )
  assert_eq(@utf8.encode(binding.contract), expected_wire)
  let again = client_read_node_original_model_storage(binding, files, key, () => {
    ()
  }).unwrap()
  assert_true(physical_equal(again, evidence))
  let still_original = node_content_mark_at(original_path)
  assert_eq(
    (still_original.device(), still_original.inode()),
    (original_contract.device(), original_contract.inode()),
  )
  assert_eq(original_model_state_test_footprint(database), footprint_before)
  let stopped = client_read_node_original_model_storage(binding, files, key, () => {
    @node_journal.abort_write(
      node_publication_coded_error("OriginalTestOwnerStopped"),
    )
  })
  guard stopped is Err(cause) else {
    abort("a stopped owner must not observe storage evidence")
  }
  assert_eq(
    node_content_file_error_code(cause),
    Some("OriginalTestOwnerStopped"),
  )
  let previous_index = node_content_path(
    files.root,
    "delivery-attempts.sqlite3",
  )
  let previous = node_content_open(previous_index, "wx", 0o600)
  {
    defer node_content_close(previous)
    assert_eq(node_write_content_block(previous, b"old", 0, 3), 3)
  }
  assert_true(
    bind_test_original_model_state_files(journal, root, 4096L, 21L) is Err(_),
  )
  let previous = node_open_model_evidence_file(previous_index)
  {
    defer node_content_close(previous)
    assert_eq(
      read_model_evidence_file_exact(
        previous,
        3,
        node_model_evidence_file_failure(),
      ),
      b"old",
    )
  }
  node_content_unlink(previous_index)
  let rejected_owner_checks = Ref(0)
  let wrong_key = client_read_node_original_model_storage(
    binding,
    files,
    Bytes::make(32, b'\x20'),
    () => rejected_owner_checks.val += 1,
  )
  guard wrong_key is Err(cause) else {
    abort("a different key must refuse the original Store binding")
  }
  assert_eq(
    node_content_file_error_code(cause),
    Some("PrivateEvidenceKeyMismatch"),
  )
  let reopened = bind_test_original_model_state_files(journal, root, 4096L, 21L).unwrap()
  let foreign = client_read_node_original_model_storage(
    binding,
    reopened,
    key,
    () => rejected_owner_checks.val += 1,
  )
  guard foreign is Err(cause) else {
    abort("a different Store owner must refuse the original binding")
  }
  assert_eq(
    node_content_file_error_code(cause),
    Some("ForeignOriginalModelStorageBinding"),
  )
  assert_eq(rejected_owner_checks.val, 0)
  let rebound = client_bind_node_original_model_storage(reopened, key, 4096L, () => {
    ()
  }).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(rebound.evidence),
    @publication.run_evidence_value_json(evidence),
  )
  let fd = node_content_open(original_path, "r+", 0o600)
  {
    defer node_content_close(fd)
    assert_eq(node_write_content_block(fd, b"0", 0, 1), 1)
  }
  assert_true(
    client_read_node_original_model_storage(rebound, reopened, key, () => ())
    is Err(_),
  )
  node_content_unlink(original_path)
  assert_true(
    client_bind_node_original_model_storage(reopened, key, 4096L, () => ())
    is Err(_),
  )
  assert_true(
    @node_journal.attempt(() => node_content_mark_at(original_path))
    is Err(cause) &&
    node_content_missing(cause),
  )
}

///|
test "original Model state retirement discovers published Runs through the existing Scope index" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(root, "run", b"run")
  defer close_original_model_state_test_database(database)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  let definitions = []
  for index in 0..<17 {
    let number = index.to_string()
    let key = "sha256:" +
      (if index < 10 { "0" + number } else { number }) +
      "a".repeat(62)
    add_original_model_state_test_row(
      database, node_model_scope_index_namespace, key, b"unread index body",
    )
    definitions.push(key)
  }
  let scope = "sha256:" + "f".repeat(64)
  let published = @publication.publication_index_scope_storage_key(
    "test-namespace",
    scope,
    definitions[0],
    262144,
    65536,
    64,
  ).unwrap()
  add_original_model_state_test_row(
    database,
    @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
    published,
    b"present",
  )
  let recovered = client_list_node_direct_model_recovery(
    journal, "test-namespace", scope, "", 16,
  ).unwrap()
  assert_eq(
    recovered.definitions,
    FixedArray::from_array(definitions[1:16].to_owned()),
  )
  assert_eq(recovered.next, Some(definitions[15]))
  let first = client_list_node_original_model_retirement(journal, "").unwrap()
  assert_eq(
    first.definitions,
    FixedArray::from_array(definitions[:16].to_owned()),
  )
  assert_eq(first.next, recovered.next)
  let next = first.next.unwrap()
  let last = client_list_node_original_model_retirement(journal, next).unwrap()
  assert_eq(last.definitions, [definitions[16]])
  assert_eq(last.next, None)
  let sweep = client_start_node_original_model_retirement()
  let preparations = Ref(0)
  let discoveries = Ref(0)
  let attempted = []
  let failures = []
  fn tick() {
    client_advance_node_original_model_retirement(
      sweep,
      journal,
      () => {
        discoveries.val += 1
        if discoveries.val == 1 {
          @node_journal.abort_write(node_model_evidence_file_failure())
        }
      },
      () => {
        preparations.val += 1
        match preparations.val {
          1 => NoOriginalModelFiles
          2 => OriginalModelCleanupRemaining
          _ =>
            OriginalModelFiles(
              model_evidence_files(
                journal,
                root,
                original_model_state_capacity,
                OriginalModelStateFiles,
              ),
            )
        }
      },
      (definition, after) => {
        attempted.push((definition, after))
        if definition == definitions[5] {
          @node_journal.abort_write(node_model_evidence_file_failure())
        }
        if definition == definitions[0] && after is None {
          Some("next holding")
        } else {
          None
        }
      },
      (definition, _) => failures.push(definition),
      None,
    )
  }
  assert_eq(tick(), 60_000)
  assert_eq(tick(), 1)
  assert_eq(tick(), 1)
  assert_eq(discoveries.val, 0)
  assert_eq(tick(), 60_000)
  assert_eq(failures, [None])
  assert_eq(tick(), 1)
  assert_eq(discoveries.val, 2)
  assert_true(attempted.is_empty())
  assert_eq(tick(), 1)
  assert_eq(tick(), 1)
  assert_eq(attempted, [
    (definitions[0], None),
    (definitions[0], Some("next holding")),
  ])
  for index in 1..<16 {
    assert_eq(tick(), 1)
    assert_eq(attempted[index + 1], (definitions[index], None))
  }
  assert_eq(discoveries.val, 2)
  assert_eq(tick(), 1)
  assert_eq(discoveries.val, 3)
  assert_eq(tick(), 1)
  assert_eq(attempted[17], (definitions[16], None))
  assert_eq(failures, [None, Some(definitions[5])])
  assert_eq(tick(), 60_000)
  assert_eq(tick(), 1)
  assert_eq(discoveries.val, 4)
  assert_eq(preparations.val, 3)
  assert_true(
    client_list_node_original_model_retirement(journal, "foreign") is Err(_),
  )
  add_original_model_state_test_row(
    database,
    node_model_scope_index_namespace,
    "z".repeat(72),
    b"bad key",
  )
  assert_true(
    client_list_node_original_model_retirement(journal, next) is Err(_),
  )
}

///|
test "original Model state retirement pages only holdings of the selected Run" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let run : @publication_host.ClientJournalPhysicalRow = {
    key: "sha256:" + "b".repeat(64),
    revision: 0L,
    body: b"current Run",
  }
  let database = open_original_model_state_test_database(
    root,
    run.key,
    run.body,
  )
  defer close_original_model_state_test_database(database)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  let namespace_name = @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE
  fn holding(link) {
    link + ":sha256:" + "f".repeat(64)
  }
  let expected = []
  for digit in "012345678" {
    let link = run.key + ":sha256:" + digit.to_string().repeat(64)
    let key = holding(link)
    if digit != '8' {
      add_original_model_state_test_row(database, namespace_name, link, b"Link")
    }
    add_original_model_state_test_row(database, namespace_name, key, b"Holding")
    expected.push(key)
  }
  for digit in ['a', 'c'] {
    let sibling = "sha256:" +
      digit.to_string().repeat(64) +
      ":sha256:" +
      "a".repeat(64)
    add_original_model_state_test_row(
      database,
      namespace_name,
      holding(sibling),
      b"Sibling",
    )
  }
  fn page(after) {
    journal
    .read((rows, _) => {
      read_node_original_model_state_retirement_page(rows, run, after)
    })
    .unwrap()
  }
  let (first, next) = page(None).unwrap()
  let (last, end) = page(next).unwrap()
  assert_eq(first, expected[:8].to_owned())
  assert_eq(next, Some(expected[7]))
  assert_eq(last, [expected[8]])
  assert_eq(end, None)
  let malformed = run.key + ":" + "z".repeat(ORIGINAL_MODEL_STATE_KEY_BYTES)
  add_original_model_state_test_row(
    database, namespace_name, malformed, b"Oversize",
  )
  assert_true(page(next) is Err(_))
}

///|
test "cold Model retirement recovers one page without the Provider's key or budget" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let run : @publication_host.ClientJournalPhysicalRow = {
    key: "sha256:" + "a".repeat(64),
    revision: 0L,
    body: b"current Run",
  }
  let database = open_original_model_state_test_database(
    root,
    run.key,
    run.body,
  )
  defer close_original_model_state_test_database(database)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  assert_true(
    client_borrow_node_original_model_retirement_files(
      client_prepare_node_original_model_recovery_files(journal, root),
      _ => false,
      () => (),
      None,
      ignore,
    )
    is Ok(NoOriginalModelFiles),
  )
  let provider = bind_test_original_model_state_files(journal, root, 4096L, 21L).unwrap()
  let body = b"original Model state"
  let cid = "sha256:" + @sha.hex(body)
  let key = Bytes::make(32, b'\x31')
  let names = []
  for ordinal in 0..<17 {
    let prefix = if ordinal < 10 { "0".repeat(63) } else { "0".repeat(62) }
    let suffix = prefix + ordinal.to_string()
    let holding : @publication_host.ClientJournalPhysicalKey = {
      namespace_name: @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
      key: run.key + ":sha256:" + "b".repeat(64) + ":sha256:" + suffix,
    }
    assert_true(
      retain_node_original_model_state_at(
        provider,
        run,
        holding,
        cid,
        key,
        body,
        4096L,
        _ => true,
        () => (),
      )
      is Committed(_),
    )
    let name = provider.layout.file_name(holding.key).unwrap()
    node_content_link(
      node_content_path(provider.root, name),
      node_content_path(provider.pending(), name),
    )
    names.push(name)
  }
  let original_usage = original_model_state_test_footprint(database)
  let charges = Ref(0)
  let currents = Ref(0)
  fn cold(fund) {
    client_borrow_node_original_model_retirement_files(
      client_prepare_node_original_model_recovery_files(journal, root),
      fund,
      () => currents.val += 1,
      None,
      ignore,
    )
  }
  assert_true(cold(_ => false) is Err(_))
  assert_eq(original_model_state_test_footprint(database), original_usage)
  assert_true(
    cold(_ => {
      charges.val += 1
      true
    })
    is Ok(OriginalModelCleanupRemaining),
  )
  assert_eq(charges.val, 16)
  let still_pending = names.filter(name => {
    @node_journal.attempt(() => {
      node_content_mark_at(node_content_path(provider.pending(), name))
    })
    is Ok(_)
  })
  assert_eq(still_pending.length(), 1)
  assert_true(
    bind_test_original_model_state_files(journal, root, 4096L, 0L) is Err(_),
  )
  assert_true(
    cold(_ => {
      charges.val += 1
      true
    })
    is Ok(OriginalModelFiles(_)),
  )
  assert_eq(charges.val, 17)
  assert_eq(currents.val, 3)
  assert_eq(original_model_state_test_footprint(database), original_usage)
  assert_true(
    bind_test_original_model_state_files(journal, root, 4096L, 0L) is Ok(_),
  )
}

///|
fn add_original_model_state_retirement_test_cut(
  database : OriginalModelStateTestDatabase,
  run : @publication_host.ClientJournalPhysicalRow,
  holding : @publication_host.ClientJournalPhysicalRow,
  confirmed : Bool,
) -> Int32 {
  let namespace_name = @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE
  let scope_cid = holding.key[72:143].to_owned()
  let state_cid = holding.key[144:].to_owned()
  let definition_cid = "sha256:" + "3".repeat(64)
  let scope : @publication_host.ClientJournalPhysicalRow = {
    key: definition_cid,
    revision: 0L,
    body: b"exact Model scope",
  }
  add_original_model_state_test_row(
    database,
    node_model_scope_index_namespace,
    scope.key,
    scope.body,
  )
  fn exact(
    namespace_name : String,
    row : @publication_host.ClientJournalPhysicalRow,
  ) -> Json {
    [
      Json::string(namespace_name),
      Json::string(row.key),
      Json::number(row.revision.to_double()),
      Json::string("sha256:" + @sha.hex(row.body)),
    ]
  }
  let link : Json = {
    "link": "resource cut",
    "resourceStateCid": state_cid,
    "originalFacts": [
      exact("client_runs", run),
      exact(node_model_scope_index_namespace, scope),
      exact(namespace_name, holding),
    ],
  }
  let operation_id = "recorded cut operation"
  let wire : Json = {
    "operation_id": operation_id,
    "identity": {
      "runId": "retained run",
      "runDefinitionCid": definition_cid,
      "preparedInvocationCid": definition_cid,
      "scopeCid": scope_cid,
      "providerBindingCid": definition_cid,
      "inputArtifactCid": definition_cid,
      "taskIndex": 0,
      "strategyRevision": 0,
    },
    "linked_cut_wire": link.stringify(),
    "request_binding": if confirmed {
      { "operation_id": operation_id, "resource_state_cid": state_cid }
    } else {
      Json::null()
    },
    "phase": if confirmed {
      "confirmed"
    } else {
      "ready"
    },
  }
  let body = @utf8.encode(wire.stringify())
  let key = holding.key[:143].to_owned()
  add_original_model_state_test_row(database, namespace_name, key, body)
  if confirmed {
    replace_original_model_state_test_row(
      database, namespace_name, key, 3L, body,
    )
  }
  scope.body.length() + body.length()
}

///|
test "original Model state retirement keeps accounting and unlink recoverable as one decision" {
  let namespace_name = @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE
  let key = Bytes::make(32, b'\x31')
  let body = b"original Model state"
  let cid = "sha256:" + @sha.hex(body)
  let quoted = @publication.private_evidence_record_bytes(
    body.length(),
    extent=@publication.OriginalModelState,
  ).unwrap()
  fn original(digit : String) -> @publication_host.ClientJournalPhysicalRow {
    { key: "sha256:" + digit.repeat(64), revision: 0L, body: b"current Run", }
  }
  fn holding(
    run : @publication_host.ClientJournalPhysicalRow,
    suffix : String,
  ) -> String {
    run.key + ":sha256:" + "b".repeat(64) + ":sha256:" + suffix.repeat(64)
  }
  fn submission(
    run : @publication_host.ClientJournalPhysicalRow,
  ) -> @publication_host.ClientJournalPhysicalRow {
    { key: run.key, revision: 0L, body: b"terminal Submission", }
  }
  let selected = original("a")
  let other = original("d")
  for
    fault in [
      "changed-run", "changed-submission", "missing-holding", "rollback", "unknown",
      "active-cut", "confirmed-cut", "",
    ] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(
      root,
      selected.key,
      selected.body,
    )
    defer close_original_model_state_test_database(database)
    add_original_model_state_test_row(
      database,
      "client_runs",
      other.key,
      other.body,
    )
    for run in [selected, other] {
      let row = submission(run)
      add_original_model_state_test_row(
        database,
        "client_submitted_intents",
        row.key,
        row.body,
      )
    }
    let points = bind_original_model_state_test_points(database)
    let journal = original_model_state_test_journal(database, points, "")
    let initial = bind_test_original_model_state_files(
      journal, root, 4096L, 21L,
    ).unwrap()
    let extra = holding(selected, "d")
    for
      (run, key_name) in [
        (selected, holding(selected, "c")),
        (selected, extra),
        (other, holding(other, "c")),
      ] {
      assert_true(
        retain_node_original_model_state_at(
          initial,
          run,
          { namespace_name, key: key_name, },
          cid,
          key,
          body,
          4096L,
          _ => true,
          () => (),
        )
        is Committed(_),
      )
    }
    fn read_reference(run : @publication_host.ClientJournalPhysicalRow) {
      journal
      .read((rows, _) => {
        let reader = client_bind_node_publication_read(
          rows.record_reader(),
          _ => true,
          None,
        )
        reader.point(namespace_name, holding(run, "c"), 68L).unwrap().unwrap()
      })
      .unwrap()
    }
    let reference = read_reference(selected)
    let foreign_reference = read_reference(other)
    let check_cut = (rows : @node_journal.ReadRows) => {
      client_check_node_model_resource_cuts_before_commit(rows, 32)
    }
    let retained_cut_bytes = if fault == "active-cut" ||
      fault == "confirmed-cut" {
      let bytes = add_original_model_state_retirement_test_cut(
        database,
        selected,
        reference,
        fault == "confirmed-cut",
      )
      assert_true(journal.read((rows, _) => check_cut(rows)) is Ok(_))
      bytes
    } else {
      0
    }
    let target_name = initial.layout.file_name(reference.key).unwrap()
    let other_name = initial.layout.file_name(foreign_reference.key).unwrap()
    let target_file = node_content_path(initial.root, target_name)
    let pending = node_content_path(initial.pending(), target_name)
    let extra_name = initial.layout.file_name(extra).unwrap()
    let extra_file = node_content_path(initial.root, extra_name)
    let extra_pending = node_content_path(initial.pending(), extra_name)
    let other_file = node_content_path(initial.root, other_name)
    let original_mark = node_content_mark_at(other_file)
    let removal_journal = original_model_state_test_journal(
      database,
      points,
      fault,
      before_commit=check_cut,
    )
    let files = bind_test_original_model_state_files(
      removal_journal, root, 4096L, 21L,
    ).unwrap()
    let saved = submission(selected)
    let keys = [
      reference.key,
      if fault == "missing-holding" {
        holding(selected, "e")
      } else {
        extra
      },
    ]
    let writes = Ref(0)
    let result = retire_node_original_model_state_page(
      files,
      if fault == "changed-run" {
        { ..selected, revision: 1L, }
      } else {
        selected
      },
      if fault == "changed-submission" {
        { ..saved, body: b"prior Submission", }
      } else {
        saved
      },
      keys[:],
      _ => true,
      () => writes.val += 1,
    )
    assert_eq(writes.val, 1)
    if fault == "changed-run" ||
      fault == "changed-submission" ||
      fault == "missing-holding" ||
      fault == "rollback" ||
      fault == "active-cut" {
      assert_true(result is DefinitelyNotCommitted(_))
      assert_eq(original_model_state_test_footprint(database), [
        204 + retained_cut_bytes,
        3,
        1,
        3 * quoted,
      ])
      assert_true(node_content_mark_at(target_file).is_file())
      assert_true(node_content_mark_at(extra_file).is_file())
      for path in [pending, extra_pending] {
        assert_true(
          @node_journal.attempt(() => node_content_mark_at(path)) is Err(cause) &&
          node_content_missing(cause),
        )
      }
      continue
    }
    assert_eq(original_model_state_test_footprint(database), [
      68 + retained_cut_bytes,
      1,
      1,
      quoted,
    ])
    if fault == "unknown" {
      assert_true(result is OutcomeUnknown(_, _))
      assert_true(node_content_mark_at(target_file).is_file())
      assert_true(node_content_mark_at(pending).is_file())
      assert_true(node_content_mark_at(extra_file).is_file())
      assert_true(node_content_mark_at(extra_pending).is_file())
      assert_true(
        drive_node_original_model_state_retirement_page(
          files,
          other,
          submission(other),
          None,
          _ => true,
          () => abort("pending page cannot borrow the Journal"),
        )
        is Err(_),
      )
      assert_true(
        retain_node_original_model_state_at(
          files,
          other,
          { namespace_name, key: holding(other, "f"), },
          cid,
          key,
          body,
          4096L,
          _ => true,
          () => abort("pending files cannot stage a write"),
        )
        is Unavailable(_),
      )
    } else {
      assert_true(result is Committed(_))
    }
    let reopening_journal = original_model_state_test_journal(
      database,
      points,
      "",
      before_commit=check_cut,
    )
    let reopened = bind_test_original_model_state_files(
      reopening_journal, root, 4096L, 21L,
    ).unwrap()
    for path in [target_file, pending, extra_file, extra_pending] {
      assert_true(
        @node_journal.attempt(() => node_content_mark_at(path)) is Err(cause) &&
        node_content_missing(cause),
      )
    }
    let retained = node_content_mark_at(other_file)
    assert_eq(retained.inode(), original_mark.inode())
    assert_true(
      retire_node_original_model_state_page(
        reopened,
        selected,
        submission(selected),
        [foreign_reference.key][:],
        _ => true,
        () => (),
      )
      is Unavailable(_),
    )
    assert_true(
      drive_node_original_model_state_retirement_page(
        reopened,
        other,
        submission(other),
        None,
        _ => true,
        () => (),
      )
      is Ok(None),
    )
    assert_eq(original_model_state_test_footprint(database), [
      retained_cut_bytes, 0, 0, 0,
    ])
  }
}
