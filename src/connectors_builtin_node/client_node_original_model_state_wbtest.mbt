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
  #|    CREATE TABLE actql_capacity (namespace TEXT PRIMARY KEY, reservation_key TEXT, bytes INTEGER, objects INTEGER) STRICT;
  #|    CREATE TABLE usage (namespace TEXT PRIMARY KEY, bytes INTEGER, objects INTEGER, reservations INTEGER) STRICT;
  #|    CREATE TABLE totals (reservations INTEGER) STRICT;
  #|    INSERT INTO totals VALUES (0);`);
  #|  db.prepare("INSERT INTO actql_records VALUES ('client_runs', ?, 0, ?)").run(run, body);
  #|  return db;
  #|}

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
    "SELECT record_key, revision, length(body) AS body_bytes FROM actql_records WHERE namespace=? AND record_key=?",
    "SELECT body FROM actql_records WHERE namespace=? AND record_key=? AND revision=? AND length(body)=?",
    "SELECT 1 FROM actql_records WHERE namespace=? AND record_key=? AND revision=? AND body=?",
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
extern "js" fn advance_original_model_state_test_revision(
  database : OriginalModelStateTestDatabase,
  namespace_name : String,
  key : String,
) -> Unit =
  #|(db, namespace, key) => { db.prepare('UPDATE actql_records SET revision=revision+1 WHERE namespace=? AND record_key=?').run(namespace, key); }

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
    let files = client_bind_node_original_model_state_files(
      journal, root, 4096L, 21L,
    ).unwrap()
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
extern "js" fn original_model_state_test_journal(
  database : OriginalModelStateTestDatabase,
  points : @node_sqlite.SqlitePointBindings,
  fault : String,
) -> @node_journal.Journal =
  #|(db, points, fault) => {
  #|  const insert = db.prepare('INSERT INTO actql_records VALUES (?, ?, 0, ?) ON CONFLICT DO NOTHING');
  #|  const point = db.prepare('SELECT 1 FROM actql_records WHERE namespace=? AND record_key=? AND revision=? AND body=?');
  #|  const total = db.prepare('SELECT reservations FROM totals');
  #|  const usage = db.prepare('SELECT bytes, objects, reservations FROM usage WHERE namespace=?');
  #|  const reservation = db.prepare('SELECT bytes, objects FROM actql_capacity WHERE namespace=? AND reservation_key=?');
  #|  for (const statement of [total, usage, reservation]) statement.setReadBigInts(true);
  #|  const assertCurrent = () => { if (!db.isTransaction) throw new Error('outside Write/Read'); };
  #|  const rows = {
  #|    matchExact: checks => checks.every(({key, revision, body}) => point.get(key.namespace, key.key, revision, body) !== undefined),
  #|    recordLoan: () => points.bind(assertCurrent),
  #|    recordWriteLoan: () => points.bindWrite(assertCurrent, insert, insert, insert, insert),
  #|    namespaceUsage: namespace => usage.get(namespace),
  #|    reservation: ({namespace, key}) => reservation.get(namespace, key),
  #|    storeUsage: () => ({...total.get(), records: null, payloadBytes: null}),
  #|    insertReservation: ({namespace, key}, {bytes, objects}) => db.prepare('INSERT INTO actql_capacity VALUES (?, ?, ?, ?)').run(namespace, key, bytes, objects),
  #|    insertNamespaceUsage: (namespace, {bytes, objects, reservations}) => db.prepare('INSERT INTO usage VALUES (?, ?, ?, ?)').run(namespace, bytes, objects, reservations),
  #|    replaceStoreUsage: (_, before, after) => {
  #|      if (db.prepare('UPDATE totals SET reservations=? WHERE reservations=?').run(after.reservations, before.reservations).changes !== 1) throw new Error('foreign usage');
  #|    },
  #|  };
  #|  const read = consume => { db.exec('BEGIN'); try { return consume(rows, {}); } finally { db.exec('ROLLBACK'); } };
  #|  const lost = new Error('reply lost');
  #|  return {
  #|    read,
  #|    write(consume, rollback) {
  #|      db.exec('BEGIN IMMEDIATE');
  #|      try {
  #|        consume(rows, {});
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
  #|  db.prepare("SELECT coalesce(sum(length(body)), 0) AS n FROM actql_records WHERE namespace<>'client_runs'").get().n,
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
  let body = b"original Model state"
  let cid = "sha256:" + @sha.hex(body)
  let aad = @publication.original_model_state_evidence_aad(cid).unwrap()
  let key = Bytes::make(32, b'\x31')
  let quoted = @publication.private_evidence_record_bytes(
    body.length(),
    extent=@publication.OriginalModelState,
  ).unwrap()
  for fault in ["unfunded", "rollback", "lost", "unknown"] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(
      root,
      selected.key,
      selected.body,
    )
    defer close_original_model_state_test_database(database)
    let points = bind_original_model_state_test_points(database)
    let journal = original_model_state_test_journal(database, points, fault)
    let files = client_bind_node_original_model_state_files(
      journal, root, 4096L, 21L,
    ).unwrap()
    let outcome = retain_node_original_model_state_at(
      files,
      selected,
      target,
      cid,
      key,
      body,
      4096L,
      _ => fault != "unfunded",
      () => (),
    )
    let footprint = original_model_state_test_footprint(database)
    if fault == "rollback" || fault == "unfunded" {
      assert_true(outcome is DefinitelyNotCommitted(_))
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
    let reopened = client_bind_node_original_model_state_files(
      journal, root, 4096L, 21L,
    ).unwrap()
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
    let saved = journal
      .read((rows, _) => {
        read_node_original_model_state(reopened, rows, target, key, aad, cid, _ => {
          true
        })
      })
      .unwrap()
      .unwrap()
    assert_eq(saved.body, body)
    assert_eq(saved.reference.namespace_name, target.namespace_name)
    assert_eq(saved.reference.row.key, target.key)
    assert_eq(saved.reference.row.body.length(), 68)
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
  let files = client_bind_node_original_model_state_files(
    journal, root, 4096L, 21L,
  ).unwrap()
  let key = Bytes::make(32, b'\x1f')
  let binding = client_bind_node_original_model_storage(files, key, 4096L, () => {
    ()
  }).unwrap()
  let expected_wire = b"{\"version\":\"actql-local-publication-store/0.1\",\"isolation\":\"execution-namespace\",\"store_authority_cid\":\"sha256:369ef16c95b40092851c0fe4080ee31f69a05b3e8751db10aea76e551ed3c3bb\"}"
  assert_true(
    client_bind_node_original_model_storage(
      files,
      key,
      expected_wire.length().to_int64() - 1L,
      () => (),
    )
    is Err(_),
  )
  let evidence = client_read_node_original_model_storage(binding, files, key, () => {
    ()
  }).unwrap()
  assert_eq(
    @publication.run_evidence_value_identity(evidence),
    "sha256:def0626111185344268591e12444d24a149fa754fa925382ae3228637fa317cd",
  )
  assert_eq(@utf8.encode(binding.contract), expected_wire)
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
    client_bind_node_original_model_state_files(journal, root, 4096L, 21L)
    is Err(_),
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
  assert_true(
    client_read_node_original_model_storage(
      binding,
      files,
      Bytes::make(32, b'\x20'),
      () => (),
    )
    is Err(_),
  )
  let reopened = client_bind_node_original_model_state_files(
    journal, root, 4096L, 21L,
  ).unwrap()
  assert_true(
    client_read_node_original_model_storage(binding, reopened, key, () => ())
    is Err(_),
  )
  let rebound = client_bind_node_original_model_storage(reopened, key, 4096L, () => {
    ()
  }).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(rebound.evidence),
    @publication.run_evidence_value_json(evidence),
  )
  let original_path = node_content_path(files.root, "store.json")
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
